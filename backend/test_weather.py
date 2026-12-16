import sys
import unittest
from pathlib import Path
from unittest.mock import patch

import requests
from bson import ObjectId
from fastapi import HTTPException

BACKEND_DIR = Path(__file__).resolve().parent
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

import main  # noqa: E402


class FakeHistoryCollection:
    def __init__(self):
        self.docs = []

    def insert_one(self, doc):
        stored = dict(doc)
        stored["_id"] = ObjectId()
        self.docs.append(stored)

        class InsertResult:
            inserted_id = stored["_id"]

        return InsertResult()


class FakeDb:
    def __init__(self):
        self.recommendation_history = FakeHistoryCollection()


class WeatherAndRecommendationTests(unittest.TestCase):
    def setUp(self):
        main._clear_weather_caches()

    def tearDown(self):
        main._clear_weather_caches()

    def test_get_live_weather_returns_parsed_weather_on_success(self):
        geocode_payload = {
            "results": [
                {
                    "name": "Chalisgaon",
                    "country_code": "IN",
                    "admin1": "Maharashtra",
                    "latitude": 20.4638,
                    "longitude": 75.0158,
                }
            ]
        }
        forecast_payload = {
            "timezone": "Asia/Kolkata",
            "current": {
                "time": "2026-12-03T20:30",
                "temperature_2m": 24.3,
                "relative_humidity_2m": 57,
                "precipitation": 0.0,
                "weather_code": 2,
                "wind_speed_10m": 6.1,
            },
        }

        with patch.object(
            main,
            "_open_meteo_get",
            side_effect=[geocode_payload, forecast_payload],
        ) as mock_get:
            weather = main.get_live_weather("Chalisgaon", "Jalgaon", "Maharashtra")

        self.assertEqual(mock_get.call_count, 2)
        self.assertEqual(weather["location"], "Chalisgaon")
        self.assertEqual(weather["district"], "Jalgaon")
        self.assertEqual(weather["temperature"], 24.3)
        self.assertEqual(weather["humidity"], 57)
        self.assertEqual(weather["rainfall"], 0.0)
        self.assertEqual(weather["description"], "Partly cloudy")
        self.assertEqual(weather["wind_speed"], 6.1)
        self.assertEqual(weather["timezone"], "Asia/Kolkata")

    def test_get_live_weather_handles_dns_failure_with_clear_503(self):
        geocode_payload = {
            "results": [
                {
                    "name": "Chalisgaon",
                    "country_code": "IN",
                    "latitude": 20.4638,
                    "longitude": 75.0158,
                }
            ]
        }
        dns_error = requests.ConnectionError(
            "HTTPSConnectionPool(host='api.open-meteo.com', port=443): "
            "Max retries exceeded: Failed to resolve 'api.open-meteo.com'"
        )

        with patch.object(
            main,
            "_open_meteo_get",
            side_effect=[geocode_payload, dns_error],
        ), patch.object(main, "_weather_fallback_providers", return_value=None):
            with self.assertRaises(HTTPException) as ctx:
                main.get_live_weather("Chalisgaon", "Jalgaon", "Maharashtra")

        self.assertEqual(ctx.exception.status_code, 503)
        self.assertIn("DNS", ctx.exception.detail)
        self.assertIn("try again", ctx.exception.detail.lower())

    def test_get_live_weather_handles_timeout_with_clear_504(self):
        geocode_payload = {
            "results": [
                {
                    "name": "Chalisgaon",
                    "country_code": "IN",
                    "latitude": 20.4638,
                    "longitude": 75.0158,
                }
            ]
        }

        with patch.object(
            main,
            "_open_meteo_get",
            side_effect=[geocode_payload, requests.Timeout("Read timed out")],
        ), patch.object(main, "_weather_fallback_providers", return_value=None):
            with self.assertRaises(HTTPException) as ctx:
                main.get_live_weather("Chalisgaon", "Jalgaon", "Maharashtra")

        self.assertEqual(ctx.exception.status_code, 504)
        self.assertIn("timed out", ctx.exception.detail.lower())

    def test_get_live_weather_rejects_incomplete_weather_payload(self):
        geocode_payload = {
            "results": [
                {
                    "name": "Chalisgaon",
                    "country_code": "IN",
                    "latitude": 20.4638,
                    "longitude": 75.0158,
                }
            ]
        }
        incomplete_payload = {"current": {"temperature_2m": 24.3}}

        with patch.object(
            main,
            "_open_meteo_get",
            side_effect=[geocode_payload, incomplete_payload],
        ), patch.object(main, "_weather_fallback_providers", return_value=None):
            with self.assertRaises(HTTPException) as ctx:
                main.get_live_weather("Chalisgaon", "Jalgaon", "Maharashtra")

        self.assertEqual(ctx.exception.status_code, 502)
        self.assertIn("Incomplete weather data", ctx.exception.detail)

    def test_geocode_taluka_surfaces_network_error_instead_of_404(self):
        with patch.object(
            main,
            "_open_meteo_get",
            side_effect=requests.Timeout("Connect timed out"),
        ), patch.object(main, "_geocode_fallback_providers", return_value=None):
            with self.assertRaises(HTTPException) as ctx:
                main.geocode_taluka("Chalisgaon", "Jalgaon", "Maharashtra")

        self.assertEqual(ctx.exception.status_code, 504)
        self.assertIn("timed out", ctx.exception.detail.lower())

    def test_recommend_for_farmer_succeeds_with_live_weather_shape(self):
        farmer_id = str(ObjectId())
        farm_doc = {
            "location": "Chalisgaon, Jalgaon",
            "taluka": "Chalisgaon",
            "district": "Jalgaon",
            "previousCrop": "Cotton",
            "landArea": 2.5,
            "waterAvailability": "Medium",
            "budget": 50000,
            "farmingSeason": "Kharif",
        }
        soil_doc = {
            "valuesVerified": True,
            "nitrogen": None,
            "phosphorus": 56.0,
            "potassium": 157.0,
            "soilPH": 6.6,
        }
        weather_doc = {
            "location": "Chalisgaon",
            "district": "Jalgaon",
            "state": "Maharashtra",
            "temperature": 24.3,
            "humidity": 57.0,
            "rainfall": 0.0,
            "description": "Partly cloudy",
            "wind_speed": 6.1,
            "latitude": 20.4638,
            "longitude": 75.0158,
            "weather_time": "2026-12-03T20:30",
            "timezone": "Asia/Kolkata",
        }
        fake_db = FakeDb()

        with patch.object(
            main, "get_latest_farm_and_soil", return_value=(farm_doc, soil_doc)
        ), patch.object(
            main, "get_live_weather", return_value=weather_doc
        ), patch.object(
            main, "db", fake_db
        ):
            res = main.recommend_for_farmer(
                main.RecommendationRequest(userId=farmer_id)
            )

        self.assertTrue(res["success"])
        self.assertEqual(res["modelUsed"], "without_N")
        self.assertEqual(res["weather"]["temperature"], 24.3)
        self.assertTrue(len(res["recommendations"]) >= 1)
        self.assertEqual(len(fake_db.recommendation_history.docs), 1)

    def test_open_meteo_get_bounds_timeout_and_disables_retry_after_sleep(self):
        captured = {}

        class DummyResponse:
            def raise_for_status(self):
                return None

            def json(self):
                return {"ok": True}

        class DummySession:
            def __init__(self):
                self.adapters = {}

            def __enter__(self):
                return self

            def __exit__(self, exc_type, exc, tb):
                return False

            def mount(self, prefix, adapter):
                self.adapters[prefix] = adapter

            def get(self, url, params=None, timeout=None):
                captured["timeout"] = timeout
                captured["adapter"] = self.adapters["https://"]
                return DummyResponse()

        with patch.object(main.requests, "Session", return_value=DummySession()):
            data = main._open_meteo_get(
                "https://api.open-meteo.com/v1/forecast",
                params={"latitude": 20.46, "longitude": 75.01},
            )

        self.assertEqual(data, {"ok": True})
        self.assertEqual(captured["timeout"], (6, 10))
        retry = captured["adapter"].max_retries
        self.assertFalse(retry.respect_retry_after_header)
        self.assertNotIn(429, retry.status_forcelist)
        self.assertEqual(retry.total, 1)

    def test_rate_limit_429_returns_503_without_fabricating_weather(self):
        resp = requests.Response()
        resp.status_code = 429
        rate_err = requests.HTTPError("429 Too Many Requests", response=resp)

        with patch.object(
            main, "_open_meteo_get", side_effect=rate_err
        ) as mock_get, patch.object(
            main, "_geocode_fallback_providers", return_value=None
        ):
            with self.assertRaises(HTTPException) as ctx:
                main.get_live_weather("Chalisgaon", "Jalgaon", "Maharashtra")

        self.assertEqual(ctx.exception.status_code, 503)
        self.assertIn("rate limited", ctx.exception.detail.lower())
        # Should stop after the first 429 without cascading through all fallback search names.
        self.assertEqual(mock_get.call_count, 1)

    def test_geocode_and_weather_cache_hits_and_ttl_expiry(self):
        geocode_payload = {
            "results": [
                {
                    "name": "Chalisgaon",
                    "country_code": "IN",
                    "admin1": "Maharashtra",
                    "latitude": 20.4638,
                    "longitude": 75.0158,
                }
            ]
        }
        forecast_payload = {
            "timezone": "Asia/Kolkata",
            "current": {
                "temperature_2m": 28.0,
                "relative_humidity_2m": 45,
                "precipitation": 0.0,
                "weather_code": 0,
                "wind_speed_10m": 5.0,
                "time": "2026-12-14T12:00",
            },
        }
        updated_forecast_payload = {
            "timezone": "Asia/Kolkata",
            "current": {
                "temperature_2m": 31.5,
                "relative_humidity_2m": 40,
                "precipitation": 1.2,
                "weather_code": 2,
                "wind_speed_10m": 7.0,
                "time": "2026-12-14T12:15",
            },
        }
        now = [1000.0]

        def fake_monotonic():
            return now[0]

        with patch.object(
            main.time, "monotonic", side_effect=fake_monotonic
        ), patch.object(
            main,
            "_open_meteo_get",
            side_effect=[
                geocode_payload,
                forecast_payload,
                updated_forecast_payload,
            ],
        ) as mock_get:
            first = main.get_live_weather("Chalisgaon", "Jalgaon", "Maharashtra")
            second = main.get_live_weather("chalisgaon", "jalgaon", "maharashtra")

            self.assertEqual(first["temperature"], 28.0)
            self.assertEqual(second["temperature"], 28.0)
            self.assertEqual(second["location"], "chalisgaon")
            self.assertEqual(mock_get.call_count, 2)

            # Advance past WEATHER_CACHE_TTL_SECONDS (600s), still inside GEOCODE_CACHE_TTL_SECONDS.
            now[0] += main.WEATHER_CACHE_TTL_SECONDS + 5.0
            third = main.get_live_weather("Chalisgaon", "Jalgaon", "Maharashtra")

            self.assertEqual(third["temperature"], 31.5)
            self.assertEqual(mock_get.call_count, 3)

            # Once weather cache expires again and Open-Meteo times out, raise 504 (no stale/fake values).
            now[0] += main.WEATHER_CACHE_TTL_SECONDS + 5.0
            mock_get.side_effect = requests.Timeout("timed out")
            with patch.object(
                main, "_weather_fallback_providers", return_value=None
            ):
                with self.assertRaises(HTTPException) as ctx:
                    main.get_live_weather("Chalisgaon", "Jalgaon", "Maharashtra")

            self.assertEqual(ctx.exception.status_code, 504)

    def test_recommend_for_farmer_logs_non_pii_stages_only(self):
        farmer_id = str(ObjectId())
        farm_doc = {
            "location": "Private Village Farm, Chalisgaon",
            "taluka": "Chalisgaon",
            "district": "Jalgaon",
            "previousCrop": "Cotton",
            "landArea": 2.5,
            "waterAvailability": "Medium",
            "budget": 50000,
            "farmingSeason": "Kharif",
        }
        soil_doc = {
            "valuesVerified": True,
            "nitrogen": 40.0,
            "phosphorus": 56.0,
            "potassium": 157.0,
            "soilPH": 6.6,
        }
        weather_doc = {
            "location": "Chalisgaon",
            "district": "Jalgaon",
            "state": "Maharashtra",
            "temperature": 24.3,
            "humidity": 57.0,
            "rainfall": 0.0,
            "description": "Partly cloudy",
            "wind_speed": 6.1,
            "latitude": 20.4638,
            "longitude": 75.0158,
            "weather_time": "2026-12-14T12:00",
            "timezone": "Asia/Kolkata",
        }
        fake_db = FakeDb()

        with patch.object(
            main, "get_latest_farm_and_soil", return_value=(farm_doc, soil_doc)
        ), patch.object(
            main, "get_live_weather", return_value=weather_doc
        ), patch.object(
            main, "db", fake_db
        ), self.assertLogs(main.logger, level="INFO") as logs_ctx:
            res = main.recommend_for_farmer(
                main.RecommendationRequest(userId=farmer_id)
            )

        self.assertTrue(res["success"])
        joined_logs = "\n".join(logs_ctx.output)
        self.assertIn("step 1/5", joined_logs.lower())
        self.assertIn("step 4/5", joined_logs.lower())
        self.assertIn("step 5/5", joined_logs.lower())
        self.assertNotIn(farmer_id, joined_logs)
        self.assertNotIn("Private Village Farm", joined_logs)

    def test_open_meteo_429_falls_back_to_openweathermap_and_activates_cooldown(self):
        resp = requests.Response()
        resp.status_code = 429
        rate_err = requests.HTTPError("429 Too Many Requests", response=resp)

        owm_geo_1 = [
            {"name": "Chalisgaon", "country": "IN", "state": "Maharashtra", "lat": 20.4626, "lon": 75.0069}
        ]
        owm_weather_1 = {
            "main": {"temp": 25.8, "humidity": 36},
            "weather": [{"id": 802}],
            "wind": {"speed": 4.2},
        }
        owm_geo_2 = [
            {"name": "Baramati", "country": "IN", "state": "Maharashtra", "lat": 18.15, "lon": 74.58}
        ]
        owm_weather_2 = {
            "main": {"temp": 29.0, "humidity": 42},
            "weather": [{"id": 800}],
            "rain": {"1h": 1.5},
            "wind": {"speed": 3.0},
        }

        with patch.object(
            main, "_open_meteo_get", side_effect=rate_err
        ) as mock_open_meteo, patch.object(
            main, "WEATHER_API_KEY", "test-owm-key"
        ), patch.object(
            main,
            "_external_weather_get",
            side_effect=[owm_geo_1, owm_weather_1, owm_geo_2, owm_weather_2],
        ):
            first = main.get_live_weather("Chalisgaon", "Jalgaon", "Maharashtra")
            self.assertEqual(first["temperature"], 25.8)
            self.assertEqual(first["humidity"], 36.0)
            self.assertEqual(first["rainfall"], 0.0)
            self.assertEqual(first["description"], "Partly cloudy")
            self.assertEqual(mock_open_meteo.call_count, 1)

            # Second location during cooldown skips Open-Meteo completely.
            second = main.get_live_weather("Baramati", "Pune", "Maharashtra")
            self.assertEqual(second["temperature"], 29.0)
            self.assertEqual(second["rainfall"], 1.5)
            self.assertEqual(second["description"], "Clear sky")
            self.assertEqual(mock_open_meteo.call_count, 1)

    def test_open_meteo_and_owm_unavailable_falls_back_to_nominatim_and_met_no(self):
        resp = requests.Response()
        resp.status_code = 429
        rate_err = requests.HTTPError("429 Too Many Requests", response=resp)

        nominatim_payload = [{"lat": "20.4626", "lon": "75.0069"}]
        met_payload = {
            "properties": {
                "timeseries": [
                    {
                        "time": "2026-12-16T14:00:00Z",
                        "data": {
                            "instant": {
                                "details": {
                                    "air_temperature": 27.4,
                                    "relative_humidity": 48.0,
                                    "wind_speed": 3.1,
                                }
                            },
                            "next_1_hours": {
                                "summary": {"symbol_code": "partlycloudy_day"},
                                "details": {"precipitation_amount": 0.4},
                            },
                        },
                    }
                ]
            }
        }

        with patch.object(
            main, "_open_meteo_get", side_effect=rate_err
        ), patch.object(
            main, "WEATHER_API_KEY", ""
        ), patch.dict(
            main.os.environ, {"WEATHER_API_KEY": ""}, clear=False
        ), patch.object(
            main,
            "_external_weather_get",
            side_effect=[nominatim_payload, met_payload],
        ):
            weather = main.get_live_weather("Chalisgaon", "Jalgaon", "Maharashtra")

        self.assertEqual(weather["temperature"], 27.4)
        self.assertEqual(weather["humidity"], 48.0)
        self.assertEqual(weather["rainfall"], 0.4)
        self.assertEqual(weather["description"], "Partly cloudy")


if __name__ == "__main__":
    unittest.main()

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
        ):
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
        ):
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
        ):
            with self.assertRaises(HTTPException) as ctx:
                main.get_live_weather("Chalisgaon", "Jalgaon", "Maharashtra")

        self.assertEqual(ctx.exception.status_code, 502)
        self.assertIn("Incomplete weather data", ctx.exception.detail)

    def test_geocode_taluka_surfaces_network_error_instead_of_404(self):
        with patch.object(
            main,
            "_open_meteo_get",
            side_effect=requests.Timeout("Connect timed out"),
        ):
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


if __name__ == "__main__":
    unittest.main()

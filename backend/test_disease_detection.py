import io
import sys
import unittest
from pathlib import Path
from unittest.mock import MagicMock, patch

from fastapi import UploadFile
from PIL import Image

BACKEND_DIR = Path(__file__).resolve().parent
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

import main  # noqa: E402


def _make_png_bytes(color=(34, 139, 34)) -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (64, 64), color=color).save(buf, format="PNG")
    return buf.getvalue()


class DiseaseDetectionPlantPartTests(unittest.IsolatedAsyncioTestCase):
    async def test_healthy_grape_leaf_returns_healthy_with_crop_and_part(self):
        upload = UploadFile(
            file=io.BytesIO(_make_png_bytes((34, 139, 34))),
            filename="healthy_grape_leaf.png",
        )
        fake_response = MagicMock()
        fake_response.ok = True
        fake_response.json.return_value = {
            "result": {
                "is_plant": {"binary": True, "probability": 0.99},
                "is_healthy": {"binary": True, "probability": 0.914},
                "disease": {"suggestions": []},
            }
        }

        with patch.object(
            main,
            "_inspect_plant_image_with_gemini",
            return_value={
                "is_plant": True,
                "is_clear_enough": True,
                "plant_name": "Grape",
                "plant_part": "leaf",
                "visible_symptoms_present": False,
                "observed_symptoms": "Green leaf surface with intact veins and no spots.",
                "issue_category": "healthy",
                "possible_conditions": [],
                "organic_care_note": "",
                "fertilizer_or_nutrition_note": "",
            },
        ), patch.object(
            main,
            "_translate_fields_to_marathi",
            return_value={
                "predictedClass": "निरोगी पान",
                "guidance": "द्राक्षाच्या पानावर रोगाची लक्षणे आढळली नाहीत.",
                "plantName": "द्राक्ष",
                "observedSymptoms": "हिरवे पान व कोणतेही डाग नाहीत.",
            },
        ), patch("main.requests.post", return_value=fake_response) as mock_post:
            res = await main.detect_disease(file=upload)

        mock_post.assert_called_once()
        self.assertTrue(res["success"])
        self.assertEqual(res["resultType"], "healthy")
        self.assertEqual(res["predictedClass"], "Healthy")
        self.assertEqual(res["confidence"], 91.4)
        self.assertEqual(res["plantName"], "Grape")
        self.assertEqual(res["plantPart"], "Leaf")
        self.assertEqual(res["plantPartMarathi"], "पान")

    async def test_diseased_grape_leaf_returns_verified_treatment_sections(self):
        upload = UploadFile(
            file=io.BytesIO(_make_png_bytes((110, 115, 45))),
            filename="diseased_grape_leaf.png",
        )
        fake_response = MagicMock()
        fake_response.ok = True
        fake_response.json.return_value = {
            "result": {
                "is_plant": {"binary": True, "probability": 0.97},
                "is_healthy": {"binary": False, "probability": 0.14},
                "disease": {
                    "suggestions": [
                        {
                            "name": "Downy mildew",
                            "probability": 0.865,
                            "details": {
                                "description": "Fungal infection causing yellow oil spots.",
                                "cause": "Plasmopara viticola",
                                "treatment": {
                                    "biological": ["Apply Trichoderma-based biocontrol where approved."],
                                    "chemical": ["Use copper-based or approved oomycete fungicide per label."],
                                    "prevention": ["Improve canopy airflow and avoid overhead irrigation."],
                                },
                            },
                        }
                    ]
                },
            }
        }

        with patch.object(
            main,
            "_inspect_plant_image_with_gemini",
            return_value={
                "is_plant": True,
                "is_clear_enough": True,
                "plant_name": "Grape",
                "plant_part": "leaf",
                "visible_symptoms_present": True,
                "observed_symptoms": "Yellow angular lesions on upper leaf surface.",
                "issue_category": "disease",
                "possible_conditions": ["Downy mildew"],
                "organic_care_note": "",
                "fertilizer_or_nutrition_note": "",
            },
        ), patch.object(
            main,
            "_translate_fields_to_marathi",
            return_value={
                "predictedClass": "डाउनी मिल्ड्यू",
                "guidance": "पानावर पिवळे डाग आढळले आहेत.",
                "plantName": "द्राक्ष",
                "organicSolutions": "ट्रायकोडर्मा आधारित जैविक उपाय वापरा.",
                "chemicalTreatment": "लेबलनुसार कॉपर बुरशीनाशक वापरा.",
                "preventionSteps": "हवा खेळती ठेवा.",
                "dosageSafetyNote": "तज्ज्ञांच्या सल्ल्यानेच प्रमाण ठरवा.",
            },
        ), patch("main.requests.post", return_value=fake_response):
            res = await main.detect_disease(file=upload)

        self.assertTrue(res["success"])
        self.assertEqual(res["resultType"], "disease")
        self.assertEqual(res["predictedClass"], "Downy mildew")
        self.assertEqual(res["confidence"], 86.5)
        self.assertEqual(res["plantPart"], "Leaf")
        self.assertIn("Trichoderma", res["organicSolutions"])
        self.assertIn("copper", res["chemicalTreatment"].lower())
        self.assertIn("airflow", res["preventionSteps"].lower())
        self.assertIn("Krishi Vigyan Kendra", res["dosageSafetyNote"])

    async def test_symptomatic_grape_bunch_is_analyzed_as_fruit_not_rejected_and_not_marked_healthy(self):
        upload = UploadFile(
            file=io.BytesIO(_make_png_bytes((95, 45, 70))),
            filename="grape_bunch_symptoms.png",
        )
        # Plant.id leaf-biased model often returns is_healthy=True on fruit bunches
        fake_response = MagicMock()
        fake_response.ok = True
        fake_response.json.return_value = {
            "result": {
                "is_plant": {"binary": True, "probability": 0.94},
                "is_healthy": {"binary": True, "probability": 0.7153},
                "disease": {"suggestions": []},
            }
        }

        with patch.object(
            main,
            "_inspect_plant_image_with_gemini",
            return_value={
                "is_plant": True,
                "is_clear_enough": True,
                "plant_name": "Grape",
                "plant_part": "fruit",
                "visible_symptoms_present": True,
                "observed_symptoms": "Shriveled dark berries with grayish mold on the grape bunch.",
                "issue_category": "disease",
                "possible_conditions": ["Botrytis bunch rot"],
                "organic_care_note": "Remove visibly rotting berries to limit spread.",
                "fertilizer_or_nutrition_note": "",
            },
        ), patch.object(
            main,
            "_translate_fields_to_marathi",
            return_value={
                "predictedClass": "लक्षणे आढळली — तपासणी आवश्यक",
                "guidance": "द्राक्षाच्या घडावर बुरशी व कुजण्याची लक्षणे दिसत आहेत.",
                "plantName": "द्राक्ष",
                "observedSymptoms": "घडातील मणी सुकलेले व करड्या बुरशीसह आहेत.",
                "organicSolutions": "सडलेले मणी काढून टाका.",
                "dosageSafetyNote": "तज्ज्ञांशिवाय फवारणी करू नका.",
            },
        ), patch("main.requests.post", return_value=fake_response) as mock_post:
            res = await main.detect_disease(file=upload)

        mock_post.assert_called_once()
        self.assertTrue(res["success"])
        self.assertNotEqual(res["predictedClass"], "Not a Plant Leaf")
        self.assertNotEqual(res["resultType"], "healthy")
        self.assertEqual(res["resultType"], "inconclusive")
        self.assertIsNone(res["confidence"])
        self.assertEqual(res["plantName"], "Grape")
        self.assertEqual(res["plantPart"], "Fruit")
        self.assertEqual(res["plantPartMarathi"], "फळ")
        self.assertIn("Shriveled dark berries", res["observedSymptoms"])

    async def test_tomato_fruit_with_symptoms_analyzed_as_fruit(self):
        upload = UploadFile(
            file=io.BytesIO(_make_png_bytes((190, 45, 35))),
            filename="tomato_fruit.png",
        )
        fake_response = MagicMock()
        fake_response.ok = True
        fake_response.json.return_value = {
            "result": {
                "is_plant": {"binary": True, "probability": 0.96},
                "is_healthy": {"binary": False, "probability": 0.19},
                "disease": {
                    "suggestions": [
                        {
                            "name": "Blossom end rot",
                            "probability": 0.78,
                            "details": {
                                "description": "Calcium-related physiological disorder on tomato fruit.",
                                "cause": "Localized calcium deficiency and irregular watering.",
                                "treatment": {
                                    "prevention": ["Maintain consistent soil moisture and balanced calcium supply."],
                                },
                            },
                        }
                    ]
                },
            }
        }

        with patch.object(
            main,
            "_inspect_plant_image_with_gemini",
            return_value={
                "is_plant": True,
                "is_clear_enough": True,
                "plant_name": "Tomato",
                "plant_part": "fruit",
                "visible_symptoms_present": True,
                "observed_symptoms": "Dark sunken leathery lesion at the blossom end of tomato fruit.",
                "issue_category": "nutrient_deficiency",
                "possible_conditions": ["Blossom end rot"],
                "organic_care_note": "Mulch soil to stabilize moisture.",
                "fertilizer_or_nutrition_note": "Verify soil calcium and pH before applying calcium supplements.",
            },
        ), patch.object(
            main,
            "_translate_fields_to_marathi",
            return_value={
                "predictedClass": "ब्लॉसम एंड रॉट",
                "guidance": "टोमॅटोच्या फळावर काळा डाग दिसत आहे.",
                "plantName": "टोमॅटो",
                "fertilizerGuidance": "माती परीक्षणानुसार कॅल्शियम व पाणी व्यवस्थापन करा.",
            },
        ), patch("main.requests.post", return_value=fake_response):
            res = await main.detect_disease(file=upload)

        self.assertTrue(res["success"])
        self.assertEqual(res["resultType"], "disease")
        self.assertEqual(res["predictedClass"], "Blossom end rot")
        self.assertEqual(res["plantPart"], "Fruit")
        self.assertIn("calcium", res["fertilizerGuidance"].lower())

    async def test_cotton_whole_plant_image_supported(self):
        upload = UploadFile(
            file=io.BytesIO(_make_png_bytes((70, 140, 60))),
            filename="cotton_plant.png",
        )
        fake_response = MagicMock()
        fake_response.ok = True
        fake_response.json.return_value = {
            "result": {
                "is_plant": {"binary": True, "probability": 0.95},
                "is_healthy": {"binary": True, "probability": 0.88},
                "disease": {"suggestions": []},
            }
        }

        with patch.object(
            main,
            "_inspect_plant_image_with_gemini",
            return_value={
                "is_plant": True,
                "is_clear_enough": True,
                "plant_name": "Cotton",
                "plant_part": "whole_plant",
                "visible_symptoms_present": False,
                "observed_symptoms": "Healthy cotton foliage and developing bolls.",
                "issue_category": "healthy",
                "possible_conditions": [],
                "organic_care_note": "",
                "fertilizer_or_nutrition_note": "",
            },
        ), patch.object(
            main,
            "_translate_fields_to_marathi",
            return_value={
                "predictedClass": "निरोगी पीक",
                "guidance": "कापूस पिकावर कोणतीही समस्या आढळली नाही.",
                "plantName": "कापूस",
            },
        ), patch("main.requests.post", return_value=fake_response):
            res = await main.detect_disease(file=upload)

        self.assertTrue(res["success"])
        self.assertEqual(res["resultType"], "healthy")
        self.assertEqual(res["plantName"], "Cotton")
        self.assertEqual(res["plantPart"], "Whole Plant")
        self.assertEqual(res["plantPartMarathi"], "संपूर्ण रोप")

    async def test_unrelated_soil_report_rejected_via_gemini_and_plant_id_fallback(self):
        upload1 = UploadFile(
            file=io.BytesIO(_make_png_bytes((240, 240, 240))),
            filename="soil_report.png",
        )
        with patch.object(
            main,
            "_inspect_plant_image_with_gemini",
            return_value={
                "is_plant": False,
                "is_clear_enough": True,
                "plant_name": "",
                "plant_part": "non_plant",
                "visible_symptoms_present": False,
                "observed_symptoms": "Soil test report document",
                "issue_category": "non_plant",
                "possible_conditions": [],
                "organic_care_note": "",
                "fertilizer_or_nutrition_note": "",
            },
        ), patch("main.requests.post") as mock_post:
            res1 = await main.detect_disease(file=upload1)

        mock_post.assert_not_called()
        self.assertEqual(res1["resultType"], "inconclusive")
        self.assertEqual(res1["predictedClass"], "Not a Plant Image")
        self.assertIs(res1["isPlant"], False)
        self.assertIsNone(res1["confidence"])

        # Also verify fallback when Gemini is unavailable and Plant.id says is_plant=False
        upload2 = UploadFile(
            file=io.BytesIO(_make_png_bytes((240, 240, 240))),
            filename="soil_report.png",
        )
        fake_response = MagicMock()
        fake_response.ok = True
        fake_response.json.return_value = {
            "result": {
                "is_plant": {"binary": False, "probability": 0.06},
                "is_healthy": {"binary": True, "probability": 0.72},
                "disease": {"suggestions": []},
            }
        }
        with patch.object(
            main,
            "_inspect_plant_image_with_gemini",
            return_value=None,
        ), patch("main.requests.post", return_value=fake_response):
            res2 = await main.detect_disease(file=upload2)

        self.assertEqual(res2["resultType"], "inconclusive")
        self.assertEqual(res2["predictedClass"], "Not a Plant Image")
        self.assertIs(res2["isPlant"], False)


class GeminiFallbackOptimizationTests(unittest.TestCase):
    def setUp(self):
        main._gemini_model_cooldowns.clear()

    def tearDown(self):
        main._gemini_model_cooldowns.clear()

    def test_503_cooldown_prevents_repeated_503_requests_across_chained_calls(self):
        class Fake503Error(Exception):
            def __init__(self, code=503):
                super().__init__(f"HTTP {code}")
                self.code = code

        called_models = []
        observed_configs = []

        def fake_generate_content(*, model, contents, config):
            called_models.append(model)
            observed_configs.append(config)
            if model == main.GEMINI_MODEL:
                raise Fake503Error(503)
            resp = MagicMock()
            if len(called_models) == 2:
                resp.text = (
                    '{"is_plant": true, "is_clear_enough": true, '
                    '"plant_name": "Grape", "plant_part": "fruit", '
                    '"visible_symptoms_present": true, '
                    '"observed_symptoms": "Spots on berries", '
                    '"issue_category": "disease", "possible_conditions": [], '
                    '"organic_care_note": "", "fertilizer_or_nutrition_note": ""}'
                )
            else:
                resp.text = '{"predictedClass": "तपासणी आवश्यक"}'
            return resp

        fake_client = MagicMock()
        fake_client.models.generate_content.side_effect = fake_generate_content

        with patch.object(main, "gemini_client", fake_client):
            info = main._inspect_plant_image_with_gemini(_make_png_bytes(), "image/png")
            translated = main._translate_fields_to_marathi(
                {"predictedClass": "Needs Verification"}
            )

        self.assertIsNotNone(info)
        self.assertEqual(info["plant_name"], "Grape")
        self.assertEqual(translated["predictedClass"], "तपासणी आवश्यक")

        # First call tried GEMINI_MODEL (got 503) -> fell back to first fallback.
        # Second chained call skipped cooled GEMINI_MODEL completely -> no second 503!
        fallback_model = main.GEMINI_FALLBACK_MODELS[0]
        self.assertEqual(called_models, [main.GEMINI_MODEL, fallback_model, fallback_model])
        for cfg in observed_configs:
            self.assertEqual(cfg.http_options.timeout, main.GEMINI_FAST_TIMEOUT_MS)
            self.assertLessEqual(cfg.http_options.timeout, 15000)
            self.assertEqual(cfg.http_options.retry_options.attempts, 1)

    def test_timeout_falls_back_and_400_stops_immediately(self):
        timeout_models = []

        def fake_timeout_then_ok(*, model, contents, config):
            timeout_models.append(model)
            if model == main.GEMINI_MODEL:
                raise TimeoutError("Timed out")
            resp = MagicMock()
            resp.text = "Healthy crop advice"
            return resp

        fake_client = MagicMock()
        fake_client.models.generate_content.side_effect = fake_timeout_then_ok

        with patch.object(main, "gemini_client", fake_client):
            resp, used_model, err = main._generate_gemini_with_fallback(
                ["Check crop"],
                temperature=0.4,
                timeout_ms=main.GEMINI_TIMEOUT_MS,
            )

        self.assertIsNotNone(resp)
        self.assertIsNone(err)
        self.assertEqual(used_model, main.GEMINI_FALLBACK_MODELS[0])
        self.assertEqual(timeout_models, [main.GEMINI_MODEL, main.GEMINI_FALLBACK_MODELS[0]])

        # Verify non-retryable 400 stops after the first attempt
        main._gemini_model_cooldowns.clear()

        class Fake400Error(Exception):
            code = 400

        bad_req_models = []

        def fake_bad_req(*, model, contents, config):
            bad_req_models.append(model)
            raise Fake400Error("Invalid request")

        fake_client.models.generate_content.side_effect = fake_bad_req
        with patch.object(main, "gemini_client", fake_client):
            resp2, _, err2 = main._generate_gemini_with_fallback(["Bad prompt"])

        self.assertIsNone(resp2)
        self.assertIsInstance(err2, Fake400Error)
        self.assertEqual(bad_req_models, [main.GEMINI_MODEL])


if __name__ == "__main__":
    unittest.main()

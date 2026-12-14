import io
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

from bson import ObjectId
from fastapi import UploadFile
from PIL import Image

BACKEND_DIR = Path(__file__).resolve().parent
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

import main  # noqa: E402


class FakeCollection:
    def __init__(self):
        self.docs = []

    def insert_one(self, doc):
        stored = dict(doc)
        stored["_id"] = ObjectId()
        self.docs.append(stored)

        class InsertResult:
            inserted_id = stored["_id"]

        return InsertResult()


class FakeUsersCollection:
    def __init__(self, farmer_id):
        self.farmer_id = farmer_id

    def find_one(self, query):
        if query.get("_id") == self.farmer_id:
            return {"_id": self.farmer_id, "name": "Test Farmer"}
        return None


class FakeDb:
    def __init__(self, farmer_id):
        self.users = FakeUsersCollection(farmer_id)
        self.soil_reports = FakeCollection()


class SoilOcrRegressionTests(unittest.IsolatedAsyncioTestCase):
    async def test_upload_soil_report_on_sample_image_succeeds_without_unbound_error(self):
        image_path = BACKEND_DIR / "ocr_test" / "sample_google.png"
        self.assertTrue(
            image_path.is_file(),
            f"Expected test soil report image at {image_path}",
        )

        farmer_id = ObjectId()
        fake_db = FakeDb(farmer_id)
        image_bytes = image_path.read_bytes()
        upload = UploadFile(
            file=io.BytesIO(image_bytes),
            filename="sample_google.png",
            headers={"content-type": "image/png"},
        )

        with patch.object(main, "db", fake_db):
            response = await main.upload_soil_report(
                file=upload,
                userId=str(farmer_id),
            )

        self.assertTrue(response["success"])
        self.assertEqual(response["imageFormat"], "PNG")
        self.assertEqual(len(fake_db.soil_reports.docs), 1)
        soil_data = response["soilData"]
        self.assertEqual(soil_data["pH"], 6.6)
        self.assertEqual(soil_data["P"], 56.0)
        self.assertEqual(soil_data["K"], 157.0)
        self.assertEqual(soil_data["calcium"], 1173.0)
        self.assertEqual(soil_data["magnesium"], 159.0)
        self.assertEqual(soil_data["sulfur"], 12.0)
        self.assertEqual(soil_data["boron"], 0.8)
        self.assertEqual(soil_data["copper"], 2.1)
        self.assertEqual(soil_data["iron"], 123.0)
        self.assertEqual(soil_data["manganese"], 101.0)
        self.assertEqual(soil_data["zinc"], 3.8)
        self.assertEqual(soil_data["organicMatter"], 5.4)
        self.assertIsNone(soil_data["sodium"])

    def test_extract_soil_report_values_handles_sodium_on_last_line_with_value(self):
        fake_ocr_text = (
            "Soil Nutrient Analysis Results\n"
            "Soil pH 6.5\n"
            "Phosphorus 42 ppm\n"
            "Potassium 180 ppm\n"
            "Sodium (Na) Na 24 ppm -"
        )
        dummy_image = Image.new("RGB", (900, 700), color="white")

        with patch("pytesseract.image_to_string", return_value=fake_ocr_text):
            values = main.extract_soil_report_values(dummy_image)

        self.assertEqual(values["ph"], 6.5)
        self.assertEqual(values["phosphorus"], 42.0)
        self.assertEqual(values["potassium"], 180.0)
        self.assertEqual(values["sodium"], 24.0)


if __name__ == "__main__":
    unittest.main()

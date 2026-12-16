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

    def update_one(self, query, update):
        matched = 0
        for doc in self.docs:
            if all(doc.get(k) == v for k, v in query.items()):
                matched += 1
                if "$set" in update:
                    doc.update(update["$set"])
                break

        class UpdateResult:
            matched_count = matched

        return UpdateResult()


class FakeUsersCollection:
    def __init__(self, farmer_ids):
        if isinstance(farmer_ids, ObjectId):
            self.farmer_ids = {farmer_ids}
        else:
            self.farmer_ids = set(farmer_ids)

    def find_one(self, query):
        uid = query.get("_id")
        if uid in self.farmer_ids:
            return {"_id": uid, "name": "Test Farmer"}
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

    def test_large_camera_image_not_upscaled_and_early_exits_when_npk_ph_found(self):
        observed_sizes = []
        observed_psms = []

        full_report_text = (
            "Soil Nutrient Analysis Results\n"
            "Nitrogen 32 ppm\n"
            "Phosphorus 18 ppm\n"
            "Potassium 210 ppm\n"
            "Soil pH 6.8"
        )

        def fake_ocr(img, config=""):
            observed_sizes.append(img.size)
            observed_psms.append(config)
            return full_report_text

        big_camera_img = Image.new("RGB", (3000, 4000), color="white")
        with patch("pytesseract.image_to_string", side_effect=fake_ocr):
            values = main.extract_soil_report_values(big_camera_img)

        # Original caller image dimensions preserved; OCR copy downscaled <= 2200 keeping 3:4 ratio
        self.assertEqual(big_camera_img.size, (3000, 4000))
        self.assertEqual(observed_sizes, [(1650, 2200)])
        # Early exit after PSM 6 when N, P, K, and pH are all extracted cleanly
        self.assertEqual(len(observed_psms), 1)
        self.assertIn("--psm 6", observed_psms[0])
        self.assertEqual(values["nitrogen"], 32.0)
        self.assertEqual(values["phosphorus"], 18.0)
        self.assertEqual(values["potassium"], 210.0)
        self.assertEqual(values["ph"], 6.8)
        self.assertFalse(values["valuesVerified"])

    async def test_small_and_large_uploads_missing_values_unverified_flag_and_user_isolation(self):
        farmer1 = ObjectId()
        farmer2 = ObjectId()
        fake_db = FakeDb([farmer1, farmer2])

        sample_path = BACKEND_DIR / "ocr_test" / "sample_google.png"
        with Image.open(sample_path) as base_img:
            small_buf = io.BytesIO()
            base_img.resize((600, 800)).save(small_buf, format="PNG")
            small_bytes = small_buf.getvalue()

            large_buf = io.BytesIO()
            base_img.resize((2800, 3600)).save(large_buf, format="JPEG")
            large_bytes = large_buf.getvalue()

        upload_small = UploadFile(
            file=io.BytesIO(small_bytes),
            filename="small_report.png",
            headers={"content-type": "image/png"},
        )
        upload_large = UploadFile(
            file=io.BytesIO(large_bytes),
            filename="large_camera.jpg",
            headers={"content-type": "image/jpeg"},
        )

        with patch.object(main, "db", fake_db):
            res1 = await main.upload_soil_report(
                file=upload_small,
                userId=str(farmer1),
            )
            res2 = await main.upload_soil_report(
                file=upload_large,
                userId=str(farmer2),
            )

            self.assertTrue(res1["success"])
            self.assertTrue(res2["success"])
            # Missing Nitrogen stays None (never fabricated); stored as unverified in MongoDB
            self.assertIsNone(res1["soilData"]["N"])
            self.assertEqual(res2["soilData"]["P"], 56.0)
            self.assertEqual(res2["soilData"]["K"], 157.0)
            self.assertEqual(res2["soilData"]["pH"], 6.6)
            self.assertEqual(len(fake_db.soil_reports.docs), 2)
            self.assertEqual(fake_db.soil_reports.docs[0]["userId"], str(farmer1))
            self.assertEqual(fake_db.soil_reports.docs[1]["userId"], str(farmer2))
            self.assertFalse(fake_db.soil_reports.docs[0]["valuesVerified"])
            self.assertFalse(fake_db.soil_reports.docs[1]["valuesVerified"])

            # Cross-user verification attempt must fail cleanly with 404
            from fastapi import HTTPException

            with self.assertRaises(HTTPException) as ctx_cross:
                main.correct_soil_values(
                    main.CorrectSoilValuesRequest(
                        userId=str(farmer1),
                        reportId=res2["reportId"],
                        nitrogen=40.0,
                        phosphorus=56.0,
                        potassium=157.0,
                        soilPH=6.6,
                    )
                )
            self.assertEqual(ctx_cross.exception.status_code, 404)
            self.assertFalse(fake_db.soil_reports.docs[1]["valuesVerified"])

    async def test_portrait_image_not_upscaled_and_digital_pdf_uses_fast_text_path(self):
        observed_sizes = []
        observed_psms = []

        def fake_ocr(img, config=""):
            observed_sizes.append(img.size)
            observed_psms.append(config)
            return (
                "Soil Nutrient Analysis Results\n"
                "Soil pH 6.8\n"
                "Phosphorus (P) 44 ppm\n"
                "Potassium (K) 190 ppm\n"
                "Nitrogen value is not available in this report."
            )

        portrait_img = Image.new("RGB", (1080, 1920), color="white")
        with patch("pytesseract.image_to_string", side_effect=fake_ocr):
            values = main.extract_soil_report_values(portrait_img)

        self.assertEqual(observed_sizes, [(1080, 1920)])
        self.assertEqual(len(observed_psms), 1)
        self.assertEqual(values["phosphorus"], 44.0)
        self.assertEqual(values["potassium"], 190.0)
        self.assertEqual(values["ph"], 6.8)
        self.assertIsNone(values["nitrogen"])

        # Digital PDF with embedded text should parse without invoking Tesseract
        import fitz

        doc = fitz.open()
        page = doc.new_page()
        page.insert_text(
            (72, 72),
            "Soil Nutrient Analysis Results\n"
            "Nitrogen 35 ppm\n"
            "Phosphorus 22 ppm\n"
            "Potassium 205 ppm\n"
            "Soil pH 6.7\n",
        )
        pdf_bytes = doc.tobytes()
        doc.close()

        farmer_id = ObjectId()
        fake_db = FakeDb(farmer_id)
        upload = UploadFile(
            file=io.BytesIO(pdf_bytes),
            filename="digital_report.pdf",
            headers={"content-type": "application/pdf"},
        )
        with patch.object(main, "db", fake_db), patch(
            "pytesseract.image_to_string"
        ) as mock_tesseract:
            res = await main.upload_soil_report(file=upload, userId=str(farmer_id))

        mock_tesseract.assert_not_called()
        self.assertTrue(res["success"])
        self.assertEqual(res["soilData"]["N"], 35.0)
        self.assertEqual(res["soilData"]["P"], 22.0)
        self.assertEqual(res["soilData"]["K"], 205.0)
        self.assertEqual(res["soilData"]["pH"], 6.7)


if __name__ == "__main__":
    unittest.main()

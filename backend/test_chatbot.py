import io
import json
import sys
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

from bson import ObjectId
from fastapi import HTTPException, UploadFile
from PIL import Image

BACKEND_DIR = Path(__file__).resolve().parent
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

import main  # noqa: E402


class _InMemoryCursor:
    def __init__(self, docs):
        self._docs = list(docs)

    def sort(self, key_or_list, direction=1):
        if isinstance(key_or_list, list):
            for field, order in reversed(key_or_list):
                self._docs.sort(
                    key=lambda d: self._sort_key(d.get(field)),
                    reverse=(order < 0),
                )
        else:
            self._docs.sort(
                key=lambda d: self._sort_key(d.get(key_or_list)),
                reverse=(direction < 0),
            )
        return self

    @staticmethod
    def _sort_key(val):
        if isinstance(val, datetime):
            if val.tzinfo is None:
                val = val.replace(tzinfo=timezone.utc)
            return val.isoformat()
        if isinstance(val, ObjectId):
            return str(val)
        return "" if val is None else str(val)

    def limit(self, count):
        self._docs = self._docs[:count]
        return self

    def __iter__(self):
        return iter(self._docs)


class _InMemoryCollection:
    def __init__(self, initial=None):
        self.docs = list(initial or [])

    @staticmethod
    def _matches(doc, query):
        for k, v in (query or {}).items():
            if doc.get(k) != v:
                return False
        return True

    def find_one(self, query=None, sort=None):
        matches = [d for d in self.docs if self._matches(d, query)]
        if not matches:
            return None
        if sort:
            matches = list(_InMemoryCursor(matches).sort(sort))
        return matches[0]

    def find(self, query=None):
        return _InMemoryCursor([d for d in self.docs if self._matches(d, query)])

    def insert_one(self, doc):
        stored = dict(doc)
        stored.setdefault("_id", ObjectId())
        self.docs.append(stored)
        return SimpleNamespace(inserted_id=stored["_id"])

    def delete_many(self, query=None):
        before = len(self.docs)
        self.docs = [d for d in self.docs if not self._matches(d, query)]
        return SimpleNamespace(deleted_count=before - len(self.docs))


class _FakeChatDb:
    def __init__(self, users=None):
        self.users = _InMemoryCollection(users or [])
        self.farm_details = _InMemoryCollection()
        self.soil_reports = _InMemoryCollection()
        self.crop_plans = _InMemoryCollection()
        self.farm_diary = _InMemoryCollection()
        self.recommendation_history = _InMemoryCollection()
        self.farm_chat_messages = _InMemoryCollection()


def _make_png_bytes(size=(64, 64), color=(34, 139, 34)) -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", size, color=color).save(buf, format="PNG")
    return buf.getvalue()


class HybridChatbotTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        main._gemini_model_cooldowns.clear()
        self.user1_oid = ObjectId()
        self.user2_oid = ObjectId()
        self.user1 = str(self.user1_oid)
        self.user2 = str(self.user2_oid)
        self.fake_db = _FakeChatDb(
            [
                {"_id": self.user1_oid, "name": "Ramesh", "email": "ramesh@example.com"},
                {"_id": self.user2_oid, "name": "Suresh", "email": "suresh@example.com"},
            ]
        )

    def tearDown(self):
        main._gemini_model_cooldowns.clear()

    def test_indexes_include_farm_chat_messages_userId_and_timestamp(self):
        mock_db = MagicMock()
        mock_db.users.aggregate.return_value = []

        main.ensure_database_indexes(mock_db)

        mock_db.farm_chat_messages.create_index.assert_any_call(
            "userId",
            name="idx_farm_chat_messages_userId",
        )
        mock_db.farm_chat_messages.create_index.assert_any_call(
            [("userId", 1), ("timestamp", 1)],
            name="idx_farm_chat_messages_userId_timestamp",
        )

    async def test_general_ai_mode_when_no_farmer_context_exists(self):
        captured = {}

        def fake_generate(*, model, contents, config):
            captured["model"] = model
            captured["contents"] = contents
            captured["system_instruction"] = config.system_instruction
            return MagicMock(
                text="पाने पिवळी पडण्यामागे पाण्याचा निचरा किंवा पोषकद्रव्यांची कमतरता असू शकते."
            )

        fake_client = MagicMock()
        fake_client.models.generate_content.side_effect = fake_generate

        with (
            patch.object(main, "db", self.fake_db),
            patch.object(main, "GEMINI_API_KEY", "test-key"),
            patch.object(main, "gemini_client", fake_client),
        ):
            res = await main.farm_diary_chat(
                userId=self.user1,
                message="टोमॅटोच्या पानांवर पिवळे डाग पडत आहेत, काय करावे?",
                language="mr",
            )

        self.assertTrue(res["success"])
        self.assertEqual(res["mode"], "general")
        self.assertEqual(res["language"], "mr")
        self.assertIn("General AI Mode", captured["system_instruction"])
        self.assertNotIn("Farmer context", captured["contents"][0])
        self.assertEqual(len(self.fake_db.farm_chat_messages.docs), 2)
        self.assertEqual(self.fake_db.farm_chat_messages.docs[0]["role"], "user")
        self.assertEqual(self.fake_db.farm_chat_messages.docs[1]["role"], "assistant")

    def test_personalized_context_prefers_verified_soil_marks_missing_and_unverified(self):
        self.fake_db.farm_details.insert_one(
            {
                "userId": self.user1,
                "district": "Jalgaon",
                "taluka": "Chalisgaon",
                "location": "Chalisgaon, Jalgaon, Maharashtra, India",
                "landArea": 4.5,
                "farmingSeason": "Kharif",
                "waterAvailability": "Medium",
                "previousCrop": "Cotton",
                "budget": 45000,
            }
        )
        # Verified soil report missing nitrogen
        self.fake_db.soil_reports.insert_one(
            {
                "userId": self.user1,
                "nitrogen": None,
                "phosphorus": 42.0,
                "potassium": 180.0,
                "soilPH": 6.5,
                "organicMatter": 5.1,
                "valuesVerified": True,
            }
        )
        # Unverified newer report must NOT override verified report
        self.fake_db.soil_reports.insert_one(
            {
                "userId": self.user1,
                "nitrogen": 999.0,
                "phosphorus": 11.0,
                "potassium": 22.0,
                "soilPH": 7.9,
                "valuesVerified": False,
            }
        )
        # User 2 unverified-only report
        self.fake_db.soil_reports.insert_one(
            {
                "userId": self.user2,
                "nitrogen": None,
                "phosphorus": 55.0,
                "potassium": None,
                "soilPH": 7.2,
                "valuesVerified": False,
            }
        )
        self.fake_db.crop_plans.insert_one(
            {
                "userId": self.user1,
                "totalLand": 4.5,
                "allocations": [{"crop": "Tomato", "landArea": 2.5}],
            }
        )
        self.fake_db.farm_diary.insert_one(
            {
                "userId": self.user1,
                "cropName": "Tomato",
                "ageDays": 24,
                "growthStage": "Vegetative growth stage",
                "activity": "Drip irrigation",
            }
        )

        with patch.object(main, "db", self.fake_db):
            ctx1, has1 = main._collect_farmer_chat_context(self.user1)
            ctx2, has2 = main._collect_farmer_chat_context(self.user2)

        self.assertTrue(has1)
        self.assertIn("Chalisgaon", ctx1)
        self.assertIn("Jalgaon", ctx1)
        self.assertIn("Verified by farmer", ctx1)
        self.assertIn("N=Not Available", ctx1)
        self.assertIn("P=42.0 ppm", ctx1)
        self.assertNotIn("999.0", ctx1)
        self.assertIn("Tomato (2.5 acre)", ctx1)
        self.assertIn("Drip irrigation", ctx1)

        self.assertTrue(has2)
        self.assertIn("Unverified (OCR extracted; pending farmer verification)", ctx2)
        self.assertIn("N=Not Available", ctx2)
        self.assertIn("K=Not Available", ctx2)
        self.assertNotIn("Chalisgaon", ctx2)

    def test_missing_soil_report_when_other_farm_data_exists(self):
        self.fake_db.farm_details.insert_one(
            {
                "userId": self.user1,
                "district": "Nashik",
                "taluka": "Niphad",
                "location": "Niphad, Nashik, Maharashtra, India",
                "landArea": 3.0,
            }
        )
        with patch.object(main, "db", self.fake_db):
            ctx, has_ctx = main._collect_farmer_chat_context(self.user1)

        self.assertTrue(has_ctx)
        self.assertIn("Niphad", ctx)
        self.assertIn("Latest Soil Report: Not uploaded / Not available", ctx)

    async def test_user_isolation_history_chronological_clear_and_deduplication(self):
        fake_client = MagicMock()
        replies = iter(["First reply", "Second reply", "User2 reply"])
        fake_client.models.generate_content.side_effect = (
            lambda *, model, contents, config: MagicMock(text=next(replies))
        )

        with (
            patch.object(main, "db", self.fake_db),
            patch.object(main, "GEMINI_API_KEY", "test-key"),
            patch.object(main, "gemini_client", fake_client),
        ):
            r1 = await main.farm_diary_chat(
                userId=self.user1,
                message="Question 1",
                language="en",
                requestId="req-1",
            )
            # Duplicate retry with same requestId must not re-call Gemini or save duplicates
            r1_dup = await main.farm_diary_chat(
                userId=self.user1,
                message="Question 1",
                language="en",
                requestId="req-1",
            )
            await main.farm_diary_chat(
                userId=self.user1,
                message="Follow-up Question 2",
                language="en",
                requestId="req-2",
            )
            await main.farm_diary_chat(
                userId=self.user2,
                message="User2 private question",
                language="en",
                requestId="req-u2",
            )

            self.assertEqual(r1["reply"], "First reply")
            self.assertTrue(r1_dup["deduplicated"])
            self.assertEqual(r1_dup["reply"], "First reply")

            hist1 = main.get_farm_chat_history(self.user1)
            self.assertEqual(hist1["count"], 4)
            self.assertEqual(
                [(m["role"], m["message"]) for m in hist1["messages"]],
                [
                    ("user", "Question 1"),
                    ("assistant", "First reply"),
                    ("user", "Follow-up Question 2"),
                    ("assistant", "Second reply"),
                ],
            )

            # Header mismatch must reject cross-user read & delete with 403
            with self.assertRaises(HTTPException) as ctx_forbidden:
                main.get_farm_chat_history(self.user2, x_user_id=self.user1)
            self.assertEqual(ctx_forbidden.exception.status_code, 403)

            with self.assertRaises(HTTPException) as ctx_del_forbidden:
                main.clear_farm_chat_history(self.user2, x_user_id=self.user1)
            self.assertEqual(ctx_del_forbidden.exception.status_code, 403)

            # Clear User 1 deletes only User 1 messages
            cleared = main.clear_farm_chat_history(self.user1, x_user_id=self.user1)
            self.assertTrue(cleared["success"])
            self.assertEqual(cleared["deletedCount"], 4)

            self.assertEqual(main.get_farm_chat_history(self.user1)["count"], 0)
            hist2 = main.get_farm_chat_history(self.user2)
            self.assertEqual(hist2["count"], 2)
            self.assertEqual(hist2["messages"][0]["message"], "User2 private question")

    async def test_follow_up_history_order_and_bound_to_latest_six(self):
        captured = {}

        def fake_generate(*, model, contents, config):
            captured["prompt"] = contents[0]
            return MagicMock(text="Follow-up answer")

        fake_client = MagicMock()
        fake_client.models.generate_content.side_effect = fake_generate

        raw_history = json.dumps(
            [
                {"role": "user", "text": f"Msg {i}"}
                if i % 2 == 0
                else {"role": "assistant", "text": f"Msg {i}"}
                for i in range(8)
            ]
        )

        with (
            patch.object(main, "db", self.fake_db),
            patch.object(main, "GEMINI_API_KEY", "test-key"),
            patch.object(main, "gemini_client", fake_client),
        ):
            await main.farm_diary_chat(
                userId=self.user1,
                message="यावर दुसरा उपाय सांग",
                language="mr",
                history=raw_history,
            )

        prompt = captured["prompt"]
        # Oldest 2 (Msg 0, Msg 1) should be trimmed; latest 6 kept in chronological order
        self.assertNotIn("Msg 0", prompt)
        self.assertNotIn("Msg 1", prompt)
        self.assertIn("Farmer: Msg 2", prompt)
        self.assertIn("Assistant: Msg 7", prompt)
        self.assertLess(prompt.index("Msg 2"), prompt.index("Msg 7"))

    async def test_image_validation_proportional_resize_and_failed_request_not_saved(self):
        fake_client = MagicMock()

        # 1. Invalid extension -> 400
        bad_ext = UploadFile(
            file=io.BytesIO(b"not an image"),
            filename="notes.txt",
        )
        with (
            patch.object(main, "db", self.fake_db),
            patch.object(main, "GEMINI_API_KEY", "test-key"),
            patch.object(main, "gemini_client", fake_client),
            self.assertRaises(HTTPException) as ctx_ext,
        ):
            await main.farm_diary_chat(
                userId=self.user1,
                message="Check this",
                image=bad_ext,
            )
        self.assertEqual(ctx_ext.exception.status_code, 400)

        # 2. Oversized > 10MB -> 400
        too_big = UploadFile(
            file=io.BytesIO(b"a" * (main.MAX_CHAT_IMAGE_BYTES + 1)),
            filename="huge.jpg",
        )
        with (
            patch.object(main, "db", self.fake_db),
            patch.object(main, "GEMINI_API_KEY", "test-key"),
            patch.object(main, "gemini_client", fake_client),
            self.assertRaises(HTTPException) as ctx_big,
        ):
            await main.farm_diary_chat(
                userId=self.user1,
                message="Check huge photo",
                image=too_big,
            )
        self.assertEqual(ctx_big.exception.status_code, 400)

        # 3. Large valid PNG (2000x1000) is proportionally resized to <=1024px JPEG
        captured_contents = {}

        def fake_image_gen(*, model, contents, config):
            captured_contents["contents"] = contents
            return MagicMock(text="Looks like mild nutrient stress.")

        fake_client.models.generate_content.side_effect = fake_image_gen
        large_png = _make_png_bytes(size=(2000, 1000))
        valid_img = UploadFile(
            file=io.BytesIO(large_png),
            filename="large_leaf.png",
        )
        with (
            patch.object(main, "db", self.fake_db),
            patch.object(main, "GEMINI_API_KEY", "test-key"),
            patch.object(main, "gemini_client", fake_client),
        ):
            res = await main.farm_diary_chat(
                userId=self.user1,
                message="Inspect leaf",
                image=valid_img,
            )

        self.assertTrue(res["success"])
        image_part = captured_contents["contents"][1]
        resized_bytes = image_part.inline_data.data
        with Image.open(io.BytesIO(resized_bytes)) as resized_img:
            self.assertEqual(resized_img.size, (1024, 512))
            self.assertEqual(resized_img.format, "JPEG")

        # 4. When all Gemini models fail (503/502), no message is stored in DB
        count_before_fail = len(self.fake_db.farm_chat_messages.docs)

        class Fake503(Exception):
            code = 503

        fake_client.models.generate_content.side_effect = Fake503("Unavailable")
        with (
            patch.object(main, "db", self.fake_db),
            patch.object(main, "GEMINI_API_KEY", "test-key"),
            patch.object(main, "gemini_client", fake_client),
            self.assertRaises(HTTPException) as ctx_502,
        ):
            await main.farm_diary_chat(
                userId=self.user1,
                message="Should fail cleanly",
            )
        self.assertEqual(ctx_502.exception.status_code, 502)
        self.assertEqual(len(self.fake_db.farm_chat_messages.docs), count_before_fail)

    async def test_gemini_503_fallback_succeeds_in_chat(self):
        class Fake503(Exception):
            code = 503

        called_models = []

        def fake_fallback(*, model, contents, config):
            called_models.append(model)
            if model == main.GEMINI_MODEL:
                raise Fake503("Overloaded")
            return MagicMock(text="Fallback reply worked")

        fake_client = MagicMock()
        fake_client.models.generate_content.side_effect = fake_fallback

        with (
            patch.object(main, "db", self.fake_db),
            patch.object(main, "GEMINI_API_KEY", "test-key"),
            patch.object(main, "gemini_client", fake_client),
        ):
            res = await main.farm_diary_chat(
                userId=self.user1,
                message="Which irrigation schedule?",
                language="en",
            )

        self.assertTrue(res["success"])
        self.assertEqual(res["reply"], "Fallback reply worked")
        self.assertEqual(res["model"], main.GEMINI_FALLBACK_MODELS[0])
        self.assertEqual(called_models, [main.GEMINI_MODEL, main.GEMINI_FALLBACK_MODELS[0]])

    async def test_hybrid_intent_switches_cleanly_between_general_and_personalized(self):
        # Populate rich personal farm + soil + crop plan data for user1
        self.fake_db.farm_details.insert_one(
            {
                "userId": self.user1,
                "district": "Jalgaon",
                "taluka": "Chalisgaon",
                "location": "Chalisgaon, Jalgaon, Maharashtra, India",
                "landArea": 4.5,
                "farmingSeason": "Kharif",
                "waterAvailability": "Medium",
                "previousCrop": "Cotton",
                "budget": 45000,
            }
        )
        self.fake_db.soil_reports.insert_one(
            {
                "userId": self.user1,
                "nitrogen": 120.0,
                "phosphorus": 42.0,
                "potassium": 180.0,
                "soilPH": 6.5,
                "valuesVerified": True,
            }
        )
        self.fake_db.crop_plans.insert_one(
            {
                "userId": self.user1,
                "totalLand": 4.5,
                "allocations": [{"crop": "Tomato", "landArea": 2.5}],
            }
        )

        calls = []

        def fake_generate(*, model, contents, config):
            calls.append(
                {
                    "prompt": contents[0],
                    "system": config.system_instruction,
                }
            )
            return MagicMock(text="Answer")

        fake_client = MagicMock()
        fake_client.models.generate_content.side_effect = fake_generate

        with (
            patch.object(main, "db", self.fake_db),
            patch.object(main, "GEMINI_API_KEY", "test-key"),
            patch.object(main, "gemini_client", fake_client),
        ):
            # 1. General agriculture question -> MUST NOT inject Jalgaon / 4.5 acres / NPK
            res_general = await main.farm_diary_chat(
                userId=self.user1,
                message="What are the benefits of drip irrigation?",
                language="en",
            )
            self.assertEqual(res_general["mode"], "general")
            self.assertNotIn("Jalgaon", calls[-1]["prompt"])
            self.assertNotIn("4.5 acres", calls[-1]["prompt"])
            self.assertNotIn("N=120.0", calls[-1]["prompt"])
            self.assertIn("Do NOT assume, mention", calls[-1]["system"])

            # 2. General Marathi follow-up after general turn -> still General mode
            res_gen_followup = await main.farm_diary_chat(
                userId=self.user1,
                message="याचे आणखी काय फायदे आहेत?",
                language="mr",
            )
            self.assertEqual(res_gen_followup["mode"], "general")
            self.assertNotIn("Jalgaon", calls[-1]["prompt"])

            # 3. Personal farm + soil question -> MUST switch to Personalized mode
            res_personal = await main.farm_diary_chat(
                userId=self.user1,
                message="माझ्या शेतातील मातीचा अहवाल आणि पिकासाठी सल्ला द्या",
                language="mr",
            )
            self.assertEqual(res_personal["mode"], "personalized")
            self.assertIn("Jalgaon", calls[-1]["prompt"])
            self.assertIn("P=42.0 ppm", calls[-1]["prompt"])
            self.assertIn("do NOT unnecessarily repeat", calls[-1]["system"])

            # 4. Follow-up after personal turn -> stays Personalized with history context
            res_pers_followup = await main.farm_diary_chat(
                userId=self.user1,
                message="आणखी काय काळजी घ्यावी?",
                language="mr",
            )
            self.assertEqual(res_pers_followup["mode"], "personalized")
            self.assertIn("Recent conversation history", calls[-1]["prompt"])
            self.assertIn("P=42.0 ppm", calls[-1]["prompt"])

            # 5. New standalone general question -> switches back to General mode
            res_back_to_general = await main.farm_diary_chat(
                userId=self.user1,
                message="What is crop rotation?",
                language="en",
            )
            self.assertEqual(res_back_to_general["mode"], "general")
            self.assertNotIn("Jalgaon", calls[-1]["prompt"])
            self.assertNotIn("P=42.0 ppm", calls[-1]["prompt"])


if __name__ == "__main__":
    unittest.main()

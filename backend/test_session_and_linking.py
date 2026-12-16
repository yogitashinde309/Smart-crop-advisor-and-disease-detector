import sys
import unittest
from pathlib import Path
from unittest.mock import MagicMock, patch

from bson import ObjectId
from fastapi import HTTPException
from pymongo.errors import PyMongoError

BACKEND_DIR = Path(__file__).resolve().parent
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

import main  # noqa: E402


class InMemoryCursor:
    def __init__(self, docs):
        self._docs = list(docs)

    def sort(self, key, direction=1):
        self._docs.sort(key=lambda d: str(d.get(key, "")), reverse=(direction < 0))
        return self

    def limit(self, count):
        self._docs = self._docs[:count]
        return self

    def __iter__(self):
        return iter(self._docs)


class InMemoryCollection:
    def __init__(self, docs=None):
        self.docs = list(docs or [])

    def _matches(self, doc, query):
        for k, v in query.items():
            if isinstance(v, dict) and "$gte" in v:
                val = doc.get(k)
                if val is None or val < v["$gte"]:
                    return False
            elif doc.get(k) != v:
                return False
        return True

    def find_one(self, query, sort=None):
        matches = [dict(d) for d in self.docs if self._matches(d, query)]
        if not matches:
            return None
        if sort:
            key, direction = sort[0]
            matches.sort(key=lambda d: d.get(key), reverse=(direction < 0))
        return matches[0]

    def find(self, query):
        return InMemoryCursor([dict(d) for d in self.docs if self._matches(d, query)])

    def insert_one(self, doc):
        stored = dict(doc)
        stored["_id"] = stored.get("_id") or ObjectId()
        self.docs.append(stored)

        class InsertResult:
            inserted_id = stored["_id"]

        return InsertResult()

    def update_one(self, query, update, upsert=False):
        matched = 0
        for doc in self.docs:
            if self._matches(doc, query):
                matched += 1
                if "$set" in update:
                    doc.update(update["$set"])
                break
        if matched == 0 and upsert:
            new_doc = dict(query)
            if "$set" in update:
                new_doc.update(update["$set"])
            new_doc["_id"] = ObjectId()
            self.docs.append(new_doc)
            matched = 1

        class UpdateResult:
            matched_count = matched

        return UpdateResult()


class FakeIsolatedDb:
    def __init__(self, users=None):
        self.users = InMemoryCollection(users)
        self.farm_details = InMemoryCollection()
        self.soil_reports = InMemoryCollection()
        self.crop_plans = InMemoryCollection()
        self.farm_diary = InMemoryCollection()
        self.recommendation_history = InMemoryCollection()


class SessionAndUserIsolationTests(unittest.TestCase):
    def test_validate_saved_session_handles_valid_missing_invalid_and_db_error(self):
        farmer_id = ObjectId()
        missing_id = ObjectId()
        fake_db = FakeIsolatedDb(
            [
                {
                    "_id": farmer_id,
                    "name": "Asha Deshmukh",
                    "email": "Asha@Example.com",
                    "password": "scrypt$hashedvalue",
                }
            ]
        )

        with patch.object(main, "db", fake_db):
            res = main.validate_saved_session(f"  {farmer_id}  ")
            self.assertTrue(res["success"])
            self.assertEqual(res["userId"], str(farmer_id))
            self.assertEqual(res["user"]["name"], "Asha Deshmukh")
            self.assertEqual(res["user"]["email"], "asha@example.com")
            self.assertNotIn("password", res)
            self.assertNotIn("password", res["user"])

            with self.assertRaises(HTTPException) as missing_ctx:
                main.validate_saved_session(str(missing_id))
            self.assertEqual(missing_ctx.exception.status_code, 404)

            with self.assertRaises(HTTPException) as invalid_ctx:
                main.validate_saved_session("not-a-valid-object-id")
            self.assertEqual(invalid_ctx.exception.status_code, 401)

        failing_db = MagicMock()
        failing_db.users.find_one.side_effect = PyMongoError("timeout")
        with patch.object(main, "db", failing_db):
            with self.assertRaises(HTTPException) as db_ctx:
                main.validate_saved_session(str(farmer_id))
            self.assertEqual(db_ctx.exception.status_code, 503)

    def test_user_specific_data_is_isolated_across_farmers(self):
        user_a_oid = ObjectId()
        user_b_oid = ObjectId()
        user_a = str(user_a_oid)
        user_b = str(user_b_oid)

        fake_db = FakeIsolatedDb(
            [
                {"_id": user_a_oid, "name": "Farmer A", "email": "a@example.com", "password": "h"},
                {"_id": user_b_oid, "name": "Farmer B", "email": "b@example.com", "password": "h"},
            ]
        )

        report_a_id = fake_db.soil_reports.insert_one(
            {
                "userId": user_a,
                "nitrogen": 50.0,
                "phosphorus": 30.0,
                "potassium": 40.0,
                "soilPH": 6.5,
                "valuesVerified": False,
            }
        ).inserted_id
        fake_db.recommendation_history.insert_one(
            {"userId": user_a, "farmLocation": "Location A", "recommendations": [{"crop": "rice"}]}
        )
        fake_db.recommendation_history.insert_one(
            {"userId": user_b, "farmLocation": "Location B", "recommendations": [{"crop": "cotton"}]}
        )

        with patch.object(main, "db", fake_db):
            main.save_farm_details(
                {
                    "userId": user_a,
                    "district": "Jalgaon",
                    "taluka": "Chalisgaon",
                    "landArea": 2.0,
                    "budget": 20000,
                }
            )
            main.save_farm_details(
                {
                    "userId": user_b,
                    "district": "Pune",
                    "taluka": "Baramati",
                    "landArea": 4.0,
                    "budget": 50000,
                }
            )
            main.save_crop_plan(
                {
                    "userId": user_a,
                    "selectedCrops": ["Rice", "Wheat"],
                    "totalLand": 2.0,
                    "allocations": [
                        {"crop": "rice", "landArea": 1.0},
                        {"crop": "wheat", "landArea": 1.0},
                    ],
                }
            )
            main.save_farm_diary(
                {
                    "userId": user_a,
                    "cropName": "Rice",
                    "plantingDate": "2026-06-15",
                    "activity": "Sowing",
                }
            )
            main.save_farm_diary(
                {
                    "userId": user_b,
                    "cropName": "Cotton",
                    "plantingDate": "2026-06-20",
                    "activity": "Weeding",
                }
            )

            # User A sees only User A's crop plan, diary, and recommendation history
            plan_a = main.get_crop_plan(user_a)["plan"]
            self.assertEqual(plan_a["userId"], user_a)
            self.assertEqual(plan_a["selectedCrops"], ["Rice", "Wheat"])
            self.assertIsNone(main.get_crop_plan(user_b)["plan"])

            diary_a = main.get_farm_diary_history(user_a)["history"]
            diary_b = main.get_farm_diary_history(user_b)["history"]
            self.assertEqual(len(diary_a), 1)
            self.assertEqual(diary_a[0]["cropName"], "Rice")
            self.assertEqual(len(diary_b), 1)
            self.assertEqual(diary_b[0]["cropName"], "Cotton")

            hist_a = main.get_recommendation_history(
                main.RecommendationRequest(userId=user_a)
            )["history"]
            self.assertEqual(len(hist_a), 1)
            self.assertEqual(hist_a[0]["farmLocation"], "Location A")

            # User B cannot modify User A's soil report
            with self.assertRaises(HTTPException) as ctx:
                main.correct_soil_values(
                    main.CorrectSoilValuesRequest(
                        userId=user_b,
                        reportId=str(report_a_id),
                        nitrogen=99.0,
                        phosphorus=99.0,
                        potassium=99.0,
                        soilPH=7.0,
                    )
                )
            self.assertEqual(ctx.exception.status_code, 404)
            unchanged = fake_db.soil_reports.find_one({"_id": report_a_id})
            self.assertFalse(unchanged["valuesVerified"])
            self.assertEqual(unchanged["phosphorus"], 30.0)

    def test_save_crop_plan_supports_1_to_3_crops_and_rejects_empty_or_mismatch(self):
        fake_db = FakeIsolatedDb()
        user_id = str(ObjectId())
        fake_db.users.insert_one({"_id": ObjectId(user_id), "name": "Farmer A"})

        with patch.object(main, "db", fake_db):
            for count, crops in [
                (1, ["Rice"]),
                (2, ["Rice", "Wheat"]),
                (3, ["Rice", "Wheat", "Cotton"]),
            ]:
                allocations = [
                    {"crop": crop, "landArea": 1.0} for crop in crops
                ]
                res = main.save_crop_plan(
                    {
                        "userId": user_id,
                        "selectedCrops": crops,
                        "totalLand": 5.0,
                        "allocations": allocations,
                    }
                )
                self.assertTrue(res["success"])
                stored = main.get_crop_plan(user_id)["plan"]
                self.assertEqual(len(stored["selectedCrops"]), count)
                self.assertEqual(len(stored["allocations"]), count)

            # Empty selection or >3 or mismatched allocations must fail with 422
            for bad_crops, bad_allocs in [
                ([], []),
                (
                    ["Rice", "Wheat", "Cotton", "Maize"],
                    [{"crop": "Rice", "landArea": 1.0}] * 4,
                ),
                (["Rice", "Wheat"], [{"crop": "Rice", "landArea": 1.0}]),
            ]:
                with self.assertRaises(HTTPException) as ctx:
                    main.save_crop_plan(
                        {
                            "userId": user_id,
                            "selectedCrops": bad_crops,
                            "totalLand": 5.0,
                            "allocations": bad_allocs,
                        }
                    )
                self.assertEqual(ctx.exception.status_code, 422)


if __name__ == "__main__":
    unittest.main()

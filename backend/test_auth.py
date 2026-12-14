import re
import sys
import unittest
from pathlib import Path
from unittest.mock import MagicMock, patch

from bson import ObjectId
from fastapi import HTTPException
from pymongo.errors import DuplicateKeyError

BACKEND_DIR = Path(__file__).resolve().parent
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

import main  # noqa: E402


class FakeUsersCollection:
    """Minimal in-memory replacement for pymongo db.users for auth unit tests."""

    def __init__(self, initial_docs=None, simulate_unique_index=True):
        self.docs = list(initial_docs or [])
        self.simulate_unique_index = simulate_unique_index

    def _matches(self, doc, query):
        for k, v in query.items():
            if isinstance(v, dict) and "$regex" in v:
                flags = re.IGNORECASE if "i" in v.get("$options", "") else 0
                if not re.search(v["$regex"], str(doc.get(k) or ""), flags):
                    return False
            elif doc.get(k) != v:
                return False
        return True

    def find_one(self, query):
        for doc in self.docs:
            if self._matches(doc, query):
                return dict(doc)
        return None

    def insert_one(self, doc):
        if self.simulate_unique_index:
            email = doc.get("email")
            if any(existing.get("email") == email for existing in self.docs):
                raise DuplicateKeyError("E11000 duplicate key error collection: users index: uniq_users_email")
        stored = dict(doc)
        stored["_id"] = ObjectId()
        self.docs.append(stored)

        class InsertResult:
            inserted_id = stored["_id"]

        return InsertResult()

    def update_one(self, query, update):
        for doc in self.docs:
            if self._matches(doc, query):
                if "$set" in update:
                    doc.update(update["$set"])
                return


class FakeDb:
    def __init__(self, users):
        self.users = users


class PasswordHashingAuthTests(unittest.TestCase):
    def test_hash_password_uses_salted_scrypt_and_never_plaintext(self):
        h1 = main.hash_password("secret123")
        h2 = main.hash_password("secret123")

        self.assertTrue(main.is_password_hashed(h1))
        self.assertTrue(main.is_password_hashed(h2))
        self.assertNotEqual(h1, h2)
        self.assertNotIn("secret123", h1)

        ok, needs_migration = main.verify_password("secret123", h1)
        self.assertTrue(ok)
        self.assertFalse(needs_migration)

        bad, needs_migration_bad = main.verify_password("wrongpass", h1)
        self.assertFalse(bad)
        self.assertFalse(needs_migration_bad)

    def test_verify_password_handles_legacy_plaintext_and_malformed_hashes(self):
        ok, needs_migration = main.verify_password("legacyPass", "legacyPass")
        self.assertTrue(ok)
        self.assertTrue(needs_migration)

        bad, needs_migration_bad = main.verify_password("wrong", "legacyPass")
        self.assertFalse(bad)
        self.assertFalse(needs_migration_bad)

        malformed_ok, malformed_mig = main.verify_password(
            "secret123", "scrypt$bad$format"
        )
        self.assertFalse(malformed_ok)
        self.assertFalse(malformed_mig)

    def test_register_and_login_store_hashed_password_and_normalize_email(self):
        fake_users = FakeUsersCollection()
        fake_db = FakeDb(fake_users)

        with patch.object(main, "db", fake_db):
            reg_res = main.register_user(
                {
                    "name": "Ramesh Patil",
                    "mobile": "9876543210",
                    "email": "  Ramesh@Example.COM  ",
                    "password": "farmerPassword1",
                }
            )
            self.assertTrue(reg_res["success"])
            self.assertNotIn("password", reg_res)
            self.assertEqual(len(fake_users.docs), 1)
            self.assertEqual(fake_users.docs[0]["email"], "ramesh@example.com")
            stored_pw = fake_users.docs[0]["password"]
            self.assertTrue(main.is_password_hashed(stored_pw))
            self.assertNotEqual(stored_pw, "farmerPassword1")

            login_res = main.login_user(
                {
                    "email": " RAMESH@example.com ",
                    "password": "farmerPassword1",
                }
            )
            self.assertTrue(login_res["success"])
            self.assertEqual(login_res["user"]["name"], "Ramesh Patil")
            self.assertEqual(login_res["user"]["email"], "ramesh@example.com")
            self.assertNotIn("password", login_res)
            self.assertNotIn("password", login_res["user"])

            with self.assertRaises(HTTPException) as ctx:
                main.login_user(
                    {
                        "email": "ramesh@example.com",
                        "password": "wrongPassword",
                    }
                )
            self.assertEqual(ctx.exception.status_code, 401)

    def test_duplicate_email_returns_409_on_precheck_and_unique_index_race(self):
        fake_users = FakeUsersCollection()
        fake_db = FakeDb(fake_users)

        with patch.object(main, "db", fake_db):
            main.register_user(
                {
                    "name": "Ramesh Patil",
                    "mobile": "9876543210",
                    "email": "ramesh@example.com",
                    "password": "farmerPassword1",
                }
            )

            # Pre-insert duplicate check (case/whitespace normalized)
            with self.assertRaises(HTTPException) as ctx:
                main.register_user(
                    {
                        "name": "Another Farmer",
                        "mobile": "9123456789",
                        "email": "  RAMESH@EXAMPLE.COM ",
                        "password": "anotherPassword1",
                    }
                )
            self.assertEqual(ctx.exception.status_code, 409)
            self.assertEqual(ctx.exception.detail, "Email already registered")
            self.assertEqual(len(fake_users.docs), 1)

        # Simulate concurrent insert bypassing pre-check and hitting MongoDB DuplicateKeyError
        race_users = MagicMock()
        race_users.find_one.return_value = None
        race_users.insert_one.side_effect = DuplicateKeyError("duplicate key")
        with patch.object(main, "db", FakeDb(race_users)):
            with self.assertRaises(HTTPException) as race_ctx:
                main.register_user(
                    {
                        "name": "Race Farmer",
                        "mobile": "9123456789",
                        "email": "race@example.com",
                        "password": "racePassword1",
                    }
                )
            self.assertEqual(race_ctx.exception.status_code, 409)
            self.assertEqual(race_ctx.exception.detail, "Email already registered")

    def test_register_validation_rejects_invalid_fields(self):
        fake_db = FakeDb(FakeUsersCollection())
        with patch.object(main, "db", fake_db):
            invalid_cases = [
                {"name": "AB", "mobile": "9876543210", "email": "a@b.com", "password": "password1"},
                {"name": "Valid Name", "mobile": "12345", "email": "a@b.com", "password": "password1"},
                {"name": "Valid Name", "mobile": "9876543210", "email": "invalid-email", "password": "password1"},
                {"name": "Valid Name", "mobile": "9876543210", "email": "a@b.com", "password": "123"},
            ]
            for payload in invalid_cases:
                with self.assertRaises(HTTPException) as ctx:
                    main.register_user(payload)
                self.assertEqual(ctx.exception.status_code, 400)

    def test_legacy_plaintext_user_logs_in_and_migrates_to_hash(self):
        legacy_id = ObjectId()
        fake_users = FakeUsersCollection(
            [
                {
                    "_id": legacy_id,
                    "name": "Suresh Kale",
                    "mobile": "9123456789",
                    "email": "Suresh@Example.com",
                    "password": "oldPlainPassword",
                }
            ]
        )
        fake_db = FakeDb(fake_users)

        with patch.object(main, "db", fake_db):
            # Wrong password must still fail without migrating
            with self.assertRaises(HTTPException) as ctx:
                main.login_user(
                    {
                        "email": "suresh@example.com",
                        "password": "wrongPassword",
                    }
                )
            self.assertEqual(ctx.exception.status_code, 401)
            self.assertEqual(fake_users.docs[0]["password"], "oldPlainPassword")

            # Correct password logs in and upgrades stored password to scrypt hash
            login_res = main.login_user(
                {
                    "email": " suresh@example.com ",
                    "password": "oldPlainPassword",
                }
            )
            self.assertTrue(login_res["success"])
            self.assertEqual(login_res["userId"], str(legacy_id))

            migrated_pw = fake_users.docs[0]["password"]
            self.assertTrue(main.is_password_hashed(migrated_pw))
            self.assertNotEqual(migrated_pw, "oldPlainPassword")

            # Subsequent login works against the migrated hash
            second_login = main.login_user(
                {
                    "email": "suresh@example.com",
                    "password": "oldPlainPassword",
                }
            )
            self.assertTrue(second_login["success"])

    def test_ensure_database_indexes_skips_unique_index_when_duplicates_exist(self):
        mock_db = MagicMock()
        mock_db.users.aggregate.return_value = [{"_id": "dup@example.com", "count": 2}]

        report = main.ensure_database_indexes(mock_db)

        self.assertFalse(report["emailUniqueIndexCreated"])
        self.assertEqual(report["duplicateEmails"], ["dup@example.com"])
        mock_db.users.create_index.assert_not_called()
        mock_db.users.delete_many.assert_not_called()
        mock_db.users.delete_one.assert_not_called()
        self.assertEqual(
            report["userIdIndexesEnsured"],
            ["farm_details", "soil_reports", "crop_plans", "farm_diary", "recommendation_history"],
        )

    def test_ensure_database_indexes_creates_unique_email_index_when_clean(self):
        mock_db = MagicMock()
        mock_db.users.aggregate.return_value = []

        report = main.ensure_database_indexes(mock_db)

        self.assertTrue(report["emailUniqueIndexCreated"])
        self.assertEqual(report["duplicateEmails"], [])
        mock_db.users.create_index.assert_called_once_with(
            "email",
            unique=True,
            name="uniq_users_email",
        )


if __name__ == "__main__":
    unittest.main()

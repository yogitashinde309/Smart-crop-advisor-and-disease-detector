import numpy as np
import fitz
from bson import ObjectId
import unicodedata
import os
import io
import re
import json
import time
import threading
import hmac
import hashlib
import secrets
import traceback
import logging
from pathlib import Path
from typing import Optional, List, Dict, Any
from urllib.request import Request, urlopen
from urllib.parse import urlencode
from pydantic import BaseModel, Field
from bson import ObjectId
from pymongo.errors import PyMongoError
import joblib
import pandas as pd
import pytesseract
import requests
from requests.adapters import HTTPAdapter
from urllib3.util.retry import Retry
from deep_translator import GoogleTranslator
from bson import ObjectId
from bson.errors import InvalidId
from dotenv import load_dotenv
from fastapi import FastAPI, File, Form, Header, HTTPException, UploadFile
from fastapi.concurrency import run_in_threadpool
from fastapi.middleware.cors import CORSMiddleware
from PIL import Image, ImageOps, UnidentifiedImageError
from pymongo import MongoClient
from pymongo.errors import DuplicateKeyError, PyMongoError
from pydantic import BaseModel, Field
import base64
import requests
from dotenv import load_dotenv
from datetime import datetime, timedelta, timezone
from google import genai
from google.genai import types
# load_dotenv()

# PLANT_ID_API_KEY = os.getenv("PLANT_ID_API_KEY")

load_dotenv()
PLANT_ID_API_KEY = os.getenv("PLANT_ID_API_KEY")

logger = logging.getLogger(__name__)
load_dotenv()
class RecommendationRequest(BaseModel):
    userId: str
class CropInput(BaseModel):
    N: Optional[float] = Field(default=None, ge=0)
    P: float = Field(ge=0)
    K: float = Field(ge=0)
    temperature: float
    humidity: float = Field(ge=0, le=100)
    ph: float = Field(ge=0, le=14)
    rainfall: float = Field(ge=0)
# ==================================================
# CONFIGURATION
# ==================================================
app = FastAPI(title="Smart Crop Advisor Backend")
BASE_DIR = Path(__file__).resolve().parent
load_dotenv(BASE_DIR / ".env")
PLANT_ID_API_KEY = PLANT_ID_API_KEY or os.getenv("PLANT_ID_API_KEY")
WEATHER_API_KEY = os.getenv("WEATHER_API_KEY")
GEMINI_API_KEY = os.getenv("GEMINI_API_KEY")
GEMINI_MODEL = os.getenv("GEMINI_MODEL", "gemini-3.5-flash-lite")
GEMINI_FALLBACK_MODELS = ["gemini-3.8-flash", "gemini-3.5-flash"]
GEMINI_TIMEOUT_MS = 15000
GEMINI_FAST_TIMEOUT_MS = 12000
GEMINI_503_COOLDOWN_SECONDS = 60.0
_gemini_model_cooldowns: Dict[str, float] = {}
gemini_client = (
    genai.Client(
        api_key=GEMINI_API_KEY,
        http_options=types.HttpOptions(
            timeout=GEMINI_TIMEOUT_MS,
            retry_options=types.HttpRetryOptions(attempts=1),
        ),
    )
    if GEMINI_API_KEY
    else None
)
MONGODB_URI = os.getenv(
    "MONGODB_URI",
    "mongodb://localhost:27017/"
)
TESSERACT_PATH = os.getenv(
    "TESSERACT_CMD",
    r"C:\Program Files\Tesseract-OCR\tesseract.exe"
)
if Path(TESSERACT_PATH).is_file():
    pytesseract.pytesseract.tesseract_cmd = TESSERACT_PATH
# ==================================================
# CORS
# ==================================================
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)
# ==================================================
# MONGODB
# ==================================================
client = MongoClient(
    MONGODB_URI,
    serverSelectionTimeoutMS=5000
)
db = client["smart_crop_advisor"]
# ==================================================
# LOAD CROP MODELS
# ==================================================
MODEL_PATH = BASE_DIR / "crop_recommendation_model.pkl"
MODEL_WITHOUT_N_PATH = (
    BASE_DIR / "crop_recommendation_model_without_N.pkl"
)
def load_crop_model(model_path):
    if not model_path.is_file():
        print(f"WARNING: Model not found: {model_path}")
        return None, []
    saved_model = joblib.load(model_path)
    if isinstance(saved_model, dict):
        model = saved_model.get("model")
        features = saved_model.get("features", [])
    else:
        model = saved_model
        features = []
    if model is None:
        raise RuntimeError(f"Invalid model file: {model_path}")
    print(f"Model loaded: {model_path.name}")
    print(f"Features: {features}")
    return model, list(features)
crop_model, crop_features = load_crop_model(MODEL_PATH)
crop_model_without_n, crop_features_without_n = load_crop_model(
    MODEL_WITHOUT_N_PATH
)

# ==================================================
# LOAD DISEASE DETECTION MODEL (OPTIONAL LOCAL FALLBACK)
# ==================================================
DISEASE_MODEL_PATH = BASE_DIR / "disease_model.keras"
DISEASE_CLASSES_PATH = BASE_DIR / "disease_classes.json"
ENABLE_LOCAL_DISEASE_MODEL = (
    os.getenv("ENABLE_LOCAL_DISEASE_MODEL", "false").strip().lower() == "true"
)

disease_model = None
disease_classes = []

try:
    if (
        ENABLE_LOCAL_DISEASE_MODEL
        and DISEASE_MODEL_PATH.is_file()
        and DISEASE_CLASSES_PATH.is_file()
    ):
        from tensorflow import keras

        disease_model = keras.models.load_model(
            DISEASE_MODEL_PATH,
            compile=False
        )

        with open(DISEASE_CLASSES_PATH, "r", encoding="utf-8") as f:
            disease_classes = json.load(f)

        if len(disease_classes) != 15:
            raise ValueError(
                f"Expected 15 disease classes, found {len(disease_classes)}"
            )

        print("Disease model loaded successfully.")
        print("Disease classes:", len(disease_classes))
    else:
        print(
            "Local Keras disease model loading skipped "
            "(ENABLE_LOCAL_DISEASE_MODEL=false; using Gemini + Plant.id)."
        )

except Exception:
    logger.exception("Could not load Disease Detection model")

# ==================================================
# COMMON HELPERS
# ==================================================
def normalize_email(email: Any) -> str:
    return str(email or "").strip().lower()


def ensure_database_indexes(target_db=None) -> Dict[str, Any]:
    """Safely create useful MongoDB indexes without modifying existing user data."""
    active_db = target_db if target_db is not None else db
    report: Dict[str, Any] = {
        "emailUniqueIndexCreated": False,
        "duplicateEmails": [],
        "userIdIndexesEnsured": [],
    }
    try:
        dups = list(
            active_db.users.aggregate(
                [
                    {
                        "$group": {
                            "_id": {"$toLower": {"$trim": {"input": "$email"}}},
                            "count": {"$sum": 1},
                        }
                    },
                    {"$match": {"count": {"$gt": 1}}},
                ]
            )
        )
        duplicate_emails = [d["_id"] for d in dups if d.get("_id")]
        report["duplicateEmails"] = duplicate_emails

        if duplicate_emails:
            logger.warning(
                "Skipped creating unique email index because duplicate emails exist: %s",
                duplicate_emails,
            )
        else:
            active_db.users.create_index(
                "email",
                unique=True,
                name="uniq_users_email",
            )
            report["emailUniqueIndexCreated"] = True

        for collection_name in (
            "farm_details",
            "soil_reports",
            "crop_plans",
            "farm_diary",
            "recommendation_history",
        ):
            active_db[collection_name].create_index(
                "userId",
                name=f"idx_{collection_name}_userId",
            )
            report["userIdIndexesEnsured"].append(collection_name)

        active_db.farm_chat_messages.create_index(
            "userId",
            name="idx_farm_chat_messages_userId",
        )
        active_db.farm_chat_messages.create_index(
            [("userId", 1), ("timestamp", 1)],
            name="idx_farm_chat_messages_userId_timestamp",
        )
    except PyMongoError as exc:
        logger.warning("MongoDB index check skipped: %s", repr(exc))
    return report


@app.on_event("startup")
def _startup_ensure_indexes():
    ensure_database_indexes()


def validate_user_id(user_id: str):
    try:
        return ObjectId(user_id)
    except (InvalidId, TypeError):
        raise HTTPException(
            status_code=400,
            detail="Invalid user ID. Please log in again."
        )
def get_farmer(user_id: str):
    farmer_id = validate_user_id(user_id)
    try:
        farmer = db.users.find_one({"_id": farmer_id})
    except PyMongoError as exc:
        print("USER DATABASE ERROR:", repr(exc))
        raise HTTPException(
            status_code=503,
            detail="Database connection failed"
        )
    if not farmer:
        raise HTTPException(
            status_code=404,
            detail="Farmer account not found"
        )
    return farmer
# ==================================================
# HOME AND HEALTH
# ==================================================
@app.get("/")
def home():
    return {
        "success": True,
        "message": "Smart Crop Advisor Backend is Running"
    }
@app.get("/health")
def health():
    return {
        "success": True,
        "status": "running"
    }
@app.get("/test-db")
def test_database():
    try:
        client.admin.command("ping")
        return {
            "success": True,
            "message": "MongoDB Connected Successfully",
            "collections": db.list_collection_names()
        }
    except PyMongoError as exc:
        print("DATABASE ERROR:", repr(exc))
        raise HTTPException(
            status_code=503,
            detail="MongoDB Connection Failed"
        )
# ==================================================
# PASSWORD HASHING HELPERS
# ==================================================
PASSWORD_HASH_SCHEME = "scrypt"
SCRYPT_N = 16384
SCRYPT_R = 8
SCRYPT_P = 1
SCRYPT_DKLEN = 64


def hash_password(password: str) -> str:
    """Hash a plaintext password using scrypt with a per-user random salt."""
    salt = secrets.token_bytes(16)
    derived = hashlib.scrypt(
        password.encode("utf-8"),
        salt=salt,
        n=SCRYPT_N,
        r=SCRYPT_R,
        p=SCRYPT_P,
        dklen=SCRYPT_DKLEN,
    )
    return (
        f"{PASSWORD_HASH_SCHEME}${SCRYPT_N}${SCRYPT_R}${SCRYPT_P}"
        f"${salt.hex()}${derived.hex()}"
    )


def is_password_hashed(stored_password: Any) -> bool:
    """Return True when stored_password uses the scrypt hash format."""
    return isinstance(stored_password, str) and stored_password.startswith(
        f"{PASSWORD_HASH_SCHEME}$"
    )


def verify_password(plain_password: str, stored_password: Any) -> tuple[bool, bool]:
    """Verify a password against a stored hash or legacy plaintext password.

    Returns (is_valid, needs_migration).
    """
    if (
        not isinstance(plain_password, str)
        or not isinstance(stored_password, str)
        or not stored_password
    ):
        return False, False

    if is_password_hashed(stored_password):
        parts = stored_password.split("$")
        if len(parts) != 6:
            return False, False
        _, n_str, r_str, p_str, salt_hex, expected_hex = parts
        try:
            n_val = int(n_str)
            r_val = int(r_str)
            p_val = int(p_str)
            salt = bytes.fromhex(salt_hex)
            expected = bytes.fromhex(expected_hex)
            if not salt or not expected:
                return False, False
            derived = hashlib.scrypt(
                plain_password.encode("utf-8"),
                salt=salt,
                n=n_val,
                r=r_val,
                p=p_val,
                dklen=len(expected),
            )
            return hmac.compare_digest(derived, expected), False
        except (ValueError, TypeError):
            return False, False

    # Legacy plaintext account: compare in constant time and flag for migration.
    matched = hmac.compare_digest(
        plain_password.encode("utf-8"),
        stored_password.encode("utf-8"),
    )
    return matched, matched


EMAIL_PATTERN = re.compile(r"^[\w.+-]+@([\w-]+\.)+[\w-]{2,}$")
MOBILE_PATTERN = re.compile(r"^[0-9]{10}$")


def _find_user_by_email(normalized_email: str):
    """Look up a farmer by normalized email, with case-insensitive legacy fallback."""
    farmer = db.users.find_one({"email": normalized_email})
    if farmer:
        return farmer
    return db.users.find_one(
        {"email": {"$regex": f"^{re.escape(normalized_email)}$", "$options": "i"}}
    )


# ==================================================
# REGISTER
# ==================================================
@app.post("/register")
def register_user(user: dict):
    name = user.get("name")
    mobile = user.get("mobile")
    email = user.get("email")
    password = user.get("password")
    if not all(
        isinstance(value, str) and value.strip()
        for value in [name, mobile, email, password]
    ):
        raise HTTPException(
            status_code=400,
            detail="All fields are required"
        )
    name = name.strip()
    mobile = mobile.strip()
    email = normalize_email(email)
    if len(name) < 3:
        raise HTTPException(
            status_code=400,
            detail="Name must be at least 3 characters"
        )
    if not MOBILE_PATTERN.fullmatch(mobile):
        raise HTTPException(
            status_code=400,
            detail="Mobile number must be 10 digits"
        )
    if not EMAIL_PATTERN.fullmatch(email):
        raise HTTPException(
            status_code=400,
            detail="Enter a valid email address"
        )
    if len(password) < 6:
        raise HTTPException(
            status_code=400,
            detail="Password must be at least 6 characters"
        )
    try:
        if _find_user_by_email(email):
            raise HTTPException(
                status_code=409,
                detail="Email already registered"
            )
        hashed_password = hash_password(password)
        result = db.users.insert_one({
            "name": name,
            "mobile": mobile,
            "email": email,
            "password": hashed_password
        })
        return {
            "success": True,
            "message": "Registration successful",
            "userId": str(result.inserted_id)
        }
    except HTTPException:
        raise
    except DuplicateKeyError:
        raise HTTPException(
            status_code=409,
            detail="Email already registered"
        )
    except PyMongoError as exc:
        print("REGISTER DATABASE ERROR:", type(exc).__name__)
        raise HTTPException(
            status_code=503,
            detail="Database error during registration"
        )
# ==================================================
# LOGIN
# ==================================================
@app.post("/login")
def login_user(user: dict):
    email = user.get("email")
    password = user.get("password")
    if (
        not isinstance(email, str)
        or not isinstance(password, str)
        or not email.strip()
        or not password
    ):
        raise HTTPException(
            status_code=400,
            detail="Email and password are required"
        )
    normalized_email = normalize_email(email)
    try:
        farmer = _find_user_by_email(normalized_email)
        if not farmer:
            raise HTTPException(
                status_code=401,
                detail="Invalid email or password"
            )
        is_valid, needs_migration = verify_password(
            password,
            farmer.get("password")
        )
        if not is_valid:
            raise HTTPException(
                status_code=401,
                detail="Invalid email or password"
            )
        if needs_migration:
            try:
                db.users.update_one(
                    {"_id": farmer["_id"]},
                    {"$set": {"password": hash_password(password)}}
                )
            except PyMongoError as exc:
                logger.warning(
                    "Legacy password migration failed for user %s: %s",
                    farmer["_id"],
                    type(exc).__name__,
                )
        return {
            "success": True,
            "message": "Login successful",
            "userId": str(farmer["_id"]),
            "user": {
                "id": str(farmer["_id"]),
                "name": farmer.get("name", ""),
                "email": normalize_email(farmer.get("email") or normalized_email)
            }
        }
    except HTTPException:
        raise
    except PyMongoError as exc:
        print("LOGIN DATABASE ERROR:", type(exc).__name__)
        raise HTTPException(
            status_code=503,
            detail="Database error during login"
        )


@app.get("/auth/session/{user_id}")
def validate_saved_session(user_id: str):
    """Verify whether a locally saved farmer session still maps to a valid account."""
    clean_user_id = str(user_id or "").strip()
    if not ObjectId.is_valid(clean_user_id):
        raise HTTPException(
            status_code=401,
            detail="Invalid session. Please log in again."
        )
    try:
        farmer = db.users.find_one({"_id": ObjectId(clean_user_id)})
    except PyMongoError as exc:
        logger.warning("Session lookup database error: %s", type(exc).__name__)
        raise HTTPException(
            status_code=503,
            detail="Database connection failed"
        ) from exc
    if not farmer:
        raise HTTPException(
            status_code=404,
            detail="Farmer account not found"
        )
    return {
        "success": True,
        "userId": str(farmer["_id"]),
        "user": {
            "id": str(farmer["_id"]),
            "name": farmer.get("name", ""),
            "email": normalize_email(farmer.get("email") or "")
        }
    }
# ==================================================
# FARM DETAILS
# ==================================================
@app.post("/farm-details")
def save_farm_details(farm: dict):
    """Validate the signed-in farmer and save farm details."""
    try:
        user_id = str(farm.get("userId") or "").strip()
        if not user_id:
            raise HTTPException(status_code=400, detail="User ID is required")
        # Keep the user lookup inside the same error boundary as the insert.
        get_farmer(user_id)
        # district = str(farm.get("district") or "").strip()
        # taluka = str(farm.get("taluka") or "").strip()
        # # village = str(farm.get("village") or "").strip()
        # old_location = str(farm.get("location") or "").strip()
        # # Support older app versions that send one location field.
        # if not district and old_location and not (taluka or village):
        #     location = old_location
        # else:
        #     if not district or not taluka or not village:
        #         raise HTTPException(
        #             status_code=422,
        #             detail="District, taluka and village are required"
        #         )
        #     location = f"{village}, {taluka}, {district}, Maharashtra, India"
        district = str(farm.get("district") or "").strip()
        taluka = str(farm.get("taluka") or "").strip()
        if not district or not taluka:
             raise HTTPException(
             status_code=422,
            detail="District and taluka are required"
        )

        location = f"{taluka}, {district}, Maharashtra, India"
        try:
            land_area = float(farm.get("landArea"))
            budget = float(farm.get("budget", 0))
        except (TypeError, ValueError):
            raise HTTPException(
                status_code=422,
                detail="landArea must be a number and budget must be a number"
            )
        if land_area <= 0:
            raise HTTPException(status_code=422, detail="landArea must be greater than zero")
        if budget < 0:
            raise HTTPException(status_code=422, detail="budget cannot be negative")
        farm_data = {
            "userId": user_id,
            "district": district,
            "taluka": taluka,
            # "village": village,
            "location": location,
            "landArea": land_area,
            "previousCrop": str(farm.get("previousCrop") or "").strip(),
            "waterAvailability": str(farm.get("waterAvailability") or "Medium").strip(),
            "budget": budget,
            "farmingSeason": str(farm.get("farmingSeason") or "Kharif").strip()
        }
        # result = db.farm_details.insert_one(farm_data)
        # return {
        #     "success": True,
        #     "message": "Farm details saved successfully",
        #     "id": str(result.inserted_id),
        #     "userId": user_id,
        #     "farmDetails": farm_data
        # }
        result = db.farm_details.insert_one(farm_data)
        farm_data.pop("_id", None)
        return {
            "success": True,
            "message": "Farm details saved successfully",
            "id": str(result.inserted_id),
            "userId": user_id,
            "farmDetails": farm_data
        }
    except HTTPException:
        raise
    except PyMongoError as exc:
        print("FARM DATABASE ERROR:", repr(exc), flush=True)
        traceback.print_exc()
        raise HTTPException(
            status_code=503,
            detail=f"Database error while saving farm details: {type(exc).__name__}: {exc}"
        )
    except Exception as exc:
        print("FARM DETAILS UNEXPECTED ERROR:", repr(exc), flush=True)
        traceback.print_exc()
        raise HTTPException(
            status_code=500,
            detail=f"Farm details error: {type(exc).__name__}: {exc}"
        )
def normalize_location(value):
    value = unicodedata.normalize("NFKD", str(value or ""))
    value = "".join(
        c for c in value if not unicodedata.combining(c)
    ).lower()
    for word in ["district", "taluka", "tehsil", "sub-district"]:
        value = value.replace(word, "")
    return "".join(c for c in value if c.isalnum())

# def geocode_taluka(taluka, district, state="Maharashtra"):
#     if not all(str(v or "").strip() for v in (taluka, district, state)):
#         raise HTTPException(
#             status_code=422,
#             detail="Taluka, district and state are required."
#         )
#     try:
#         response = requests.get(
#             # "https://geocoding-api.open-meteo.com/v1/search",
#               "https://geocoding-api.open-meteo.com/v1/search",
#             params={
#                 "name": taluka.strip(),
#                 "count": 100,
#                 "language": "en",
#                 "format": "json"
#             },
#             timeout=(5, 20)
#         )
#         response.raise_for_status()
#         results = response.json().get("results", [])
#     except requests.RequestException as exc:
#         logger.exception("Taluka geocoding failed")
#         raise HTTPException(
#             status_code=502,
#             detail="Location search service is unavailable."
#         ) from exc
#     wanted_taluka = normalize_location(taluka)
#     wanted_district = normalize_location(district)
#     wanted_state = normalize_location(state)
#     for place in results:
#         if place.get("country_code", "").upper() != "IN":
#             continue
#         if normalize_location(place.get("admin1")) != wanted_state:
#             continue
#         if normalize_location(place.get("name")) != wanted_taluka:
#             continue
#         admin_values = [
#             place.get("admin2", ""),
#             place.get("admin3", ""),
#             place.get("admin4", "")
#         ]
#         district_found = any(
#             normalize_location(value) == wanted_district
#             for value in admin_values if value
#         )
#         if not district_found:
#             continue
#         if place.get("latitude") is None or place.get("longitude") is None:
#             continue
#         return place
#     raise HTTPException(
#         status_code=404,
#         detail=(
#             "Taluka coordinates not found. "
#             "Verify the taluka and district names."
#         )
#     )



GEOCODE_CACHE_TTL_SECONDS = 86400.0  # 24 hours for taluka/district coordinates
WEATHER_CACHE_TTL_SECONDS = 600.0    # 10 minutes for live weather conditions
OPEN_METEO_COOLDOWN_SECONDS = 300.0  # 5 minutes skip after Open-Meteo HTTP 429
_WEATHER_CACHE_LOCK = threading.Lock()
_GEOCODE_CACHE: Dict[tuple, tuple] = {}
_WEATHER_CACHE: Dict[tuple, tuple] = {}
_OPEN_METEO_COOLDOWN_UNTIL = 0.0


def _location_cache_key(taluka: Any, district: Any, state: Any) -> tuple:
    """Return a normalized in-memory cache key for a location."""
    return (
        str(taluka or "").strip().lower(),
        str(district or "").strip().lower(),
        str(state or "").strip().lower(),
    )


def _get_cached_entry(cache: Dict[tuple, tuple], key: tuple) -> Optional[dict]:
    """Return a shallow copy of a non-expired cache entry, or None."""
    now = time.monotonic()
    with _WEATHER_CACHE_LOCK:
        entry = cache.get(key)
        if not entry:
            return None
        expires_at, value = entry
        if now >= expires_at:
            cache.pop(key, None)
            return None
        return dict(value)


def _set_cached_entry(
    cache: Dict[tuple, tuple],
    key: tuple,
    value: dict,
    ttl_seconds: float,
) -> None:
    """Store a shallow copy of a cache entry with an explicit TTL."""
    expires_at = time.monotonic() + ttl_seconds
    with _WEATHER_CACHE_LOCK:
        cache[key] = (expires_at, dict(value))


def _clear_weather_caches() -> None:
    """Clear in-memory geocoding/weather caches and rate-limit cooldown (used by tests)."""
    global _OPEN_METEO_COOLDOWN_UNTIL
    with _WEATHER_CACHE_LOCK:
        _GEOCODE_CACHE.clear()
        _WEATHER_CACHE.clear()
        _OPEN_METEO_COOLDOWN_UNTIL = 0.0


def _is_open_meteo_cooled_down() -> bool:
    """Return True while Open-Meteo is temporarily skipped after an HTTP 429."""
    now = time.monotonic()
    with _WEATHER_CACHE_LOCK:
        return now < _OPEN_METEO_COOLDOWN_UNTIL


def _mark_open_meteo_rate_limited() -> None:
    """Record a short Open-Meteo cooldown after receiving HTTP 429."""
    global _OPEN_METEO_COOLDOWN_UNTIL
    with _WEATHER_CACHE_LOCK:
        _OPEN_METEO_COOLDOWN_UNTIL = (
            time.monotonic() + OPEN_METEO_COOLDOWN_SECONDS
        )


def _is_http_429(exc: Exception) -> bool:
    """Return True when exc is a requests HTTPError with status 429."""
    return (
        isinstance(exc, requests.HTTPError)
        and exc.response is not None
        and exc.response.status_code == 429
    )


def _external_weather_get(
    url: str,
    params: Optional[dict] = None,
    headers: Optional[dict] = None,
    timeout=(5, 8),
):
    """Perform a single bounded GET request to fallback geocoding/weather providers."""
    response = requests.get(
        url,
        params=params,
        headers=headers,
        timeout=timeout,
    )
    response.raise_for_status()
    return response.json()


def _open_meteo_get(url: str, params: dict, timeout=(6, 10)):
    """Perform a GET request to Open-Meteo with bounded retries and no Retry-After sleeps."""
    retry = Retry(
        total=1,
        connect=1,
        read=0,
        backoff_factor=0.3,
        status_forcelist=(500, 502, 503, 504),
        allowed_methods=("GET",),
        respect_retry_after_header=False,
    )
    adapter = HTTPAdapter(max_retries=retry)
    with requests.Session() as session:
        session.mount("https://", adapter)
        session.mount("http://", adapter)
        response = session.get(url, params=params, timeout=timeout)
        response.raise_for_status()
        return response.json()


def _raise_weather_http_error(exc: Exception, service_name: str = "Weather"):
    """Convert network, DNS, timeout, rate-limit, or JSON errors into clear HTTP responses."""
    if isinstance(exc, requests.Timeout):
        raise HTTPException(
            status_code=504,
            detail=(
                f"{service_name} service timed out while connecting to weather provider. "
                "Please check your internet connection and try again."
            ),
        ) from exc

    if _is_http_429(exc):
        raise HTTPException(
            status_code=503,
            detail=(
                f"{service_name} service is temporarily busy (rate limited). "
                "Please try again shortly."
            ),
        ) from exc

    if isinstance(exc, requests.ConnectionError):
        err_text = str(exc).lower()
        if (
            "resolve" in err_text
            or "getaddrinfo" in err_text
            or "nameresolutionerror" in err_text
        ):
            raise HTTPException(
                status_code=503,
                detail=(
                    f"Could not resolve weather {service_name.lower()} server "
                    "(DNS/network error). Please check internet or DNS settings "
                    "and try again."
                ),
            ) from exc
        raise HTTPException(
            status_code=503,
            detail=(
                f"Unable to connect to weather {service_name.lower()} service. "
                "Please check your internet connection and try again."
            ),
        ) from exc

    raise HTTPException(
        status_code=502,
        detail=f"{service_name} service returned an invalid response. Please try again.",
    ) from exc


def _geocode_via_openweathermap(taluka: str, district: str, state: str) -> Optional[dict]:
    """Resolve Indian taluka/district coordinates using OpenWeatherMap Direct Geocoding."""
    api_key = (WEATHER_API_KEY or os.getenv("WEATHER_API_KEY") or "").strip()
    if not api_key:
        return None

    queries = [
        f"{taluka},{state},IN",
        f"{taluka},IN",
        f"{district},{state},IN",
    ]
    for query in queries:
        try:
            results = _external_weather_get(
                "https://api.openweathermap.org/geo/1.0/direct",
                params={"q": query, "limit": 5, "appid": api_key},
                timeout=(5, 8),
            )
            if not isinstance(results, list):
                continue
            for item in results:
                if str(item.get("country", "")).upper() != "IN":
                    continue
                if item.get("lat") is not None and item.get("lon") is not None:
                    return {
                        "name": item.get("name", taluka),
                        "country_code": "IN",
                        "admin1": item.get("state", state),
                        "latitude": float(item["lat"]),
                        "longitude": float(item["lon"]),
                    }
        except (requests.RequestException, ValueError, TypeError) as exc:
            logger.warning("OpenWeatherMap geocoding fallback failed: %s", type(exc).__name__)
    return None


def _geocode_via_nominatim(taluka: str, district: str, state: str) -> Optional[dict]:
    """Resolve Indian taluka/district coordinates via OpenStreetMap Nominatim."""
    queries = [
        f"{taluka}, {district}, {state}, India",
        f"{district}, {state}, India",
    ]
    headers = {"User-Agent": "SmartCropAdvisor/1.0 (https://github.com/yogitashinde309)"}
    for query in queries:
        try:
            results = _external_weather_get(
                "https://nominatim.openstreetmap.org/search",
                params={"q": query, "format": "json", "countrycodes": "in", "limit": 3},
                headers=headers,
                timeout=(5, 8),
            )
            if not isinstance(results, list):
                continue
            for item in results:
                if item.get("lat") is not None and item.get("lon") is not None:
                    return {
                        "name": taluka,
                        "country_code": "IN",
                        "admin1": state,
                        "latitude": float(item["lat"]),
                        "longitude": float(item["lon"]),
                    }
        except (requests.RequestException, ValueError, TypeError) as exc:
            logger.warning("Nominatim geocoding fallback failed: %s", type(exc).__name__)
    return None


def _geocode_fallback_providers(taluka: str, district: str, state: str) -> Optional[dict]:
    """Try non-Open-Meteo live geocoding providers in order."""
    place = _geocode_via_openweathermap(taluka, district, state)
    if place is not None:
        return place
    return _geocode_via_nominatim(taluka, district, state)


def _owm_code_to_description(code: Any) -> str:
    """Map OpenWeatherMap weather condition ID to AppTranslations description."""
    try:
        cid = int(code)
    except (TypeError, ValueError):
        return "Weather conditions unavailable"

    if cid == 800:
        return "Clear sky"
    if cid == 801:
        return "Mainly clear"
    if cid == 802:
        return "Partly cloudy"
    if cid in (803, 804):
        return "Overcast"
    if 700 <= cid < 800:
        return "Fog"
    if 300 <= cid < 310:
        return "Light drizzle"
    if 310 <= cid < 400:
        return "Moderate drizzle"
    if cid == 500:
        return "Slight rain"
    if cid == 501:
        return "Moderate rain"
    if 502 <= cid <= 504:
        return "Heavy rain"
    if cid == 520:
        return "Rain showers"
    if 521 <= cid <= 531:
        return "Moderate rain showers"
    if 200 <= cid < 300:
        return "Thunderstorm"
    return "Weather conditions unavailable"


def _met_symbol_to_description(symbol_code: Any) -> str:
    """Map MET Norway symbol_code to AppTranslations description."""
    code = str(symbol_code or "").lower()
    if not code:
        return "Weather conditions unavailable"
    if "thunder" in code:
        return "Thunderstorm"
    if "heavyrain" in code:
        return "Heavy rain"
    if "rainshowers" in code:
        return "Rain showers"
    if "lightrain" in code:
        return "Slight rain"
    if "rain" in code:
        return "Moderate rain"
    if "fog" in code:
        return "Fog"
    if "clearsky" in code:
        return "Clear sky"
    if "fair" in code:
        return "Mainly clear"
    if "partlycloudy" in code:
        return "Partly cloudy"
    if "cloudy" in code:
        return "Overcast"
    return "Weather conditions unavailable"


def _fetch_weather_openweathermap(
    latitude: float,
    longitude: float,
    taluka: str,
    district: str,
    state: str,
) -> Optional[dict]:
    """Fetch live current weather from OpenWeatherMap using configured WEATHER_API_KEY."""
    api_key = (WEATHER_API_KEY or os.getenv("WEATHER_API_KEY") or "").strip()
    if not api_key:
        return None

    try:
        data = _external_weather_get(
            "https://api.openweathermap.org/data/2.5/weather",
            params={
                "lat": latitude,
                "lon": longitude,
                "appid": api_key,
                "units": "metric",
            },
            timeout=(5, 8),
        )
        main_block = data.get("main") if isinstance(data, dict) else None
        if not isinstance(main_block, dict):
            return None
        temp = main_block.get("temp")
        humidity = main_block.get("humidity")
        if temp is None or humidity is None:
            return None

        rain_block = data.get("rain") if isinstance(data.get("rain"), dict) else {}
        if rain_block.get("1h") is not None:
            rainfall = float(rain_block["1h"])
        elif rain_block.get("3h") is not None:
            rainfall = round(float(rain_block["3h"]) / 3.0, 2)
        else:
            rainfall = 0.0

        weather_list = data.get("weather") or []
        condition_id = (
            weather_list[0].get("id")
            if isinstance(weather_list, list) and weather_list and isinstance(weather_list[0], dict)
            else None
        )
        wind_block = data.get("wind") if isinstance(data.get("wind"), dict) else {}

        return {
            "location": taluka,
            "district": district,
            "state": state,
            "temperature": float(temp),
            "humidity": float(humidity),
            "rainfall": rainfall,
            "description": _owm_code_to_description(condition_id),
            "wind_speed": wind_block.get("speed"),
            "latitude": latitude,
            "longitude": longitude,
            "weather_time": None,
            "timezone": "Asia/Kolkata",
        }
    except (requests.RequestException, ValueError, TypeError) as exc:
        logger.warning("OpenWeatherMap weather fallback failed: %s", type(exc).__name__)
        return None


def _fetch_weather_met_no(
    latitude: float,
    longitude: float,
    taluka: str,
    district: str,
    state: str,
) -> Optional[dict]:
    """Fetch live current weather from MET Norway Locationforecast (no API key required)."""
    try:
        data = _external_weather_get(
            "https://api.met.no/weatherapi/locationforecast/2.0/compact",
            params={"lat": round(float(latitude), 4), "lon": round(float(longitude), 4)},
            headers={"User-Agent": "SmartCropAdvisor/1.0 (https://github.com/yogitashinde309)"},
            timeout=(5, 8),
        )
        timeseries = (
            data.get("properties", {}).get("timeseries", [])
            if isinstance(data, dict)
            else []
        )
        if not timeseries or not isinstance(timeseries[0], dict):
            return None

        entry = timeseries[0]
        entry_data = entry.get("data", {})
        instant = entry_data.get("instant", {}).get("details", {})
        temp = instant.get("air_temperature")
        humidity = instant.get("relative_humidity")
        if temp is None or humidity is None:
            return None

        next_1h = entry_data.get("next_1_hours") or {}
        next_6h = entry_data.get("next_6_hours") or {}
        precip_1h = next_1h.get("details", {}).get("precipitation_amount")
        precip_6h = next_6h.get("details", {}).get("precipitation_amount")
        if precip_1h is not None:
            rainfall = float(precip_1h)
        elif precip_6h is not None:
            rainfall = round(float(precip_6h) / 6.0, 2)
        else:
            rainfall = 0.0

        symbol_code = (
            next_1h.get("summary", {}).get("symbol_code")
            or next_6h.get("summary", {}).get("symbol_code")
        )

        return {
            "location": taluka,
            "district": district,
            "state": state,
            "temperature": float(temp),
            "humidity": float(humidity),
            "rainfall": rainfall,
            "description": _met_symbol_to_description(symbol_code),
            "wind_speed": instant.get("wind_speed"),
            "latitude": latitude,
            "longitude": longitude,
            "weather_time": entry.get("time"),
            "timezone": "UTC",
        }
    except (requests.RequestException, ValueError, TypeError) as exc:
        logger.warning("MET Norway weather fallback failed: %s", type(exc).__name__)
        return None


def _weather_fallback_providers(
    latitude: float,
    longitude: float,
    taluka: str,
    district: str,
    state: str,
) -> Optional[dict]:
    """Try non-Open-Meteo live weather providers in order."""
    result = _fetch_weather_openweathermap(
        latitude, longitude, taluka, district, state
    )
    if result is not None:
        return result
    return _fetch_weather_met_no(latitude, longitude, taluka, district, state)


def geocode_taluka(taluka, district, state="Maharashtra"):
    if not taluka or not district:
        raise HTTPException(
            status_code=422,
            detail="Taluka and district are required."
        )

    cache_key = _location_cache_key(taluka, district, state)
    cached_place = _get_cached_entry(_GEOCODE_CACHE, cache_key)
    if cached_place is not None:
        logger.info("Geocode cache hit (TTL=%ss)", int(GEOCODE_CACHE_TTL_SECONDS))
        return cached_place

    # First try Open-Meteo unless temporarily cooled down after a 429.
    search_names = [
        f"{taluka}, {district}, {state}, India",
        f"{taluka}, Maharashtra, India",
        f"{district}, Maharashtra, India",
    ]

    had_success_response = False
    last_network_exc: Optional[Exception] = None

    if not _is_open_meteo_cooled_down():
        for search_name in search_names:
            try:
                payload = _open_meteo_get(
                    "https://geocoding-api.open-meteo.com/v1/search",
                    params={
                        "name": search_name,
                        "count": 10,
                        "language": "en",
                        "format": "json",
                    },
                    timeout=(6, 10),
                )
                had_success_response = True
                results = payload.get("results", [])

                for place in results:
                    if place.get("country_code", "").upper() != "IN":
                        continue

                    if (
                        place.get("latitude") is not None
                        and place.get("longitude") is not None
                    ):
                        _set_cached_entry(
                            _GEOCODE_CACHE,
                            cache_key,
                            place,
                            GEOCODE_CACHE_TTL_SECONDS,
                        )
                        logger.info(
                            "Geocode live lookup succeeded (lat=%s, lon=%s)",
                            place.get("latitude"),
                            place.get("longitude"),
                        )
                        return dict(place)

            except (requests.RequestException, ValueError) as exc:
                last_network_exc = exc
                logger.warning(
                    "Geocoding attempt failed: %s",
                    type(exc).__name__,
                )
                if _is_http_429(exc):
                    _mark_open_meteo_rate_limited()
                    break

    # Fall back to OpenWeatherMap / Nominatim when Open-Meteo is rate-limited or unavailable.
    if not had_success_response:
        fallback_place = _geocode_fallback_providers(taluka, district, state)
        if fallback_place is not None:
            _set_cached_entry(
                _GEOCODE_CACHE,
                cache_key,
                fallback_place,
                GEOCODE_CACHE_TTL_SECONDS,
            )
            logger.info(
                "Geocode fallback succeeded (lat=%s, lon=%s)",
                fallback_place.get("latitude"),
                fallback_place.get("longitude"),
            )
            return dict(fallback_place)

    if not had_success_response and last_network_exc is not None:
        _raise_weather_http_error(last_network_exc, "Location")

    raise HTTPException(
        status_code=404,
        detail=(
            "Could not find this location. "
            "Please check the selected taluka and district."
        ),
    )

def get_live_weather(taluka, district, state="Maharashtra"):
    if not taluka or not district:
        raise HTTPException(
            status_code=422,
            detail="Taluka and district are required."
        )

    cache_key = _location_cache_key(taluka, district, state)
    cached_weather = _get_cached_entry(_WEATHER_CACHE, cache_key)
    if cached_weather is not None:
        logger.info("Weather cache hit (TTL=%ss)", int(WEATHER_CACHE_TTL_SECONDS))
        cached_weather["location"] = taluka
        cached_weather["district"] = district
        cached_weather["state"] = state
        return cached_weather

    place = geocode_taluka(taluka, district, state)
    latitude = place["latitude"]
    longitude = place["longitude"]

    open_meteo_exc: Optional[Exception] = None
    data = None
    if not _is_open_meteo_cooled_down():
        try:
            data = _open_meteo_get(
                "https://api.open-meteo.com/v1/forecast",
                params={
                    "latitude": latitude,
                    "longitude": longitude,
                    "current": (
                        "temperature_2m,"
                        "relative_humidity_2m,"
                        "precipitation,"
                        "weather_code,"
                        "wind_speed_10m"
                    ),
                    "timezone": "auto"
                },
                timeout=(6, 10),
            )
        except (requests.RequestException, ValueError) as exc:
            open_meteo_exc = exc
            if _is_http_429(exc):
                _mark_open_meteo_rate_limited()
                logger.warning("Open-Meteo forecast rate-limited (429); using fallback provider")
            else:
                logger.warning("Open-Meteo forecast failed (%s); trying fallback provider", type(exc).__name__)

    if isinstance(data, dict):
        current = data.get("current", {})
        required = [
            "temperature_2m",
            "relative_humidity_2m",
            "precipitation"
        ]
        if any(current.get(key) is None for key in required):
            fallback_weather = _weather_fallback_providers(
                latitude, longitude, taluka, district, state
            )
            if fallback_weather is not None:
                _set_cached_entry(
                    _WEATHER_CACHE,
                    cache_key,
                    fallback_weather,
                    WEATHER_CACHE_TTL_SECONDS,
                )
                return fallback_weather
            raise HTTPException(
                status_code=502,
                detail="Incomplete weather data received."
            )
    else:
        fallback_weather = _weather_fallback_providers(
            latitude, longitude, taluka, district, state
        )
        if fallback_weather is not None:
            _set_cached_entry(
                _WEATHER_CACHE,
                cache_key,
                fallback_weather,
                WEATHER_CACHE_TTL_SECONDS,
            )
            return fallback_weather
        if open_meteo_exc is not None:
            _raise_weather_http_error(open_meteo_exc, "Weather")
        raise HTTPException(
            status_code=503,
            detail="Weather service is temporarily busy (rate limited). Please try again shortly.",
        )
    descriptions = {
        0: "Clear sky",
        1: "Mainly clear",
        2: "Partly cloudy",
        3: "Overcast",
        45: "Fog",
        48: "Depositing rime fog",
        51: "Light drizzle",
        53: "Moderate drizzle",
        55: "Dense drizzle",
        61: "Slight rain",
        63: "Moderate rain",
        65: "Heavy rain",
        80: "Rain showers",
        81: "Moderate rain showers",
        82: "Heavy rain showers",
        95: "Thunderstorm",
        96: "Thunderstorm with hail",
        99: "Thunderstorm with heavy hail"
    }
    weather_result = {
        "location": taluka,
        "district": district,
        "state": state,
        "temperature": current["temperature_2m"],
        "humidity": current["relative_humidity_2m"],
        "rainfall": current["precipitation"],
        "description": descriptions.get(
            current.get("weather_code"),
            "Weather conditions unavailable"
        ),
        "wind_speed": current.get("wind_speed_10m"),
        "latitude": latitude,
        "longitude": longitude,
        "weather_time": current.get("time"),
        "timezone": data.get("timezone")
    }
    _set_cached_entry(
        _WEATHER_CACHE,
        cache_key,
        weather_result,
        WEATHER_CACHE_TTL_SECONDS,
    )
    return weather_result
# def get_live_weather(village, taluka, district, state):
#     place = geocode_village(
#         village, taluka, district, state
#     )
#     latitude = place["latitude"]
#     longitude = place["longitude"]
#     try:
#         response = requests.get(
#             "https://api.open-meteo.com/v1/forecast",
#             params={
#                 "latitude": latitude,
#                 "longitude": longitude,
#                 "current": (
#                     "temperature_2m,"
#                     "relative_humidity_2m,"
#                     "precipitation,"
#                     "weather_code,"
#                     "wind_speed_10m"
#                 ),
#                 "timezone": "auto"
#             },
#             timeout=(5, 20)
#         )
#         response.raise_for_status()
#         data = response.json()
#         current = data.get("current", {})
#     except requests.RequestException as exc:
#         logger.exception("Weather request failed")
#         raise HTTPException(
#             status_code=502,
#             detail="Weather service is unavailable. Try again."
#         ) from exc
#     required = [
#         "temperature_2m",
#         "relative_humidity_2m",
#         "precipitation"
#     ]
#     if any(current.get(key) is None for key in required):
#         raise HTTPException(
#             status_code=502,
#             detail="Weather service returned incomplete data."
#         )
#     descriptions = {
#         0: "Clear sky",
#         1: "Mainly clear",
#         2: "Partly cloudy",
#         3: "Overcast",
#         45: "Fog",
#         48: "Depositing rime fog",
#         51: "Light drizzle",
#         53: "Moderate drizzle",
#         55: "Dense drizzle",
#         61: "Slight rain",
#         63: "Moderate rain",
#         65: "Heavy rain",
#         71: "Slight snowfall",
#         73: "Moderate snowfall",
#         75: "Heavy snowfall",
#         80: "Rain showers",
#         81: "Moderate rain showers",
#         82: "Heavy rain showers",
#         95: "Thunderstorm",
#         96: "Thunderstorm with hail",
#         99: "Thunderstorm with heavy hail"
#     }
#     return {
#         "location": place.get("name", village),
#         "requested_location": (
#             f"{village}, {taluka}, {district}, {state}, India"
#         ),
#         "administrative_area": {
#             "taluka": taluka,
#             "district": district,
#             "state": state
#         },
#         "temperature": current["temperature_2m"],
#         "humidity": current["relative_humidity_2m"],
#         "rainfall": current["precipitation"],
#         "description": descriptions.get(
#             current.get("weather_code"),
#             "Weather conditions unavailable"
#         ),
#         "wind_speed": current.get("wind_speed_10m"),
#         "latitude": latitude,
#         "longitude": longitude,
#         "weather_time": current.get("time"),
#         "timezone": data.get("timezone")
#     }
# @app.get("/weather")
# def get_weather(
#     village: str,
#     taluka: str,
#     district: str,
#     state: str = "Maharashtra"
# ):
#     return {
#         "success": True,
#         "weather": get_live_weather(
#             village=village,
#             taluka=taluka,
#             district=district,
#             state=state
#         )
#     }

@app.get("/weather")
def get_weather(
    taluka: str,
    district: str,
    state: str = "Maharashtra"
):
    weather = get_live_weather(
        taluka=taluka,
        district=district,
        state=state
    )

    return {
        "success": True,
        "weather": weather
    }
# ==================================================
# SOIL REPORT OCR
# ==================================================
def preprocess_soil_image(image: Image.Image) -> Image.Image:
    image = ImageOps.exif_transpose(image).convert("L")
    image = ImageOps.autocontrast(image)
    if image.width < 1600:
        scale = 1600 / max(image.width, 1)
        image = image.resize(
            (
                int(image.width * scale),
                int(image.height * scale)
            ),
            Image.Resampling.LANCZOS
        )
    return image
def correct_ph(raw_text: str):
    text = raw_text.strip().replace(",", ".")
    match = re.search(r"(?<!\d)(\d{1,2}\.\d+|\d{1,2})(?!\d)", text)
    if not match:
        return None
    candidate_text = match.group(1)
    if "." not in candidate_text and len(candidate_text) == 2:
        candidate_text = candidate_text[0] + "." + candidate_text[1]
    try:
        candidate = float(candidate_text)
    except ValueError:
        return None
    if 0 <= candidate <= 14:
        return candidate
    return None


def extract_soil_report_values(
    image: Optional[Image.Image],
    pre_extracted_text: Optional[str] = None,
):
    import re
    import pytesseract
    from PIL import ImageOps

    if image is not None:
        image = ImageOps.exif_transpose(image).convert("L")
        image = ImageOps.autocontrast(image)

        # Keep aspect ratio while bounding resolution: downscale oversized mobile
        # photos, avoid upscaling >=1600px portrait photos, and integer-upscale tiny scans.
        max_dim = max(image.width, image.height)
        if max_dim > 2200:
            image.thumbnail((2200, 2200), Image.Resampling.LANCZOS)
        elif image.width < 1200 and max_dim < 1600:
            scale = max(2, min(3, 2200 // max(image.width, 1)))
            image = image.resize(
                (image.width * scale, image.height * scale),
                Image.Resampling.LANCZOS,
            )

    def clean(text):
        return re.sub(r"\s+", " ", text).strip().lower()


    # def get_number(text):
    #     text = text.replace(",", "")

    # # Match a number followed by a recognized measurement unit.
    #     match = re.search(
    #         r"(?<![a-z])(\d+(?:\.\d+)?)\s*"
    #         r"(kg\s*/\s*ha|ppm|mg\s*/\s*kg(?:\s+soil)?|%)",
    #         text,
    #         re.IGNORECASE,
    #     )

    # if match:
    #     try:
    #         return float(match.group(1))
    #     except ValueError:
    #         return None

    # # Otherwise, accept only a single unambiguous number.
    # nums = re.findall(r"(?<![a-z])\d+(?:\.\d+)?", text)
    # if len(nums) == 1:
    #     try:
    #         return float(nums[0])
    #     except ValueError:
    #         pass

    # return None
    
    def get_number(text):
        text = text.replace(",", "")

        # Match a number followed by a recognized measurement unit.
        match = re.search(
            r"(?<![a-z])(\d+(?:\.\d+)?)\s*"
            r"(kg\s*/\s*ha|ppm|mg\s*/\s*kg(?:\s+soil)?|%)",
            text,
            re.IGNORECASE,
        )

        if match:
            try:
                return float(match.group(1))
            except ValueError:
                return None

        # Otherwise, accept only a single unambiguous number.
        nums = re.findall(r"(?<![a-z])\d+(?:\.\d+)?", text)

        if len(nums) == 1:
            try:
                return float(nums[0])
            except ValueError:
                pass

        return None


    # Parse only the soil-analysis part when section headings are present.
    def soil_section(text):
        lines = [clean(line) for line in text.splitlines()]
        lines = [line for line in lines if line]

        start = 0
        for i, line in enumerate(lines):
            if (
                "soil nutrient analysis" in line
                or "soil test ratings" in line
            ):
                start = i
                break

        end = len(lines)
        for i in range(start + 1, len(lines)):
            if (
                "soil fertility guidelines" in lines[i]
                or "recommendations" == lines[i]
                or "key findings" == lines[i]
            ):
                end = i
                break

        return lines[start:end]

    # Match a nutrient's label to its own row, never a distant row.
    patterns = {
        "nitrogen": [
            r"\bnitrogen\b",
        ],
        "phosphorus": [
            r"\bphosphorus\b",
            r"\bphosphate\b",
        ],
        "potassium": [
            r"\bpotassium\b",
        ],
        # "ph": [
        #     r"\bsoil\s*ph\b",
        #     r"\bph\s*value\b",
        # ],
        
        # "ph": [
        #     r"\bsoil\s*ph\b",
        #     r"\bph\s*value\b",
        #     r"^\s*ph\b",
        # ],

        # "bufferPH": [
        #     r"\bbuffer\s*ph\b",
        # ],
        
        "ph": [
            r"\bsoil\s*ph\b",
            r"\bph\s*value\b",
            r"^\s*ph\s*$",
        ],

        "bufferPH": [
            r"\bbuffer\s*ph\b",
        ],

        "sodium": [
            r"\bsodium\s*\(\s*na\s*\)",
            r"\bsodium\b",
        ],
        "calcium": [r"\bcalcium\b"],
        "magnesium": [r"\bmagnesium\b"],
        "sulfur": [r"\bsulfur\b", r"\bsulphur\b"],
        "boron": [r"\bboron\b"],
        "copper": [r"\bcopper\b"],
        "iron": [r"\biron\b"],
        "manganese": [r"\bmanganese\b"],
        "zinc": [r"\bzinc\b"],
        # "sodium": [r"\bsodium\b"],
        "organicMatter": [
            r"\borganic\s*matter\b",
            r"\borganic\s*carbon\b",
        ],
        "solubleSalts": [
            r"\bsoluble\s*salts\b",
            r"\belectrical\s+conductivity\b",
        ],
    }

    def valid_value(key, value):
        if value is None or value < 0:
            return False
        if key in ("ph", "bufferPH"):
            return 0 <= value <= 14
        if key in ("nitrogen", "phosphorus", "potassium"):
            return value <= 100000
        return value <= 1000000

    def extract_from_lines(lines, key):
        for i, line in enumerate(lines):
            for pattern in patterns[key]:
                match = re.search(pattern, line)
                if not match:
                    continue

                # Buffer pH must never be mistaken for Soil pH.
                if key == "ph" and re.search(r"\bbuffer\s*ph\b", line):
                    continue

                # Nitrogen must be explicitly identified as a soil value.
                # Never infer it from fertilizer recommendation text.
                if key == "nitrogen" and re.search(
                    r"\bnitrate\s+nitrogen\b", line
                ):
                    continue

                # Try the label's row first.
                # value = get_number(line[match.end():])
                # if valid_value(key, value):
                #     return value
                
                # pH rows may contain both the measured value
                # and recommended range, e.g. "pH 6.8 6.0 7.5".
                # Use the first number after the pH label.
                # if key == "ph":
                #     tail = line[match.end():]
                #     nums = re.findall(r"\d+(?:\.\d+)?", tail)

                #     if nums:
                #         try:
                #             value = float(nums[0])
                #             if valid_value(key, value) and 3.0 <= value <= 10.5:
                #                 return value
                #         except ValueError:
                #             pass

                #     continue
                    
                if key == "ph":
                    tail = line[match.end():]
                    nums = re.findall(r"\d+(?:\.\d+)?", tail)

                    # If the pH value is on the next OCR line
                    if not nums and i + 1 < len(lines):
                        next_line = lines[i + 1]

                        # Do not confuse soil pH with buffer pH
                        if not re.search(r"\bbuffer\s*ph\b", next_line):
                            nums = re.findall(
                                r"\d+(?:\.\d+)?", next_line
                            )

                    if nums:
                        try:
                            value = float(nums[0])
                            if valid_value(key, value) and 3.0 <= value <= 10.5:
                                return value
                        except ValueError:
                            pass

                    continue

                if key == "sodium":
                    print("SODIUM DEBUG LINE:", i, repr(line))
                    if i + 1 < len(lines):
                        print("SODIUM NEXT LINE:", repr(lines[i + 1]))
                    unit_match = None
                    tail = line[match.end():]
                    unit_match = re.search(
                        r"(\d+(?:\.\d+)?)\s*ppm\b",
                        tail,
                        re.IGNORECASE,
                    )
                    if unit_match:
                        value = float(unit_match.group(1))
                        if valid_value(key, value):
                            return value

                # Existing number extraction for other parameters.
                value = get_number(line[match.end():])
                
                if valid_value(key, value):
                    return value


                # # Existing number extraction for other parameters.
                # value = get_number(line[match.end():])
                if valid_value(key, value):
                    return value
                                  


                # Only inspect the immediately following line if it looks
                # like a split table cell, not another nutrient/recommendation.
                if i + 1 < len(lines):
                    next_line = lines[i + 1]
                    has_other_label = any(
                        re.search(p, next_line)
                        for other_key, other_patterns in patterns.items()
                        if other_key != key
                        for p in other_patterns
                    )
                    if not has_other_label:
                        value = get_number(next_line)
                        if valid_value(key, value):
                            return value

        return None

    # Keep OCR results separate and extract incrementally so we avoid
    # redundant Tesseract passes once required soil values are already extracted.
    values = {key: None for key in patterns}
    found_any_text = False

    def _apply_text_pass(raw_text: str, pass_label: str) -> None:
        nonlocal found_any_text
        if not raw_text or not raw_text.strip():
            return
        found_any_text = True
        lines = soil_section(raw_text)

        print(f"\nSOIL REPORT OCR ({pass_label}):")
        for line in lines:
            print(line)

        for key in values:
            if values[key] is not None:
                continue
            candidate = extract_from_lines(lines, key)
            if candidate is not None:
                values[key] = candidate

    if pre_extracted_text and pre_extracted_text.strip():
        _apply_text_pass(pre_extracted_text, "PDF TEXT")

    has_core_pk_ph = (
        values["phosphorus"] is not None
        and values["potassium"] is not None
        and values["ph"] is not None
    )

    if not has_core_pk_ph and image is not None:
        for psm in (6, 11, 12):
            # After PSM 6 + 11, skip PSM 12 if core nutrients (P, K, pH) are already found.
            if (
                psm == 12
                and values["phosphorus"] is not None
                and values["potassium"] is not None
                and values["ph"] is not None
            ):
                break

            try:
                text = pytesseract.image_to_string(
                    image, config=f"--oem 3 --psm {psm}"
                )
            except pytesseract.TesseractError:
                continue

            if not text.strip():
                continue

            _apply_text_pass(text, f"PSM {psm}")

            # Stop immediately if N, P, K, and pH are all extracted cleanly.
            if all(
                values[k] is not None
                for k in ("nitrogen", "phosphorus", "potassium", "ph")
            ):
                break

            # Also stop after PSM 6 when P, K, pH are found and no unparsed
            # numeric Nitrogen appears on the report (avoids doubling OCR time).
            if (
                psm == 6
                and values["phosphorus"] is not None
                and values["potassium"] is not None
                and values["ph"] is not None
                and (
                    not re.search(r"\bnitrogen\b", text, re.I)
                    or re.search(
                        r"\bnitrogen\b[^\n\r]*not\s+available", text, re.I
                    )
                )
            ):
                break

    if not found_any_text:
        raise ValueError("No readable text found in the soil report.")

    # Only accept plausible soil pH values.
    if values["ph"] is not None and not (3.0 <= values["ph"] <= 10.5):
        values["ph"] = None

    # Organic matter should be a percentage when a percent sign is present.
    for key, value in values.items():
        print(f"OCR {key}: value={value!r}")

   
        # Mark extracted values as unverified.
    # Farmer verification is required before crop recommendation.
    # values["valuesVerified"] = False
    # return values
    values["valuesVerified"] = False

    print("OCR FUNCTION REACHED RETURN")
    print("OCR FINAL VALUES:", values)

    return values


def _process_and_store_soil_report(
    clean_user_id: str,
    filename: str,
    content_type: Optional[str],
    extension: str,
    file_bytes: bytes,
) -> dict:
    """Decode PDF/image, run OCR off the async event loop, and insert into MongoDB."""
    get_farmer(clean_user_id)

    actual_format = extension.lstrip(".").upper()
    image: Optional[Image.Image] = None
    pdf_text: Optional[str] = None

    try:
        if extension == ".pdf":
            pdf = fitz.open(stream=file_bytes, filetype="pdf")
            if pdf.page_count == 0:
                pdf.close()
                raise HTTPException(
                    status_code=400,
                    detail="The PDF contains no pages.",
                )

            # First page only; fast-path digital PDFs when core values parse cleanly.
            page = pdf.load_page(0)
            extracted_pdf_text = (page.get_text("text") or "").strip()
            if len(extracted_pdf_text) >= 40 and any(
                kw in extracted_pdf_text.lower()
                for kw in ("ph", "phosphorus", "potassium", "nitrogen")
            ):
                try:
                    candidate_values = extract_soil_report_values(
                        None,
                        pre_extracted_text=extracted_pdf_text,
                    )
                    if (
                        candidate_values.get("phosphorus") is not None
                        and candidate_values.get("potassium") is not None
                        and candidate_values.get("ph") is not None
                    ):
                        pdf_text = extracted_pdf_text
                except ValueError:
                    pass

            if pdf_text is None:
                max_pt = max(page.rect.width, page.rect.height, 1.0)
                zoom = min(2.0, 2200.0 / max_pt)
                pix = page.get_pixmap(
                    matrix=fitz.Matrix(zoom, zoom),
                    alpha=False,
                )
                image = Image.open(io.BytesIO(pix.tobytes("png"))).convert("L")
            pdf.close()
        else:
            with Image.open(io.BytesIO(file_bytes)) as img:
                actual_format = img.format or actual_format
                if actual_format not in {"JPEG", "PNG"}:
                    raise HTTPException(
                        status_code=400,
                        detail="Invalid image format.",
                    )
                img.load()
                image = ImageOps.exif_transpose(img).convert("L")

    except HTTPException:
        raise
    except Exception as exc:
        logger.exception("Soil report file could not be opened")
        raise HTTPException(
            status_code=400,
            detail="The selected file is not a readable image or PDF.",
        ) from exc

    try:
        if (
            image is not None
            and os.getenv("DEBUG_SAVE_OCR_INPUT", "false").strip().lower() == "true"
        ):
            print("OCR INPUT IMAGE SIZE:", image.size)
            print("OCR INPUT IMAGE MODE:", image.mode)
            image.save(BASE_DIR / "ocr_input_debug.png")

        soil_values = extract_soil_report_values(
            image,
            pre_extracted_text=pdf_text,
        )

        print("DEBUG soil_values:", repr(soil_values))
        print("DEBUG return type:", type(soil_values))
    except pytesseract.TesseractNotFoundError as exc:
        raise HTTPException(
            status_code=503,
            detail="Tesseract OCR was not found. Configure TESSERACT_CMD.",
        ) from exc
    except pytesseract.TesseractError as exc:
        raise HTTPException(
            status_code=422,
            detail="Could not analyze this report. Try a clearer image.",
        ) from exc

    soil_data = {
        "userId": clean_user_id,
        "fileName": filename,
        "fileType": content_type,
        "imageFormat": actual_format,
        "nitrogen": soil_values.get("nitrogen"),
        "phosphorus": soil_values.get("phosphorus"),
        "potassium": soil_values.get("potassium"),
        "soilPH": soil_values.get("ph"),
        "bufferPH": soil_values.get("bufferPH"),
        "calcium": soil_values.get("calcium"),
        "magnesium": soil_values.get("magnesium"),
        "sulfur": soil_values.get("sulfur"),
        "boron": soil_values.get("boron"),
        "copper": soil_values.get("copper"),
        "iron": soil_values.get("iron"),
        "manganese": soil_values.get("manganese"),
        "zinc": soil_values.get("zinc"),
        "sodium": soil_values.get("sodium"),
        "organicMatter": soil_values.get("organicMatter"),
        "solubleSalts": soil_values.get("solubleSalts"),
        "valuesVerified": False,
    }

    result = db.soil_reports.insert_one(soil_data)

    return {
        "success": True,
        "message": "Report analyzed. Verify values before recommendation.",
        "fileName": filename,
        "imageFormat": actual_format,
        "reportId": str(result.inserted_id),
        "userId": clean_user_id,
        "soilData": {
            "N": soil_values.get("nitrogen"),
            "P": soil_values.get("phosphorus"),
            "K": soil_values.get("potassium"),
            "pH": soil_values.get("ph"),
            "calcium": soil_values.get("calcium"),
            "magnesium": soil_values.get("magnesium"),
            "sulfur": soil_values.get("sulfur"),
            "boron": soil_values.get("boron"),
            "copper": soil_values.get("copper"),
            "iron": soil_values.get("iron"),
            "manganese": soil_values.get("manganese"),
            "zinc": soil_values.get("zinc"),
            "sodium": soil_values.get("sodium"),
            "organicMatter": soil_values.get("organicMatter"),
        },
    }


@app.post("/upload-soil-report")
async def upload_soil_report(
    file: UploadFile = File(...),
    userId: str = Form(...),
):
    try:
        clean_user_id = str(userId or "").strip()
        filename = os.path.basename(file.filename or "")
        extension = os.path.splitext(filename)[1].lower()

        if extension not in {".jpg", ".jpeg", ".png", ".pdf"}:
            raise HTTPException(
                status_code=400,
                detail="Upload a PNG, JPG, JPEG or PDF soil report.",
            )

        file_bytes = await file.read()
        if not file_bytes:
            raise HTTPException(
                status_code=400,
                detail="The selected file is empty.",
            )

        return await run_in_threadpool(
            _process_and_store_soil_report,
            clean_user_id,
            filename,
            file.content_type,
            extension,
            file_bytes,
        )

    except HTTPException:
        raise
    except PyMongoError as exc:
        logger.exception("Soil database error")
        raise HTTPException(
            status_code=503,
            detail="Database error while saving the soil report.",
        ) from exc
    except Exception as exc:
        logger.exception("Soil report processing failed")
        raise HTTPException(
            status_code=500,
            detail="Error processing soil report. Check backend logs.",
        ) from exc
    finally:
        await file.close()



# ==================================================
# CORRECT AND SAVE SOIL VALUES
# ==================================================
class CorrectSoilValuesRequest(BaseModel):
    userId: str
    reportId: str
    nitrogen: float | None = Field(default=None, ge=0)
    phosphorus: float = Field(ge=0)
    potassium: float = Field(ge=0)
    soilPH: float = Field(ge=0, le=14)




@app.post("/correct-soil-values")
def correct_soil_values(data: CorrectSoilValuesRequest):
    get_farmer(data.userId)

    if not ObjectId.is_valid(data.reportId):
        raise HTTPException(
            status_code=400,
            detail="Invalid soil report ID."
        )

    try:
        result = db.soil_reports.update_one(
            {
                "_id": ObjectId(data.reportId),
                "userId": data.userId
            },
            {
                "$set": {
                    "nitrogen": data.nitrogen,
                    "phosphorus": data.phosphorus,
                    "potassium": data.potassium,
                    "soilPH": data.soilPH,
                    "valuesVerified": True
                }
            }
        )

        if result.matched_count == 0:
            raise HTTPException(
                status_code=404,
                detail="Soil report not found for this farmer."
            )

    except PyMongoError as exc:
        logger.exception("Could not save verified soil values")
        raise HTTPException(
            status_code=503,
            detail="Could not save soil values."
        ) from exc

    return {
        "success": True,
        "message": "Soil values verified and saved successfully.",
        "reportId": data.reportId,
        "valuesVerified": True,
        "soilData": {
            "N": data.nitrogen,
            "P": data.phosphorus,
            "K": data.potassium,
            "pH": data.soilPH
        }
    }



# ==================================================
# RECOMMENDATION REQUEST MODELS
# ==================================================
# ==================================================
# FETCH FARM AND SOIL REPORT
# ==================================================
def get_latest_farm_and_soil(user_id: str):
    
    get_farmer(user_id)
    try:
        farm = db.farm_details.find_one(
            {"userId": user_id},
            sort=[("_id", -1)]
        )
        if not farm:
            raise HTTPException(
                status_code=404,
                detail="Farm details not found for this user"
            )
        soil = db.soil_reports.find_one(
            {"userId": user_id},
            sort=[("_id", -1)]
        )
        if not soil:
            raise HTTPException(
                status_code=404,
                detail="Soil report not found for this user"
            )
        return farm, soil
    except HTTPException:
        raise
    except PyMongoError as exc:
        print("FETCH INPUTS DATABASE ERROR:", repr(exc))
        raise HTTPException(
            status_code=503,
            detail="Database error while fetching recommendation inputs"
        )
# ==================================================
# RECOMMENDATION INPUTS
# ==================================================
@app.post("/recommendation-inputs")
def get_recommendation_inputs(data: RecommendationRequest):
    farm, soil = get_latest_farm_and_soil(data.userId)
    return {
        "success": True,
        "message": "Farm Details and Soil Report fetched successfully",
        "data": {
            "userId": data.userId,
            "farmDetails": {
                "location": farm.get("location"),
                "landArea": farm.get("landArea"),
                "previousCrop": farm.get("previousCrop"),
                "waterAvailability": farm.get("waterAvailability"),
                "budget": farm.get("budget"),
                "farmingSeason": farm.get("farmingSeason")
            },
            "soilReport": {
                "fileName": soil.get("fileName"),
                "imageFormat": soil.get("imageFormat"),
                "N": soil.get("nitrogen"),
                "P": soil.get("phosphorus"),
                "K": soil.get("potassium"),
                "pH": soil.get("soilPH")
            }
        }
    }
# ==================================================
# TOP THREE CROP PREDICTIONS
# ==================================================
def generate_top_crops(values: dict):
    use_nitrogen_model = values.get("N") is not None
    if use_nitrogen_model:
        model = crop_model
        features = crop_features
        expected_features = [
            "N", "P", "K", "temperature",
            "humidity", "ph", "rainfall"
        ]
    else:
        model = crop_model_without_n
        features = crop_features_without_n
        expected_features = [
            "P", "K", "temperature",
            "humidity", "ph", "rainfall"
        ]
    if model is None:
        model_name = (
            "crop_recommendation_model.pkl"
            if use_nitrogen_model
            else "crop_recommendation_model_without_N.pkl"
        )
        raise HTTPException(
            status_code=503,
            detail=f"Required crop model file is missing: {model_name}"
        )
    if features and list(features) != expected_features:
        raise HTTPException(
            status_code=500,
            detail=(
                "Model feature order does not match expected inputs. "
                "Check the saved model's feature names and order."
            )
        )
    feature_values = {
        "N": values.get("N"),
        "P": values["P"],
        "K": values["K"],
        "temperature": values["temperature"],
        "humidity": values["humidity"],
        "ph": values["ph"],
        "rainfall": values["rainfall"]
    }
    input_data = pd.DataFrame(
        [[float(feature_values[name]) for name in expected_features]],
        columns=expected_features
    )
    try:
        if hasattr(model, "predict_proba"):
            probabilities = model.predict_proba(input_data)[0]
            ranked_indices = probabilities.argsort()[::-1][:3]
            return [
                {
                    "crop": str(model.classes_[i]),
                    "probability": round(
                        float(probabilities[i]) * 100,
                        2
                    )
                }
                for i in ranked_indices
            ]
        prediction = model.predict(input_data)[0]
        return [{
            "crop": str(prediction),
            "probability": None
        }]
    except Exception as exc:
        print("CROP MODEL ERROR:", repr(exc))
        raise HTTPException(
            status_code=500,
            detail="Could not generate crop recommendations"
        )
# ==================================================
# MANUAL CROP RECOMMENDATION
# ==================================================
@app.post("/recommend-crop")
def recommend_crop(data: CropInput):
    values = {
        "N": data.N,
        "P": data.P,
        "K": data.K,
        "temperature": data.temperature,
        "humidity": data.humidity,
        "ph": data.ph,
        "rainfall": data.rainfall
    }
    recommendations = generate_top_crops(values)
    return {
        "success": True,
        "message": "Crop recommendations generated successfully",
        "recommendations": recommendations
    }

    




@app.post("/recommend-for-farmer")
def recommend_for_farmer(data: RecommendationRequest):
    logger.info("Recommendation step 1/5: fetching farm details and verified soil report")
    # 1. Get the farmer's latest farm details and soil report
    farm, soil = get_latest_farm_and_soil(data.userId)

    if not farm:
        raise HTTPException(
            status_code=404,
            detail="Farm details not found. Please save farm details first."
        )

    if not soil:
        raise HTTPException(
            status_code=404,
            detail="Soil report not found. Please upload a soil report first."
        )

    # 2. Ensure the farmer has verified the extracted soil values
    if soil.get("valuesVerified") is not True:
        raise HTTPException(
            status_code=422,
            detail="Please verify and save soil values before recommendation."
        )

    # 3. Read soil values
    nitrogen = soil.get("nitrogen")
    phosphorus = soil.get("phosphorus")
    potassium = soil.get("potassium")
    ph_value = soil.get("soilPH")

    # 4. Validate required soil values
    missing = []

    if phosphorus is None:
        missing.append("Phosphorus (P)")

    if potassium is None:
        missing.append("Potassium (K)")

    if ph_value is None:
        missing.append("Soil pH")

    if missing:
        raise HTTPException(
            status_code=422,
            detail=(
                "Missing required soil values: "
                + ", ".join(missing)
                + ". Please verify your soil report values."
            )
        )

    # Validate numeric ranges
    try:
        phosphorus = float(phosphorus)
        potassium = float(potassium)
        ph_value = float(ph_value)

        if phosphorus < 0 or potassium < 0:
            raise ValueError("P and K cannot be negative")

        if not 0 <= ph_value <= 14:
            raise ValueError("Soil pH must be between 0 and 14")

        if nitrogen is not None:
            nitrogen = float(nitrogen)
            if nitrogen < 0:
                raise ValueError("Nitrogen cannot be negative")

    except (TypeError, ValueError) as exc:
        raise HTTPException(
            status_code=422,
            detail=f"Invalid soil values: {exc}"
        ) from exc

    # 5. Get the saved farm location
    location = farm.get("location")

    if not location or not str(location).strip():
        raise HTTPException(
            status_code=422,
            detail="Farm location is missing. Please update farm details."
        )

    try:
        # 6. Get live weather using the saved taluka and district
        logger.info("Recommendation step 2/5: soil values validated; fetching live weather")
        weather = get_live_weather(
            taluka=farm.get("taluka"),
            district=farm.get("district"),
            state="Maharashtra"
        )

        required_weather = [
            "temperature",
            "humidity",
            "rainfall"
        ]

        missing_weather = [
            key for key in required_weather
            if weather.get(key) is None
        ]

        if missing_weather:
            raise HTTPException(
                status_code=502,
                detail=(
                    "Weather data is incomplete: "
                    + ", ".join(missing_weather)
                )
            )

        # 7. Convert weather values to numeric values
        temperature = float(weather["temperature"])
        humidity = float(weather["humidity"])
        rainfall = float(weather["rainfall"])

        if not 0 <= humidity <= 100:
            raise HTTPException(
                status_code=502,
                detail="Received invalid humidity data."
            )

        if rainfall < 0:
            raise HTTPException(
                status_code=502,
                detail="Received invalid rainfall data."
            )

        # 8. Prepare model inputs
        model_values = {
            "P": phosphorus,
            "K": potassium,
            "temperature": temperature,
            "humidity": humidity,
            "ph": ph_value,
            "rainfall": rainfall
        }

        if nitrogen is not None:
            model_values["N"] = nitrogen

        # 9. Non-sensitive stage logging (no userId, location PII, or secrets)
        logger.info(
            "Recommendation step 3/5: weather received (temp=%s, humidity=%s, rainfall=%s)",
            temperature,
            humidity,
            rainfall,
        )
        logger.info(
            "Recommendation step 4/5: running Random Forest prediction (has_N=%s)",
            nitrogen is not None,
        )

        # 10. Generate crop recommendations
        recommendations = generate_top_crops(model_values)

        if not recommendations:
            raise HTTPException(
                status_code=500,
                detail="The model could not generate crop recommendations."
            )

        logger.info(
            "Recommendation step 5/5: generated %d crop recommendations; saving history",
            len(recommendations),
        )

        # 11. Identify which model input version was used
        model_used = (
            "with_N"
            if model_values.get("N") is not None
            else "without_N"
        )

        # 12. Save recommendation history
        history = {
            "userId": data.userId,
            "farmLocation": location,
            "soilValues": {
                "N": model_values.get("N"),
                "P": model_values["P"],
                "K": model_values["K"],
                "pH": model_values["ph"]
            },
            "weather": weather,
            "modelInput": model_values,
            "recommendations": recommendations,
            "modelUsed": model_used
        }

        try:
            result = db.recommendation_history.insert_one(history)
            logger.info("Recommendation completed: history saved successfully")

        except PyMongoError as exc:
            logger.exception(
                "Recommendation history database error"
            )
            raise HTTPException(
                status_code=503,
                detail="Could not save recommendation history."
            ) from exc

        # 13. Return response to Flutter
        return {
            "success": True,
            "message": "Crop recommendations generated successfully",
            "recommendationId": str(result.inserted_id),
            "modelUsed": model_used,

            "farmDetails": {
                "location": location,
                "previousCrop": farm.get("previousCrop"),
                "landArea": farm.get("landArea"),
                "waterAvailability": farm.get("waterAvailability"),
                "budget": farm.get("budget"),
                "farmingSeason": farm.get("farmingSeason")
            },

            "soilReport": {
                "N": model_values.get("N"),
                "P": model_values["P"],
                "K": model_values["K"],
                "pH": model_values["ph"]
            },

            "weather": weather,
            "modelInput": model_values,
            "recommendations": recommendations
        }

    except HTTPException:
        raise

    except (TypeError, ValueError, KeyError) as exc:
        logger.exception("Invalid soil or weather data")
        raise HTTPException(
            status_code=502,
            detail="Soil or weather data contains invalid values."
        ) from exc

    except Exception as exc:
        logger.exception("Crop recommendation failed")
        raise HTTPException(
            status_code=500,
            detail="Could not generate crop recommendations. Please try again."
        ) from exc

# ==================================================
# RECOMMENDATION HISTORY
# ==================================================
@app.post("/recommendation-history")
def get_recommendation_history(data: RecommendationRequest):
    get_farmer(data.userId)
    try:
        records = list(
            db.recommendation_history.find(
                {"userId": data.userId}
            ).sort("_id", -1).limit(50)
        )
        history = []
        for record in records:
            history.append({
                "id": str(record["_id"]),
                "farmLocation": record.get("farmLocation"),
                "soilValues": record.get("soilValues", {}),
                "weather": record.get("weather", {}),
                "recommendations": record.get("recommendations", []),
                "modelUsed": record.get("modelUsed")
            })
        return {
            "success": True,
            "history": history
        }
    except PyMongoError as exc:
        print("HISTORY FETCH ERROR:", repr(exc))
        raise HTTPException(
            status_code=503,
            detail="Could not fetch recommendation history"
        )
@app.get("/market-price")
def get_market_price(
    commodity: str = "Soybean",
    state: str = "Maharashtra",
    district: str = ""
):
    api_key = os.getenv("DATA_GOV_API_KEY")
    if not api_key:
        raise HTTPException(
            status_code=500,
            detail="DATA_GOV_API_KEY is missing in .env"
        )
    # API dataset uses "Soyabean" spelling
    if commodity.strip().lower() == "soybean":
        api_commodity = "Soyabean"
    else:
        api_commodity = commodity
    params = {
        "api-key": api_key,
        "format": "json",
        "limit": 10,
        "filters[state.keyword]": state,
        "filters[commodity]": api_commodity,
    }
    if district:
        params["filters[district]"] = district
    url = (
        "https://api.data.gov.in/resource/"
        "9ef84268-d588-465a-a308-a864a43d0070"
    )
    try:
        request_url = url + "?" + urlencode(params)
        req = Request(
            request_url,
            headers={"User-Agent": "Mozilla/5.0"}
        )
        with urlopen(req, timeout=25) as response:
            data = json.loads(response.read().decode("utf-8"))
        records = data.get("records", [])
        return {
            "success": True,
            "commodity": commodity,
            "state": state,
            "records": records,
            "count": len(records)
        }
    except Exception as e:
        logger.exception("Market price API request failed")
        return {
            "success": False,
            "commodity": commodity,
            "state": state,
            "records": [],
            "message": "Market price data is temporarily unavailable."
        }
# @app.get("/market-price")
# def get_market_price(
#     commodity: str = "Soybean",
#     state: str = "Maharashtra",
#     district: str = ""
# ):
#     api_key = os.getenv("DATA_GOV_API_KEY")
#     if not api_key:
#         raise HTTPException(
#             status_code=500,
#             detail="DATA_GOV_API_KEY is missing in .env"
#         )
#     params = {
#         "api-key": api_key,
#         "format": "json",
#         "limit": 10,
#         "filters[state.keyword]": state,
#         "filters[commodity]": commodity,
#     }
#     if district:
#         params["filters[district]"] = district
#     try:
#         response = requests.get(
#             "https://api.data.gov.in/resource/9ef84268-d588-465a-a308-a864a43d0070",
#             params=params,
#             timeout=(5, 15)
#         )
#         response.raise_for_status()
#         data = response.json()
#         return {
#             "success": True,
#             "commodity": commodity,
#             "state": state,
#             "records": data.get("records", [])
#         }
#     except requests.exceptions.Timeout:
#         return {
#             "success": False,
#             "commodity": commodity,
#             "state": state,
#             "records": [],
#             "message": "Market price service is temporarily slow. Please try again."
#         }
#     except requests.RequestException:
#         logger.exception("Market price API request failed")
#         return {
#             "success": False,
#             "commodity": commodity,
#             "state": state,
#             "records": [],
#             "message": "Market price data is temporarily unavailable."
#         }
#     except ValueError:
#         logger.exception("Invalid JSON received from market price API")
#         return {
#             "success": False,
#             "commodity": commodity,
#             "state": state,
#             "records": [],
#             "message": "Invalid response received from market price service."
#         }



def translate_to_marathi(text):
    if not text:
        return ""

    # Common plant disease names
    disease_names = {
        "Healthy": "निरोगी पान",
        "Plasmopara": "प्लाझ्मोपारा रोग",
        "Inconclusive": "निश्चित ओळख झाली नाही",
        "Possible plant health issue": "वनस्पतीच्या आरोग्याची संभाव्य समस्या"
    }

    # Common guidance messages
    guidance_messages = {
        "The service did not detect a likely health problem. Continue monitoring the plant regularly.":
            "पानामध्ये रोगाची ठोस लक्षणे आढळली नाहीत. पिकाचे नियमित निरीक्षण करत राहा.",

        "A possible plant health issue was detected. Confirm with a local agricultural expert before treatment.":
            "पिकामध्ये रोगाची शक्यता आढळली आहे. कोणतेही उपचार करण्यापूर्वी स्थानिक कृषी तज्ज्ञांचा सल्ला घ्या.",

        "The service could not identify a clear health condition. Try a clear photo of the affected leaf and consult an expert if symptoms continue.":
            "पानावरील समस्या निश्चितपणे ओळखता आली नाही. पानाचा स्पष्ट फोटो पुन्हा अपलोड करा. लक्षणे कायम राहिल्यास कृषी तज्ज्ञांचा सल्ला घ्या."
    }

    # Exact match
    if text in disease_names:
        return disease_names[text]

    if text in guidance_messages:
        return guidance_messages[text]

    # Fallback for unknown text
    return "मराठी माहिती उपलब्ध नाही. कृपया कृषी तज्ज्ञांचा सल्ला घ्या."

# def translate_to_marathi(text):
#     if not text:
#         return ""

#     try:
#         translated = GoogleTranslator(
#             source="en",
#             target="mr"
#         ).translate(text)

#         return translated or text

#     except Exception as exc:
#         print("Marathi translation failed:", str(exc))
#         return text

# def translate_to_marathi(text):
    # if not text:
    #     return ""

    # try:
    #     return GoogleTranslator(
    #         source="en",
    #         target="mr"
    #     ).translate(text)
    # except Exception as exc:
    #     print("Marathi translation failed:", str(exc))
    #     return text
# ==================================================
# DISEASE DETECTION
# ==================================================

# @app.post("/detect-disease")
# async def detect_disease(file: UploadFile = File(...)):
    # if not PLANT_ID_API_KEY:
    #     raise HTTPException(
    #         status_code=503,
    #         detail="Plant disease API key is not configured."
    #     )

    # filename = os.path.basename(file.filename or "")
    # extension = os.path.splitext(filename)[1].lower()

    # if extension not in {".jpg", ".jpeg", ".png"}:
    #     raise HTTPException(
    #         status_code=400,
    #         detail="Upload a JPG, JPEG or PNG leaf image."
    #     )

    # try:
    #     file_bytes = await file.read()

    #     if not file_bytes:
    #         raise HTTPException(
    #             status_code=400,
    #             detail="The uploaded image is empty."
    #         )

    #     # Validate the uploaded image.
    #     try:
    #         with Image.open(io.BytesIO(file_bytes)) as source:
    #             if source.format not in {"JPEG", "PNG"}:
    #                 raise HTTPException(
    #                     status_code=400,
    #                     detail="Invalid image format."
    #                 )
    #             source.verify()
    #     except HTTPException:
    #         raise
    #     except (UnidentifiedImageError, OSError, ValueError) as exc:
    #         raise HTTPException(
    #             status_code=400,
    #             detail="Could not read the image. Upload a clear leaf photo."
    #         ) from exc

    #     image_base64 = base64.b64encode(file_bytes).decode("ascii")

    #     url = "https://api.plant.id/v3/health_assessment"
    #     headers = {
    #         "Api-Key": PLANT_ID_API_KEY,
    #         "Content-Type": "application/json"
    #     }
    #     payload = {
    #         "images": [image_base64],
    #         "health": "only"
    #     }

    #     try:
    #         response = requests.post(
    #             url,
    #             headers=headers,
    #             json=payload,
    #             timeout=90
    #         )
    #     except requests.RequestException as exc:
    #         raise HTTPException(
    #             status_code=502,
    #             detail="Could not connect to the plant health service."
    #         ) from exc

    #     if not response.ok:
    #         print("Plant.id error:", response.status_code, response.text[:500])
    #         raise HTTPException(
    #             status_code=502,
    #             detail="Plant health service returned an error. Check API usage and credits."
    #         )

    #     data = response.json()
    #     result = data.get("result", {})
    #     health = result.get("is_healthy", {})
    #     disease = result.get("disease", {})
    #     suggestions = disease.get("suggestions", [])

    #     # Some responses may represent health as a boolean.
    #     if isinstance(health, dict):
    #         is_healthy = health.get("binary")
    #         health_confidence = health.get("probability")
    #     else:
    #         is_healthy = health
    #         health_confidence = None

    #     if is_healthy is True:
    #         predicted_class = "Healthy"
    #         result_type = "healthy"
    #         confidence = (
    #             float(health_confidence) * 100
    #             if health_confidence is not None else 0
    #         )
    #         guidance = (
    #             "The service did not detect a likely health problem. "
    #             "Continue monitoring the plant regularly."
    #         )

    #     elif suggestions:
    #         best = max(
    #             suggestions,
    #             key=lambda item: item.get("probability", 0)
    #         )
    #         predicted_class = best.get("name", "Possible plant health issue")
    #         confidence = round(
    #             float(best.get("probability", 0)) * 100, 2
    #         )
    #         result_type = "disease"

    #         details = best.get("details", {})
    #         treatment = details.get("treatment")
    #         description = details.get("description")

    #         guidance_parts = []
    #         if description:
    #             guidance_parts.append(description)
    #         if treatment:
    #             guidance_parts.append("Treatment: " + str(treatment))

    #         guidance = " ".join(guidance_parts) or (
    #             "Possible health issue detected. Confirm with a local "
    #             "agricultural expert before applying treatment."
    #         )

    #     else:
    #         predicted_class = "Inconclusive"
    #         result_type = "unknown"
    #         confidence = 0
    #         guidance = (
    #             "The service could not identify a clear health condition. "
    #             "Try a clear photo of the affected leaf and consult an expert "
    #             "if symptoms continue."
    #         )

    #         return {
    #         "success": True,
    #         "predictedClass": predicted_class,
    #         "resultType": result_type,
    #         "confidence": round(confidence, 2),
    #         "guidance": guidance,
    #         "predictedClassMarathi": translate_to_marathi(predicted_class),
    #         "guidanceMarathi": translate_to_marathi(guidance)
    #        }

    #      finally:
    #         await file.close()

    #     # finally:
    #     #     await file.close()

    # # return {
    # # "success": True,
    # # "predictedClass": predicted_class,
    # # "resultType": result_type,
    # # "confidence": round(confidence, 2),
    # # "guidance": guidance
    # # }


_PLANT_PART_LABELS = {
    "leaf": ("Leaf", "पान"),
    "fruit": ("Fruit", "फळ"),
    "flower": ("Flower", "फूल"),
    "stem_or_branch": ("Stem / Branch", "खोड / फांदी"),
    "root": ("Root", "मूळ"),
    "whole_plant": ("Whole Plant", "संपूर्ण रोप"),
    "seed_or_grain": ("Seed / Pod / Grain", "बिया / शेंगा / दाणे"),
    "damaged_plant_part": ("Damaged Plant Part", "क्षतिग्रस्त वनस्पती भाग"),
}


def _format_plant_part_label(raw_part: str) -> tuple[str, str]:
    key = (raw_part or "").strip().lower()
    if key in _PLANT_PART_LABELS:
        return _PLANT_PART_LABELS[key]
    if key:
        return key.replace("_", " ").title(), "वनस्पतीचा भाग"
    return "Plant Part", "वनस्पतीचा भाग"


def _format_treatment_field(value: Any) -> str:
    """Format Plant.id treatment subfields (list or string) into readable text."""
    if value is None:
        return ""
    if isinstance(value, list):
        items = [str(item).strip() for item in value if str(item).strip()]
        return " ".join(items)
    return str(value).strip()


def _get_gemini_candidate_models(now: Optional[float] = None) -> List[str]:
    """Return deduplicated Gemini models, skipping models in active 503 cooldown."""
    current_time = time.monotonic() if now is None else now
    ordered = list(
        dict.fromkeys(
            str(m).strip()
            for m in [GEMINI_MODEL, *GEMINI_FALLBACK_MODELS]
            if str(m or "").strip()
        )
    )
    ready = [
        m for m in ordered if _gemini_model_cooldowns.get(m, 0.0) <= current_time
    ]
    if ready:
        return ready
    if ordered:
        oldest = min(ordered, key=lambda m: _gemini_model_cooldowns.get(m, 0.0))
        return [oldest]
    return []


def _is_gemini_fallback_error(exc: Exception) -> tuple[bool, bool]:
    """Return (should_try_next_model, should_cooldown_model)."""
    status_code = getattr(exc, "code", None) or getattr(exc, "status_code", None)
    exc_name = type(exc).__name__.lower()
    if status_code in (429, 503):
        return True, True
    if status_code in (404, 408, 500, 502, 504):
        return True, False
    if "timeout" in exc_name or isinstance(exc, TimeoutError):
        return True, False
    return False, False


def _generate_gemini_with_fallback(
    contents: Any,
    *,
    temperature: float = 0.0,
    response_mime_type: Optional[str] = None,
    system_instruction: Optional[str] = None,
    timeout_ms: int = GEMINI_TIMEOUT_MS,
) -> tuple[Optional[Any], str, Optional[Exception]]:
    """Run Gemini generation across fallback models with bounded per-attempt timeout."""
    if gemini_client is None:
        return None, GEMINI_MODEL, None

    candidates = _get_gemini_candidate_models()
    last_exc: Optional[Exception] = None
    used_model = candidates[0] if candidates else GEMINI_MODEL

    for model_name in candidates:
        try:
            config_kwargs: Dict[str, Any] = {
                "temperature": temperature,
                "http_options": types.HttpOptions(
                    timeout=timeout_ms,
                    retry_options=types.HttpRetryOptions(attempts=1),
                ),
            }
            if response_mime_type is not None:
                config_kwargs["response_mime_type"] = response_mime_type
            if system_instruction is not None:
                config_kwargs["system_instruction"] = system_instruction

            response = gemini_client.models.generate_content(
                model=model_name,
                contents=contents,
                config=types.GenerateContentConfig(**config_kwargs),
            )
            _gemini_model_cooldowns.pop(model_name, None)
            used_model = model_name
            return response, used_model, None
        except Exception as exc:
            last_exc = exc
            should_fallback, should_cooldown = _is_gemini_fallback_error(exc)
            if should_cooldown:
                _gemini_model_cooldowns[model_name] = (
                    time.monotonic() + GEMINI_503_COOLDOWN_SECONDS
                )
            logger.warning(
                "Gemini API attempt failed on %s (%s)",
                model_name,
                type(exc).__name__,
            )
            if not should_fallback:
                break

    return None, used_model, last_exc


def _translate_fields_to_marathi(fields: Dict[str, str]) -> Dict[str, str]:
    """Translate non-empty English plant-health text fields into Marathi."""
    non_empty = {
        k: str(v).strip()
        for k, v in fields.items()
        if v is not None and str(v).strip()
    }
    if not non_empty:
        return {}

    translated: Dict[str, str] = {}
    if gemini_client is not None:
        prompt = (
            "Translate each string value in this JSON object from English to clear, natural Marathi "
            "for Indian farmers. Preserve technical disease/crop names accurately, do NOT invent any "
            "new facts or chemical dosages, and return strictly valid JSON with the exact same keys.\n"
            + json.dumps(non_empty, ensure_ascii=False)
        )
        response, _, _ = _generate_gemini_with_fallback(
            [prompt],
            temperature=0.1,
            response_mime_type="application/json",
            timeout_ms=GEMINI_FAST_TIMEOUT_MS,
        )
        if response is not None:
            try:
                raw_text = (getattr(response, "text", None) or "").strip()
                if raw_text.startswith("```"):
                    raw_text = re.sub(
                        r"^```(?:json)?\s*|\s*```$", "", raw_text
                    ).strip()
                if raw_text:
                    parsed = json.loads(raw_text)
                    if isinstance(parsed, dict):
                        for key in non_empty:
                            val = parsed.get(key)
                            if isinstance(val, str) and val.strip():
                                translated[key] = val.strip()
            except Exception as exc:
                logger.warning(
                    "Marathi field translation parse failed (%s)",
                    type(exc).__name__,
                )

    for key, val in non_empty.items():
        if key not in translated:
            known = translate_to_marathi(val)
            if known != "मराठी माहिती उपलब्ध नाही. कृपया कृषी तज्ज्ञांचा सल्ला घ्या.":
                translated[key] = known
            else:
                try:
                    mr_text = GoogleTranslator(source="en", target="mr").translate(
                        val[:4500]
                    )
                    translated[key] = mr_text.strip() if mr_text else val
                except Exception:
                    translated[key] = val
    return translated


def _build_non_plant_or_unclear_response(
    reason_type: str = "non_plant",
    observed_subject: str = "",
) -> dict:
    """Return a clear inconclusive result for non-plant or unreadable images."""
    subject_clean = re.sub(r"\s+", " ", str(observed_subject or "")).strip()

    if reason_type == "unclear":
        predicted_class = "Image Unclear"
        predicted_class_mr = "फोटो स्पष्ट नाही"
        guidance = (
            "The uploaded image is too blurry, dark, or unclear to inspect plant health reliably. "
            "Please upload a clear, well-lit close-up photo of the affected plant part "
            "(leaf, fruit, flower, stem, root, or whole plant)."
        )
        guidance_mr = (
            "अपलोड केलेला फोटो अस्पष्ट किंवा अंधुक असल्याने पिकाची स्थिती नीट तपासता येत नाही. "
            "कृपया पुरेशा प्रकाशात पिकाच्या भागाचा (पान, फळ, फूल, खोड, मूळ किंवा संपूर्ण रोप) स्पष्ट फोटो अपलोड करा."
        )
    else:
        predicted_class = "Not a Plant Image"
        predicted_class_mr = "वनस्पतीचा फोटो आढळला नाही"
        base_en = (
            "No crop or plant tissue was detected in this image. "
            "Please upload a clear photo of a crop or plant part (leaf, fruit, flower, stem, root, or whole plant)."
        )
        guidance = f"Detected subject: {subject_clean}. {base_en}" if subject_clean else base_en
        guidance_mr = (
            "या फोटोमध्ये कोणतेही पीक किंवा वनस्पती आढळली नाही. "
            "कृपया पिकाचे पान, फळ, फूल, खोड, मूळ किंवा संपूर्ण रोपाचा स्पष्ट फोटो अपलोड करा."
        )

    return {
        "success": True,
        "predictedClass": predicted_class,
        "predictedClassMarathi": predicted_class_mr,
        "resultType": "inconclusive",
        "confidence": None,
        "isPlant": False if reason_type == "non_plant" else True,
        "guidance": guidance,
        "guidanceMarathi": guidance_mr,
    }


def _inspect_plant_image_with_gemini(
    image_bytes: bytes,
    mime_type: str,
) -> Optional[Dict[str, Any]]:
    """Inspect any plant/crop image for plant identity, visible organ, and symptoms.

    Accepts leaves, fruits, flowers, stems/branches, roots, seeds/pods, whole plants,
    or damaged crop parts. Rejects only non-plant images or unreadable photos.
    Returns None if Gemini inspection is unavailable or fails.
    """
    if gemini_client is None:
        return None

    prompt = (
        "Inspect this agricultural image for a general plant health and disease detector.\n"
        "Accept ANY crop or plant part: leaves, fruits (e.g., grape bunches, tomatoes), flowers, "
        "stems/branches, roots, seeds/pods, whole plants/trees, or damaged crop parts.\n"
        "Respond strictly with JSON:\n"
        "{\n"
        '  "is_plant": boolean,\n'
        '  "is_clear_enough": boolean,\n'
        '  "plant_name": string,\n'
        '  "plant_part": "leaf"|"fruit"|"flower"|"stem_or_branch"|"root"|"whole_plant"|"seed_or_grain"|"damaged_plant_part"|"non_plant",\n'
        '  "visible_symptoms_present": boolean,\n'
        '  "observed_symptoms": string,\n'
        '  "issue_category": "healthy"|"disease"|"pest"|"nutrient_deficiency"|"physical_damage"|"unclear"|"non_plant",\n'
        '  "possible_conditions": [string],\n'
        '  "organic_care_note": string,\n'
        '  "fertilizer_or_nutrition_note": string\n'
        "}\n"
        "Strict rules:\n"
        "- Set is_plant=true for ANY real plant, crop, fruit, flower, stem, root, or tree.\n"
        "- Set is_plant=false ONLY for non-plant images (documents, soil reports, people, buildings, objects).\n"
        "- Set is_clear_enough=false if too blurry, dark, or distant to evaluate plant condition.\n"
        "- If you observe rot, mold, spots, lesions, wilting, curling, holes, pest injury, cracking, "
        "or discoloration on ANY plant part (including fruits/grape bunches), set visible_symptoms_present=true "
        "and describe the visible symptoms objectively.\n"
        "- Never invent specific pesticide/chemical dosages or unverified fertilizer recipes.\n"
        "- Keep fertilizer_or_nutrition_note empty unless a nutrient/mineral disorder is visually indicated."
    )

    validation_bytes = image_bytes
    validation_mime = mime_type
    try:
        with Image.open(io.BytesIO(image_bytes)) as img:
            rgb_img = ImageOps.exif_transpose(img).convert("RGB")
            rgb_img.thumbnail((512, 512), Image.Resampling.LANCZOS)
            buf = io.BytesIO()
            rgb_img.save(buf, format="JPEG", quality=82)
            validation_bytes = buf.getvalue()
            validation_mime = "image/jpeg"
    except Exception:
        pass

    image_part = types.Part.from_bytes(
        data=validation_bytes,
        mime_type=validation_mime,
    )
    response, _, _ = _generate_gemini_with_fallback(
        [prompt, image_part],
        temperature=0.0,
        response_mime_type="application/json",
        timeout_ms=GEMINI_FAST_TIMEOUT_MS,
    )
    if response is not None:
        try:
            raw_text = (getattr(response, "text", None) or "").strip()
            if raw_text.startswith("```"):
                raw_text = re.sub(
                    r"^```(?:json)?\s*|\s*```$", "", raw_text
                ).strip()
            if raw_text:
                parsed = json.loads(raw_text)
                if isinstance(parsed, dict) and isinstance(parsed.get("is_plant"), bool):
                    raw_conditions = parsed.get("possible_conditions")
                    conditions = (
                        [str(c).strip() for c in raw_conditions if str(c).strip()][:2]
                        if isinstance(raw_conditions, list)
                        else []
                    )
                    return {
                        "is_plant": parsed["is_plant"],
                        "is_clear_enough": bool(parsed.get("is_clear_enough", True)),
                        "plant_name": str(parsed.get("plant_name") or "").strip(),
                        "plant_part": str(parsed.get("plant_part") or "plant_part").strip(),
                        "visible_symptoms_present": bool(
                            parsed.get("visible_symptoms_present", False)
                        ),
                        "observed_symptoms": str(
                            parsed.get("observed_symptoms") or ""
                        ).strip(),
                        "issue_category": str(
                            parsed.get("issue_category") or "unclear"
                        ).strip(),
                        "possible_conditions": conditions,
                        "organic_care_note": str(
                            parsed.get("organic_care_note") or ""
                        ).strip(),
                        "fertilizer_or_nutrition_note": str(
                            parsed.get("fertilizer_or_nutrition_note") or ""
                        ).strip(),
                    }
        except Exception as exc:
            logger.warning(
                "Plant image inspection response parse failed (%s)",
                type(exc).__name__,
            )

    return None


@app.post("/detect-disease")
async def detect_disease(file: UploadFile = File(...)):
    if not PLANT_ID_API_KEY:
        raise HTTPException(
            status_code=503,
            detail="Plant disease API key is not configured."
        )

    filename = os.path.basename(file.filename or "")
    extension = os.path.splitext(filename)[1].lower()

    if extension not in {".jpg", ".jpeg", ".png"}:
        raise HTTPException(
            status_code=400,
            detail="Upload a JPG, JPEG or PNG plant image."
        )

    try:
        file_bytes = await file.read()

        if not file_bytes:
            raise HTTPException(
                status_code=400,
                detail="The uploaded image is empty."
            )

        # Validate image content
        try:
            with Image.open(io.BytesIO(file_bytes)) as source:
                if source.format not in {"JPEG", "PNG"}:
                    raise HTTPException(
                        status_code=400,
                        detail="Invalid image format."
                    )
                detected_mime = (
                    "image/png" if source.format == "PNG" else "image/jpeg"
                )
                source.verify()

        except HTTPException:
            raise
        except (UnidentifiedImageError, OSError, ValueError) as exc:
            raise HTTPException(
                status_code=400,
                detail="Could not read the image. Upload a clear plant photo."
            ) from exc

        # Step 1: Plant-part-aware inspection (accepts leaves, fruits, flowers, stems, roots, whole plants)
        plant_info = _inspect_plant_image_with_gemini(file_bytes, detected_mime)
        if plant_info is not None:
            if plant_info.get("is_plant") is False:
                return _build_non_plant_or_unclear_response(
                    reason_type="non_plant",
                    observed_subject=plant_info.get("observed_symptoms", ""),
                )
            if plant_info.get("is_clear_enough") is False:
                return _build_non_plant_or_unclear_response(
                    reason_type="unclear",
                    observed_subject=plant_info.get("observed_symptoms", ""),
                )

        # Resize overly large camera images to keep Plant.id upload fast and reliable
        plant_id_bytes = file_bytes
        try:
            with Image.open(io.BytesIO(file_bytes)) as img:
                if max(img.size) > 800:
                    rgb_img = ImageOps.exif_transpose(img).convert("RGB")
                    rgb_img.thumbnail((800, 800), Image.Resampling.LANCZOS)
                    buf = io.BytesIO()
                    rgb_img.save(buf, format="JPEG", quality=82)
                    plant_id_bytes = buf.getvalue()
        except Exception:
            pass

        image_base64 = base64.b64encode(plant_id_bytes).decode("ascii")

        url = "https://api.plant.id/v3/health_assessment"
        params = {
            "details": "local_name,description,treatment,cause,classification",
        }
        headers = {
            "Api-Key": PLANT_ID_API_KEY,
            "Content-Type": "application/json"
        }
        payload = {
            "images": [image_base64],
            "health": "only"
        }

        try:
            response = requests.post(
                url,
                params=params,
                headers=headers,
                json=payload,
                timeout=(25, 60)
            )
        except requests.RequestException as exc:
            print("Plant.id connection error:", str(exc))
            raise HTTPException(
                status_code=502,
                detail="Could not connect to the plant health service."
            ) from exc

        if not response.ok:
            print(
                "Plant.id error:",
                response.status_code,
                response.text[:500]
            )
            raise HTTPException(
                status_code=502,
                detail="Plant health service returned an error. Check API usage and credits."
            )

        data = response.json()
        result = data.get("result") or {}

        # Secondary Plant.id is_plant check when visual inspection was unavailable
        is_plant_info = result.get("is_plant")
        if isinstance(is_plant_info, dict):
            is_plant_binary = is_plant_info.get("binary")
            is_plant_prob = is_plant_info.get("probability")
        else:
            is_plant_binary = is_plant_info
            is_plant_prob = None

        if plant_info is None and (
            is_plant_binary is False
            or (is_plant_prob is not None and float(is_plant_prob) < 0.5)
        ):
            return _build_non_plant_or_unclear_response(reason_type="non_plant")

        health = result.get("is_healthy") or {}
        disease = result.get("disease") or {}
        suggestions = disease.get("suggestions") or []

        if isinstance(health, dict):
            is_healthy = health.get("binary")
            health_confidence = health.get("probability")
        else:
            is_healthy = health
            health_confidence = None

        plant_name = (plant_info or {}).get("plant_name") or ""
        raw_part = (plant_info or {}).get("plant_part") or ""
        plant_part_en, plant_part_mr = _format_plant_part_label(raw_part)
        observed_symptoms = (plant_info or {}).get("observed_symptoms") or ""
        visible_symptoms_present = bool(
            (plant_info or {}).get("visible_symptoms_present", False)
        )
        possible_conditions = (plant_info or {}).get("possible_conditions") or []
        organic_care_note = (plant_info or {}).get("organic_care_note") or ""
        fertilizer_note = (plant_info or {}).get("fertilizer_or_nutrition_note") or ""

        best = (
            max(suggestions, key=lambda item: float(item.get("probability") or 0))
            if suggestions
            else None
        )
        best_prob = float(best.get("probability") or 0) if best else 0.0

        organic_solutions = ""
        chemical_treatment = ""
        prevention_steps = ""
        fertilizer_guidance = fertilizer_note
        dosage_safety_note = ""

        # Case 1: Plant.id has a supported disease/pest/deficiency suggestion.
        # When visual inspection saw no symptoms, require high Plant.id confidence (>= 65%)
        # to avoid false positives (e.g. white cotton bolls mistaken for gray mold).
        min_disease_prob = (
            0.20
            if (plant_info is None or visible_symptoms_present)
            else 0.65
        )
        if best is not None and best_prob >= min_disease_prob and (
            is_healthy is not True or visible_symptoms_present
        ):
            predicted_class = best.get("name", "Possible plant health issue")
            confidence = round(best_prob * 100, 2)
            result_type = "disease"

            details = best.get("details") or {}
            description = details.get("description")
            cause = details.get("cause")
            treatment = details.get("treatment") or {}
            if isinstance(treatment, dict):
                organic_solutions = _format_treatment_field(
                    treatment.get("biological")
                )
                chemical_treatment = _format_treatment_field(
                    treatment.get("chemical")
                )
                prevention_steps = _format_treatment_field(
                    treatment.get("prevention")
                )
            elif treatment:
                prevention_steps = _format_treatment_field(treatment)

            if not organic_solutions and organic_care_note:
                organic_solutions = organic_care_note

            guidance_parts = []
            if observed_symptoms:
                guidance_parts.append("Observed symptoms: " + observed_symptoms)
            if description:
                guidance_parts.append("Description: " + str(description).strip())
            if cause:
                guidance_parts.append("Possible cause: " + str(cause).strip())

            guidance = " ".join(guidance_parts) or (
                "A possible plant health issue was detected. "
                "Confirm with a local agricultural expert before applying treatment."
            )

            if chemical_treatment or fertilizer_guidance:
                dosage_safety_note = (
                    "Follow exact product label instructions or consult your local "
                    "Krishi Vigyan Kendra (KVK) / agricultural officer for crop-specific "
                    "dosage, dilution, and safe pre-harvest intervals."
                )

        # Case 2: Both Plant.id and visual inspection confirm healthy plant/part
        elif is_healthy is True and not visible_symptoms_present:
            predicted_class = "Healthy"
            result_type = "healthy"
            confidence = (
                round(float(health_confidence) * 100, 2)
                if health_confidence is not None
                else None
            )
            part_phrase = f" ({plant_part_en.lower()})" if raw_part else ""
            crop_phrase = f"{plant_name}{part_phrase}" if plant_name else "the plant"
            guidance = (
                f"No disease or pest symptoms were detected on {crop_phrase}. "
                "Continue regular monitoring, balanced irrigation, and field hygiene."
            )

        # Case 3: Visible symptoms detected (e.g., damaged fruit/grape bunch)
        # where Plant.id could not reliably pinpoint a specific disease
        elif visible_symptoms_present:
            predicted_class = "Visible Symptoms Detected — Needs Verification"
            result_type = "inconclusive"
            confidence = None

            guidance_parts = []
            if observed_symptoms:
                guidance_parts.append("Observed symptoms: " + observed_symptoms)
            if possible_conditions:
                guidance_parts.append(
                    "Possible causes to check with an expert: "
                    + ", ".join(possible_conditions)
                    + "."
                )
            guidance_parts.append(
                "This condition could not be confirmed with high certainty from this single image. "
                "Please upload another clear close-up photo (including nearby leaves or affected tissue) "
                "or share additional crop history, and consult a local agricultural expert before treatment."
            )
            guidance = " ".join(guidance_parts)
            organic_solutions = organic_care_note
            dosage_safety_note = (
                "Do not apply chemical sprays or fertilizers without confirming the exact cause "
                "and verified dosage with a local agricultural officer or product label."
            )

        # Case 4: Unclear / low-confidence condition
        else:
            predicted_class = "Inconclusive"
            result_type = "inconclusive"
            confidence = None
            guidance = (
                "The service could not reliably identify the plant's health condition from this photo. "
                "Please upload another clear, well-lit photo of the affected part (or nearby leaves) "
                "and consult a local agricultural expert if symptoms continue."
            )

        mr_translations = _translate_fields_to_marathi(
            {
                "predictedClass": predicted_class,
                "guidance": guidance,
                "plantName": plant_name,
                "observedSymptoms": observed_symptoms,
                "organicSolutions": organic_solutions,
                "chemicalTreatment": chemical_treatment,
                "preventionSteps": prevention_steps,
                "fertilizerGuidance": fertilizer_guidance,
                "dosageSafetyNote": dosage_safety_note,
            }
        )

        return {
            "success": True,
            "predictedClass": predicted_class,
            "predictedClassMarathi": mr_translations.get(
                "predictedClass", translate_to_marathi(predicted_class)
            ),
            "resultType": result_type,
            "confidence": confidence,
            "isPlant": True,
            "plantName": plant_name or None,
            "plantNameMarathi": mr_translations.get("plantName") or None,
            "plantPart": plant_part_en if raw_part else None,
            "plantPartMarathi": plant_part_mr if raw_part else None,
            "observedSymptoms": observed_symptoms or None,
            "observedSymptomsMarathi": mr_translations.get("observedSymptoms") or None,
            "organicSolutions": organic_solutions or None,
            "organicSolutionsMarathi": mr_translations.get("organicSolutions") or None,
            "chemicalTreatment": chemical_treatment or None,
            "chemicalTreatmentMarathi": mr_translations.get("chemicalTreatment") or None,
            "preventionSteps": prevention_steps or None,
            "preventionStepsMarathi": mr_translations.get("preventionSteps") or None,
            "fertilizerGuidance": fertilizer_guidance or None,
            "fertilizerGuidanceMarathi": mr_translations.get("fertilizerGuidance") or None,
            "dosageSafetyNote": dosage_safety_note or None,
            "dosageSafetyNoteMarathi": mr_translations.get("dosageSafetyNote") or None,
            "guidance": guidance,
            "guidanceMarathi": mr_translations.get(
                "guidance", translate_to_marathi(guidance)
            ),
        }

    except HTTPException:
        raise

    except Exception as exc:
        print("Disease detection error:", repr(exc))
        raise HTTPException(
            status_code=500,
            detail="An unexpected error occurred during disease detection."
        ) from exc

    finally:
        await file.close()



# Save the farmer's selected crops and land allocation
@app.post("/crop-plans")
def save_crop_plan(data: dict):
    user_id = str(data.get("userId") or "").strip()
    selected_crops = data.get("selectedCrops", [])
    total_land = data.get("totalLand")
    allocations = data.get("allocations", [])

    if not user_id:
        raise HTTPException(status_code=400, detail="User ID is required")

    get_farmer(user_id)

    if (
        not isinstance(selected_crops, list)
        or not isinstance(allocations, list)
        or not (1 <= len(selected_crops) <= 3)
        or len(allocations) != len(selected_crops)
    ):
        raise HTTPException(
            status_code=422,
            detail="Select 1 to 3 crops with matching land allocations"
        )

    try:
        total_land = float(total_land)
        areas = [float(item["landArea"]) for item in allocations]

        if total_land <= 0 or any(area <= 0 for area in areas):
            raise ValueError()

        if sum(areas) > total_land:
            raise HTTPException(
                status_code=422,
                detail="Allocated land exceeds total land"
            )
    except (TypeError, ValueError, KeyError):
        raise HTTPException(
            status_code=422,
            detail="Invalid land allocation values"
        )

    plan = {
        "userId": user_id,
        "selectedCrops": selected_crops,
        "totalLand": total_land,
        "allocations": allocations,
        "updatedAt": datetime.now(timezone.utc)
    }

    try:
        db.crop_plans.update_one(
            {"userId": user_id},
            {"$set": plan},
            upsert=True
        )
    except PyMongoError as exc:
        logger.exception("Crop plan save failed")
        raise HTTPException(
            status_code=503,
            detail="Could not save crop plan"
        ) from exc

    return {
        "success": True,
        "message": "Selected crops saved successfully"
    }


# Fetch the farmer's saved crop plan
@app.get("/crop-plans/{user_id}")
def get_crop_plan(user_id: str):
    user_id = str(user_id or "").strip()
    get_farmer(user_id)

    try:
        plan = db.crop_plans.find_one({"userId": user_id})

        if not plan:
            return {"success": True, "plan": None}

        plan["_id"] = str(plan["_id"])
        return {"success": True, "plan": plan}

    except PyMongoError as exc:
        logger.exception("Crop plan fetch failed")
        raise HTTPException(
            status_code=503,
            detail="Could not fetch crop plan"
        ) from exc

# ==================================================
# DAILY FARM DIARY - SAVE AND FETCH HISTORY
# ==================================================

from datetime import datetime, timedelta, timezone
from fastapi import Body


@app.post("/farm-diary")
def save_farm_diary(data: dict = Body(...)):
    user_id = str(data.get("userId") or "").strip()
    crop_name = str(data.get("cropName", "")).strip()
    activity = str(data.get("activity", "")).strip()
    planting_date = data.get("plantingDate")
    age_days = data.get("ageDays")
    growth_stage = str(data.get("growthStage", "")).strip()
    guidance = str(data.get("guidance", "")).strip()

    if not user_id:
        raise HTTPException(
            status_code=400,
            detail="User ID is required."
        )

    get_farmer(user_id)

    if not crop_name or not activity or not planting_date:
        raise HTTPException(
            status_code=422,
            detail="Crop name, planting date and activity are required."
        )

    try:
        parsed_planting_date = datetime.fromisoformat(
            planting_date.replace("Z", "+00:00")
        )
    except (ValueError, AttributeError):
        raise HTTPException(
            status_code=422,
            detail="Invalid planting date. Use ISO date format."
        )

    try:
        if age_days is not None:
            age_days = int(age_days)
            if age_days < 0:
                raise ValueError()
    except (ValueError, TypeError):
        raise HTTPException(
            status_code=422,
            detail="Invalid crop age."
        )

    entry = {
        "userId": user_id,
        "cropName": crop_name,
        "plantingDate": parsed_planting_date,
        "activity": activity,
        "ageDays": age_days,
        "growthStage": growth_stage,
        "guidance": guidance,
        "createdAt": datetime.now(timezone.utc)
    }

    try:
        result = db.farm_diary.insert_one(entry)

        return {
            "success": True,
            "message": "Farm activity saved successfully.",
            "entry": {
                "id": str(result.inserted_id),
                "cropName": crop_name,
                "plantingDate": planting_date,
                "activity": activity,
                "ageDays": age_days,
                "growthStage": growth_stage,
                "guidance": guidance,
                "createdAt": entry["createdAt"].isoformat()
            }
        }

    except PyMongoError as exc:
        logger.exception("Farm diary save failed")
        raise HTTPException(
            status_code=503,
            detail="Could not save farm activity."
        ) from exc


@app.get("/farm-diary/{user_id}")
def get_farm_diary_history(
    user_id: str,
    days: int = 0
):
    user_id = str(user_id or "").strip()
    get_farmer(user_id)

    # if days < 1 or days > 3650:
    #     raise HTTPException(
    #         status_code=422,
    #         detail="Days must be between 1 and 3650."
    #     )
    if days < 0 or days > 3650:
           raise HTTPException(
              status_code=422,
              detail="Days must be 0 or between 1 and 3650."
         )

    query = {"userId": user_id}

    if days > 0:
        cutoff = datetime.now(timezone.utc) - timedelta(days=days)
        query["createdAt"] = {"$gte": cutoff}

    # cutoff = datetime.now(timezone.utc) - timedelta(days=days)

    try:
        records = list(
            db.farm_diary.find(query)
        )

        history = []

        for record in records:
            history.append({
                "id": str(record["_id"]),
                "cropName": record.get("cropName", ""),
                "plantingDate": record.get(
                    "plantingDate"
                ).isoformat()
                if record.get("plantingDate") else None,
                "activity": record.get("activity", ""),
                "ageDays": record.get("ageDays"),
                "growthStage": record.get("growthStage", ""),
                "guidance": record.get("guidance", ""),
                "createdAt": record.get(
                    "createdAt"
                ).isoformat()
                if record.get("createdAt") else None
            })

        return {
            "success": True,
            "days": days,
            "count": len(history),
            "history": history
        }

    except PyMongoError as exc:
        logger.exception("Farm diary history fetch failed")
        raise HTTPException(
            status_code=503,
            detail="Could not fetch farm diary history."
        ) from exc


# ==================================================
# DAILY FARM DIARY - GEMINI AI CHATBOT
# ==================================================
MAX_CHAT_IMAGE_BYTES = 10 * 1024 * 1024
MAX_CHAT_IMAGE_DIMENSION = 1024
MAX_CHAT_HISTORY_MESSAGES = 6
MAX_CHAT_HISTORY_CHAR_LEN = 800
MAX_STORED_CHAT_MESSAGE_LEN = 4000
ALLOWED_CHAT_IMAGE_FORMATS = {
    "JPEG": "image/jpeg",
    "PNG": "image/png",
    "WEBP": "image/webp",
}


def _authorize_farmer_request(
    user_id: str,
    x_user_id: Any = None,
) -> tuple[str, dict]:
    """Validate user_id against users collection and optional X-User-Id header."""
    clean_user_id = str(user_id or "").strip()
    if isinstance(x_user_id, str):
        clean_header_id = x_user_id.strip()
        if not clean_header_id:
            raise HTTPException(
                status_code=401,
                detail="Authentication required. Please log in again.",
            )
        if clean_header_id != clean_user_id:
            raise HTTPException(
                status_code=403,
                detail="Not authorized to access another user's chat history.",
            )
    farmer = get_farmer(clean_user_id)
    return clean_user_id, farmer


def _fmt_soil_value(value: Any, unit: str = "") -> str:
    if value is None:
        return "Not Available"
    text = str(value).strip()
    if not text:
        return "Not Available"
    return f"{text}{unit}"


def _collect_farmer_chat_context(user_id: str) -> tuple[str, bool]:
    """Read-only lookup of the logged-in farmer's available context.

    Returns (context_text, has_personal_context). Missing data is explicitly
    labeled instead of fabricated so Gemini operates safely in Hybrid mode.
    """
    clean_user_id = str(user_id or "").strip()
    context_lines: List[str] = []
    has_personal_context = False

    try:
        farm = db.farm_details.find_one(
            {"userId": clean_user_id},
            sort=[("_id", -1)],
        )
        if isinstance(farm, dict) and farm:
            has_personal_context = True
            farm_bits: List[str] = []
            for label, key, suffix in (
                ("District", "district", ""),
                ("Taluka", "taluka", ""),
                ("Location", "location", ""),
                ("Land Area", "landArea", " acres"),
                ("Season", "farmingSeason", ""),
                ("Water Availability", "waterAvailability", ""),
                ("Previous Crop", "previousCrop", ""),
                ("Budget", "budget", ""),
            ):
                val = farm.get(key)
                if val is not None and str(val).strip():
                    farm_bits.append(f"{label}: {str(val).strip()}{suffix}")
            if farm_bits:
                context_lines.append("Farm Details: " + "; ".join(farm_bits))

        soil = db.soil_reports.find_one(
            {"userId": clean_user_id, "valuesVerified": True},
            sort=[("_id", -1)],
        )
        if not soil:
            soil = db.soil_reports.find_one(
                {"userId": clean_user_id},
                sort=[("_id", -1)],
            )

        if isinstance(soil, dict) and soil:
            has_personal_context = True
            is_verified = bool(soil.get("valuesVerified", False))
            status_label = (
                "Verified by farmer"
                if is_verified
                else "Unverified (OCR extracted; pending farmer verification)"
            )
            core_metrics = (
                f"N={_fmt_soil_value(soil.get('nitrogen'), ' ppm')}, "
                f"P={_fmt_soil_value(soil.get('phosphorus'), ' ppm')}, "
                f"K={_fmt_soil_value(soil.get('potassium'), ' ppm')}, "
                f"Soil pH={_fmt_soil_value(soil.get('soilPH'))}, "
                f"Organic Matter={_fmt_soil_value(soil.get('organicMatter'), '%')}"
            )
            extra_micros: List[str] = []
            for label, key, unit in (
                ("Calcium", "calcium", " ppm"),
                ("Magnesium", "magnesium", " ppm"),
                ("Sulfur", "sulfur", " ppm"),
                ("Boron", "boron", " ppm"),
                ("Copper", "copper", " ppm"),
                ("Iron", "iron", " ppm"),
                ("Manganese", "manganese", " ppm"),
                ("Zinc", "zinc", " ppm"),
                ("Soluble Salts", "solubleSalts", ""),
            ):
                val = soil.get(key)
                if val is not None and str(val).strip():
                    extra_micros.append(f"{label}={val}{unit}")
            micro_suffix = (
                f" | Micronutrients: {', '.join(extra_micros)}"
                if extra_micros
                else ""
            )
            context_lines.append(
                f"Latest Soil Report ({status_label}): {core_metrics}{micro_suffix}"
            )
        else:
            context_lines.append("Latest Soil Report: Not uploaded / Not available")

        plan = db.crop_plans.find_one({"userId": clean_user_id})
        if isinstance(plan, dict) and plan:
            allocations = plan.get("allocations") or []
            crops = [
                f"{item.get('crop', '')} ({item.get('landArea', '')} acre)"
                for item in allocations
                if isinstance(item, dict) and item.get("crop")
            ]
            if not crops and isinstance(plan.get("selectedCrops"), list):
                crops = [
                    str(c).strip()
                    for c in plan["selectedCrops"]
                    if str(c or "").strip()
                ]
            if crops:
                has_personal_context = True
                total_land = plan.get("totalLand")
                total_suffix = (
                    f" (Total allocated plan land: {total_land} acres)"
                    if total_land
                    else ""
                )
                context_lines.append(
                    "Crop Plan: " + ", ".join(crops) + total_suffix
                )

        recent_entries = list(
            db.farm_diary.find({"userId": clean_user_id})
            .sort("_id", -1)
            .limit(5)
        )
        if recent_entries:
            diary_bits: List[str] = []
            for entry in recent_entries:
                if not isinstance(entry, dict):
                    continue
                crop_name = str(entry.get("cropName") or "").strip()
                activity = str(entry.get("activity") or "").strip()
                if not crop_name and not activity:
                    continue
                age_val = entry.get("ageDays")
                stage = str(entry.get("growthStage") or "").strip()
                age_label = f"{age_val}d" if age_val is not None else "?"
                stage_label = f", {stage}" if stage else ""
                diary_bits.append(f"{crop_name} ({age_label}{stage_label}): {activity}")
            if diary_bits:
                has_personal_context = True
                context_lines.append("Recent Farm Diary Logs: " + " | ".join(diary_bits))
    except PyMongoError:
        logger.warning("Optional farmer chat context lookup failed")

    if not has_personal_context:
        return (
            "No personal farm details, soil report, crop plan, or farm diary entries are saved for this farmer yet.",
            False,
        )

    return "\n".join(context_lines), True


def _build_farmer_chat_context(user_id: str) -> str:
    """Return formatted read-only context string for the farmer."""
    context_text, _ = _collect_farmer_chat_context(user_id)
    return context_text


_PERSONAL_EN_PATTERNS = (
    re.compile(
        r"\bmy\s+(?:farm|field|fields|land|acre|acres|soil|report|soil\s+report|"
        r"npk|ph|crop|crops|plant|plants|plan|crop\s+plan|diary|records|"
        r"location|district|taluka|budget|water|irrigation|previous\s+crop|"
        r"yield|harvest|soil\s+test|fertilizer\s+schedule|saved\s+(?:crops?|details?|data|plan|diary))\b"
    ),
    re.compile(
        r"\b(?:for|in|on|of|from|based\s+on|check|about)\s+my\s+"
        r"(?:farm|field|land|soil|crop|crops|report|diary|plan|location)\b"
    ),
    re.compile(
        r"\b(?:what\s+does\s+my\s+(?:soil|report|diary|plan)|"
        r"how\s+is\s+my\s+(?:soil|crop|farm)|"
        r"which\s+crop\s+should\s+i\s+(?:grow|plant|select)|"
        r"suitable\s+for\s+my\s+(?:farm|land|soil))\b"
    ),
)

_PERSONAL_SUBSTRINGS = (
    "माझे शेत",
    "माझ्या शेता",
    "माझी शेती",
    "माझ्या शेती",
    "माझ्या शेतात",
    "माझे पीक",
    "माझ्या पिका",
    "माझी पिके",
    "माझ्या पिकां",
    "माझी जमीन",
    "माझ्या जमिनी",
    "माझ्या एकर",
    "माझे क्षेत्र",
    "माझी माती",
    "माझ्या माती",
    "माझा माती",
    "मातीचा अहवाल",
    "मातीच्या अहवाला",
    "माती परीक्षण अहवाल",
    "माझा सॉईल",
    "माझ्या रिपोर्ट",
    "माझा अहवाल",
    "माझी डायरी",
    "शेती डायरी",
    "माझ्या नोंदी",
    "माझे पीक नियोजन",
    "माझ्या प्लॅन",
    "माझा जिल्हा",
    "माझा तालुका",
    "माझे बजेट",
    "माझ्या पाण्या",
    "माझ्यासाठी कोणते पीक",
    "मी कोणते पीक घ्यावे",
    "mazya shet",
    "majhya shet",
    "mazi sheti",
    "majhi sheti",
    "mazya pik",
    "majhya pik",
    "maza soil",
    "mazya soil",
    "maza report",
    "mazya mati",
    "majhya mati",
    "mazi jamin",
    "mazya diary",
    "maza crop plan",
)

_FOLLOW_UP_EN_PATTERNS = (
    re.compile(
        r"^(?:why|how|what\s+else|and\s+what|tell\s+me\s+more|more\s+details|"
        r"explain|continue|next\s+step|any\s+other)\b"
    ),
    re.compile(
        r"\b(?:what\s+else|more\s+about\s+it|based\s+on\s+that|for\s+that|"
        r"second\s+option|another\s+(?:option|remedy|solution)|previous\s+(?:answer|question))\b"
    ),
)

_FOLLOW_UP_SUBSTRINGS = (
    "यावर",
    "त्यावर",
    "याबद्दल",
    "त्याबद्दल",
    "आणखी",
    "अजून",
    "पुढे काय",
    "दुसरा उपाय",
    "दुसरे काही",
    "ते कसे",
    "मग काय",
)


def _has_personal_farm_intent(text: str) -> bool:
    """Return True only when text explicitly asks about the farmer's own farm/soil/plan/diary."""
    cleaned = re.sub(r"\s+", " ", str(text or "").lower()).strip()
    if not cleaned:
        return False
    if any(marker in cleaned for marker in _PERSONAL_SUBSTRINGS):
        return True
    return any(pattern.search(cleaned) for pattern in _PERSONAL_EN_PATTERNS)


def _is_follow_up_question(text: str) -> bool:
    """Return True when text appears to be a continuation/follow-up to prior turns."""
    cleaned = re.sub(r"\s+", " ", str(text or "").lower()).strip()
    if not cleaned:
        return False
    if any(marker in cleaned for marker in _FOLLOW_UP_SUBSTRINGS):
        return True
    return any(pattern.search(cleaned) for pattern in _FOLLOW_UP_EN_PATTERNS)


def _should_use_personal_context(
    cleaned_message: str,
    recent_history: List[Dict[str, str]],
) -> bool:
    """Select Personalized mode only when the question (or its follow-up) targets personal farm data."""
    if _has_personal_farm_intent(cleaned_message):
        return True

    if _is_follow_up_question(cleaned_message) and recent_history:
        recent_user_turns = [
            item["text"] for item in recent_history if item.get("role") == "user"
        ][-2:]
        if any(_has_personal_farm_intent(turn) for turn in recent_user_turns):
            return True

    return False


def _prepare_chat_image_part(image_bytes: bytes) -> types.Part:
    """Validate, EXIF-orient, proportionally resize, and compress chat image in memory."""
    try:
        with Image.open(io.BytesIO(image_bytes)) as img:
            img_format = (img.format or "").upper()
            if img_format not in ALLOWED_CHAT_IMAGE_FORMATS:
                raise HTTPException(
                    status_code=400,
                    detail="Invalid image format. Use JPG, PNG, or WEBP.",
                )
            rgb_img = ImageOps.exif_transpose(img).convert("RGB")
            if max(rgb_img.size) > MAX_CHAT_IMAGE_DIMENSION:
                rgb_img.thumbnail(
                    (MAX_CHAT_IMAGE_DIMENSION, MAX_CHAT_IMAGE_DIMENSION),
                    Image.Resampling.LANCZOS,
                )
            out_buf = io.BytesIO()
            rgb_img.save(out_buf, format="JPEG", quality=80, optimize=True)
            compressed_bytes = out_buf.getvalue()
    except HTTPException:
        raise
    except (UnidentifiedImageError, OSError, ValueError) as exc:
        raise HTTPException(
            status_code=400,
            detail="Could not read the uploaded plant image.",
        ) from exc

    return types.Part.from_bytes(
        data=compressed_bytes,
        mime_type="image/jpeg",
    )


def _normalize_history_items(items: List[Dict[str, Any]]) -> List[Dict[str, str]]:
    """Sanitize and bound conversation history to the latest relevant turns."""
    cleaned: List[Dict[str, str]] = []
    for item in items:
        if not isinstance(item, dict):
            continue
        role = str(item.get("role") or "").strip().lower()
        if role not in {"user", "assistant"}:
            continue
        raw_text = item.get("text") if "text" in item else item.get("message")
        text = re.sub(r"\s+", " ", str(raw_text or "")).strip()
        if not text:
            continue
        cleaned.append(
            {
                "role": role,
                "text": text[:MAX_CHAT_HISTORY_CHAR_LEN],
            }
        )
    return cleaned[-MAX_CHAT_HISTORY_MESSAGES:]


def _load_recent_chat_history_from_db(
    user_id: str,
    limit: int = MAX_CHAT_HISTORY_MESSAGES,
) -> List[Dict[str, str]]:
    """Load the latest chronological chat turns for user_id from MongoDB."""
    try:
        docs = list(
            db.farm_chat_messages.find({"userId": user_id})
            .sort([("timestamp", -1), ("_id", -1)])
            .limit(limit)
        )
        docs.reverse()
        return _normalize_history_items(docs)
    except PyMongoError:
        logger.warning("Recent chat history fallback lookup failed")
        return []


def _resolve_chat_history(raw_history: str, user_id: str) -> List[Dict[str, str]]:
    """Parse client-provided follow-up history or fall back to user's MongoDB history."""
    text = (raw_history or "").strip()
    if text and text != "[]":
        try:
            parsed = json.loads(text)
            if isinstance(parsed, list):
                normalized = _normalize_history_items(parsed)
                if normalized:
                    return normalized
        except (ValueError, TypeError):
            logger.warning("Ignoring malformed client chat history JSON")
    return _load_recent_chat_history_from_db(user_id)


def _serialize_chat_timestamp(ts: Any) -> Optional[str]:
    if isinstance(ts, datetime):
        if ts.tzinfo is None:
            ts = ts.replace(tzinfo=timezone.utc)
        return ts.isoformat()
    if ts is not None:
        return str(ts)
    return None


@app.get("/farm-diary/chat/history/{user_id}")
def get_farm_chat_history(
    user_id: str,
    limit: int = 100,
    x_user_id: Optional[str] = Header(default=None, alias="X-User-Id"),
):
    """Fetch chronological permanent AI chat history for the logged-in farmer."""
    clean_user_id, _ = _authorize_farmer_request(user_id, x_user_id)
    safe_limit = max(1, min(int(limit or 100), 200))

    try:
        records = list(
            db.farm_chat_messages.find({"userId": clean_user_id})
            .sort([("timestamp", 1), ("_id", 1)])
            .limit(safe_limit)
        )
        messages = []
        for record in records:
            if not isinstance(record, dict):
                continue
            messages.append(
                {
                    "id": str(record.get("_id", "")),
                    "userId": record.get("userId", clean_user_id),
                    "role": record.get("role", "assistant"),
                    "message": record.get("message", ""),
                    "hasImage": bool(record.get("hasImage", False)),
                    "timestamp": _serialize_chat_timestamp(record.get("timestamp")),
                }
            )
        return {
            "success": True,
            "userId": clean_user_id,
            "count": len(messages),
            "messages": messages,
        }
    except PyMongoError as exc:
        logger.exception("Farm chat history fetch failed")
        raise HTTPException(
            status_code=503,
            detail="Could not load chat history.",
        ) from exc


@app.delete("/farm-diary/chat/history/{user_id}")
def clear_farm_chat_history(
    user_id: str,
    x_user_id: Optional[str] = Header(default=None, alias="X-User-Id"),
):
    """Delete only the logged-in farmer's permanent AI chat history."""
    clean_user_id, _ = _authorize_farmer_request(user_id, x_user_id)

    try:
        result = db.farm_chat_messages.delete_many({"userId": clean_user_id})
        return {
            "success": True,
            "userId": clean_user_id,
            "deletedCount": int(getattr(result, "deleted_count", 0) or 0),
        }
    except PyMongoError as exc:
        logger.exception("Farm chat history clear failed")
        raise HTTPException(
            status_code=503,
            detail="Could not clear chat history.",
        ) from exc


@app.post("/farm-diary/chat")
async def farm_diary_chat(
    userId: str = Form(...),
    message: str = Form(""),
    language: str = Form("en"),
    history: str = Form("[]"),
    requestId: Optional[str] = Form(None),
    image: Optional[UploadFile] = File(None),
    x_user_id: Optional[str] = Header(default=None, alias="X-User-Id"),
):
    """Answer farmer text and plant-photo questions in Hybrid mode with permanent history."""
    if not GEMINI_API_KEY or gemini_client is None:
        raise HTTPException(
            status_code=503,
            detail="Gemini AI service is not configured on the backend."
        )

    clean_user_id, _ = _authorize_farmer_request(userId, x_user_id)

    cleaned_message = message.strip() if isinstance(message, str) else ""
    lang_code = "mr" if isinstance(language, str) and language.strip().lower().startswith("mr") else "en"
    raw_history = history if isinstance(history, str) else "[]"
    clean_request_id = (
        requestId.strip() if isinstance(requestId, str) and requestId.strip() else ""
    )
    upload_image = image if (image is not None and hasattr(image, "read")) else None

    if not cleaned_message and upload_image is None:
        raise HTTPException(
            status_code=400,
            detail="Please provide a question or a plant image."
        )

    recent_history = _resolve_chat_history(raw_history, clean_user_id)
    use_personal_context = _should_use_personal_context(
        cleaned_message, recent_history
    )

    farmer_context = ""
    has_personal_context = False
    if use_personal_context:
        farmer_context, has_personal_context = _collect_farmer_chat_context(clean_user_id)
    chat_mode = (
        "personalized" if (use_personal_context and has_personal_context) else "general"
    )

    # Prevent duplicate saves / calls on retried client submissions with same requestId
    if clean_request_id:
        try:
            existing_reply = db.farm_chat_messages.find_one(
                {
                    "userId": clean_user_id,
                    "requestId": clean_request_id,
                    "role": "assistant",
                }
            )
            if existing_reply and str(existing_reply.get("message") or "").strip():
                return {
                    "success": True,
                    "reply": str(existing_reply["message"]).strip(),
                    "language": lang_code,
                    "model": existing_reply.get("model") or GEMINI_MODEL,
                    "mode": chat_mode,
                    "deduplicated": True,
                }
        except PyMongoError:
            logger.warning("Chat deduplication check skipped due to database error")

    image_part = None
    has_image = False
    try:
        if upload_image is not None:
            filename = os.path.basename(upload_image.filename or "")
            extension = os.path.splitext(filename)[1].lower()
            if extension and extension not in {".jpg", ".jpeg", ".png", ".webp"}:
                raise HTTPException(
                    status_code=400,
                    detail="Upload a JPG, JPEG, PNG or WEBP plant photo."
                )

            image_bytes = await upload_image.read()
            if not image_bytes:
                raise HTTPException(
                    status_code=400,
                    detail="The uploaded plant image is empty."
                )

            if len(image_bytes) > MAX_CHAT_IMAGE_BYTES:
                raise HTTPException(
                    status_code=400,
                    detail="Plant image must be smaller than 10 MB."
                )

            image_part = _prepare_chat_image_part(image_bytes)
            has_image = True

        language_instruction = (
            "Respond clearly in natural, farmer-friendly Marathi (मराठी)."
            if lang_code == "mr"
            else "Respond clearly in simple, farmer-friendly English."
        )

        if chat_mode == "personalized":
            mode_instruction = (
                "Operate in Personalized AI Mode using ONLY the provided Farmer Context below because the farmer specifically asked about their own farm, soil, crops, or diary. "
                "Cite only the specific details directly needed to answer their question; do NOT unnecessarily repeat or dump their District, Taluka, Land Area, Budget, NPK, or other personal profile details in every response. "
                "Respect 'Not Available' values and unverified OCR warnings; never invent or auto-correct missing NPK, pH, or soil values."
            )
        elif use_personal_context and not has_personal_context:
            mode_instruction = (
                "Operate in General AI Mode. The farmer asked about their own farm or soil data, but no personal farm details, soil report, crop plan, or diary entries are saved in the system yet. "
                "State briefly that that personal record is not available yet if they asked for it, give helpful general agriculture guidance without requiring profile completion, "
                "and never invent NPK, pH, or soil measurements."
            )
        else:
            mode_instruction = (
                "Operate in General AI Mode. This is a general question, so answer naturally using general agricultural and helpful knowledge. "
                "Do NOT assume, mention, or ask about the farmer's District, Taluka, Land Area, Budget, NPK, Soil Report, Crop Plan, or Farm Diary unless they bring it up."
            )

        system_instruction = (
            "You are a helpful agricultural assistant inside the Daily Farm Diary "
            "of Smart Crop Advisor for farmers in Maharashtra, India. "
            f"{language_instruction} "
            f"{mode_instruction} "
            "Give practical, concise, step-by-step advice on crops, irrigation, "
            "fertilizers, weather care, and visible plant issues. "
            "Guardrails: Do not diagnose a specific disease with certainty from leaf color or text alone, "
            "and never prescribe specific chemical pesticide or fertilizer dosages without verified crop/lab basis. "
            "Instead explain possible causes, safe checks (irrigation, drainage, inspecting leaves/stems), "
            "ask clarifying questions when needed, and suggest uploading a clear plant photo or soil report when helpful. "
            "Never guarantee yields."
        )

        prompt_parts: List[str] = []
        if chat_mode == "personalized" and farmer_context:
            prompt_parts.append(f"Farmer context (personalized mode):\n{farmer_context}")

        if recent_history:
            history_lines = [
                f"{'Farmer' if item['role'] == 'user' else 'Assistant'}: {item['text']}"
                for item in recent_history
            ]
            prompt_parts.append(
                "Recent conversation history (chronological):\n"
                + "\n".join(history_lines)
            )

        if cleaned_message:
            prompt_parts.append(f"Current farmer question: {cleaned_message}")
        else:
            prompt_parts.append(
                "Current farmer question: Please inspect this plant photo, describe any visible issues, "
                "and suggest practical crop care steps."
            )

        contents: List[Any] = ["\n\n".join(prompt_parts)]
        if image_part is not None:
            contents.append(image_part)

        response, used_model, last_exc = _generate_gemini_with_fallback(
            contents,
            temperature=0.4,
            system_instruction=system_instruction,
            timeout_ms=GEMINI_TIMEOUT_MS,
        )

        if response is None:
            logger.error(
                "Gemini API request failed: %s",
                type(last_exc).__name__ if last_exc else "UnknownError",
            )
            raise HTTPException(
                status_code=502,
                detail="AI assistant is temporarily unavailable. Please try again."
            ) from last_exc

        reply_text = (getattr(response, "text", None) or "").strip()
        if not reply_text:
            raise HTTPException(
                status_code=502,
                detail="AI assistant returned an empty response. Please try again."
            )

        stored_user_message = (
            cleaned_message
            if cleaned_message
            else (
                "कृपया या रोपाचा फोटो तपासून सल्ला द्या."
                if lang_code == "mr"
                else "Please inspect this plant photo and advise."
            )
        )[:MAX_STORED_CHAT_MESSAGE_LEN]
        stored_reply_text = reply_text[:MAX_STORED_CHAT_MESSAGE_LEN]

        # Save user and assistant messages only after Gemini succeeds so failed/retried
        # requests never create duplicate or orphan records. Keep monotonic millisecond
        # timestamps so rapid back-to-back turns stay strictly chronological in MongoDB.
        try:
            user_ts = datetime.now(timezone.utc)
            last_doc = db.farm_chat_messages.find_one(
                {"userId": clean_user_id},
                sort=[("timestamp", -1), ("_id", -1)],
            )
            last_ts = last_doc.get("timestamp") if isinstance(last_doc, dict) else None
            if isinstance(last_ts, datetime):
                if last_ts.tzinfo is None:
                    last_ts = last_ts.replace(tzinfo=timezone.utc)
                if user_ts <= last_ts + timedelta(milliseconds=1):
                    user_ts = last_ts + timedelta(milliseconds=2)
            assistant_ts = user_ts + timedelta(milliseconds=1)

            user_doc: Dict[str, Any] = {
                "userId": clean_user_id,
                "role": "user",
                "message": stored_user_message,
                "hasImage": has_image,
                "language": lang_code,
                "timestamp": user_ts,
            }
            assistant_doc: Dict[str, Any] = {
                "userId": clean_user_id,
                "role": "assistant",
                "message": stored_reply_text,
                "hasImage": False,
                "language": lang_code,
                "model": used_model,
                "mode": chat_mode,
                "timestamp": assistant_ts,
            }
            if clean_request_id:
                user_doc["requestId"] = clean_request_id
                assistant_doc["requestId"] = clean_request_id

            db.farm_chat_messages.insert_one(user_doc)
            db.farm_chat_messages.insert_one(assistant_doc)
        except PyMongoError:
            logger.exception("Failed to save chat turn to farm_chat_messages")

        return {
            "success": True,
            "reply": reply_text,
            "language": lang_code,
            "model": used_model,
            "mode": chat_mode,
        }

    finally:
        if upload_image is not None:
            await upload_image.close()


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(
        "main:app",
        host=os.getenv("BACKEND_HOST", "0.0.0.0"),
        port=int(os.getenv("PORT") or os.getenv("BACKEND_PORT", "8002")),
    )

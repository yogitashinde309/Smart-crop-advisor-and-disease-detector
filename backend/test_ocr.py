
from pathlib import Path
from PIL import Image, ImageOps, ImageFilter
import pytesseract
import re

pytesseract.pytesseract.tesseract_cmd = (
    r"C:\Program Files\Tesseract-OCR\tesseract.exe"
)

IMAGE_PATHS = [
    Path("ocr_test/soil_report.png"),
    Path("ocr_test/sample_google.png"),
]

REFERENCE_WIDTH = 926
REFERENCE_HEIGHT = 791

ROWS = [
    ("Soil pH", 56, 76, "ph"),
    ("Buffer pH", 76, 94, "blank"),
    ("Phosphorus (P)", 94, 113, "number"),
    ("Potassium (K)", 113, 131, "number"),
    ("Calcium (Ca)", 131, 149, "number"),
    ("Magnesium (Mg)", 149, 167, "number"),
    ("Sulfur (S)", 167, 185, "number"),
    ("Boron (B)", 185, 203, "number"),
    ("Copper (Cu)", 203, 221, "number"),
    ("Iron (Fe)", 221, 239, "number"),
    ("Manganese (Mn)", 239, 257, "number"),
    ("Zinc (Zn)", 257, 275, "number"),
    ("Sodium (Na)", 275, 294, "number"),
    ("Soluble Salts", 294, 312, "blank"),
    ("Organic Matter", 312, 330, "organic"),
    ("Nitrate Nitrogen", 330, 349, "blank"),
]

DEBUG_ROOT = Path("ocr_debug_rows")
DEBUG_ROOT.mkdir(exist_ok=True)


def clean_number(text):
    match = re.search(r"\d+(?:\.\d+)?", text)
    return match.group(0) if match else None


def correct_ph(text):
    text = text.strip()

    # Keep a decimal value if OCR detected it.
    match = re.search(r"\b\d{1,2}\.\d+\b", text)
    if match:
        value = float(match.group())
        return match.group() if 0 <= value <= 14 else None

    # A two-digit reading such as 66 may mean 6.6,
    # but it must be verified against the report.
    digits = re.sub(r"\D", "", text)
    if len(digits) == 2:
        candidate = float(digits[0] + "." + digits[1])
        if 0 <= candidate <= 14:
            return f"{candidate:.1f}"

    return None


def fixed_layout_ocr(image, debug_dir):
    """Use only for the original report layout."""
    width, height = image.size

    x1 = round(211 * width / REFERENCE_WIDTH)
    x2 = round(319 * width / REFERENCE_WIDTH)

    results = {}

    for index, (label, y1, y2, kind) in enumerate(ROWS, start=1):
        top = round(y1 * height / REFERENCE_HEIGHT)
        bottom = round(y2 * height / REFERENCE_HEIGHT)

        crop = image.crop((x1, top, x2, bottom))
        processed = ImageOps.autocontrast(
            ImageOps.grayscale(crop)
        )
        processed = processed.resize(
            (max(1, processed.width * 5),
             max(1, processed.height * 5))
        )
        processed = processed.filter(ImageFilter.SHARPEN)

        processed.save(debug_dir / f"{index:02d}_processed.png")

        config = (
            "--psm 13 -c tessedit_char_whitelist=0123456789."
            if kind == "ph"
            else "--psm 7 -c tessedit_char_whitelist=0123456789.%"
        )

        raw = pytesseract.image_to_string(
            processed, config=config
        ).strip()

        if kind == "ph":
            value = correct_ph(raw)
        elif kind == "organic":
            match = re.search(r"\d+(?:\.\d+)?\s*%", raw)
            value = match.group().replace(" ", "") if match else None
        elif kind == "blank":
            value = raw if raw else None
        else:
            value = clean_number(raw)

        results[label] = {
            "value": value,
            "raw_ocr": raw,
            "method": "fixed-layout",
        }

    return results


def full_page_ocr(image):
    """Read only values found on the same line as their labels."""
    gray = ImageOps.autocontrast(ImageOps.grayscale(image))
    gray = gray.resize((gray.width * 2, gray.height * 2))

    text = pytesseract.image_to_string(
        gray, config="--psm 6"
    )

    print("\nFULL PAGE OCR TEXT:")
    print(text)

    lines = [line.strip() for line in text.splitlines() if line.strip()]
    results = {
        "Soil pH": None,
        "Phosphorus (P)": None,
        "Potassium (K)": None,
        "Nitrate Nitrogen": None,
    }

    # Avoid numbers from comments, recommendations, or unrelated text.
    ignored_words = (
        "comment", "recommend", "fertilizer", "apply ",
        "spring", "summer", "acre", "yield", "lbs"
    )

    for line in lines:
        low = line.lower()

        if any(word in low for word in ignored_words):
            continue

        # pH: require a soil-pH label and value on the same line.
        if re.search(r"\bsoil\s*pH\b", line, re.I):
            if not re.search(r"\bbuffer\s*pH\b", line, re.I):
                tail = re.split(r"\bsoil\s*pH\b", line, flags=re.I)[-1]
                nums = re.findall(r"\d{1,2}(?:\.\d+)?", tail)
                for item in nums:
                    try:
                        n = float(item)
                        if 0 <= n <= 14:
                            results["Soil pH"] = item
                            break
                    except ValueError:
                        pass

        # Phosphorus: value must be on its own labelled row.
        if re.search(r"\bphosphorus\b", low):
            tail = re.split(r"\bphosphorus\b", line, flags=re.I)[-1]
            nums = re.findall(r"\d+(?:\.\d+)?", tail)
            if nums:
                results["Phosphorus (P)"] = nums[0]

        # Potassium: value must be on its own labelled row.
        if re.search(r"\bpotassium\b", low):
            tail = re.split(r"\bpotassium\b", line, flags=re.I)[-1]
            nums = re.findall(r"\d+(?:\.\d+)?", tail)
            if nums:
                results["Potassium (K)"] = nums[0]

        # Only accept nitrogen if a nitrogen label and number share a row.
        # A sentence saying "not available" must remain missing.
        if re.search(r"\b(nitrate nitrogen|available nitrogen|nitrogen)\b", low):
            if "not available" in low or "no nitrogen" in low:
                continue
            if "nitrogen value" in low:
                continue

            tail = re.split(
                r"\b(nitrate nitrogen|available nitrogen|nitrogen)\b",
                line, maxsplit=1, flags=re.I
            )[-1]

            nums = re.findall(r"\d+(?:\.\d+)?", tail)
            if nums:
                results["Nitrate Nitrogen"] = nums[0]

    return {
        label: {
            "value": value,
            "raw_ocr": "same-line label match" if value else "",
            "method": "full-page",
        }
        for label, value in results.items()
    }


def process_image(path):
    print("\n" + "=" * 55)
    print("TESTING:", path)
    print("=" * 55)

    if not path.exists():
        print("IMAGE NOT FOUND:", path.resolve())
        return

    image = Image.open(path).convert("RGB")
    width, height = image.size
    ratio = width / height

    debug_dir = DEBUG_ROOT / path.stem
    debug_dir.mkdir(parents=True, exist_ok=True)

    print(f"Image size: {width} x {height}")

    # Select fixed coordinates only when the image ratio closely
    # matches the original report. Other layouts use full-page OCR.
    original_ratio = REFERENCE_WIDTH / REFERENCE_HEIGHT

    if abs(ratio - original_ratio) < 0.035:
        results = fixed_layout_ocr(image, debug_dir)
        print("OCR METHOD: fixed-layout")
    else:
        results = full_page_ocr(image)
        print("OCR METHOD: full-page")

    print("\n======= EXTRACTED VALUES =======")
    for label, item in results.items():
        value = item["value"]
        display = value if value is not None else "REVIEW REQUIRED"
        print(f"{label}: {display} (raw: {item['raw_ocr']!r})")

    print("\nIMPORTANT: Compare values with the original report.")
    print("Do not save unverified OCR values to the database.")


def main():
    for path in IMAGE_PATHS:
        process_image(path)


if __name__ == "__main__":
    main()

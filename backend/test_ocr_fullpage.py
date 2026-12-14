from pathlib import Path
from PIL import Image, ImageOps
import pytesseract

pytesseract.pytesseract.tesseract_cmd = (
    r"C:\Program Files\Tesseract-OCR\tesseract.exe"
)

IMAGE_PATHS = [
    Path("ocr_test/soil_report.png"),
    Path("ocr_test/sample_google.png"),
]

OUTPUT_DIR = Path("ocr_fullpage_debug")
OUTPUT_DIR.mkdir(exist_ok=True)


def prepare_image(image):
    image = ImageOps.exif_transpose(image).convert("RGB")
    gray = ImageOps.grayscale(image)
    gray = ImageOps.autocontrast(gray)

    # Enlarge for OCR while preserving the whole page; no fixed coordinates.
    scale = max(2, min(3, 2200 // max(gray.width, 1)))
    gray = gray.resize(
        (gray.width * scale, gray.height * scale),
        Image.Resampling.LANCZOS,
    )
    return gray


def main():
    for path in IMAGE_PATHS:
        print("\n" + "=" * 70)
        print("FULL-PAGE OCR:", path)
        print("=" * 70)

        if not path.exists():
            print("IMAGE NOT FOUND:", path)
            continue

        try:
            with Image.open(path) as source:
                image = prepare_image(source)
        except Exception as exc:
            print("Could not open image:", exc)
            continue

        image.save(OUTPUT_DIR / f"{path.stem}_processed.png")

        for psm in (6, 11):
            config = f"--oem 3 --psm {psm}"
            text = pytesseract.image_to_string(image, config=config)

            output_file = OUTPUT_DIR / f"{path.stem}_psm{psm}.txt"
            output_file.write_text(text, encoding="utf-8")

            print(f"\n--- OCR TEXT USING PSM {psm} ---")
            print(text.strip() or "[No text detected]")
            print("Saved text to:", output_file.resolve())

    print("\nDiagnostic files saved in:", OUTPUT_DIR.resolve())
    print(
        "\nNOTE: This is a diagnostic full-page OCR test. "
        "It does not automatically verify extracted values."
    )


if __name__ == "__main__":
    main()


from pathlib import Path
from PIL import Image
from main import extract_soil_report_values

images = [
    Path("ocr_test/soil_report.png"),
    Path("ocr_test/sample_google.png"),
]

for path in images:
    print("\n" + "=" * 55)
    print("Testing:", path)

    if not path.exists():
        print("IMAGE NOT FOUND")
        continue

    try:
        with Image.open(path) as image:
            values = extract_soil_report_values(image.copy())

        print("\nEXTRACTED VALUES:")
        for key, value in values.items():
            print(f"{key}: {value}")

    except Exception as error:
        print("TEST ERROR:", repr(error))


from deep_translator import GoogleTranslator

try:
    result = GoogleTranslator(
        source="en",
        target="mr"
    ).translate(
        "A possible plant health issue was detected. "
        "Confirm with a local agricultural expert before treatment."
    )

    print("MARATHI TRANSLATION:", result)

except Exception as e:
    print("TRANSLATION ERROR:", repr(e))

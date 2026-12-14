
import os
import requests
from dotenv import load_dotenv

load_dotenv()

api_key = os.getenv("PLANT_ID_API_KEY")

if not api_key:
    print("ERROR: API key .env file madhye sapadli nahi.")
else:
    url = "https://api.plant.id/v3/usage_info"
    headers = {"Api-Key": api_key}

    try:
        response = requests.get(url, headers=headers, timeout=30)
        print("Status Code:", response.status_code)

        if response.ok:
            print("Plant.id API connection successful!")
            print("Usage information:", response.json())
        else:
            print("API error:", response.text[:500])

    except requests.RequestException as error:
        print("Connection error:", error)

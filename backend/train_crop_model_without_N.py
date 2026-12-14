
import pandas as pd
import joblib
from pathlib import Path
from sklearn.ensemble import RandomForestClassifier
from sklearn.model_selection import train_test_split
from sklearn.metrics import accuracy_score

BASE_DIR = Path(__file__).resolve().parent
DATASET_PATH = BASE_DIR / "dataset" / "Crop_recommendation.csv"

df = pd.read_csv(DATASET_PATH)

features = [
    "P", "K", "temperature",
    "humidity", "ph", "rainfall"
]

X = df[features]
y = df["label"]

X_train, X_test, y_train, y_test = train_test_split(
    X, y,
    test_size=0.2,
    random_state=42,
    stratify=y
)

model = RandomForestClassifier(
    n_estimators=200,
    random_state=42,
    class_weight="balanced"
)

model.fit(X_train, y_train)

predictions = model.predict(X_test)
accuracy = accuracy_score(y_test, predictions)

print(f"Model Accuracy without N: {accuracy * 100:.2f}%")

MODEL_PATH = BASE_DIR / "crop_recommendation_model_without_N.pkl"

joblib.dump(
    {"model": model, "features": features},
    MODEL_PATH
)

print("Model saved successfully!")
print(f"Saved location: {MODEL_PATH}")

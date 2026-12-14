FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

WORKDIR /app/backend

# Install Tesseract OCR binary & English traineddata for soil report OCR
RUN apt-get update && apt-get install -y --no-install-recommends \
    tesseract-ocr \
    tesseract-ocr-eng \
    && rm -rf /var/lib/apt/lists/*

COPY backend/requirements.txt ./requirements.txt
RUN pip install --upgrade pip && pip install --no-cache-dir -r requirements.txt

# Copy backend code and runtime Random Forest / class metadata files
COPY backend/main.py ./main.py
COPY backend/crop_recommendation_model.pkl ./crop_recommendation_model.pkl
COPY backend/crop_recommendation_model_without_N.pkl ./crop_recommendation_model_without_N.pkl
COPY backend/disease_classes.json ./disease_classes.json

EXPOSE 8002

CMD ["sh", "-c", "uvicorn main:app --host 0.0.0.0 --port ${PORT:-8002} --workers 1"]


import pandas as pd

# Dataset file path
file_path = "dataset/Crop_recommendation.csv"

# Read CSV file
df = pd.read_csv(file_path)

# Display basic information
print("\nDataset loaded successfully!")
print("\nFirst 5 rows:")
print(df.head())

print("\nDataset shape:")
print(df.shape)

print("\nColumn names:")
print(df.columns.tolist())

print("\nMissing values:")
print(df.isnull().sum())
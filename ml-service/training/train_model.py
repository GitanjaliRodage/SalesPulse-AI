"""
Trains the SalesPulse AI lead conversion model.

Usage:
    python -m training.train_model --rows 3000 --seed 42

Outputs:
    dataset/leads_sample.csv                 reproducible synthetic dataset
    models/lead_scoring_pipeline.joblib      scikit-learn pipeline
    models/model_metadata.json               metrics and training metadata
"""

from __future__ import annotations

import argparse
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

import joblib
import numpy as np
import pandas as pd
from sklearn.compose import ColumnTransformer
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import (
    accuracy_score,
    f1_score,
    precision_score,
    recall_score,
    roc_auc_score,
)
from sklearn.model_selection import train_test_split
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import OneHotEncoder, StandardScaler

BASE_DIR = Path(__file__).resolve().parents[1]
DATASET_DIR = BASE_DIR / "dataset"
MODEL_DIR = BASE_DIR / "models"

NUMERIC_FEATURES = [
    "number_of_employees",
    "annual_revenue",
    "website_visits",
    "email_opens",
    "days_since_last_activity",
    "email_opt_out",
]

CATEGORICAL_FEATURES = [
    "lead_source",
    "industry",
    "status",
    "rating",
    "title",
    "country",
]

LEAD_SOURCES = ["Web", "Referral", "Partner", "Event", "Advertisement", "Cold Call", "Other"]
INDUSTRIES = ["Technology", "Financial Services", "Manufacturing", "Healthcare", "Retail", "Education", "Other"]
STATUSES = ["New", "Working - Contacted", "Nurturing", "Qualified", "Unqualified"]
RATINGS = ["Hot", "Warm", "Cold", ""]
TITLES = ["CEO", "VP Sales", "Sales Manager", "Marketing Manager", "Operations Director", "Individual Contributor", ""]
COUNTRIES = ["United States", "Canada", "United Kingdom", "Germany", "India", "Australia", "Other"]

MODEL_VERSION = "salespulse-logreg-v1"


def generate_dataset(rows: int, seed: int) -> pd.DataFrame:
    rng = np.random.default_rng(seed)

    lead_source = rng.choice(LEAD_SOURCES, size=rows, p=[0.24, 0.18, 0.12, 0.12, 0.14, 0.14, 0.06])
    industry = rng.choice(INDUSTRIES, size=rows, p=[0.28, 0.16, 0.14, 0.14, 0.12, 0.08, 0.08])
    status = rng.choice(STATUSES, size=rows, p=[0.3, 0.24, 0.18, 0.16, 0.12])
    rating = rng.choice(RATINGS, size=rows, p=[0.18, 0.34, 0.36, 0.12])
    title = rng.choice(TITLES, size=rows, p=[0.08, 0.14, 0.2, 0.16, 0.14, 0.2, 0.08])
    country = rng.choice(COUNTRIES, size=rows, p=[0.46, 0.1, 0.12, 0.09, 0.12, 0.06, 0.05])

    number_of_employees = np.round(np.clip(rng.lognormal(mean=4.6, sigma=1.2, size=rows), 1, 50000)).astype(int)
    annual_revenue = np.clip(
        number_of_employees * rng.lognormal(mean=11.2, sigma=0.8, size=rows),
        0,
        2_000_000_000,
    )
    annual_revenue = np.round(annual_revenue, 0)

    source_visit_mean = np.select(
        [
            np.isin(lead_source, ["Web", "Referral"]),
            np.isin(lead_source, ["Partner", "Event"]),
            np.isin(lead_source, ["Advertisement", "Cold Call"]),
        ],
        [11.0, 7.0, 3.0],
        default=5.0,
    )
    website_visits = rng.poisson(lam=source_visit_mean)
    email_opens = rng.poisson(lam=np.clip(source_visit_mean * 0.65, 0.5, 20))
    days_since_last_activity = np.round(np.clip(rng.exponential(scale=18.0, size=rows), 0, 180)).astype(int)
    email_opt_out = rng.random(rows) < 0.28

    def indicator(values: np.ndarray, target: str) -> np.ndarray:
        return (values == target).astype(float)

    log_employees = np.log1p(number_of_employees)
    log_revenue = np.log1p(annual_revenue)

    latent = (
        -2.15
        + 1.35 * indicator(lead_source, "Web")
        + 1.55 * indicator(lead_source, "Referral")
        + 0.8 * indicator(lead_source, "Partner")
        + 0.35 * indicator(lead_source, "Event")
        - 0.15 * indicator(lead_source, "Advertisement")
        - 1.1 * indicator(lead_source, "Cold Call")
        + 1.75 * indicator(rating, "Hot")
        + 0.65 * indicator(rating, "Warm")
        - 0.9 * indicator(rating, "Cold")
        + 1.35 * indicator(status, "Qualified")
        + 0.55 * indicator(status, "Working - Contacted")
        + 0.15 * indicator(status, "Nurturing")
        - 1.4 * indicator(status, "Unqualified")
        + 0.55 * indicator(title, "CEO")
        + 0.4 * indicator(title, "VP Sales")
        + 0.3 * indicator(title, "Sales Manager")
        + 0.55 * indicator(industry, "Technology")
        + 0.15 * indicator(industry, "Financial Services")
        + 0.85 * np.minimum(website_visits, 15) / 5.0
        + 0.7 * np.minimum(email_opens, 12) / 4.0
        - 0.95 * np.minimum(days_since_last_activity, 120) / 30.0
        + 0.32 * (log_employees - 4.6)
        + 0.18 * (log_revenue - 11.2)
        - 1.25 * email_opt_out
        + 0.35 * indicator(country, "United States")
        + 0.2 * indicator(country, "Canada")
        + rng.normal(0, 0.75, size=rows)
    )
    conversion_probability = 1.0 / (1.0 + np.exp(-latent))
    converted = (rng.random(rows) < conversion_probability).astype(int)

    return pd.DataFrame(
        {
            "lead_id": [f"LEAD-{index + 1:05d}" for index in range(rows)],
            "lead_source": lead_source,
            "industry": industry,
            "status": status,
            "rating": rating,
            "title": title,
            "country": country,
            "number_of_employees": number_of_employees,
            "annual_revenue": annual_revenue,
            "website_visits": website_visits,
            "email_opens": email_opens,
            "days_since_last_activity": days_since_last_activity,
            "email_opt_out": email_opt_out.astype(int),
            "converted": converted,
        }
    )


def build_pipeline() -> Pipeline:
    preprocessor = ColumnTransformer(
        transformers=[
            ("num", StandardScaler(), NUMERIC_FEATURES),
            ("cat", OneHotEncoder(handle_unknown="ignore", sparse_output=False), CATEGORICAL_FEATURES),
        ],
        remainder="drop",
    )
    classifier = LogisticRegression(
        max_iter=3000,
        class_weight="balanced",
        solver="lbfgs",
        random_state=42,
    )
    return Pipeline([("preprocessor", preprocessor), ("classifier", classifier)])


def train(rows: int, seed: int) -> dict:
    DATASET_DIR.mkdir(parents=True, exist_ok=True)
    MODEL_DIR.mkdir(parents=True, exist_ok=True)

    dataset = generate_dataset(rows=rows, seed=seed)
    dataset_path = DATASET_DIR / "leads_sample.csv"
    dataset.to_csv(dataset_path, index=False)

    features = dataset[CATEGORICAL_FEATURES + NUMERIC_FEATURES]
    target = dataset["converted"]

    x_train, x_test, y_train, y_test = train_test_split(
        features,
        target,
        test_size=0.25,
        random_state=seed,
        stratify=target,
    )

    pipeline = build_pipeline()
    pipeline.fit(x_train, y_train)

    probabilities = pipeline.predict_proba(x_test)[:, 1]
    predictions = (probabilities >= 0.5).astype(int)
    metrics = {
        "accuracy": round(float(accuracy_score(y_test, predictions)), 4),
        "roc_auc": round(float(roc_auc_score(y_test, probabilities)), 4),
        "precision": round(float(precision_score(y_test, predictions, zero_division=0)), 4),
        "recall": round(float(recall_score(y_test, predictions, zero_division=0)), 4),
        "f1": round(float(f1_score(y_test, predictions, zero_division=0)), 4),
    }

    model_path = MODEL_DIR / "lead_scoring_pipeline.joblib"
    joblib.dump(pipeline, model_path, compress=3)

    metadata = {
        "model_version": MODEL_VERSION,
        "trained_at": datetime.now(timezone.utc).isoformat(),
        "training_rows": int(rows),
        "test_rows": int(len(x_test)),
        "positive_rate": round(float(dataset["converted"].mean()), 4),
        "seed": seed,
        "features": {
            "categorical": CATEGORICAL_FEATURES,
            "numeric": NUMERIC_FEATURES,
        },
        "classification_thresholds": {"hot": 70, "warm": 40},
        "metrics": metrics,
    }
    (MODEL_DIR / "model_metadata.json").write_text(
        json.dumps(metadata, indent=2),
        encoding="utf-8",
    )

    print(f"Dataset written to {dataset_path} ({len(dataset)} rows)")
    print(f"Model written to {model_path}")
    print("Metrics:")
    for name, value in metrics.items():
        print(f"  {name}: {value}")
    print(f"Positive rate: {metadata['positive_rate']:.2%}")
    return metadata


def main() -> int:
    parser = argparse.ArgumentParser(description="Train the SalesPulse AI lead conversion model.")
    parser.add_argument("--rows", type=int, default=3000, help="Number of synthetic rows to generate.")
    parser.add_argument("--seed", type=int, default=42, help="Random seed for reproducibility.")
    args = parser.parse_args()

    if args.rows < 200:
        print("Use at least 200 rows so the train/test split stays meaningful.", file=sys.stderr)
        return 1

    metadata = train(rows=args.rows, seed=args.seed)
    if metadata["metrics"]["roc_auc"] < 0.65:
        print("Warning: ROC AUC is below 0.65; inspect feature generation.", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

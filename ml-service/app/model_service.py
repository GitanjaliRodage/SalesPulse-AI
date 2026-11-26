from __future__ import annotations

import json
import math
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from threading import Lock
from typing import Any

import joblib
import pandas as pd

BASE_DIR = Path(__file__).resolve().parents[1]
MODEL_PATH = BASE_DIR / "models" / "lead_scoring_pipeline.joblib"
METADATA_PATH = BASE_DIR / "models" / "model_metadata.json"

HOT_THRESHOLD = 70.0
WARM_THRESHOLD = 40.0
HEURISTIC_MODEL_VERSION = "heuristic-fallback-v1"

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

NUMERIC_LABELS = {
    "number_of_employees": "Company size",
    "annual_revenue": "Annual revenue",
    "website_visits": "Website visits",
    "email_opens": "Email opens",
    "days_since_last_activity": "Days since last activity",
    "email_opt_out": "Email opt-out",
}

CATEGORICAL_LABELS = {
    "lead_source": "Lead source",
    "industry": "Industry",
    "status": "Lead status",
    "rating": "Rating",
    "title": "Job title",
    "country": "Country",
}


@dataclass
class ModelBundle:
    pipeline: Any
    metadata: dict[str, Any]
    feature_labels: list[str]


_bundle: ModelBundle | None = None
_bundle_error: str | None = None
_lock = Lock()


def load_bundle(force: bool = False) -> ModelBundle | None:
    """Loads and caches the trained pipeline. Returns None when unavailable."""
    global _bundle, _bundle_error
    if _bundle is not None and not force:
        return _bundle
    if _bundle_error is not None and not force:
        return None

    with _lock:
        if _bundle is not None and not force:
            return _bundle
        if not MODEL_PATH.exists():
            _bundle_error = f"Model artifact not found at {MODEL_PATH}"
            return None
        try:
            pipeline = joblib.load(MODEL_PATH)
            metadata: dict[str, Any] = {}
            if METADATA_PATH.exists():
                metadata = json.loads(METADATA_PATH.read_text(encoding="utf-8"))
            preprocessor = pipeline.named_steps["preprocessor"]
            feature_names = list(preprocessor.get_feature_names_out())
            labels = [human_label(name) for name in feature_names]
            _bundle = ModelBundle(pipeline=pipeline, metadata=metadata, feature_labels=labels)
            _bundle_error = None
            return _bundle
        except Exception as exc:  # pragma: no cover - defensive guard
            _bundle_error = f"Unable to load model: {exc}"
            return None


def bundle_error() -> str | None:
    return _bundle_error


def prepare_frame(payload: dict[str, Any]) -> pd.DataFrame:
    row = {name: payload.get(name, "") for name in CATEGORICAL_FEATURES}
    for name in NUMERIC_FEATURES:
        value = payload.get(name, 0)
        if name == "email_opt_out":
            row[name] = 1 if bool(value) else 0
        else:
            row[name] = float(value or 0)
    return pd.DataFrame([row], columns=CATEGORICAL_FEATURES + NUMERIC_FEATURES)


def human_label(feature_name: str) -> str:
    if feature_name.startswith("num__"):
        key = feature_name[len("num__") :]
        return NUMERIC_LABELS.get(key, key.replace("_", " ").title())
    if feature_name.startswith("cat__"):
        remainder = feature_name[len("cat__") :]
        for key in CATEGORICAL_FEATURES:
            prefix = f"{key}_"
            if remainder.startswith(prefix):
                category = remainder[len(prefix) :].replace("_", " ").strip()
                label = CATEGORICAL_LABELS.get(key, key.replace("_", " ").title())
                return f"{label}: {category or 'Unknown'}"
        return remainder.replace("_", " ").title()
    return feature_name.replace("_", " ").title()


def classify(probability: float) -> str:
    if probability >= HOT_THRESHOLD:
        return "Hot"
    if probability >= WARM_THRESHOLD:
        return "Warm"
    return "Cold"


def model_version(bundle: ModelBundle | None) -> str:
    if bundle is None:
        return HEURISTIC_MODEL_VERSION
    return str(bundle.metadata.get("model_version", "salespulse-logreg-v1"))


def explain(bundle: ModelBundle, frame: pd.DataFrame, limit: int = 5) -> list[dict[str, Any]]:
    preprocessor = bundle.pipeline.named_steps["preprocessor"]
    classifier = bundle.pipeline.named_steps["classifier"]
    transformed = preprocessor.transform(frame)
    if hasattr(transformed, "toarray"):
        transformed = transformed.toarray()
    vector = transformed[0]
    coefficients = classifier.coef_[0]
    contributions = [float(value) * float(coefficient) for value, coefficient in zip(vector, coefficients)]

    pairs = list(zip(bundle.feature_labels, contributions))
    pairs.sort(key=lambda item: abs(item[1]), reverse=True)
    top = [item for item in pairs[:limit] if abs(item[1]) > 1e-9]
    total = sum(abs(value) for _, value in top)
    if total == 0:
        return []

    factors: list[dict[str, Any]] = []
    for label, contribution in top:
        impact = round(contribution / total * 100, 2)
        factors.append({"factor": label, "impact": impact})
    return factors


def build_reasons(probability: float, factors: list[dict[str, Any]], source_label: str) -> list[str]:
    if probability >= HOT_THRESHOLD:
        summary = "High conversion likelihood: this lead clears the Hot threshold."
    elif probability >= WARM_THRESHOLD:
        summary = "Moderate conversion likelihood: this lead sits in the Warm tier."
    else:
        summary = "Low conversion likelihood: this lead currently trends Cold."

    reasons = [summary]
    positive = [factor for factor in factors if factor["impact"] > 0][:2]
    negative = [factor for factor in factors if factor["impact"] < 0][:2]
    for factor in positive:
        reasons.append(f"Strong signal — {factor['factor']} (+{factor['impact']:.1f}% relative influence).")
    for factor in negative:
        reasons.append(f"Risk signal — {factor['factor']} ({factor['impact']:.1f}% relative influence).")
    if len(reasons) == 1:
        reasons.append("Prediction driven by the overall profile; no single dominant factor.")
    reasons.append(f"Scored by {source_label}.")
    return reasons


def heuristic_prediction(payload: dict[str, Any]) -> dict[str, Any]:
    """Transparent fallback that keeps scoring available without the trained artifact."""
    lead_source = str(payload.get("lead_source") or "").strip().lower()
    rating = str(payload.get("rating") or "").strip().lower()
    status = str(payload.get("status") or "").strip().lower()
    website_visits = float(payload.get("website_visits") or 0)
    email_opens = float(payload.get("email_opens") or 0)
    days_since = float(payload.get("days_since_last_activity") or 0)
    employees = float(payload.get("number_of_employees") or 0)
    revenue = float(payload.get("annual_revenue") or 0)
    opt_out = bool(payload.get("email_opt_out"))

    score = 32.0
    factors: list[dict[str, Any]] = []

    source_weights = {
        "web": 14.0,
        "referral": 16.0,
        "partner": 10.0,
        "event": 7.0,
        "advertisement": 4.0,
        "cold call": -6.0,
        "other": 0.0,
    }
    source_score = source_weights.get(lead_source, 2.0)
    score += source_score
    factors.append({"factor": f"Lead source: {payload.get('lead_source') or 'Unknown'}", "impact": source_score})

    rating_score = {"hot": 18.0, "warm": 8.0, "cold": -8.0}.get(rating, 0.0)
    score += rating_score
    factors.append({"factor": f"Rating: {payload.get('rating') or 'Unknown'}", "impact": rating_score})

    status_score = {
        "qualified": 15.0,
        "working - contacted": 7.0,
        "nurturing": 2.0,
        "unqualified": -12.0,
    }.get(status, 0.0)
    score += status_score
    factors.append({"factor": f"Lead status: {payload.get('status') or 'Unknown'}", "impact": status_score})

    visits_score = min(16.0, website_visits * 1.2)
    score += visits_score
    factors.append({"factor": "Website visits", "impact": visits_score})

    opens_score = min(12.0, email_opens * 0.9)
    score += opens_score
    factors.append({"factor": "Email opens", "impact": opens_score})

    recency_score = max(-14.0, min(8.0, 8.0 - days_since * 0.25))
    score += recency_score
    factors.append({"factor": "Days since last activity", "impact": recency_score})

    size_score = min(6.0, math.log1p(max(employees, 0)) * 0.9)
    score += size_score
    factors.append({"factor": "Company size", "impact": size_score})

    revenue_score = min(6.0, math.log1p(max(revenue, 0)) * 0.25)
    score += revenue_score
    factors.append({"factor": "Annual revenue", "impact": revenue_score})

    if opt_out:
        score -= 10.0
        factors.append({"factor": "Email opt-out", "impact": -10.0})

    probability = max(2.0, min(98.0, round(score, 1)))
    total = sum(abs(factor["impact"]) for factor in factors) or 1.0
    normalized = [
        {
            "factor": factor["factor"],
            "impact": round(factor["impact"] / total * 100, 2),
        }
        for factor in factors
    ]
    normalized.sort(key=lambda factor: abs(factor["impact"]), reverse=True)
    normalized = normalized[:5]

    return {
        "conversion_probability": probability,
        "classification": classify(probability),
        "confidence": 55.0,
        "model_version": HEURISTIC_MODEL_VERSION,
        "reasons": build_reasons(probability, normalized, "the heuristic fallback"),
        "top_factors": normalized,
    }


def predict(payload: dict[str, Any]) -> dict[str, Any]:
    bundle = load_bundle()
    if bundle is None:
        return heuristic_prediction(payload)

    frame = prepare_frame(payload)
    probabilities = bundle.pipeline.predict_proba(frame)[0]
    converted = float(probabilities[1]) if len(probabilities) > 1 else float(probabilities[0])
    probability = round(converted * 100.0, 2)
    factors = explain(bundle, frame)
    confidence = round(max(converted, 1.0 - converted) * 100.0, 2)
    version = model_version(bundle)
    return {
        "conversion_probability": probability,
        "classification": classify(probability),
        "confidence": max(50.0, min(99.0, confidence)),
        "model_version": version,
        "reasons": build_reasons(probability, factors, f"model {version}"),
        "top_factors": factors,
    }


def model_info() -> dict[str, Any]:
    bundle = load_bundle()
    metadata = bundle.metadata if bundle is not None else {}
    return {
        "model_loaded": bundle is not None,
        "model_version": model_version(bundle),
        "trained_at": metadata.get("trained_at"),
        "training_rows": metadata.get("training_rows"),
        "metrics": metadata.get("metrics", {}),
        "classification_thresholds": {"hot": HOT_THRESHOLD, "warm": WARM_THRESHOLD},
    }


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()

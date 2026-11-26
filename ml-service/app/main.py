from __future__ import annotations

import logging

from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware

from . import __version__
from .model_service import bundle_error, model_info, predict
from .schemas import (
    HealthResponse,
    LeadFeatures,
    ModelInfoResponse,
    PredictionResponse,
)

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s")
LOGGER = logging.getLogger("salespulse.ml")

app = FastAPI(
    title="SalesPulse AI Lead Scoring API",
    description=(
        "Serves explainable lead conversion predictions for the SalesPulse AI Salesforce app. "
        "The service returns conversion probability, Hot/Warm/Cold classification, confidence, "
        "natural-language reasons and signed factor contributions."
    ),
    version=__version__,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["GET", "POST"],
    allow_headers=["*"],
)


@app.get("/", include_in_schema=False)
def root() -> dict[str, str]:
    return {"service": "salespulse-ai-lead-scoring", "docs": "/docs", "health": "/health"}


@app.get("/health", response_model=HealthResponse)
def health() -> HealthResponse:
    info = model_info()
    if not info["model_loaded"]:
        LOGGER.warning("Health check: model not loaded (%s)", bundle_error())
    return HealthResponse(
        status="ok",
        model_loaded=bool(info["model_loaded"]),
        model_version=str(info["model_version"]),
    )


@app.get("/model-info", response_model=ModelInfoResponse)
def get_model_info() -> ModelInfoResponse:
    return ModelInfoResponse(**model_info())


@app.post("/predict", response_model=PredictionResponse)
def score_lead(payload: LeadFeatures) -> PredictionResponse:
    try:
        result = predict(payload.model_dump())
    except Exception as exc:  # pragma: no cover - defensive guard
        LOGGER.exception("Prediction failed")
        raise HTTPException(status_code=500, detail=f"Prediction failed: {exc}") from exc

    LOGGER.info(
        "Scored lead %s: %.2f%% (%s, %s)",
        payload.lead_id or "anonymous",
        result["conversion_probability"],
        result["classification"],
        result["model_version"],
    )
    return PredictionResponse(**result)

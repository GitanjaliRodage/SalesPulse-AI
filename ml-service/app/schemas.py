from __future__ import annotations

from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator


class LeadFeatures(BaseModel):
    """Feature payload mirrored by SalesPulse AI's Apex callout."""

    model_config = ConfigDict(extra="ignore", str_strip_whitespace=True)

    lead_id: str | None = None
    lead_source: str = ""
    industry: str = ""
    status: str = ""
    rating: str = ""
    title: str = ""
    country: str = ""
    number_of_employees: float = 0
    annual_revenue: float = 0
    website_visits: float = 0
    email_opens: float = 0
    days_since_last_activity: float = 0
    email_opt_out: bool = False

    @field_validator(
        "number_of_employees",
        "annual_revenue",
        "website_visits",
        "email_opens",
        "days_since_last_activity",
        mode="before",
    )
    @classmethod
    def default_missing_numbers(cls, value: object) -> object:
        if value is None or value == "":
            return 0
        return value

    @field_validator(
        "number_of_employees",
        "annual_revenue",
        "website_visits",
        "email_opens",
        "days_since_last_activity",
    )
    @classmethod
    def clamp_non_negative(cls, value: float) -> float:
        return max(0.0, float(value))


class Factor(BaseModel):
    factor: str
    impact: float


class PredictionResponse(BaseModel):
    conversion_probability: float = Field(ge=0, le=100)
    classification: Literal["Hot", "Warm", "Cold"]
    confidence: float = Field(ge=0, le=100)
    model_version: str
    reasons: list[str]
    top_factors: list[Factor]


class HealthResponse(BaseModel):
    status: Literal["ok"]
    model_loaded: bool
    model_version: str


class ModelInfoResponse(BaseModel):
    model_loaded: bool
    model_version: str
    trained_at: str | None = None
    training_rows: int | None = None
    metrics: dict[str, float] = Field(default_factory=dict)
    classification_thresholds: dict[str, float] = Field(default_factory=dict)

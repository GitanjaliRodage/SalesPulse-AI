from __future__ import annotations

from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)

STRONG_LEAD = {
    "lead_id": "00Q-strong",
    "lead_source": "Web",
    "industry": "Technology",
    "status": "Qualified",
    "rating": "Hot",
    "title": "VP Sales",
    "country": "United States",
    "number_of_employees": 850,
    "annual_revenue": 42000000,
    "website_visits": 24,
    "email_opens": 18,
    "days_since_last_activity": 1,
    "email_opt_out": False,
}

WEAK_LEAD = {
    "lead_id": "00Q-weak",
    "lead_source": "Cold Call",
    "industry": "Other",
    "status": "Unqualified",
    "rating": "Cold",
    "title": "Individual Contributor",
    "country": "Other",
    "number_of_employees": 3,
    "annual_revenue": 50000,
    "website_visits": 0,
    "email_opens": 0,
    "days_since_last_activity": 150,
    "email_opt_out": True,
}


def test_health_endpoint() -> None:
    response = client.get("/health")
    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "ok"
    assert isinstance(body["model_loaded"], bool)
    assert body["model_version"]


def test_model_info_endpoint() -> None:
    response = client.get("/model-info")
    assert response.status_code == 200
    body = response.json()
    assert body["classification_thresholds"] == {"hot": 70.0, "warm": 40.0}
    assert isinstance(body["model_loaded"], bool)


def test_predict_strong_lead() -> None:
    response = client.post("/predict", json=STRONG_LEAD)
    assert response.status_code == 200
    body = response.json()

    assert 0 <= body["conversion_probability"] <= 100
    assert body["classification"] in {"Hot", "Warm", "Cold"}
    assert body["classification"] in {"Hot", "Warm"}
    assert 0 <= body["confidence"] <= 100
    assert body["model_version"]
    assert len(body["reasons"]) >= 1
    assert len(body["top_factors"]) >= 1
    for factor in body["top_factors"]:
        assert isinstance(factor["factor"], str)
        assert isinstance(factor["impact"], (int, float))


def test_predict_weak_lead() -> None:
    response = client.post("/predict", json=WEAK_LEAD)
    assert response.status_code == 200
    body = response.json()
    assert body["classification"] == "Cold"
    assert body["conversion_probability"] < 40


def test_predict_defaults_missing_fields() -> None:
    response = client.post("/predict", json={})
    assert response.status_code == 200
    body = response.json()
    assert body["classification"] in {"Hot", "Warm", "Cold"}
    assert 0 <= body["conversion_probability"] <= 100


def test_invalid_numeric_payload_is_rejected() -> None:
    payload = dict(STRONG_LEAD)
    payload["website_visits"] = "many"
    response = client.post("/predict", json=payload)
    assert response.status_code == 422

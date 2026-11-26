# SalesPulse AI

**Intelligent Sales & Lead Management System** — an explainable AI lead-scoring, follow-up automation, revenue-forecasting and customer-360 solution built on Salesforce DX with a Python FastAPI / scikit-learn model service.

![Status](https://img.shields.io/badge/Salesforce%20metadata-source%20complete-0B3D91)
![Status](https://img.shields.io/badge/ML%20service-tested%20%C2%B7%206%20passing-056B3E)
![Status](https://img.shields.io/badge/Apex%20validation-27%2F27%20tests%20%C2%B7%2088.03%25-0B3D91)

---

## What it does

| Capability | Implementation |
| --- | --- |
| AI lead conversion scoring | FastAPI + scikit-learn logistic pipeline; Apex callout through a Named Credential; deterministic heuristic fallback |
| Explainability | Per-lead reasons and signed top-factor contributions returned by the model and stored on every `Lead_Score__c` record |
| Lead prioritisation | `AI Lead Console` LWC with SOQL filters, SOSL global search, score bars, detail panel and re-score action |
| Automated follow-ups | Trigger-driven tasks, `Follow_Up_History__c` audit trail, SLA tracking, overdue reminders, invocable Apex for Flows |
| Hot-lead alerting | Record-triggered Flow creates a high-priority task without duplicate open alerts |
| Lead routing | Record-triggered Flow assigns new leads to the `SalesPulse Leads` queue |
| Revenue forecasting | 15-point monthly trend (12 lookback + 3 forecast) in Apex; confidence bands persisted to `Sales_Forecast__c` |
| Executive dashboard | `SalesPulse Dashboard` LWC: KPIs, source mix, funnel and AI classification mix |
| Forecast board | `Forecast Board` LWC: trajectory chart, confidence bands, top performers, persisted rows |
| Follow-up centre | `Follow-Up Center` LWC: create, filter and complete follow-ups; overdue/SLA indicators |
| Customer 360 | `Customer 360` LWC on Account: health score, contacts, opportunities, follow-ups and activity |
| Security | System-mode data access with class-level sharing, boundary `Security.stripInaccessible`, Named Credential callouts, no hard-coded secrets or URLs |
| Test suite | 7 Apex test classes + 6 passing Python API tests |

---

## Repository layout

```text
SalesPulse AI/
├─ force-app/main/default/
│  ├─ applications/          SalesPulse_AI Lightning app
│  ├─ classes/               Apex services, controllers, queueable/batch/schedulers, tests
│  ├─ flows/                 Lead_Auto_Assign, Hot_Lead_Alert
│  ├─ layouts/               Custom-object layouts
│  ├─ lwc/                   leadScoreCard, leadConsole, salesDashboard,
│  │                         forecastBoard, followUpCenter, customer360
│  ├─ objects/               Lead_Score__c, Sales_Forecast__c, Follow_Up_History__c,
│  │                         SalesPulse_Settings__c + standard-object AI fields
│  ├─ permissionsets/        SalesPulse_AI_User
│  ├─ queues/                SalesPulse_Leads
│  ├─ reports/SalesPulse_AI/ AI Lead Scoring Overview, AI Pipeline and Forecast
│  ├─ tabs/                  Custom-object and LWC tabs
│  └─ triggers/              LeadTrigger, OpportunityTrigger
├─ ml-service/
│  ├─ app/                   FastAPI app, Pydantic schemas, model service
│  ├─ dataset/               leads_sample.csv (3,000 reproducible rows)
│  ├─ models/                trained joblib pipeline + metrics metadata
│  ├─ tests/                 6 API tests
│  └─ training/              train_model.py (synthetic data + training)
├─ config/project-scratch-def.json
├─ scripts/                  create/deploy org, seed demo data, train/run/test ML
├─ sfdx-project.json
└─ README.md
```

---

## Architecture

```mermaid
flowchart LR
    subgraph Salesforce
        UI[Lightning app + 6 LWCs]
        TRG[Lead / Opportunity triggers]
        APEX[Apex services<br/>scoring · follow-ups · forecast · controllers]
        OBJ[(Custom objects<br/>Lead_Score__c · Sales_Forecast__c<br/>Follow_Up_History__c · Settings)]
        FLOW[Flows<br/>auto-assign · hot alert]
        NC[Named Credential<br/>SalesPulse_ML]
        UI --> APEX
        TRG --> APEX
        FLOW --> OBJ
        APEX --> OBJ
        APEX --> NC
    end
    subgraph ML Service
        API[FastAPI /predict]
        MODEL[scikit-learn pipeline<br/>joblib artifact]
        API --> MODEL
    end
    NC -- HTTPS/HTTP --> API
    TEST[Training script] --> MODEL
    TEST --> DATA[(leads_sample.csv)]
```

The Apex layer never calls the ML host directly: the endpoint is `callout:SalesPulse_ML/predict`, so the host and authentication live in the Named Credential. If the callout is disabled or fails, `LeadScoringService` returns a transparent, deterministic fallback and labels the record **Heuristic Fallback**.

### AI lead scoring sequence

```mermaid
sequenceDiagram
    participant U as User / automation
    participant T as LeadTrigger
    participant Q as LeadScoringQueueable
    participant S as LeadScoringService
    participant ML as FastAPI service
    participant DB as Salesforce data
    U->>T: Lead created or AI-relevant field changed
    T->>Q: enqueue lead Ids (no callout in trigger context)
    Q->>S: scoreLead(leadId)
    S->>S: load lead with WITH SYSTEM_MODE
    S->>ML: POST /predict (feature JSON)
    ML-->>S: probability, class, confidence, reasons, factors
    S->>DB: insert Lead_Score__c, update Lead AI fields
    Note over S: On callout failure, heuristic fallback is persisted
```

---

## Data model

```mermaid
erDiagram
    LEAD ||--o{ LEAD_SCORE : "has history"
    LEAD ||--o{ FOLLOW_UP_HISTORY : "has follow-ups"
    LEAD ||--o| LEAD_SCORE : "current score"
    ACCOUNT ||--o{ OPPORTUNITY : "owns"
    ACCOUNT ||--o{ FOLLOW_UP_HISTORY : "account context"
    OPPORTUNITY ||--o{ FOLLOW_UP_HISTORY : "opportunity context"
    CONTACT ||--o{ FOLLOW_UP_HISTORY : "contact context"

    LEAD {
        decimal AI_Score__c
        decimal AI_Conversion_Probability__c
        picklist AI_Classification__c "Hot/Warm/Cold"
        text AI_Score_Source__c
        datetime AI_Last_Scored__c
        text AI_Score_Reason__c
        text AI_Model_Version__c
        decimal Website_Visits__c
        decimal Email_Opens__c
        decimal Days_Since_Last_Activity__c
        datetime Next_Follow_Up__c
    }
    LEAD_SCORE {
        lookup Lead__c
        decimal Probability__c
        picklist Classification__c
        decimal Confidence__c
        text Reason__c
        text Top_Factors__c
        text Model_Version__c
        text Score_Source__c
        datetime Scored_At__c
        boolean Is_Current__c
        text Lead_Status_At_Score__c
        decimal Scoring_Duration_Ms__c
    }
    FOLLOW_UP_HISTORY {
        lookup Lead__c
        lookup Account__c
        lookup Opportunity__c
        lookup Contact__c
        lookup Assigned_To__c
        picklist Action_Type__c
        picklist Channel__c
        picklist Status__c
        text Outcome__c
        datetime Follow_Up_Date__c
        datetime Completed_At__c
        text Notes__c
        boolean Auto_Generated__c
        text Task_Id__c
        decimal Days_Overdue__c
        datetime Last_Reminder_Sent__c
        decimal Reminder_Count__c
        lookup Lead_Score__c
    }
    SALES_FORECAST {
        text External_Id__c "unique"
        date Forecast_Month__c
        picklist Forecast_Type__c
        currency Predicted_Revenue__c
        currency Actual_Revenue__c
        currency Lower_Bound__c
        currency Upper_Bound__c
        decimal Confidence__c
        decimal Opportunity_Count__c
        decimal Won_Count__c
        text Model_Version__c
        datetime Generated_At__c
        text Notes__c
        currency Forecast_Variance__c "formula"
    }
    OPPORTUNITY {
        decimal AI_Win_Probability__c
        picklist AI_Forecast_Category__c
        datetime AI_Last_Synced__c
        text AI_Insight__c
    }
    ACCOUNT {
        decimal Health_Score__c
        date Customer_Since__c
        datetime Last_Interaction__c
    }
```

`SalesPulse_Settings__c` is a hierarchy custom setting that centralises the ML toggle, Named Credential name, timeout, auto-scoring flag, follow-up SLA, hot/warm thresholds, forecast lookback and model label. Missing values fall back to safe defaults in `SalesPulseConfig`.

---

## ML service

### Contract

`POST /predict`

Request:

```json
{
  "lead_id": "00Q...",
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
  "email_opt_out": false
}
```

Response:

```json
{
  "conversion_probability": 100.0,
  "classification": "Hot",
  "confidence": 99.0,
  "model_version": "salespulse-logreg-v1",
  "reasons": [
    "High conversion likelihood: this lead clears the Hot threshold.",
    "Strong signal — Website visits (+34.0% relative influence).",
    "Strong signal — Email opens (+26.2% relative influence).",
    "Scored by model salespulse-logreg-v1."
  ],
  "top_factors": [
    { "factor": "Website visits", "impact": 33.96 },
    { "factor": "Email opens", "impact": 26.17 }
  ]
}
```

- Thresholds: **Hot ≥ 70**, **Warm ≥ 40**, otherwise **Cold**.
- `impact` is a signed relative contribution: positive factors push toward conversion, negative factors push away. The returned top factors are normalised so their absolute impacts sum to 100.
- `confidence` is the model's certainty in the predicted conversion outcome (50–99).
- `GET /health` and `GET /model-info` expose readiness, version, metrics and thresholds.

### Training results (this workspace)

```text
Rows: 3,000 synthetic leads (reproducible seed 42)
Train/test: 75% / 25%, stratified
Accuracy:  0.7907
ROC AUC:   0.8864
Precision: 0.9005
Recall:    0.7734
F1:        0.8321
```

The training script writes `dataset/leads_sample.csv`, `models/lead_scoring_pipeline.joblib` and `models/model_metadata.json`. The model is a `ColumnTransformer` (one-hot categorical + standard-scaled numeric) feeding a class-balanced logistic regression, which makes factor contributions directly explainable.

---

## Quick start

### 1. Prerequisites

- Salesforce CLI (`sf`) authenticated to a Dev Hub: `sf org login web`
- A scratch org / sandbox with Leads, Opportunities and Accounts enabled
- Python 3.11+ (this workspace used 3.14.6)
- PowerShell 5.1+ on Windows (scripts are PowerShell; the commands are easy to translate to bash)

### 2. Create and deploy

```powershell
./scripts/create-scratch-org.ps1 -Alias SalesPulseScratch
# or, for an existing org:
./scripts/deploy.ps1 -TargetOrg MyOrgAlias
sf org assign permset --name SalesPulse_AI_User --target-org MyOrgAlias
```

`deploy.ps1` runs the seven Apex test classes by default. Use `-SkipTests` only for a quick metadata-only deploy.

### 3. Train and run the ML service

```powershell
python -m venv ml-service/.venv
ml-service/.venv/Scripts/python.exe -m pip install -r ml-service/requirements.txt
./scripts/train-ml.ps1 -Rows 3000 -Seed 42
./scripts/run-ml.ps1 -Port 8000
```

Open `http://127.0.0.1:8000/docs` for interactive API documentation and `http://127.0.0.1:8000/health` for readiness.

### 4. Connect Salesforce to the service

Create a **Legacy Named Credential** in Setup:

| Field | Value |
| --- | --- |
| Label | `SalesPulse ML` |
| Name | `SalesPulse_ML` |
| URL | `http://127.0.0.1:8000` for local development (use HTTPS in shared/production orgs) |
| Identity Type | `Anonymous` |
| Authentication | `No Authentication` for a local, unauthenticated service |

The Apex endpoint is `callout:SalesPulse_ML/predict`; no URL or credential is stored in code. For a shared org, terminate TLS in front of the service (reverse proxy or container ingress) and add authentication at that layer.

> **Note:** If the Named Credential is not created, AI scoring remains available through the clearly labelled heuristic fallback. The dashboard and console continue to work.

### 5. Configure thresholds and automation

Create the org-level `SalesPulse Settings` custom setting (`SalesPulse_Settings__c`) and set:

```text
ML_Service_Enabled__c         = true
Named_Credential__c           = SalesPulse_ML
Request_Timeout_Ms__c         = 8000
Auto_Scoring_on_Lead_Change__c = true
Follow_Up_SLA_Hours__c        = 24
Hot_Lead_Threshold__c         = 70
Warm_Lead_Threshold__c        = 40
Forecast_Lookback_Months__c   = 12
Model_Version__c              = salespulse-lead-conversion-v1
```

Schedule the jobs from Anonymous Apex:

```apex
System.schedule('SalesPulse Nightly Lead Scoring', '0 0 2 * * ?', new LeadScoringScheduler());
System.schedule('SalesPulse Follow-Up Reminders', '0 0 8 * * ?', new FollowUpScheduler());
```

### 6. Seed demo data (optional)

```powershell
sf apex run --file scripts/seed-demo-data.apex --target-org MyOrgAlias
```

The script creates 5 accounts, 12 leads, 9 opportunities and 4 follow-ups, and disables live ML callouts so the fallback path is exercised. Re-running it is safe: it exits if the demo accounts already exist.

### 7. Open the app

```powershell
sf org open --target-org MyOrgAlias
```

Choose **SalesPulse AI** from the App Launcher. For a record-page demo, add the **Lead Score Card** component to a Lead Lightning record page and **Customer 360** to an Account record page.

---

## Security design

- Apex services use system-mode SOQL/DML while classes remain `with sharing`, so record access is still governed by sharing on user-facing entry points.
- `Security.stripInaccessible` is applied to SOSL/search results at the controller boundary.
- Automation writes are performed in system mode to remain reliable for owned records.
- The callout target is a Named Credential API name validated against `[A-Za-z0-9_]+`; no user input reaches the endpoint string.
- No secrets, org URLs or API keys exist in the repository.
- The permission set grants only the objects/fields/Apex classes the app needs; delete is denied on most objects.
- Flows perform queue assignment and task creation with the running user's sharing rules.

---

## Testing and verification status

### Verified in this workspace

```text
Salesforce validation: sf project deploy validate --source-dir force-app --target-org SalesPulseOrg --test-level RunLocalTests
  - Status: success (0 failures)
  - Apex tests: 27/27 passed
  - Coverage: 88.03% (1211 locations, 145 uncovered; requirement 75%)
ML service: 6 tests passed
  - health and model-info
  - strong lead → Hot/Warm
  - weak lead → Cold
  - missing-field defaults
  - invalid numeric payload → HTTP 422
Training: ROC AUC 0.8864, accuracy 0.7907
```

### Validation only; not deployed

A source deployment was not performed. The metadata compiled and all local tests passed during validation; run `scripts/deploy.ps1` or your normal pipeline to deploy to a target org. Remaining environment-specific setup:

- Actual metadata deployment to the target org
- Flow activation and queue assignment confirmation
- Named Credential creation and end-to-end callout
- Manual record-page checks for LWC components and report/dashboard fields
- LWC Jest tests are not included

The validation badge reflects a successful `sf project deploy validate` only, not a deployment.

---

## Key implementation notes and known limitations

- **Local ML over HTTP**: Salesforce Named Credentials normally require HTTPS. For a local demo, use a tunneling/reverse-proxy HTTPS endpoint or run the service behind TLS; the current README uses `http://127.0.0.1:8000` for simplicity. Adjust the Named Credential URL to your HTTPS endpoint for any shared org.
- **Named Credential is intentionally not committed**: its URL/identity are environment-specific. Create it manually as described above.
- **Report folder**: reports deploy inside `SalesPulse_AI/`; report fields reference the custom AI fields. The LWC dashboards are the primary visual layer.
- **Forecast model**: the Apex trend is deliberately simple and explainable. It is not a substitute for the Python model; it keeps the forecast board resilient when the external service is unavailable.
- **Confidence semantics**: the Python service reports model certainty; the Apex heuristic reports a conservative 55–80 band. Both are normalised to 0–100.
- **Bulk safety**: the trigger only enqueues; scoring runs asynchronously. The batch is limited to 50 leads per scope and uses callouts. The queueable respects the org's queueable limit.
- **Formula fields**: `Days_Overdue__c` and `Forecast_Variance__c` are read-only; permission sets mark them non-editable.
- **Tests and callouts**: Apex tests use `LeadScoringService.endpointOverride` and disable ML/auto-scoring through the test factory; no live callouts occur in tests.

---

## Roadmap

- Add Jest tests for the six LWCs and a GitHub Actions pipeline that runs Python tests and `sf project deploy validate`.
- Add a custom report type for `Follow_Up_History__c` and a native Salesforce dashboard on top of the included reports.
- Add model monitoring (prediction drift, calibration) and a retraining job.
- Add OAuth/mTLS in front of the ML service for shared environments.
- Add a Lead conversion workflow that promotes the current score to the converted Account/Opportunity.

---

## License

MIT for the source code and documentation. The synthetic dataset is generated locally and contains no real customer data.

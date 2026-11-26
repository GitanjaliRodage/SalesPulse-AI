param(
    [int]$Port = 8000
)

$ErrorActionPreference = "Stop"
$serviceRoot = Join-Path $PSScriptRoot "..\ml-service"
$python = Join-Path $serviceRoot ".venv\Scripts\python.exe"
$model = Join-Path $serviceRoot "models\lead_scoring_pipeline.joblib"

if (-not (Test-Path -LiteralPath $python)) {
    Write-Error "Python virtual environment not found at $python. See ml-service/README.md for setup."
}

if (-not (Test-Path -LiteralPath $model)) {
    Write-Host "No trained model found. Training one now..." -ForegroundColor Yellow
    & "$PSScriptRoot\train-ml.ps1"
}

Push-Location $serviceRoot
try {
    Write-Host "Starting SalesPulse AI ML service on http://127.0.0.1:$Port (Ctrl+C to stop)..." -ForegroundColor Cyan
    & $python -m uvicorn app.main:app --host 127.0.0.1 --port $Port --reload
} finally {
    Pop-Location
}

param(
    [int]$Rows = 3000,
    [int]$Seed = 42
)

$ErrorActionPreference = "Stop"
$serviceRoot = Join-Path $PSScriptRoot "..\ml-service"
$python = Join-Path $serviceRoot ".venv\Scripts\python.exe"

if (-not (Test-Path -LiteralPath $python)) {
    Write-Error "Python virtual environment not found at $python. Create it with: python -m venv ml-service\.venv; ml-service\.venv\Scripts\python.exe -m pip install -r ml-service\requirements.txt"
}

Push-Location $serviceRoot
try {
    & $python "training\train_model.py" --rows $Rows --seed $Seed
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Training failed."
    }
    Write-Host "Model and dataset refreshed." -ForegroundColor Green
} finally {
    Pop-Location
}

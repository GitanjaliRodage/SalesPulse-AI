$ErrorActionPreference = "Stop"
$serviceRoot = Join-Path $PSScriptRoot "..\ml-service"
$python = Join-Path $serviceRoot ".venv\Scripts\python.exe"

if (-not (Test-Path -LiteralPath $python)) {
    Write-Error "Python virtual environment not found at $python. See ml-service/README.md for setup."
}

Push-Location $serviceRoot
try {
    & $python -m pytest
    if ($LASTEXITCODE -ne 0) {
        Write-Error "ML tests failed."
    }
    Write-Host "ML tests passed." -ForegroundColor Green
} finally {
    Pop-Location
}

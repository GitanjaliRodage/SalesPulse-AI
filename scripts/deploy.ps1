param(
    [Parameter(Mandatory = $true)]
    [string]$TargetOrg,
    [switch]$SkipTests
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command sf -ErrorAction SilentlyContinue)) {
    Write-Error "Salesforce CLI (sf) is not installed. Install it from https://developer.salesforce.com/tools/salesforcecli and authenticate with 'sf org login web'."
}

$testClasses = @(
    "LeadScoringServiceTest",
    "LeadAutomationTest",
    "FollowUpServiceTest",
    "SalesForecastServiceTest",
    "AnalyticsControllerTest",
    "LeadConsoleControllerTest",
    "Customer360ControllerTest"
) -join ","

$arguments = @(
    "project", "deploy", "start",
    "--source-dir", "force-app",
    "--target-org", $TargetOrg,
    "--wait", "30"
)

if (-not $SkipTests) {
    $arguments += @("--test-level", "RunSpecifiedTests", "--tests", $testClasses)
}

Write-Host "Deploying force-app to $TargetOrg..." -ForegroundColor Cyan
& sf @arguments

if ($LASTEXITCODE -ne 0) {
    Write-Error "Deployment failed. Review the output above."
}

Write-Host "Deployment finished successfully." -ForegroundColor Green

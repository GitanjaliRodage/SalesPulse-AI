param(
    [string]$Alias = "SalesPulseScratch",
    [int]$DurationDays = 30
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command sf -ErrorAction SilentlyContinue)) {
    Write-Error "Salesforce CLI (sf) is not installed. Install it from https://developer.salesforce.com/tools/salesforcecli and run 'sf org login web' first."
}

Write-Host "Creating scratch org '$Alias' from config/project-scratch-def.json..." -ForegroundColor Cyan
sf org create scratch --definition-file config/project-scratch-def.json --alias $Alias --duration-days $DurationDays --set-default

Write-Host "Deploying SalesPulse AI metadata..." -ForegroundColor Cyan
& "$PSScriptRoot\deploy.ps1" -TargetOrg $Alias

Write-Host "Assigning the SalesPulse AI User permission set..." -ForegroundColor Cyan
sf org assign permset --name SalesPulse_AI_User --target-org $Alias

Write-Host ""
Write-Host "Scratch org ready." -ForegroundColor Green
Write-Host "Open it with: sf org open --target-org $Alias"
Write-Host "Then configure the SalesPulse_ML Named Credential and create the SalesPulse Settings custom setting."

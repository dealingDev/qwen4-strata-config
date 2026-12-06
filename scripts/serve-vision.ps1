# Foreground Strata serve with the vision-enabled run config.
# Parameterized copy of the working launcher's serve step. DO NOT close this window:
# foreground serve dies with its terminal.
#
# Usage:
#   .\serve-vision.ps1                          # defaults: our config name, 127.0.0.1:8081, key 'local'
#   .\serve-vision.ps1 -ConfigPath 'C:\path\strata-....json' -Port 8081 -ApiKey 'local'
param(
  [string]$ConfigPath = (Join-Path $env:LOCALAPPDATA 'Strata\install\strata-qwen4-35b-a3b-custom-qwen4-ud-iq4-xs-local.json'),
  [int]$Port = 8081,
  [string]$BindHost = '127.0.0.1',
  [string]$ApiKey = 'local',
  [int]$Parallel = 1
)
$ErrorActionPreference = 'Continue'
if (-not (Test-Path -LiteralPath $ConfigPath)) { Write-Host "ERROR: run config not found: $ConfigPath"; Write-Host 'Run config\apply-config.ps1 first (INSTALL.md step 4).'; exit 1 }
if (-not (Get-Command strata -ErrorAction SilentlyContinue)) { Write-Host 'ERROR: strata not on PATH. Install Strata and reopen the terminal.'; exit 1 }
$env:STRATA_API_KEY = $ApiKey
Write-Host "Strata serve on ${BindHost}:$Port, vision settings from config. Ctrl+C stops it. Keep this window OPEN."
strata serve --config $ConfigPath --host $BindHost --port $Port --parallel $Parallel
Write-Host 'serve exited.'

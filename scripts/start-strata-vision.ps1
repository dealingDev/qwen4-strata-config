# Daily launcher: stops other engines, fixes vision keys in the run config (with backup),
# starts serve-vision.ps1 in a NEW window, waits for the engine, probes /health with retries.
# Parameterized copy of the working launcher. Originals on the reference machine are untouched.
#
# WARNING: kills llama-server, 'strata launch' instances, the owner of the port, and
# strata/strata-vision/strata-q4-lite processes. Two engines must never run at once.
#
# Usage:
#   .\start-strata-vision.ps1
#   .\start-strata-vision.ps1 -Port 8081 -ApiKey 'local' -ConfigPath 'C:\...\strata-....json'
param(
  [string]$ConfigPath = (Join-Path $env:LOCALAPPDATA 'Strata\install\strata-qwen4-35b-a3b-custom-qwen4-ud-iq4-xs-local.json'),
  [int]$Port = 8081,
  [string]$ApiKey = 'local',
  [string]$ServeScript = (Join-Path $PSScriptRoot 'serve-vision.ps1'),
  [int]$VisionMaxTokens = 4096,
  [double]$EngineWsGiB = 12,
  [double]$ArenaNeedGiB = 16.25
)
$ErrorActionPreference = 'Continue'
if (-not (Test-Path -LiteralPath $ConfigPath)) { Write-Host "ERROR: run config not found: $ConfigPath"; Write-Host 'Run config\apply-config.ps1 first (INSTALL.md step 4).'; exit 1 }

# RAM pre-check: the expert arena needs ~16.25 GiB AVAILABLE at engine start, else the
# engine falls back to mmap and prompts read ~3x slower (see TROUBLESHOOTING.md).
$os = Get-CimInstance Win32_OperatingSystem
$availGiB = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
Write-Host "RAM available: $availGiB GiB (expert arena needs ~$ArenaNeedGiB GiB)"
if ($availGiB -lt $ArenaNeedGiB) { Write-Host "WARNING: available RAM below arena need - engine may start in mmap mode (~3x slower prompts). Close background apps, then re-run this launcher." }

# vision keys: setup.py owns them and 'strata launch' rewrites them; keep our values.
$raw = [IO.File]::ReadAllText($ConfigPath, [Text.Encoding]::UTF8)
$new = [regex]::Replace($raw, '("max_tokens"\s*:\s*)\d+', ('${1}' + $VisionMaxTokens))
$new = [regex]::Replace($new, '("gpu"\s*:\s*)false', '${1}true')
if ($new -ne $raw) { Copy-Item -LiteralPath $ConfigPath -Destination "$ConfigPath.bak-auto" -Force; [IO.File]::WriteAllText($ConfigPath, $new, (New-Object Text.UTF8Encoding($false))); Write-Host "config fixed: cap $VisionMaxTokens + GPU reader (backup .bak-auto)" } else { Write-Host 'config already correct' }

Get-Process -Name 'llama-server' -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "stopping llama pid $($_.Id)"; Stop-Process -Id $_.Id -Force }
strata launch --stop | Out-Null
Start-Sleep -Seconds 3
$own = (Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue).OwningProcess
foreach ($p in @($own)) { if ($p) { try { Stop-Process -Id $p -Force -ErrorAction Stop } catch { } } }
Get-Process -Name 'strata','strata-vision','strata-q4-lite' -ErrorAction SilentlyContinue | ForEach-Object { Stop-Process -Id $_.Id -Force }
Start-Sleep -Seconds 4

$serveArgs = @('-NoExit', '-File', ('"{0}"' -f $ServeScript), '-ConfigPath', ('"{0}"' -f $ConfigPath), '-Port', "$Port", '-ApiKey', $ApiKey)
Start-Process powershell -ArgumentList $serveArgs

$loaded = $false
for ($i = 0; $i -lt 120; $i++) { $ep = Get-Process -Name 'strata','strata-q4-lite' -ErrorAction SilentlyContinue | Where-Object { $_.WorkingSet64 -gt ($EngineWsGiB * 1GB) }; if ($ep) { $loaded = $true; break }; Start-Sleep -Seconds 3 }
Write-Host "engine loaded: $loaded"
$health = $false
for ($h = 0; $h -lt 40; $h++) {
  try { $null = Invoke-WebRequest -UseBasicParsing "http://127.0.0.1:$Port/health" -TimeoutSec 5; $health = $true; break } catch { Start-Sleep -Seconds 3 }
}
if ($health) { Write-Host 'health: UP' } else { Write-Host "health: down (no answer in ~120 s)" }
Write-Host 'first picture pays ~19 s reader warm-up, then ~0.1 s each'
Write-Host 'verify arena/mmap and commit free: scripts\sanity-check.ps1'

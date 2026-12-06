# One-block health check: /health, /v1/models alias, short inference, engine log
# (arena locked / no mmap), RAM available and commit free. Read-only plus one tiny request.
#
# Usage:
#   .\sanity-check.ps1
#   .\sanity-check.ps1 -BaseUrl 'http://127.0.0.1:8081' -ApiKey 'local'
param(
  [string]$BaseUrl = 'http://127.0.0.1:8081',
  [string]$ApiKey = 'local',
  [string]$LogPath = (Join-Path $env:LOCALAPPDATA 'Strata\install\strata-qwen4-35b-a3b-custom-qwen4-ud-iq4-xs-local.log'),
  [string]$Alias = 'qwen4-local'
)
$ErrorActionPreference = 'Continue'
$problems = @()
function Get-Json([string]$Url, [hashtable]$Headers) {
  $r = Invoke-WebRequest -UseBasicParsing $Url -Headers $Headers -TimeoutSec 15
  return ([Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()) | ConvertFrom-Json)
}

Write-Host '=== 1. /health (no auth)'
try {
  $h = Get-Json "$BaseUrl/health" @{}
  Write-Host ("status={0} loaded={1} max_context={2} images={3} model={4}" -f $h.status, $h.loaded, $h.max_context, $h.images, $h.model)
  if ($h.status -ne 'ok' -or -not $h.loaded) { $problems += 'health: not ok/loaded' }
} catch { $problems += "health: $($_.Exception.Message)"; Write-Host "FAIL: $($_.Exception.Message)" }

Write-Host '=== 2. /v1/models (alias)'
$auth = @{ Authorization = "Bearer $ApiKey" }
try {
  $m = Get-Json "$BaseUrl/v1/models" $auth
  $ids = @($m.data | ForEach-Object { $_.id })
  Write-Host ("ids: {0}" -f ($ids -join ', '))
  if ($ids -notcontains $Alias) { $problems += "alias $Alias not listed" }
} catch { $problems += "models: $($_.Exception.Message)"; Write-Host "FAIL: $($_.Exception.Message)" }

Write-Host '=== 3. short inference (non-stream, effort off, 16 tokens)'
try {
  $body = @{ model = $Alias; messages = @(@{ role = 'user'; content = 'Reply with exactly: OK' }); max_tokens = 16; temperature = 0; reasoning_effort = 'off'; stream = $false } | ConvertTo-Json -Depth 6
  $bytes = [Text.Encoding]::UTF8.GetBytes($body)
  $r = Invoke-WebRequest -UseBasicParsing "$BaseUrl/v1/chat/completions" -Method Post -Headers $auth -ContentType 'application/json' -Body $bytes -TimeoutSec 120
  $j = [Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()) | ConvertFrom-Json
  $content = $j.choices[0].message.content
  Write-Host ("content: {0} | finish: {1} | usage: in={2} out={3}" -f $content, $j.choices[0].finish_reason, $j.usage.prompt_tokens, $j.usage.completion_tokens)
  if (-not $content) { $problems += 'inference: empty content' }
} catch { $problems += "inference: $($_.Exception.Message)"; Write-Host "FAIL: $($_.Exception.Message)" }

Write-Host '=== 4. engine log: arena / mmap (last engine start)'
if (Test-Path -LiteralPath $LogPath) {
  try {
    $fs = [IO.File]::Open($LogPath, 'Open', 'Read', 'ReadWrite')
    $sr = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8)
    $txt = $sr.ReadToEnd(); $sr.Close(); $fs.Close()
    $lines = $txt -split "`r?`n"
    $startIdx = -1
    for ($i = $lines.Count - 1; $i -ge 0; $i--) { if ($lines[$i] -match 'engine started') { $startIdx = $i; break } }
    $block = if ($startIdx -ge 0) { $lines[$startIdx..($lines.Count - 1)] } else { $lines }
    $arena = @($block | Where-Object { $_ -match 'expert arena: locked' })
    $mmap = @($block | Where-Object { $_ -match 'experts via mmap|not enough RAM for the expert arena' })
    $slots = @($block | Where-Object { $_ -match 'expert cache \d+ slots' })
    $loadedLine = @($block | Where-Object { $_ -match 'loaded [\d.]+ GiB at' })
    foreach ($l in $loadedLine) { Write-Host $l }
    foreach ($l in $arena) { Write-Host $l }
    foreach ($l in $slots) { Write-Host $l }
    if ($mmap.Count -gt 0) { foreach ($l in $mmap) { Write-Host "MMAP: $l" }; $problems += 'engine in mmap mode (~3x slower prompts): close background apps, restart launcher' }
    if ($arena.Count -eq 0 -and $mmap.Count -eq 0) { $problems += 'no arena marker found in last start block (engine still loading?)' }
  } catch { $problems += "log: $($_.Exception.Message)"; Write-Host "FAIL: $($_.Exception.Message)" }
} else { $problems += "log not found: $LogPath"; Write-Host "log not found: $LogPath" }

Write-Host '=== 5. memory: available RAM + commit free'
$os = Get-CimInstance Win32_OperatingSystem
$availGiB = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
Write-Host "RAM available: $availGiB GiB"
$mem = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory
$commitFreeGiB = [math]::Round(($mem.CommitLimit - $mem.CommittedBytes) / 1GB, 2)
Write-Host ("commit free: {0} GiB of {1} GiB limit" -f $commitFreeGiB, [math]::Round($mem.CommitLimit / 1GB, 2))
if ($commitFreeGiB -lt 0.5) { $problems += "commit free $commitFreeGiB GiB < 0.5 GiB: stop heavy work, close background apps" }

Write-Host '=== SUMMARY'
if ($problems.Count -eq 0) { Write-Host 'PASS: all checks green'; exit 0 }
foreach ($p in $problems) { Write-Host "PROBLEM: $p" }
exit 1

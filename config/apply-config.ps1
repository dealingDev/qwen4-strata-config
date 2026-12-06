# Generates the real Strata run config from run-config.template.json using local paths.
# Backs up any existing config (.bak-pre-apply-<timestamp>) and prints the rollback command.
# Prerequisite: Strata must already have prepared the model (INSTALL.md step 3), so the
# trunk view, expert profile, pack and engine exist at the default Strata-data locations.
#
# Usage:
#   .\apply-config.ps1 -ModelDir 'D:\models\Qwen4-35B-A3B-GGUF\UD-IQ4_XS'
#   .\apply-config.ps1 -ModelDir '...' -WhatIf        # resolve + validate, write nothing
#   .\apply-config.ps1 -ModelDir '...' -Rollback      # restore the newest .bak-pre-apply-*
param(
  [Parameter(Mandatory = $true)][string]$ModelDir,
  [string]$StrataHome = (Join-Path $env:LOCALAPPDATA 'Strata'),
  [string]$TemplatePath = (Join-Path $PSScriptRoot 'run-config.template.json'),
  [string]$LabelSlug = 'qwen4-ud-iq4-xs-local',
  [switch]$WhatIf,
  [switch]$Rollback
)
$ErrorActionPreference = 'Stop'

$tag = "qwen4-35b-a3b-custom-$LabelSlug"
$configName = "strata-$tag"
$installDir = Join-Path $StrataHome 'install'
$target = Join-Path $installDir "$configName.json"

if ($Rollback) {
  $baks = Get-ChildItem -LiteralPath $installDir -Filter "$configName.json.bak-pre-apply-*" -ErrorAction SilentlyContinue | Sort-Object Name -Descending
  if (-not $baks) { throw "no .bak-pre-apply-* backup found in $installDir" }
  $newest = $baks[0].FullName
  Copy-Item -LiteralPath $newest -Destination $target -Force
  Write-Host "restored: $newest -> $target"
  Write-Host 'restart the server with scripts\start-strata-vision.ps1 to apply'
  return
}

# --- resolve local paths -------------------------------------------------------------
$ModelDir = (Resolve-Path -LiteralPath $ModelDir).Path
$dataDir = Join-Path $StrataHome 'Strata-data'
$packDir = Join-Path $dataDir "packs\$tag"
$preparedDir = Join-Path $dataDir 'models\qwen4-35b-a3b\prepared\UD-IQ4_XS'
$terminalDir = Join-Path $StrataHome 'terminal\current'
$engineRoot = Join-Path $StrataHome 'components\shapes\q4_lite\engine'
$engineDir = Get-ChildItem -LiteralPath $engineRoot -Directory -ErrorAction SilentlyContinue |
  Where-Object { $_.Name -like '*-windows-x86_64-cuda-cuda13' } | Sort-Object Name -Descending | Select-Object -First 1
if (-not $engineDir) { throw "no CUDA13 engine found under $engineRoot - run INSTALL.md step 3 first (strata launch fetches the engine)" }
$engineDir = $engineDir.FullName

# shard 2 (PLE table): byte-identical across quants; two possible local names
$pleCandidates = @(
  (Join-Path $ModelDir 'Qwen4-35B-A3B-UD-IQ4_XS-00002-of-00002.gguf'),
  (Join-Path $ModelDir 'Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf')
)
$ple = $pleCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1

# --- validate prerequisites ----------------------------------------------------------
$required = @(
  @{ Path = (Join-Path $ModelDir 'Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf'); Hint = 'GGUF shard 1 missing: download it (INSTALL.md step 2)' },
  @{ Path = $ple; Hint = 'GGUF shard 2 (PLE table) missing under either name: download it (INSTALL.md step 2)' },
  @{ Path = (Join-Path $ModelDir 'mmproj-BF16.gguf'); Hint = 'mmproj-BF16.gguf missing: download it (INSTALL.md step 2)' },
  @{ Path = (Join-Path $preparedDir 'trunk40-UD-IQ4_XS.gguf'); Hint = 'prepared trunk missing: Strata has not prepared the model yet (INSTALL.md step 3)' },
  @{ Path = (Join-Path $preparedDir 'expert-profile-40x256.bin'); Hint = 'expert profile missing: Strata has not prepared the model yet (INSTALL.md step 3)' },
  @{ Path = (Join-Path $packDir 'tokenizer\vocab.json'); Hint = 'pack tokenizer missing: Strata has not prepared the model yet (INSTALL.md step 3)' },
  @{ Path = (Join-Path $engineDir 'strata.exe'); Hint = 'engine strata.exe missing: run strata update / INSTALL.md step 3' },
  @{ Path = (Join-Path $engineDir 'strata-vision.exe'); Hint = 'vision reader strata-vision.exe missing: run strata update / INSTALL.md step 3' }
)
foreach ($r in $required) {
  if (-not $r.Path -or -not (Test-Path -LiteralPath $r.Path)) { throw $r.Hint }
}

# --- substitute placeholders ---------------------------------------------------------
function Esc([string]$p) { return $p.Replace('\', '\\') }
$raw = [IO.File]::ReadAllText($TemplatePath, [Text.Encoding]::UTF8)
$map = @{
  '{MODEL_DIR}'    = (Esc $ModelDir)
  '{PLE_GGUF}'     = (Esc $ple)
  '{STRATA_HOME}'  = (Esc $StrataHome)
  '{DATA_DIR}'     = (Esc $dataDir)
  '{PACK_DIR}'     = (Esc $packDir)
  '{PREPARED_DIR}' = (Esc $preparedDir)
  '{ENGINE_DIR}'   = (Esc $engineDir)
  '{TERMINAL_DIR}' = (Esc $terminalDir)
  '{INSTALL_DIR}'  = (Esc $installDir)
  '{CONFIG_NAME}'  = $configName
}
foreach ($k in $map.Keys) { $raw = $raw.Replace($k, $map[$k]) }
if ($raw -match '\{[A-Z_]+\}') { throw "unresolved placeholder left in template: $($Matches[0])" }
$null = $raw | ConvertFrom-Json   # validate JSON

Write-Host "target:      $target"
Write-Host "model dir:   $ModelDir"
Write-Host "ple shard:   $ple"
Write-Host "prepared:    $preparedDir"
Write-Host "pack:        $packDir"
Write-Host "engine:      $engineDir"
Write-Host 'JSON valid:  yes'

if ($WhatIf) { Write-Host '-WhatIf: nothing written.'; return }

# --- backup + write ------------------------------------------------------------------
if (Test-Path -LiteralPath $target) {
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
  $bak = "$target.bak-pre-apply-$stamp"
  Copy-Item -LiteralPath $target -Destination $bak -Force
  Write-Host "backup:      $bak"
}
if (-not (Test-Path -LiteralPath $installDir)) { $null = New-Item -ItemType Directory -Path $installDir -Force }
[IO.File]::WriteAllText($target, $raw, (New-Object Text.UTF8Encoding($false)))
Write-Host "written:     $target (UTF-8, no BOM)"
Write-Host ''
Write-Host 'rollback:'
Write-Host "  .\apply-config.ps1 -ModelDir '$ModelDir' -Rollback"
Write-Host 'then restart: scripts\start-strata-vision.ps1'

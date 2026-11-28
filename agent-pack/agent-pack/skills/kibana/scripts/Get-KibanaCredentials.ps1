<#
.SYNOPSIS
Resolves Kibana (OpenSearch Dashboards) credentials for the kibana skill.

.DESCRIPTION
Resolution order per variable: process environment first, then the harness
.env file (harness-aware by the script's own location):
  Claude copy (~\Documents\...\.claude\skills\...) -> ~\.claude\.env
  pi copy (~\.pi\agent\skills\...)                 -> ~\.pi\agent\.env
  anything else (e.g. Kilo ~\.config\kilo\skills\) -> ~\.config\kilo\.env
Returns a PSCustomObject with BaseUrl, User, Password; exits 1 with a
friendly stderr message when a required value is missing. Never prints the
password.
#>
[CmdletBinding()]
param(
  # Explicit .env location override.
  [string]$EnvFile
)

$ErrorActionPreference = 'Stop'

function Get-HarnessEnvFile {
  param([string]$ScriptPath)
  $p = $ScriptPath -replace '\\', '/'
  if ($p -match '/\.claude/skills/') { return (Join-Path $HOME '.claude/.env') }
  if ($p -match '/\.pi/agent/skills/') { return (Join-Path $HOME '.pi/agent/.env') }
  if ($env:PI_CODING_AGENT -eq 'true') { return (Join-Path $HOME '.pi/agent/.env') }
  return (Join-Path $HOME '.config/kilo/.env')
}

function Resolve-EnvKey {
  param([string]$Key, [string]$File)
  # Process environment first.
  $val = [Environment]::GetEnvironmentVariable($Key)
  if (-not $val -and (Test-Path -LiteralPath $File)) {
    foreach ($line in (Get-Content -LiteralPath $File)) {
      # Strip optional "export " prefix, KEY=VALUE form only.
      if ($line -match '^\s*(export\s+)?([A-Z_][A-Z0-9_]*)\s*=\s*(.*)$') {
        if ($Matches[2] -eq $Key) {
          $val = $Matches[3].Trim()
          # Strip one pair of surrounding quotes (passwords may contain '#').
          if ($val.Length -ge 2) {
            if (($val.StartsWith('"') -and $val.EndsWith('"')) -or ($val.StartsWith("'") -and $val.EndsWith("'"))) {
              $val = $val.Substring(1, $val.Length - 2)
            }
          }
          break
        }
      }
    }
  }
  return $val
}

if (-not $EnvFile) { $EnvFile = Get-HarnessEnvFile $PSCommandPath }

$baseUrl = Resolve-EnvKey -Key 'KIBANA_BASE_URL' -File $EnvFile
# Corporate TEST instance — the safe default; override for other environments.
if (-not $baseUrl) { $baseUrl = 'https://kibana-test.akbars.tech' }
$user = Resolve-EnvKey -Key 'KIBANA_USER' -File $EnvFile
$password = Resolve-EnvKey -Key 'KIBANA_PASSWORD' -File $EnvFile

$missing = @()
if (-not $user) { $missing += 'KIBANA_USER' }
if (-not $password) { $missing += 'KIBANA_PASSWORD' }
if ($missing.Count -gt 0) {
  [Console]::Error.WriteLine("Missing Kibana credentials: $($missing -join ', ').")
  [Console]::Error.WriteLine("Set them in the process environment or in: $EnvFile")
  [Console]::Error.WriteLine('Required lines:')
  [Console]::Error.WriteLine('  KIBANA_USER=<login>')
  [Console]::Error.WriteLine('  KIBANA_PASSWORD=<password>')
  [Console]::Error.WriteLine('Save interactively with Save-KibanaCredentials.ps1 (stdin: user, password).')
  exit 1
}

[pscustomobject]@{
  BaseUrl  = $baseUrl.TrimEnd('/')
  User     = $user
  Password = $password
}

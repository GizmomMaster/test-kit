#Requires -Version 7.0
<#
.SYNOPSIS
Resolves Vault credentials for the vault skill.

.DESCRIPTION
Resolution order per variable: process environment first, then the harness
.env file (harness-aware by the script's own location):
  Claude copy (~\.claude\skills\...)                -> ~\.claude\.env
  pi copy (~\.pi\agent\skills\...)                  -> ~\.pi\agent\.env
  anything else (e.g. Kilo ~\.config\kilo\skills\)  -> ~\.config\kilo\.env
Returns a PSCustomObject with BaseUrl, Token, KvMount; exits 1 with a
friendly stderr message when a required value is missing. Never prints the
token (it lives only inside the returned object).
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
          # Strip one pair of surrounding quotes (tokens may contain '#').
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

$addr = Resolve-EnvKey -Key 'VAULT_ADDR' -File $EnvFile
# Corporate instance — the built-in default; override with VAULT_ADDR.
if (-not $addr) { $addr = 'https://vault.akbars.tech' }
$addr = $addr.TrimEnd('/')
$token = Resolve-EnvKey -Key 'VAULT_TOKEN' -File $EnvFile
$mount = Resolve-EnvKey -Key 'VAULT_KV_MOUNT' -File $EnvFile
if (-not $mount) { $mount = 'secret' }

if (-not $token) {
  [Console]::Error.WriteLine('Missing Vault credentials: VAULT_TOKEN.')
  [Console]::Error.WriteLine("Set it in the process environment or in: $EnvFile")
  [Console]::Error.WriteLine('Required line:')
  [Console]::Error.WriteLine('  VAULT_TOKEN=<token>')
  [Console]::Error.WriteLine('Save interactively with Save-VaultCredentials.ps1 (stdin: token[, addr]).')
  exit 1
}

[pscustomobject]@{
  BaseUrl = $addr
  Token   = $token
  KvMount = $mount
}

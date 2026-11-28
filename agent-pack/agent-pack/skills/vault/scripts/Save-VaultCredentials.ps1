#Requires -Version 7.0
<#
.SYNOPSIS
Saves Vault credentials to the harness .env file (upsert).

.DESCRIPTION
Secrets arrive on stdin, never in the argument list:
  line 1: Vault token      (required)
  line 2: Vault base url   (optional; built-in default https://vault.akbars.tech)
Options (upsert only when given): -VaultAddr <url> (wins over stdin line 2),
-EnvFile <path>.
Preserves all unrelated keys (e.g. ABDT_GITLAB_TOKEN, JIRA_PAT), comments, blanks.
Writes UTF-8 without BOM, LF line endings. Prints only a masked token
confirmation (last 4 characters).

.EXAMPLE
$token captured via the question tool, kept in memory; then:
"$token" | & Save-VaultCredentials.ps1
"$token`n$addr" | & Save-VaultCredentials.ps1   # с адресом
#>
[CmdletBinding()]
param(
  [string]$VaultAddr,
  [string]$EnvFile
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Get-HarnessEnvFile {
  param([string]$ScriptPath)
  $p = $ScriptPath -replace '\\', '/'
  if ($p -match '/\.claude/skills/') { return (Join-Path $HOME '.claude/.env') }
  if ($p -match '/\.pi/agent/skills/') { return (Join-Path $HOME '.pi/agent/.env') }
  if ($env:PI_CODING_AGENT -eq 'true') { return (Join-Path $HOME '.pi/agent/.env') }
  return (Join-Path $HOME '.config/kilo/.env')
}

if (-not $EnvFile) { $EnvFile = Get-HarnessEnvFile $PSCommandPath }

# --- stdin: line 1 = token, line 2 = addr (optional)
$line1 = [Console]::In.ReadLine()
$line2 = [Console]::In.ReadLine()
$token = if ($null -ne $line1) { $line1.Trim() } else { '' }
$stdinAddr = if ($null -ne $line2) { $line2.Trim() } else { '' }
if (-not $token) {
  [Console]::Error.WriteLine('Usage: Vault token on stdin line 1, optional base url on line 2.')
  [Console]::Error.WriteLine('  "$token" | & Save-VaultCredentials.ps1 [-VaultAddr <url>]')
  exit 2
}

$addr = $VaultAddr
if (-not $addr) { $addr = $stdinAddr }
if ($addr -and $addr -notlike 'http*') {
  [Console]::Error.WriteLine("Vault base url must start with http(s)://, got: $addr")
  exit 2
}

function Get-Masked {
  param([string]$S)
  if ($S.Length -gt 4) { return ('…' + $S.Substring($S.Length - 4)) }
  return '••••'
}

$managed = '^\s*(export\s+)?(VAULT_ADDR|VAULT_TOKEN)\s*='

$existing = @()
if (Test-Path -LiteralPath $EnvFile) {
  $existing = Get-Content -LiteralPath $EnvFile
}

$kept = @($existing | Where-Object { $_ -notmatch $managed })

$newLines = @()
if ($addr) { $newLines += "VAULT_ADDR=$addr" }
$newLines += "VAULT_TOKEN=$token"

$all = ($kept + $newLines) -join "`n"
if ($all.Length -gt 0) { $all += "`n" }
# UTF-8 no BOM, LF endings (pwsh 7).
[IO.File]::WriteAllText($EnvFile, $all, [System.Text.UTF8Encoding]::new($false))

Write-Output "Saved Vault credentials to: $EnvFile"
if ($addr) { Write-Output "  VAULT_ADDR = $addr" }
Write-Output "  VAULT_TOKEN = $(Get-Masked $token)  (masked)"
Write-Output 'Running sessions do not see new values until restarted.'

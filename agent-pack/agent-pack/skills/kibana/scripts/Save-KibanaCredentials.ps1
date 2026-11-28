<#
.SYNOPSIS
Saves Kibana (OpenSearch Dashboards) credentials to the harness .env file (upsert).

.DESCRIPTION
Secrets arrive on stdin, never in the argument list:
  line 1: Kibana login     (required)
  line 2: Kibana password  (required)
Options (upsert only when given): -KibanaBaseUrl <url>, -EnvFile <path>.
Preserves all unrelated keys (e.g. ABDT_GITLAB_TOKEN), comments, blanks.
Writes UTF-8 without BOM, LF line endings. Prints the login and only a masked
password confirmation (last 4 characters).

.EXAMPLE
$pat captured via the question tool, kept in memory; then:
"$user`n$password" | & Save-KibanaCredentials.ps1
#>
[CmdletBinding()]
param(
  [string]$KibanaBaseUrl,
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

# --- stdin: line 1 = user, line 2 = password
$line1 = [Console]::In.ReadLine()
$line2 = [Console]::In.ReadLine()
$user = if ($null -ne $line1) { $line1.Trim() } else { '' }
$password = if ($null -ne $line2) { $line2.Trim() } else { '' }
if (-not $user -or -not $password) {
  [Console]::Error.WriteLine('Usage: Kibana login on stdin line 1, password on line 2.')
  [Console]::Error.WriteLine('  "$user`n$password" | & Save-KibanaCredentials.ps1 [-KibanaBaseUrl <url>]')
  exit 2
}

function Get-Masked {
  param([string]$S)
  if ($S.Length -gt 4) { return ('…' + $S.Substring($S.Length - 4)) }
  return '••••'
}

$managed = '^\s*(export\s+)?(KIBANA_BASE_URL|KIBANA_USER|KIBANA_PASSWORD)\s*='

$existing = @()
if (Test-Path -LiteralPath $EnvFile) {
  $existing = Get-Content -LiteralPath $EnvFile
}

$kept = @($existing | Where-Object { $_ -notmatch $managed })

$newLines = @()
if ($KibanaBaseUrl) { $newLines += "KIBANA_BASE_URL=$KibanaBaseUrl" }
$newLines += "KIBANA_USER=$user"
$newLines += "KIBANA_PASSWORD=$password"

$all = ($kept + $newLines) -join "`n"
if ($all.Length -gt 0) { $all += "`n" }
# UTF-8 no BOM, LF endings (pwsh 7).
[IO.File]::WriteAllText($EnvFile, $all, [System.Text.UTF8Encoding]::new($false))

Write-Output "Saved Kibana credentials to: $EnvFile"
if ($KibanaBaseUrl) { Write-Output "  KIBANA_BASE_URL = $KibanaBaseUrl" }
Write-Output "  KIBANA_USER = $user"
Write-Output "  KIBANA_PASSWORD = $(Get-Masked $password)  (masked)"
Write-Output 'Running sessions do not see new values until restarted.'

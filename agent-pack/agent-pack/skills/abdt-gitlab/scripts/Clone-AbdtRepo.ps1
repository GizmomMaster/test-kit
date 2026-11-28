<#
.SYNOPSIS
  Clones an Abdt* library repository from the corporate GitLab (READ-ONLY).

.DESCRIPTION
  Reads the ABDT_GITLAB_TOKEN internally and clones
  https://gitlab.akbars.tech/sharedprojects/<Name>.git using oauth2 auth.
  The token is never printed and is scrubbed from any error output.

  The token scopes (read_api, read_repository) enforce read-only access at
  the GitLab level: push will fail. The clone is for reading/analysis only.

.PARAMETER Name
  Repository name, e.g. Abdt.Infrastructure or Abdt.Common.

.PARAMETER Destination
  Optional target directory. Defaults to ./<Name>.

.PARAMETER Branch
  Optional branch/tag to checkout (--branch).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Name,
    [string]$Destination,
    [string]$Branch
)

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$token = & (Join-Path $scriptDir 'Get-AbdtToken.ps1')
if ([string]::IsNullOrEmpty($token)) {
    Write-Error "Cannot clone: token is unavailable (see Get-AbdtToken.ps1 errors)."
    exit 1
}

$url = "https://oauth2:$token@gitlab.akbars.tech/sharedprojects/$Name.git"
if ([string]::IsNullOrEmpty($Destination)) { $Destination = $Name }

$gitArgs = @('clone')
if ($Branch) { $gitArgs += @('--branch', $Branch) }
$gitArgs += @($url, $Destination)

# Merge streams, then scrub the token from any output before printing.
$out = & git @gitArgs 2>&1
$code = $LASTEXITCODE
$scrubbed = ($out | Out-String) -replace [regex]::Escape($token), '***'

if ($code -ne 0) {
    Write-Error "git clone failed for $Name (exit $code).`n$scrubbed"
} else {
    Write-Output "Cloned $Name -> $Destination (READ-ONLY: do not push or modify)"
    Write-Output "Token scopes (read_api, read_repository) enforce read-only at GitLab level."
}
exit $code
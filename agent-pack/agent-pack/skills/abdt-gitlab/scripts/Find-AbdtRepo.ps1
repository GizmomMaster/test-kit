<#
.SYNOPSIS
  Searches corporate GitLab projects by name via the API.

.DESCRIPTION
  Reads ABDT_GITLAB_TOKEN internally and queries
  https://gitlab.akbars.tech/api/v4/projects?search=<term>.
  Prints id, name, path_with_namespace, default_branch, web_url.
  The token is never printed.

.PARAMETER Search
  Search term, e.g. Abdt.Infrastructure.

.PARAMETER PerPage
  Results per page (default 100).

.PARAMETER SearchNamespaces
  Also search within namespace names (search_namespaces=true).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Search,
    [int]$PerPage = 100,
    [switch]$SearchNamespaces
)

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$token = & (Join-Path $scriptDir 'Get-AbdtToken.ps1')
if ([string]::IsNullOrEmpty($token)) {
    Write-Error "Cannot search: token is unavailable (see Get-AbdtToken.ps1 errors)."
    exit 1
}

$query = "search=$([uri]::EscapeDataString($Search))&per_page=$PerPage"
if ($SearchNamespaces) { $query += '&search_namespaces=true' }
$uri = "https://gitlab.akbars.tech/api/v4/projects?$query"

try {
    $projects = Invoke-RestMethod -Uri $uri -Headers @{ 'PRIVATE-TOKEN' = $token } -ErrorAction Stop
} catch {
    $msg = $_.ErrorDetails.Message
    if ([string]::IsNullOrEmpty($msg)) { $msg = $_.Exception.Message }
    # Scrub token just in case it appears in an error body.
    $msg = $msg -replace [regex]::Escape($token), '***'
    Write-Error "GitLab API request failed: $msg"
    exit 1
}

if (-not $projects) {
    Write-Output "No projects found for '$Search'."
    exit 0
}

$projects | Select-Object id, name, path_with_namespace, default_branch, web_url |
    Format-Table -AutoSize
exit 0

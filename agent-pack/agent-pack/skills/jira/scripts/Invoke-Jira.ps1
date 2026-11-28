#Requires -Version 7.0
<#
.SYNOPSIS
Read-only Jira Server/Data Center client: read, search (JQL), attachments, download.

.DESCRIPTION
Credentials are resolved internally by Get-JiraCredentials.ps1
(JIRA_BASE_URL + JIRA_PAT); the token is never printed and is sent as an
Authorization: Bearer header (kept out of any process argument list).

.EXAMPLE
& <skill>/scripts/Invoke-Jira.ps1 read PROJ-123
& <skill>/scripts/Invoke-Jira.ps1 search "project = PROJ AND type = Bug" 25
& <skill>/scripts/Invoke-Jira.ps1 attachments PROJ-123
& <skill>/scripts/Invoke-Jira.ps1 download PROJ-123 <id|filename> [output-dir]

.NOTES
Exit codes: 0 success; 1 API/network/credential failure; 2 usage error.
#>
[CmdletBinding()]
param(
  [Parameter(Position = 0)]
  [ValidateSet('read', 'search', 'attachments', 'download')]
  [string]$Command,

  [Parameter(Position = 1, ValueFromRemainingArguments = $true)]
  [string[]]$Rest
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Show-Usage {
  [Console]::Error.WriteLine('Usage: Invoke-Jira.ps1 read <key> | search <jql> [limit] | attachments <key> | download <key> <id|filename> [dir]')
  exit 2
}

function Expand-AdfText {
  # Extracts plain text from an ADF (Atlassian Document Format) node, or
  # returns a plain string as-is. Mirrors adf() in the bash variant.
  param($Node)
  if ($null -eq $Node) { return '' }
  if ($Node -is [string]) { return $Node }
  $texts = New-Object System.Collections.Generic.List[string]
  $stack = New-Object System.Collections.Stack
  $stack.Push($Node)
  while ($stack.Count -gt 0) {
    $cur = $stack.Pop()
    if ($null -eq $cur -or $cur -is [string]) { continue }
    if ($cur -is [System.Collections.IEnumerable] -and $cur -isnot [System.Management.Automation.PSCustomObject]) {
      foreach ($item in $cur) { $stack.Push($item) }
      continue
    }
    if ($cur -is [System.Management.Automation.PSCustomObject]) {
      if ($cur.PSObject.Properties.Name -contains 'text' -and $cur.text) {
        $texts.Add([string]$cur.text)
      }
      foreach ($p in $cur.PSObject.Properties) { $stack.Push($p.Value) }
    }
  }
  return (($texts -join ' ').Trim())
}

# --- credentials ---------------------------------------------------------------
try {
  $credObj = & (Join-Path $PSScriptRoot 'Get-JiraCredentials.ps1')
}
catch {
  [Console]::Error.WriteLine($_.Exception.Message)
  exit 1
}
$base = $credObj.BaseUrl.TrimEnd('/')
$authHeader = @{ Authorization = "Bearer $($credObj.Pat)" }

# --- low-level API call: returns parsed JSON or exits with a friendly message -
function Invoke-JiraApi {
  param([string]$Method, [string]$Uri, $Body)
  try {
    $headers = @{ Accept = 'application/json' } + $script:authHeader
    if ($null -ne $Body) {
      return (Invoke-RestMethod -Method $Method -Uri $Uri -Headers $headers `
        -ContentType 'application/json' `
        -Body ($Body | ConvertTo-Json -Depth 16 -Compress))
    }
    return (Invoke-RestMethod -Method $Method -Uri $Uri -Headers $headers)
  }
  catch {
    $resp = $_.Exception.Response
    if ($null -eq $resp) {
      [Console]::Error.WriteLine("Network error reaching $base — check JIRA_BASE_URL and connectivity.")
      exit 1
    }
    $code = [int]$resp.StatusCode
    $body = ''
    try {
      $sr = New-Object System.IO.StreamReader($resp.GetResponseStream())
      $body = $sr.ReadToEnd()
    } catch { }
    switch ($code) {
      401 { [Console]::Error.WriteLine('Authentication failed (HTTP 401) — check JIRA_PAT.'); exit 1 }
      403 { [Console]::Error.WriteLine('Access denied (HTTP 403) — no permission for this project/issue.'); exit 1 }
      404 { [Console]::Error.WriteLine('Not found (HTTP 404) — wrong issue key or no access to the project.'); exit 1 }
      default {
        if ($body.Length -gt 500) { $body = $body.Substring(0, 500) }
        [Console]::Error.WriteLine(("Jira API error (HTTP {0}):`n{1}" -f $code, $body))
        exit 1
      }
    }
  }
}

# --- argument validation ---------------------------------------------------------
$key = ''; $jql = ''; $limit = 10; $target = ''; $outdir = '.'
switch ($Command) {
  'read'        { if (-not $Rest -or -not $Rest[0]) { Show-Usage }; $key = $Rest[0] }
  'search'      {
    if (-not $Rest -or -not $Rest[0]) { Show-Usage }
    $jql = $Rest[0]
    if ($Rest.Count -ge 2) {
      if (-not [int]::TryParse($Rest[1], [ref]$limit) -or $limit -le 0) { Show-Usage }
    }
  }
  'attachments' { if (-not $Rest -or -not $Rest[0]) { Show-Usage }; $key = $Rest[0] }
  'download'    {
    if (-not $Rest -or -not $Rest[0] -or -not $Rest[1]) { Show-Usage }
    $key = $Rest[0]; $target = $Rest[1]
    if ($Rest.Count -ge 3 -and $Rest[2]) { $outdir = $Rest[2] }
  }
}

# --- commands ---------------------------------------------------------------------
switch ($Command) {
  'read' {
    $issue = Invoke-JiraApi -Method GET -Uri "$base/rest/api/2/issue/$key"
    $f = $issue.fields
    Write-Output ("Key: " + $issue.key)
    Write-Output ("Summary: " + $f.summary)
    Write-Output ("Status: " + $f.status.name)
    Write-Output ("Type: " + $f.issuetype.name)
    Write-Output ("Project: " + $f.project.name)
    Write-Output ("Assignee: " + ($f.assignee.displayName ?? 'Unassigned'))
    Write-Output ("Priority: " + ($f.priority.name ?? 'N/A'))
    Write-Output ("Description: " + (Expand-AdfText $f.description))
    Write-Output 'Comments:'
    $i = 1
    foreach ($c in ($f.comment.comments ?? @())) {
      Write-Output ("  {0}. {1}" -f $i, (Expand-AdfText $c.body))
      $i++
    }
  }
  'search' {
    $r = Invoke-JiraApi -Method POST -Uri "$base/rest/api/2/search" -Body @{
      jql        = $jql
      maxResults = $limit
      fields     = @('summary', 'status', 'assignee')
    }
    Write-Output ("Total: " + $r.total)
    foreach ($it in ($r.issues ?? @())) {
      Write-Output ('{0} | {1} | {2} | {3}' -f $it.key, $it.fields.status.name, ($it.fields.assignee.displayName ?? 'Unassigned'), $it.fields.summary)
    }
  }
  'attachments' {
    $issue = Invoke-JiraApi -Method GET -Uri "$base/rest/api/2/issue/$key?fields=attachment"
    $att = @($issue.fields.attachment)
    if ($att.Count -eq 0) {
      Write-Output 'No attachments.'
      break
    }
    Write-Output ("Attachments: {0}" -f $att.Count)
    $i = 1
    foreach ($a in $att) {
      Write-Output ('  {0}. ID={1} | {2} | {3} KB | {4}' -f $i, $a.id, $a.filename, [Math]::Round($a.size / 1KB, 1), $a.mimeType)
      $i++
    }
  }
  'download' {
    $issue = Invoke-JiraApi -Method GET -Uri "$base/rest/api/2/issue/$key?fields=attachment"
    $found = $null
    foreach ($a in @($issue.fields.attachment)) {
      if ($a.id -eq $target -or $a.filename -eq $target) { $found = $a; break }
    }
    if ($null -eq $found) {
      [Console]::Error.WriteLine(('Attachment "{0}" not found in {1}. Run first: Invoke-Jira.ps1 attachments {1}' -f $target, $key))
      exit 1
    }
    $safeName = [IO.Path]::GetFileName($found.filename)
    if (-not $safeName) {
      [Console]::Error.WriteLine('Empty filename from API; cannot save.')
      exit 1
    }
    if (-not (Test-Path -LiteralPath $outdir)) {
      New-Item -ItemType Directory -Path $outdir -Force | Out-Null
    }
    $outPath = Join-Path $outdir $safeName
    $contentUrl = [string]$found.content
    if ($contentUrl -match '^https?://') {
      # Абсолютный URL от сервера — Bearer отправляем только на хост самого Jira,
      # иначе токен уйдёт на произвольный хост, указанный в метаданных вложения.
      $baseHost = if ($base -match '^https?://([^/]+)') { $Matches[1] } else { '' }
      $urlHost  = if ($contentUrl -match '^https?://([^/]+)') { $Matches[1] } else { '' }
      if ([string]::IsNullOrEmpty($baseHost) -or -not $urlHost.Equals($baseHost, [System.StringComparison]::OrdinalIgnoreCase)) {
        [Console]::Error.WriteLine('Attachment content URL points outside the Jira host — refusing to send credentials there.')
        exit 1
      }
      $url = $contentUrl
    }
    else {
      $url = "$base$contentUrl"
    }
    Invoke-WebRequest -Uri $url -Headers $authHeader -OutFile $outPath -UseBasicParsing | Out-Null
    $bytes = (Get-Item -LiteralPath $outPath).Length
    Write-Output ("Saved: {0} ({1} bytes)" -f $outPath, $bytes)
  }
}

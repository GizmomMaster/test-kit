#Requires -Version 7.0
<#
.SYNOPSIS
Read-only Confluence Server/Data Center client: search (CQL), read [--raw] [-o file],
attachments, download.

.DESCRIPTION
Credentials are resolved internally by Get-ConfluenceCredentials.ps1
(CONFLUENCE_BASE_URL + CONFLUENCE_PAT, falling back to the shared JIRA_PAT).
The token is never printed and is sent as an Authorization: Bearer header
(kept out of any process argument list).

.EXAMPLE
& <skill>/scripts/Invoke-Confluence.ps1 search "title ~ 'BRD' AND space = 'ENG'"
& <skill>/scripts/Invoke-Confluence.ps1 read 123456789
& <skill>/scripts/Invoke-Confluence.ps1 read 123456789 --raw
& <skill>/scripts/Invoke-Confluence.ps1 read 123456789 -o page.md
& <skill>/scripts/Invoke-Confluence.ps1 attachments 123456789
& <skill>/scripts/Invoke-Confluence.ps1 download 123456789 <id|filename> [dir]

.NOTES
Exit codes: 0 success; 1 API/network/credential failure; 2 usage error.
#>
[CmdletBinding()]
param(
  [Parameter(Position = 0)]
  [ValidateSet('search', 'read', 'attachments', 'download')]
  [string]$Command,

  [Parameter(Position = 1, ValueFromRemainingArguments = $true)]
  [string[]]$Rest
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Show-Usage {
  [Console]::Error.WriteLine('Usage: Invoke-Confluence.ps1 search <cql> [limit] | read <page-id> [--raw] [-o file] | attachments <page-id> | download <page-id> <id|filename> [dir]')
  exit 2
}

# --- argument parsing ---------------------------------------------------------
$cql = ''; $limit = 10; $pageId = ''; $rawMode = $false; $outFile = ''
$target = ''; $outdir = '.'
switch ($Command) {
  'search' {
    if (-not $Rest -or -not $Rest[0]) { Show-Usage }
    $cql = $Rest[0]
    if ($Rest.Count -ge 2) {
      if (-not [int]::TryParse($Rest[1], [ref]$limit) -or $limit -le 0) { Show-Usage }
    }
  }
  'read' {
    $i = 0
    while ($i -lt $Rest.Count) {
      $a = $Rest[$i]
      switch -Regex ($a) {
        '^--raw$' { $rawMode = $true }
        '^-o$' {
          if (($i + 1) -ge $Rest.Count) {
            [Console]::Error.WriteLine('Option -o requires a file argument.')
            exit 2
          }
          $outFile = $Rest[$i + 1]; $i++
        }
        '^-o=' { $outFile = $a.Substring(3) }
        default {
          if (-not $pageId) { $pageId = $a } else {
            [Console]::Error.WriteLine("Unexpected argument: $a")
            exit 2
          }
        }
      }
      $i++
    }
    if (-not $pageId) { Show-Usage }
  }
  'attachments' {
    if (-not $Rest -or -not $Rest[0]) { Show-Usage }
    $pageId = $Rest[0]
  }
  'download' {
    if (-not $Rest -or -not $Rest[0] -or -not $Rest[1]) { Show-Usage }
    $pageId = $Rest[0]; $target = $Rest[1]
    if ($Rest.Count -ge 3 -and $Rest[2]) { $outdir = $Rest[2] }
  }
}

# --- credentials -----------------------------------------------------------------
try {
  $credObj = & (Join-Path $PSScriptRoot 'Get-ConfluenceCredentials.ps1')
}
catch {
  [Console]::Error.WriteLine($_.Exception.Message)
  exit 1
}
$base = $credObj.BaseUrl.TrimEnd('/')
$confHeaders = [ordered]@{
  Authorization = ('Bearer ' + $credObj.Pat)
  Accept        = 'application/json'
}

# --- low-level GET (parsed JSON or friendly error) --------------------------------
# Аналог require_json в bash-варианте: успешный HTTP, но тело не JSON
# (SSO/интерстишл, не тот хост, HTML-страница) — внятная диагностика, не тихий
# пустой результат и не вводящая в заблуждение "network error".
function Fail-NotJson([string]$Uri) {
  [Console]::Error.WriteLine('Response is not JSON (wrong base URL host, or an SSO/interstitial page was returned):')
  [Console]::Error.WriteLine('  ' + $Uri)
  exit 1
}

function Invoke-ConfApi {
  param([string]$Uri, [hashtable]$Headers)
  try {
    $result = Invoke-RestMethod -Method GET -Uri $Uri -Headers $Headers
    # Контент с Content-Type: text/html (код 200) не парсится и приходит строкой.
    if ($null -eq $result -or $result -is [string]) { Fail-NotJson $Uri }
    return $result
  }
  catch {
    $resp = $_.Exception.Response
    if ($null -eq $resp) {
      [Console]::Error.WriteLine("Network error reaching $base — check CONFLUENCE_BASE_URL and connectivity.")
      exit 1
    }
    $code = [int]$resp.StatusCode
    # 2xx, но Invoke-RestMethod не смог распарсить JSON — SSO/интерстишл/HTML-ответ.
    if ($code -ge 200 -and $code -lt 300) { Fail-NotJson $Uri }
    $bodyText = ''
    try {
      $sr = New-Object System.IO.StreamReader($resp.GetResponseStream())
      $bodyText = $sr.ReadToEnd()
    }
    catch { }
    switch ($code) {
      401 { [Console]::Error.WriteLine('Authentication failed (HTTP 401) — check CONFLUENCE_PAT (or shared JIRA_PAT).'); exit 1 }
      403 { [Console]::Error.WriteLine('Access denied (HTTP 403) — no permission for this space/page.'); exit 1 }
      404 { [Console]::Error.WriteLine('Not found (HTTP 404) — wrong page ID or no access to the space.'); exit 1 }
      default {
        if ($bodyText.Length -gt 500) { $bodyText = $bodyText.Substring(0, 500) }
        [Console]::Error.WriteLine(("Confluence API error (HTTP {0}):`n{1}" -f $code, $bodyText))
        exit 1
      }
    }
  }
}

# Confluence marks API errors via status:"error" or a statusCode property.
function Test-ConfApiError {
  param($Result)
  if ($null -eq $Result) { return $true }
  $props = $Result.PSObject.Properties.Name
  if (($props -contains 'status') -and $Result.status -eq 'error') { return $true }
  if ($props -contains 'statusCode') { return $true }
  return $false
}

function Fail-ApiError([string]$Context) {
  [Console]::Error.WriteLine("Confluence API error $Context.")
  exit 1
}

# HTML body -> readable plain text (mirrors html_to_text in the bash variant).
function Convert-HtmlToReadableText {
  param([string]$Html)
  if ([string]::IsNullOrWhiteSpace($Html)) { return '' }
  $t = $Html
  $t = $t -replace '&nbsp;', ' '
  $t = $t -replace '&lt;', '<'
  $t = $t -replace '&gt;', '>'
  $t = $t -replace '&quot;', '"'
  $t = $t -replace '&#39;', "'"
  $t = $t -replace '&amp;', '&'
  $t = $t -replace '(?i)<br[^>]*>', "`n"
  $t = $t -replace '(?i)</p>', "`n"
  $t = $t -replace '(?i)</div>', "`n"
  $t = $t -replace '(?i)</h[1-6]>', "`n"
  $t = $t -replace '(?i)</li>', "`n"
  $t = $t -replace '(?i)</tr>', "`n"
  $t = $t -replace '(?i)</t[dh]>', ' | '
  $t = $t -replace '(?i)<li[^>]*>', "`n- "
  $t = $t -replace '(?i)<h1[^>]*>', "`n# "
  $t = $t -replace '(?i)<h2[^>]*>', "`n## "
  $t = $t -replace '(?i)<h3[^>]*>', "`n### "
  $t = $t -replace '(?i)<h4[^>]*>', "`n#### "
  $t = $t -replace '(?i)<h5[^>]*>', "`n##### "
  $t = $t -replace '(?i)<h6[^>]*>', "`n###### "
  $t = [regex]::Replace($t, '<[^>]+>', '')

  $out = New-Object System.Collections.Generic.List[string]
  $blankRun = 0
  foreach ($rawLine in ($t -split "`n")) {
    $line = (($rawLine -replace '[ \t]+', ' ') -as [string])
    if ($null -eq $line) { $line = '' }
    $line = $line.Trim()
    if ($line.Length -eq 0) {
      $blankRun++
      if ($blankRun -gt 1) { continue }
    }
    else { $blankRun = 0 }
    $out.Add($line)
  }
  return ($out -join "`n")
}

# --- commands ----------------------------------------------------------------------
switch ($Command) {
  'search' {
    $query = ('cql={0}&limit={1}&expand=space,history' -f [uri]::EscapeDataString($cql), $limit)
    $r = Invoke-ConfApi -Uri "$base/rest/api/content/search?$query" -Headers $confHeaders
    if (Test-ConfApiError $r) { Fail-ApiError 'in search' }
    $results = @($r.results)
    Write-Output ("Total: {0}" -f $(if ($null -ne $r.size) { $r.size } else { $results.Count }))
    foreach ($it in $results) {
      $spaceKey = if ($it.space.key) { $it.space.key } elseif ($it.space.id) { $it.space.id } else { '?' }
      Write-Output ('{0} | {1} | space={2} | {3}' -f $it.id, $it.title, $spaceKey, ($it._links.webui ?? ''))
    }
  }
  'read' {
    $pageUrl = $base + '/rest/api/content/' + $pageId + '?expand=body.view,version,space'
    $page = Invoke-ConfApi -Uri $pageUrl -Headers $confHeaders
    if (Test-ConfApiError $page) { Fail-ApiError "reading page $pageId" }
    $header = [string]::Join("`n", @(
      'ID: ' + $page.id,
      'Title: ' + $page.title,
      'Space: ' + ($page.space.name ?? ''),
      'Version: ' + ($page.version.number ?? 0),
      'URL: ' + ($page._links.webui ?? '')
    ))
    $bodyValue = $page.body.view.value
    if ([string]::IsNullOrEmpty($bodyValue)) {
      [Console]::Error.WriteLine('Failed to extract the body of the page.')
      exit 1
    }
    if ($rawMode) {
      $result = $header + "`nContent (raw HTML):`n" + $bodyValue
    }
    else {
      $result = $header + "`nContent:`n" + (Convert-HtmlToReadableText $bodyValue)
    }
    if ($outFile) {
      [System.IO.File]::WriteAllText($outFile, $result + "`n", (New-Object System.Text.UTF8Encoding($false)))
      Write-Output ("Saved: {0}" -f $outFile)
    }
    else {
      Write-Output $result
    }
  }
  'attachments' {
    $r = Invoke-ConfApi -Uri ($base + '/rest/api/content/' + $pageId + '/child/attachment?limit=100') -Headers $confHeaders
    if (Test-ConfApiError $r) { Fail-ApiError ('listing attachments of page ' + $pageId) }
    $items = @($r.results)
    if ($items.Count -eq 0) {
      Write-Output 'No attachments.'
      break
    }
    Write-Output ("Attachments: {0}" -f $items.Count)
    $i = 1
    foreach ($a in $items) {
      $size = if ($a.extensions.fileSize) { $a.extensions.fileSize } else { 0 }
      Write-Output ('  {0}. ID={1} | {2} | {3} KB | {4}' -f $i, $a.id, $a.title, [Math]::Round($size / 1KB, 1), ($a.metadata.mediaType ?? '?'))
      $i++
    }
  }
  'download' {
    $r = Invoke-ConfApi -Uri ($base + '/rest/api/content/' + $pageId + '/child/attachment?limit=100') -Headers $confHeaders
    if (Test-ConfApiError $r) { Fail-ApiError ('resolving attachment on page ' + $pageId) }
    $found = $null
    foreach ($a in @($r.results)) {
      if ($a.id -eq $target -or $a.title -eq $target) { $found = $a; break }
    }
    if ($null -eq $found) {
      [Console]::Error.WriteLine(('Attachment "{0}" not found on page {1}. Run first: Invoke-Confluence.ps1 attachments {1}' -f $target, $pageId))
      exit 1
    }
    $safeName = [IO.Path]::GetFileName($found.title)
    if (-not $safeName) {
      [Console]::Error.WriteLine('Empty attachment name from API; cannot save.')
      exit 1
    }
    if (-not (Test-Path -LiteralPath $outdir)) { New-Item -ItemType Directory -Path $outdir -Force | Out-Null }
    $dl = $found._links.download
    if ($dl) { $url = $base + $dl } else {
      $url = $base + '/download/attachments/' + $pageId + '/' + [uri]::EscapeDataString($safeName) + '?api=v2'
    }
    $outPath = Join-Path $outdir $safeName
    try {
      Invoke-WebRequest -Uri $url -Headers $confHeaders -OutFile $outPath -UseBasicParsing | Out-Null
    }
    catch {
      [Console]::Error.WriteLine('Attachment download failed (HTTP 404/405 = wrong attachment name; re-run: Invoke-Confluence.ps1 attachments page-id).')
      exit 1
    }
    $bytes = (Get-Item -LiteralPath $outPath).Length
    Write-Output ("Saved: {0} ({1} bytes)" -f $outPath, $bytes)
  }
}

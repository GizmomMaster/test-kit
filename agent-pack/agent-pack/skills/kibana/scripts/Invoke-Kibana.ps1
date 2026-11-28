#Requires -Version 7.0
<#
.SYNOPSIS
Read-only client for corporate Kibana (OpenSearch Dashboards): cluster status,
index-pattern lookup, log search, tail, raw DSL via console proxy.

.DESCRIPTION
Credentials are resolved internally by Get-KibanaCredentials.ps1
(KIBANA_BASE_URL + KIBANA_USER + KIBANA_PASSWORD); the password is sent as a
Basic Authorization header and is never printed or passed as an argument.

.EXAMPLE
& <skill>/scripts/Invoke-Kibana.ps1 status
& <skill>/scripts/Invoke-Kibana.ps1 patterns afds 50
& <skill>/scripts/Invoke-Kibana.ps1 search afds-test-* "TimeoutException" --last 1h --size 30
& <skill>/scripts/Invoke-Kibana.ps1 search afds-test-* "" --last 15m --time-field timestamp --filter Level.keyword=Error
& <skill>/scripts/Invoke-Kibana.ps1 tail afds-test-* 10
& <skill>/scripts/Invoke-Kibana.ps1 raw "/afds-test-*/_search" POST '{"size":5,"aggs":{"by_level":{"terms":{"field":"Level.keyword"}}}}'

.NOTES
Exit codes: 0 success; 1 API/network/credential failure; 2 usage error.
#>
[CmdletBinding()]
param(
  [Parameter(Position = 0)]
  [ValidateSet('status', 'patterns', 'search', 'tail', 'raw')]
  [string]$Command,

  [Parameter(Position = 1, ValueFromRemainingArguments = $true)]
  [string[]]$Rest
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Show-Usage {
  [Console]::Error.WriteLine(@"
Usage:
  Invoke-Kibana.ps1 status
  Invoke-Kibana.ps1 patterns <substring> [limit]
  Invoke-Kibana.ps1 search <pattern> [text] [--last 15m] [--from ISO] [--to ISO]
                    [--time-field F] [--filter F=V]... [--size N]
                    [--order asc|desc] [--source f1,f2] [--full]
  Invoke-Kibana.ps1 tail <pattern> [N] [--time-field F] [--source f1,f2] [--full]
  Invoke-Kibana.ps1 raw <es-path> [method] [json-body]
"@)
  exit 2
}

# --- credentials ---------------------------------------------------------------
try {
  $credObj = & (Join-Path $PSScriptRoot 'Get-KibanaCredentials.ps1')
}
catch {
  [Console]::Error.WriteLine($_.Exception.Message)
  exit 1
}
$base = $credObj.BaseUrl
$basic = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($credObj.User):$($credObj.Password)"))
# osd-xsrf required by OSD on POST/PUT; harmless on GET.
$headers = @{ Authorization = $basic; Accept = 'application/json'; 'osd-xsrf' = 'true' }

# --- low-level API call: returns parsed JSON or exits with a friendly message ---
function Invoke-KibanaApi {
  param([string]$Method, [string]$Uri, $Body, [switch]$RawBody)
  try {
    if ($null -ne $Body) {
      $payload = if ($RawBody) { [string]$Body } else { ($Body | ConvertTo-Json -Depth 16 -Compress) }
      return (Invoke-RestMethod -Method $Method -Uri $Uri -Headers $headers `
        -ContentType 'application/json' -TimeoutSec 60 -Body $payload)
    }
    return (Invoke-RestMethod -Method $Method -Uri $Uri -Headers $headers -TimeoutSec 60)
  }
  catch {
    $code = 0
    $detail = ''
    try {
      $code = [int]$_.Exception.Response.StatusCode
    } catch { }
    if ($_.ErrorDetails -and $_.ErrorDetails.Message) { $detail = $_.ErrorDetails.Message }
    if ($code -eq 0) {
      [Console]::Error.WriteLine("Network error reaching $base — check connectivity/KIBANA_BASE_URL.")
      exit 1
    }
    switch ($code) {
      401 { [Console]::Error.WriteLine('Authentication failed (HTTP 401) — wrong/expired KIBANA_USER or KIBANA_PASSWORD.'); exit 1 }
      403 { [Console]::Error.WriteLine("Access denied (HTTP 403) — your role has no permission for this index/path (e.g. 'no permissions for [indices:data/read/search]')."); exit 1 }
      404 { [Console]::Error.WriteLine('Not found (HTTP 404) — wrong index pattern, ES path, or no access.'); exit 1 }
      429 { [Console]::Error.WriteLine('Too many requests (HTTP 429) — cluster rejected the query (circuit breaker / es_rejected_execution). Narrow it: shorter --last window, --filter, fewer indices.'); exit 1 }
      400 {
        if ($detail.Length -gt 500) { $detail = $detail.Substring(0, 500) }
        [Console]::Error.WriteLine("Bad request (HTTP 400) — invalid query/payload. Server says:`n$detail")
        exit 1
      }
      default {
        if ($detail.Length -gt 500) { $detail = $detail.Substring(0, 500) }
        [Console]::Error.WriteLine(("Kibana API error (HTTP {0}):`n{1}" -f $code, $detail))
        exit 1
      }
    }
  }
}

# --- option parsing --------------------------------------------------------------
$pos = New-Object System.Collections.Generic.List[string]
$filters = New-Object System.Collections.Generic.List[string]
$Last = ''; $From = ''; $To = ''; $TimeField = '@timestamp'; $Size = ''; $Order = 'desc'; $Source = ''; $Full = $false
$arr = @($Rest)
$i = 0
while ($i -lt $arr.Count) {
  $a = [string]$arr[$i]
  if ($a -eq '--last')        { $Last = [string]$arr[$i + 1]; $i += 2 }
  elseif ($a -like '--last=*')       { $Last = $a.Substring(7); $i++ }
  elseif ($a -eq '--from')    { $From = [string]$arr[$i + 1]; $i += 2 }
  elseif ($a -like '--from=*')       { $From = $a.Substring(7); $i++ }
  elseif ($a -eq '--to')      { $To = [string]$arr[$i + 1]; $i += 2 }
  elseif ($a -like '--to=*')         { $To = $a.Substring(5); $i++ }
  elseif ($a -eq '--time-field')     { $TimeField = [string]$arr[$i + 1]; $i += 2 }
  elseif ($a -like '--time-field=*') { $TimeField = $a.Substring(13); $i++ }
  elseif ($a -eq '--filter')  { if ($i + 1 -ge $arr.Count) { Show-Usage }; $filters.Add([string]$arr[$i + 1]); $i += 2 }
  elseif ($a -like '--filter=*')     { $filters.Add($a.Substring(9)); $i++ }
  elseif ($a -eq '--size')    { $Size = [string]$arr[$i + 1]; $i += 2 }
  elseif ($a -like '--size=*')       { $Size = $a.Substring(7); $i++ }
  elseif ($a -eq '--order')   { $Order = [string]$arr[$i + 1]; $i += 2 }
  elseif ($a -like '--order=*')      { $Order = $a.Substring(8); $i++ }
  elseif ($a -eq '--source')  { $Source = [string]$arr[$i + 1]; $i += 2 }
  elseif ($a -like '--source=*')     { $Source = $a.Substring(9); $i++ }
  elseif ($a -eq '--full')    { $Full = $true; $i++ }
  elseif ($a -eq '--help' -or $a -eq '-h') { Show-Usage }
  elseif ($a.StartsWith('--')) { Show-Usage }
  else { $pos.Add($a); $i++ }
}

# --- shared helpers ---------------------------------------------------------------
function Get-HitTotal {
  param($Hits)
  $t = $Hits.total
  if ($t -is [System.Management.Automation.PSCustomObject]) {
    $rel = ''
    if ($t.relation -eq 'gte') { $rel = '+' }
    return ("{0}{1}" -f $t.value, $rel)
  }
  return "$t"
}

# --- commands -----------------------------------------------------------------------
switch ($Command) {
  'status' {
    $r = Invoke-KibanaApi -Method GET -Uri "$base/api/status"
    Write-Output ("Name: " + $r.name)
    Write-Output ("Version: " + $r.version.number)
    Write-Output ("Overall: {0} — {1}" -f $r.status.overall.state, $r.status.overall.title)
  }
  'patterns' {
    if ($pos.Count -lt 1) { Show-Usage }
    $sub = $pos[0]
    $limit = 50
    if ($pos.Count -ge 2) {
      if (-not [int]::TryParse($pos[1], [ref]$limit) -or $limit -le 0) { Show-Usage }
    }
    $enc = [uri]::EscapeDataString($sub)
    $r = Invoke-KibanaApi -Method GET -Uri "$base/api/saved_objects/_find?type=index-pattern&search_fields=title&search=$enc&per_page=$limit&fields=title"
    Write-Output ("Total: " + $r.total)
    foreach ($o in @($r.saved_objects)) {
      Write-Output $o.attributes.title
    }
  }
  { $_ -in 'search', 'tail' } {
    if ($pos.Count -lt 1) { Show-Usage }
    $pattern = $pos[0]
    $text = ''
    if ($Command -eq 'search' -and $pos.Count -ge 2) { $text = $pos[1] }
    if ($Command -eq 'tail' -and $pos.Count -ge 2) { $Size = $pos[1] }
    if (-not $Size) { $Size = 20 }
    $sizeInt = 0
    if (-not [int]::TryParse($Size, [ref]$sizeInt) -or $sizeInt -le 0 -or $sizeInt -gt 200) { Show-Usage }
    if ($Order -notin 'asc', 'desc') { Show-Usage }
    $lim = 800
    if ($Full) { $lim = 100000 }

    # --- build ES DSL body
    $boolObj = @{}
    if ($Command -eq 'search' -and $text) {
      $boolObj.must = @{ query_string = @{ query = $text } }
    }
    $rangeAndTerms = @()
    if ($Last) {
      $gte = if ($Last.StartsWith('now')) { $Last }
             elseif ($Last -match '^\d+[smhdwMy]$') { "now-$Last" }
             else { Show-Usage }
      $rangeAndTerms += @{ range = @{ $TimeField = @{ gte = $gte } } }
    }
    if ($From) { $rangeAndTerms += @{ range = @{ $TimeField = @{ gte = $From } } } }
    if ($To)   { $rangeAndTerms += @{ range = @{ $TimeField = @{ lte = $To } } } }
    foreach ($f in $filters) {
      if (-not $f) { continue }
      $idx = $f.IndexOf('=')
      if ($idx -lt 1) { [Console]::Error.WriteLine("--filter must be FIELD=VALUE, got: $f"); exit 2 }
      $field = $f.Substring(0, $idx)
      $value = $f.Substring($idx + 1)
      $rangeAndTerms += @{ term = @{ $field = $value } }
    }
    if ($rangeAndTerms.Count -gt 0) { $boolObj.filter = $rangeAndTerms }

    $body = [ordered]@{ size = $sizeInt }
    if ($boolObj.Count -gt 0) { $body.query = @{ bool = $boolObj } }
    $body.sort = @( @{ $TimeField = @{ order = $Order; unmapped_type = 'date' } } )
    if ($Source) { $body._source = @($Source.Split(',') | Where-Object { $_ }) }

    $payload = @{ params = @{ index = $pattern; body = $body } }
    $r = Invoke-KibanaApi -Method POST -Uri "$base/internal/search/opensearch" -Body $payload
    $resp = if ($r.rawResponse) { $r.rawResponse } else { $r }
    $hits = $resp.hits
    if (-not $hits) {
      [Console]::Error.WriteLine('Unexpected response shape (no hits block).')
      exit 1
    }
    Write-Output ("Total: " + (Get-HitTotal $hits))
    # Shard-level failures return HTTP 200 — surface them, otherwise a
    # security-filtered index looks like an empty result.
    $sh = $resp._shards
    if ($sh -and [int]$sh.failed -gt 0) {
      $msg = "Shards: {0} of {1} failed — partial result." -f $sh.failed, $sh.total
      $f0 = @($sh.failures)[0]
      if ($f0) {
        $reason = if ($f0.reason -is [string]) { [string]$f0.reason } else { [string]$f0.reason.reason }
        if ($reason) {
          if ($reason.Length -gt 300) { $reason = $reason.Substring(0, 300) + '…' }
          $msg += " First failure: $reason"
        }
      }
      Write-Output $msg
    }
    $n = 0
    foreach ($h in @($hits.hits)) {
      $n++
      $src = $h._source
      $ts = $src.($TimeField)
      if (-not $ts) { $ts = $src.'@timestamp' }
      if (-not $ts) { $ts = $src.timestamp }
      # ConvertFrom-Json may auto-parse ISO strings into DateTime — keep ISO in output.
      if ($ts -is [datetime]) { $ts = $ts.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffffffZ') }
      $head = "--- #{0} {1}" -f $n, $h._index
      if ($ts) { $head += " | $ts" }
      Write-Output $head
      $json = if ($null -ne $src) { $src | ConvertTo-Json -Depth 12 -Compress } else { '{}' }
      if (-not $Full -and $json.Length -gt $lim) { $json = $json.Substring(0, $lim) + '…' }
      Write-Output $json
    }
  }
  'raw' {
    if ($pos.Count -lt 1) { Show-Usage }
    $esPath = $pos[0]
    if (-not $esPath.StartsWith('/')) { [Console]::Error.WriteLine("es-path must start with '/' (e.g. /afds-test-*/_search)"); exit 2 }
    $method = 'GET'
    if ($pos.Count -ge 2) {
      $method = $pos[1]
      if ($method -notin 'GET', 'POST') { [Console]::Error.WriteLine('Only GET/POST are allowed (read-only).'); exit 2 }
    }
    $body = $null
    if ($pos.Count -ge 3) {
      if ($method -ne 'POST') { [Console]::Error.WriteLine('JSON body requires method POST.'); exit 2 }
      $body = $pos[2]
    }
    $enc = [uri]::EscapeDataString($esPath)
    $uri = "$base/api/console/proxy?path=$enc&method=$method"
    if ($null -ne $body) {
      # Body is a raw JSON string — pass through verbatim via -RawBody.
      $r = Invoke-KibanaApi -Method POST -Uri $uri -Body $body -RawBody
    }
    else {
      $r = Invoke-KibanaApi -Method GET -Uri $uri
    }
    $json = $r | ConvertTo-Json -Depth 16 -Compress
    if ($json.Length -gt 20000) { $json = $json.Substring(0, 20000) + '…' }
    Write-Output $json
  }
  default { Show-Usage }
}

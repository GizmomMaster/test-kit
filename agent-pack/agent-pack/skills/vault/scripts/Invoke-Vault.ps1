#Requires -Version 7.0
<#
.SYNOPSIS
Read-only client for corporate HashiCorp Vault: server status, token info,
mounts, KV v2 key-tree listing, secret reading, raw API GET/LIST.

.DESCRIPTION
Credentials are resolved internally by Get-VaultCredentials.ps1
(VAULT_ADDR + VAULT_TOKEN + VAULT_KV_MOUNT); the token is sent as the
X-Vault-Token header and is never printed.

Transport: curl.exe (built into Windows 10+). Only GET and LIST requests are
issued — POST/PUT/PATCH/DELETE are refused at the script level, so the client
cannot write anything. A real HTTP LIST method is required: this Vault build
(1.3.x) answers the GET+X-Vault-List header variant with 403.

.EXAMPLE
& <skill>/scripts/Invoke-Vault.ps1 status
& <skill>/scripts/Invoke-Vault.ps1 token
& <skill>/scripts/Invoke-Vault.ps1 mounts
& <skill>/scripts/Invoke-Vault.ps1 list hubs/general/informationsystems/afds/tenants/test/environments/ -Depth 1
& <skill>/scripts/Invoke-Vault.ps1 read hubs/general/informationsystems/afds/tenants/test/environments/afds-dev/kubernetes/documentservice -Lengths
& <skill>/scripts/Invoke-Vault.ps1 read <key-path> -Fields "ENV_App__DbConnectionString"
& <skill>/scripts/Invoke-Vault.ps1 raw auth/token/lookup-self
& <skill>/scripts/Invoke-Vault.ps1 raw pki_abcloud_ru/root/certificates

.NOTES
Exit codes: 0 success; 1 API/network/credential failure; 2 usage error.
#>
[CmdletBinding()]
param(
  [Parameter(Position = 0)]
  [ValidateSet('status', 'token', 'mounts', 'list', 'read', 'raw')]
  [string]$Command,

  [Parameter(Position = 1, ValueFromRemainingArguments = $true)]
  [string[]]$Rest
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Show-Usage {
  [Console]::Error.WriteLine(@"
Usage:
  Invoke-Vault.ps1 status | token | mounts
  Invoke-Vault.ps1 list [path] [-Depth N] [-Limit N]
  Invoke-Vault.ps1 read <key-path> [-Version N] [-Fields "f1,f2"] [-Lengths] [-Full]
  Invoke-Vault.ps1 raw <api-path> [LIST]
"@)
  exit 2
}

# --- credentials ---------------------------------------------------------------
try {
  $credObj = & (Join-Path $PSScriptRoot 'Get-VaultCredentials.ps1')
} catch {
  [Console]::Error.WriteLine($_.Exception.Message)
  exit 1
}
$base = $credObj.BaseUrl
$token = $credObj.Token
$kvMount = $credObj.KvMount.TrimEnd('/')
if (-not $token) {
  [Console]::Error.WriteLine('Missing VAULT_TOKEN — see Save-VaultCredentials.ps1.')
  exit 1
}
if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) {
  [Console]::Error.WriteLine('curl.exe not found — it ships with Windows 10+ (or install Git for Windows).')
  exit 1
}

# --- arg parsing -----------------------------------------------------------------
$pos = @()
$optDepth = 0
$optLimit = 400
$optVersion = ''
$optFields = ''
$optLengths = $false
$optFull = $false

$i = 0
while ($i -lt $Rest.Count) {
  $a = $Rest[$i]
  $al = $a.ToLowerInvariant()
  if ($al -eq '-depth' -or $al -eq '-d')           { if ($i + 1 -ge $Rest.Count) { Show-Usage }; $optDepth = [int]$Rest[$i+1]; $i += 2 }
  elseif ($al -eq '-limit' -or $al -eq '-l')       { if ($i + 1 -ge $Rest.Count) { Show-Usage }; $optLimit = [int]$Rest[$i+1]; $i += 2 }
  elseif ($al -eq '-version' -or $al -eq '-v')     { if ($i + 1 -ge $Rest.Count) { Show-Usage }; $optVersion = $Rest[$i+1]; $i += 2 }
  elseif ($al -eq '-fields' -or $al -eq '-f')      { if ($i + 1 -ge $Rest.Count) { Show-Usage }; $optFields = $Rest[$i+1]; $i += 2 }
  elseif ($al -eq '-lengths')                      { $optLengths = $true; $i += 1 }
  elseif ($al -eq '-full')                         { $optFull = $true; $i += 1 }
  elseif ($al -eq '-help' -or $al -eq '-h')        { Show-Usage }
  elseif ($a.StartsWith('-'))                      { [Console]::Error.WriteLine("Unknown option: $a"); exit 2; $i += 1 }
  else                                             { $pos += $a; $i += 1 }
}
if ($optDepth -lt 0 -or $optLimit -lt 1) { Show-Usage }
if ($optVersion -and $optVersion -notmatch '^\d+$') { Show-Usage }

# --- low-level call via curl.exe: returns parsed JSON object or exits ------------
# With -Soft: API errors (403/404/…) do not exit — the function returns $null
# (used by list recursion to mark inaccessible subtrees and keep going).
function Invoke-VaultApi {
  param([string]$Path, [switch]$List, [switch]$Soft, [switch]$NoRetry, [string[]]$AcceptCodes = @())
  $method = if ($List) { 'LIST' } else { 'GET' }
  $tmp = Join-Path ([IO.Path]::GetTempPath()) ("vault_resp_{0}.json" -f [guid]::NewGuid().ToString('N'))
  # Token travels via a curl config file — never on the command line (ps exposure).
  $cfg = Join-Path ([IO.Path]::GetTempPath()) ("vault_auth_{0}.cfg" -f [guid]::NewGuid().ToString('N'))
  $escTok = $token.Replace('\', '\\').Replace('"', '\"')
  [IO.File]::WriteAllText($cfg, "header = `"X-Vault-Token: $escTok`"", [System.Text.UTF8Encoding]::new($false))
  try {
    foreach ($attempt in 1..2) {
      # stderr is not captured into $code (would corrupt it into an array);
      # transport failure is detected via $LASTEXITCODE below.
      $code = & curl.exe -sS -L --max-time 60 --max-redirs 3 `
        --config $cfg -H 'Accept: application/json' `
        -X $method -o $tmp -w '%{http_code}' "$base/v1/$Path" 2>$null
      if ($LASTEXITCODE -ne 0) {
        if ($Soft) { return $null }
        [Console]::Error.WriteLine("Network error reaching $base — check connectivity/VAULT_ADDR.")
        exit 1
      }
      if ($code -eq '429' -and -not $NoRetry -and $attempt -eq 1) {
        [Console]::Error.WriteLine('(rate limited, retrying in 5 s…)')
        Start-Sleep -Seconds 5
        continue
      }
      break
    }
    $body = Get-Content -LiteralPath $tmp -Raw -ErrorAction SilentlyContinue
    $okCodes = @('200','201','204') + $AcceptCodes
    if ($code -notin $okCodes) {
      if ($Soft) { return $null }
      switch ($code) {
        '400' { [Console]::Error.WriteLine('Vault API error (HTTP 400) — invalid request or invalid/expired token.') }
        '403' { [Console]::Error.WriteLine('Access denied (HTTP 403) — token policy does not cover this path (or it is an admin endpoint such as sys/policies/*).') }
        '404' { [Console]::Error.WriteLine('Not found (HTTP 404) — wrong path: check folder/leaf (trailing "/"), tenant/environment names via "list".') }
        '429' { [Console]::Error.WriteLine('Rate limited (HTTP 429) — too many requests, wait a few seconds and retry.') }
        default { [Console]::Error.WriteLine("Vault API error (HTTP $code):") }
      }
      if ($body) { [Console]::Error.WriteLine($body.Substring(0, [Math]::Min(500, $body.Length))) }
      exit 1
    }
    if (-not $body) { return $null }
    $script:lastHttpCode = $code
    return ($body | ConvertFrom-Json)
  } finally {
    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $cfg -Force -ErrorAction SilentlyContinue
  }
}

# --- formatting helpers ----------------------------------------------------------
function Format-HumanSeconds {
  param([long]$S)
  $dd = [math]::Floor($S / 86400)
  $hh = [math]::Floor(($S % 86400) / 3600)
  $mm = [math]::Floor(($S % 3600) / 60)
  $ss = $S % 60
  $parts = @()
  if ($dd) { $parts += "${dd}d" }
  if ($hh) { $parts += "${hh}h" }
  if ($mm -and -not $dd) { $parts += "${mm}m" }
  if ($ss -and -not $dd -and -not $hh -and -not $mm) { $parts += "${ss}s" }
  if ($parts.Count -eq 0) { return '0s' }
  return ($parts -join ' ')
}

function Format-SecretValue {
  param($V, [int]$Cap)
  if ($null -eq $V) { return '' }
  $s = if ($V -is [string]) { $V } else { ($V | ConvertTo-Json -Compress -Depth 10) }
  if ($Cap -gt 0 -and $s.Length -gt $Cap) {
    return $s.Substring(0, $Cap) + "… (+ $($s.Length - $Cap) chars)"
  }
  return $s
}

# --- commands ---------------------------------------------------------------------
switch ($Command) {
  'status' {
    # Vault health semantics: 200 = active, 429 = standby, 472 = DR secondary,
    # 501 = performance standby — body is a full health report in all cases.
    # NoRetry: a standby node answers 429 forever — retrying is pointless.
    $r = Invoke-VaultApi 'sys/health' -NoRetry -AcceptCodes @('429','472','501')
    if ($null -eq $r) { exit 1 }
    if ($script:lastHttpCode -ne '200') {
      [Console]::Error.WriteLine("(HTTP $script:lastHttpCode from sys/health = non-active node; this is still the health report)")
    }
    Write-Output "Initialized: $($r.initialized)"
    $sealedLine = "Sealed: $($r.sealed)"
    if ($r.sealed) { $sealedLine += '   <-- VAULT IS SEALED (unseal needed, ask admins)' }
    Write-Output $sealedLine
    Write-Output "Standby: $($r.standby)"
    Write-Output "Version: $($r.version)"
    Write-Output "Cluster: $($r.cluster_name)"
  }

  'token' {
    $r = Invoke-VaultApi 'auth/token/lookup-self'
    $id = [string]$r.data.id
    if ($id.Length -gt 12) { Write-Output "Id: $($id.Substring(0, 8))… (len $($id.Length))" }
    else { Write-Output "Id: $id" }
    Write-Output "Policies: $(@($r.data.policies) -join ', ')"
    $ttl = [long]$r.data.ttl
    $maxTtl = if ($r.data.explicit_max_ttl) { " / max $([long]$r.data.explicit_max_ttl) s" } else { '' }
    Write-Output ("TTL left: {0} ({1} s){2}" -f (Format-HumanSeconds $ttl), $ttl, $maxTtl)
    Write-Output "Renewable: $($r.data.renewable)   Orphan: $($r.data.orphan)"
    if ($r.data.meta -and $r.data.meta.PSObject.Properties.Count -gt 0) {
      $meta = @($r.data.meta.PSObject.Properties | ForEach-Object { "$($_.Name)=$($_.Value)" })
      Write-Output "Meta: $($meta -join ', ')"
    }
  }

  'mounts' {
    $r = Invoke-VaultApi 'sys/mounts'
    $rows = @($r.data.PSObject.Properties | ForEach-Object {
      [pscustomobject]@{ Path = $_.Name; Type = $_.Value.type; Desc = (([string]$_.Value.description).Split("`n")[0]) }
    } | Sort-Object Path)
    foreach ($row in $rows) {
      $line = "{0,-16} {1,-40} " -f $row.Type, $row.Path
      if ($row.Desc) { $line += $row.Desc }
      Write-Output $line
    }
  }

  'list' {
    $root = if ($pos.Count -gt 0) { $pos[0] } else { '' }
    $root = $root.TrimStart('/').TrimEnd('/')

    $script:listCount = 0
    $script:listStop = $false

    function List-Recurse {
      param([string]$Acc, [int]$D)
      if ($script:listStop) { return }
      $api = "$kvMount/metadata/" + $(if ($Acc) { "$Acc/" } else { '' })
      # Soft for subfolders: an inaccessible subtree is marked, listing continues.
      $soft = [bool]$Acc
      $resp = Invoke-VaultApi $api -List -Soft:$soft
      if ($null -eq $resp) {
        Write-Output (("  " * $D) + "(no access: $Acc/)".TrimEnd('/'))
        return
      }
      $keys = if ($null -ne $resp.data) { @($resp.data.keys) } else { @() }
      foreach ($k in $keys) {
        if (-not $k) { continue }
        $script:listCount++
        $indent = ('  ' * $D)
        $prefix = if ($Acc) { "$Acc/" } else { '' }
        Write-Output "$indent${prefix}$k"
        if ($script:listCount -ge $optLimit) {
          Write-Output "(limit reached: $optLimit)"
          $script:listStop = $true
          return
        }
        if ($k.EndsWith('/') -and $D -lt $optDepth) {
          List-Recurse -Acc "$(if ($Acc) { "$Acc/" } else { '' })$(($k.TrimEnd('/')))" -D ($D + 1)
        }
      }
    }

    List-Recurse -Acc $root -D 0
  }

  'read' {
    if ($pos.Count -lt 1) { Show-Usage }
    $keyPath = $pos[0].TrimStart('/').TrimEnd('/')
    if (-not $keyPath) { Show-Usage }
    $cap = if ($optFull) { 0 } else { 2000 }
    $api = "$kvMount/data/$keyPath"
    if ($optVersion) { $api += "?version=$optVersion" }
    $r = Invoke-VaultApi $api
    if ($r.warnings -and @($r.warnings).Count -gt 0) {
      Write-Output "Warnings: $(@($r.warnings) -join '; ')"
    }
    $m = $r.data.metadata
    $inner = $r.data.data
    Write-Output ("Version: {0}   Created: {1}   Updated: {2}" -f `
      ($(if ($m.version -ne $null) { $m.version } else { '-' })), `
      $(if ($m.created_time) { $m.created_time } else { '-' }), `
      $(if ($m.updated_time) { $m.updated_time } else { '-' }))
    if (-not $inner -or $inner.PSObject.Properties.Count -eq 0) {
      Write-Output '(empty secret)'
      break
    }
    $want = $null
    if ($optFields) {
      $want = @($optFields -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }
    $props = @($inner.PSObject.Properties | Sort-Object Name)
    foreach ($p in $props) {
      if ($want -and $want -notcontains $p.Name) { continue }
      if ($optLengths) {
        $v = $p.Value
        if ($v -is [System.Collections.IList] -and $v -isnot [string]) { $t = "array[$($v.Count)]" }
        elseif ($v -is [System.Management.Automation.PSCustomObject]) { $t = 'object' }
        elseif ($null -eq $v) { $t = 'null' }
        else { $t = $v.GetType().Name.ToLowerInvariant() }
        $rep = if ($v -is [string]) { $v } else { ($v | ConvertTo-Json -Compress -Depth 10) }
        Write-Output ("{0}`t{1}`tlen={2}" -f $p.Name, $t, $rep.Length)
      } else {
        Write-Output ("{0}`t{1}" -f $p.Name, (Format-SecretValue $p.Value $cap))
      }
    }
  }

  'raw' {
    if ($pos.Count -lt 1) { Show-Usage }
    $apiPath = $pos[0].TrimStart('/')
    if (-not $apiPath) { Show-Usage }
    $listMode = $false
    if ($pos.Count -ge 2) {
      switch ($pos[1]) {
        'LIST' { $listMode = $true }
        'GET'  { }
        default { [Console]::Error.WriteLine('Only GET/LIST are allowed (read-only).'); exit 2 }
      }
    }
    $r = Invoke-VaultApi $apiPath -List:$listMode
    if ($null -ne $r) {
      $s = ($r | ConvertTo-Json -Depth 20 -Compress)
      if ($s.Length -gt 20000) { $s = $s.Substring(0, 20000) }
      Write-Output $s
    }
  }
}

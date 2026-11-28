#Requires -Version 7.0
<#
.SYNOPSIS
Saves TestRail credentials to the harness .env file (upsert). Secrets arrive
on the pipeline, never in the argument list:
  pipeline item 1: TESTRAIL_USER (email)   (required)
  pipeline item 2: TESTRAIL_API_KEY        (required)
  pipeline item 3: base URL                (optional; blank -> corporate default)
A single piped string containing embedded newlines is accepted too.

Optional parameters (upsert only when given):
  -TestRailBaseUrl      -> TESTRAIL_BASE_URL
  -EnvFile              explicit .env location (default: harness-aware)

Behavior:
  - Upserts TESTRAIL_USER and TESTRAIL_API_KEY (+ TESTRAIL_BASE_URL when given).
  - Removes the legacy TESTRAIL_URL line so base-URL mode is unambiguous.
  - Preserves all unrelated keys (e.g. JIRA_PAT), comments, blanks.
  - Tolerates CRLF input files; writes UTF-8 without BOM, LF endings.
  - Prints only masked confirmations (last 4 chars of the API key).

.EXAMPLE
"$user", "$key" | & <skill>/scripts/Save-TestRailCredentials.ps1
#>
[CmdletBinding()]
param(
  [string]$TestRailBaseUrl,
  [Parameter(Position = 0)]
  [string]$EnvFile,
  [Parameter(ValueFromPipeline = $true)]
  [AllowEmptyString()]
  [string]$PipedLine
)

begin {
  $script:pipedLines = New-Object System.Collections.Generic.List[string]
}

process {
  $null = $script:pipedLines.Add([string]$PipedLine)
}

end {
  $ErrorActionPreference = 'Stop'

  function Resolve-HarnessEnvFile {
    param([string]$ScriptPath)
    if ($ScriptPath -match '[/\\]\.claude[/\\]skills[/\\]') {
      Join-Path $HOME '.claude' '.env'
    }
    elseif ($ScriptPath -match '[/\\]\.pi[/\\]agent[/\\]') {
      Join-Path $HOME '.pi' 'agent' '.env'
    }
    elseif ($env:PI_CODING_AGENT -eq 'true') {
      Join-Path $HOME '.pi' 'agent' '.env'
    }
    else {
      Join-Path (Join-Path (Join-Path $HOME '.config') 'kilo') '.env'
    }
  }

  if ([string]::IsNullOrWhiteSpace($EnvFile)) {
    $EnvFile = Resolve-HarnessEnvFile $MyInvocation.MyCommand.Path
  }

  $parts = (($script:pipedLines -join "`n") -replace "`r", '') -split "`n"
  $user = if ($parts.Count -ge 1) { $parts[0].Trim() } else { '' }
  $apiKey = if ($parts.Count -ge 2) { $parts[1].Trim() } else { '' }
  $stdinUrl = if ($parts.Count -ge 3) { $parts[2].Trim() } else { '' }

  if (-not $user -or -not $apiKey) {
    [Console]::Error.WriteLine('Expected stdin lines: 1 = TESTRAIL_USER (email), 2 = TESTRAIL_API_KEY.')
    [Console]::Error.WriteLine('  "$user", "$key" | & Save-TestRailCredentials.ps1 [-TestRailBaseUrl <url>]')
    exit 2
  }
  $baseUrl = if ($TestRailBaseUrl) { $TestRailBaseUrl } else { $stdinUrl }

  function Mask-Secret {
    param([string]$s)
    if ($s.Length -gt 4) { return ('…' + $s.Substring($s.Length - 4)) } else { return '••••' }
  }

  $managedKeys = 'TESTRAIL_BASE_URL', 'TESTRAIL_USER', 'TESTRAIL_API_KEY', 'TESTRAIL_URL'

  $kept = @()
  if (Test-Path -LiteralPath $EnvFile) {
    foreach ($line in (Get-Content -LiteralPath $EnvFile)) {
      $isManaged = $false
      foreach ($k in $managedKeys) {
        if ($line -match "^\s*(?:export\s+)?${k}\s*=") { $isManaged = $true; break }
      }
      if (-not $isManaged) { $kept += $line }
    }
  }

  $newLines = @("TESTRAIL_USER=$user", "TESTRAIL_API_KEY=$apiKey")
  if ($baseUrl) { $newLines = @("TESTRAIL_BASE_URL=$baseUrl") + $newLines }

  $outDir = Split-Path -Parent $EnvFile
  if ($outDir -and -not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }

  [System.IO.File]::WriteAllText($EnvFile, (((@($kept) + $newLines) -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding($false)))

  Write-Output "Saved TestRail credentials to: $EnvFile"
  Write-Output "  TESTRAIL_USER = $user"
  Write-Output ("  TESTRAIL_API_KEY = " + (Mask-Secret $apiKey) + "  (masked)")
  if ($baseUrl) {
    Write-Output "  TESTRAIL_BASE_URL = $baseUrl"
  }
  else {
    Write-Output '  TESTRAIL_BASE_URL not set (the corporate default is used at runtime).'
  }
  Write-Output 'Running sessions do not see new values until restarted.'
}

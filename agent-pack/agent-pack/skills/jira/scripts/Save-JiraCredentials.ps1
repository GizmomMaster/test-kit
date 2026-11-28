#Requires -Version 7.0
<#
.SYNOPSIS
Saves Jira (and optionally Confluence) personal access tokens to the harness
.env file (upsert). Secrets arrive on the pipeline, never in the argument list:
  pipeline item 1: Jira PAT            (required)
  pipeline item 2: Confluence PAT      (optional; blank -> Confluence reuses JIRA_PAT)
A single piped string containing an embedded newline is accepted too.

Optional parameters (upsert only when given):
  -JiraBaseUrl          -> JIRA_BASE_URL
  -ConfluenceBaseUrl    -> CONFLUENCE_BASE_URL
  -EnvFile              explicit .env location (default: harness-aware)

Behavior:
  - Upserts JIRA_PAT (+ CONFLUENCE_PAT when given, + URL lines when given).
  - Removes legacy basic-auth lines (JIRA_USERNAME/JIRA_PASSWORD/JIRA_EMAIL/
    JIRA_API_TOKEN) so PAT mode is unambiguous.
  - Preserves all unrelated keys (e.g. ABDT_GITLAB_TOKEN), comments, blanks.
  - Tolerates CRLF input files; writes UTF-8 without BOM, LF endings.
  - Prints only masked confirmations (last 4 chars of each secret).

.EXAMPLE
"jira-pat-value" | & <skill>/scripts/Save-JiraCredentials.ps1 -JiraBaseUrl "https://team.akbars.ru"
#>
[CmdletBinding()]
param(
  [string]$JiraBaseUrl,
  [string]$ConfluenceBaseUrl,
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
    else {
      Join-Path (Join-Path (Join-Path $HOME '.config') 'kilo') '.env'
    }
  }

  if ([string]::IsNullOrWhiteSpace($EnvFile)) {
    $EnvFile = Resolve-HarnessEnvFile $MyInvocation.MyCommand.Path
  }

  $parts = (($script:pipedLines -join "`n") -replace "`r", '') -split "`n"
  $jiraPat = if ($parts.Count -ge 1) { $parts[0].Trim() } else { '' }
  $confPat = if ($parts.Count -ge 2) { $parts[1].Trim() } else { '' }

  if (-not $jiraPat) {
    throw 'Expected the Jira personal access token as the first pipeline line. Example: "pat" | & Save-JiraCredentials.ps1'
  }

  function Mask-Secret {
    param([string]$s)
    if ($s.Length -gt 4) { return ('…' + $s.Substring($s.Length - 4)) } else { return '••••' }
  }

  $managedKeys = 'JIRA_BASE_URL', 'CONFLUENCE_BASE_URL', 'JIRA_PAT', 'CONFLUENCE_PAT', 'JIRA_USERNAME', 'JIRA_PASSWORD', 'JIRA_EMAIL', 'JIRA_API_TOKEN'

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

  $newLines = @()
  if ($JiraBaseUrl)       { $newLines += "JIRA_BASE_URL=$JiraBaseUrl" }
  if ($ConfluenceBaseUrl) { $newLines += "CONFLUENCE_BASE_URL=$ConfluenceBaseUrl" }
  $newLines += "JIRA_PAT=$jiraPat"
  if ($confPat)           { $newLines += "CONFLUENCE_PAT=$confPat" }

  $outDir = Split-Path -Parent $EnvFile
  if ($outDir -and -not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }

  [System.IO.File]::WriteAllText($EnvFile, (((@($kept) + $newLines) -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding($false)))

  Write-Output "Saved Jira personal access token to: $EnvFile"
  if ($JiraBaseUrl)       { Write-Output "  JIRA_BASE_URL = $JiraBaseUrl" }
  if ($ConfluenceBaseUrl) { Write-Output "  CONFLUENCE_BASE_URL = $ConfluenceBaseUrl" }
  Write-Output ("  JIRA_PAT = " + (Mask-Secret $jiraPat) + "  (masked)")
  if ($confPat) {
    Write-Output ("  CONFLUENCE_PAT = " + (Mask-Secret $confPat) + "  (masked)")
  }
  else {
    Write-Output '  CONFLUENCE_PAT not set (the confluence skill will reuse JIRA_PAT).'
  }
  Write-Output 'Running sessions do not see new values until restarted.'
}

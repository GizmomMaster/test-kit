#Requires -Version 7.0
<#
.SYNOPSIS
Resolves Confluence credentials (CONFLUENCE_BASE_URL + CONFLUENCE_PAT) for the
confluence skill.

.DESCRIPTION
Outputs a single PSCustomObject with properties: BaseUrl, Pat, EnvFile.
The PAT resolves as: CONFLUENCE_PAT, falling back to JIRA_PAT (one shared token
works when both products are issued from the same admin area). BaseUrl:
process env -> harness .env -> built-in corporate default https://kb.akbars.ru.
Harness-aware .env location:
  - Claude copy of the skill (~/.claude/skills/...)   -> ~/.claude/.env
  - Kilo copy of the skill (~/.config/kilo/skills/...) -> ~/.config/kilo/.env
Override the .env path with -EnvFile (an explicit location).

The Pat property must never be printed. Throws when no PAT is available.

.EXAMPLE
$cred = & <skill>/scripts/Get-ConfluenceCredentials.ps1
$base = $cred.BaseUrl.TrimEnd('/')
#>
[CmdletBinding()]
param(
  [Parameter(Position = 0)]
  [string]$EnvFile
)

$ErrorActionPreference = 'Stop'

function Resolve-HarnessEnvFile {
  param([string]$ScriptPath)
  if ($ScriptPath -match '[/\\]\.claude[/\\]skills[/\\]') {
    Join-Path $HOME '.claude' '.env'
  }
  elseif ($ScriptPath -match '[/\\]\.pi[/\\]agent[/\\]skills[/\\]') {
    Join-Path $HOME '.pi' 'agent' '.env'
  }
  elseif ($env:PI_CODING_AGENT -eq 'true') {
    # pi fallback: явный маркер окружения (симлинки/кастомные пути).
    Join-Path $HOME '.pi' 'agent' '.env'
  }
  else {
    Join-Path (Join-Path (Join-Path $HOME '.config') 'kilo') '.env'
  }
}

# Returns the value of the first present key among $Keys: process environment
# first, then the .env file (empty string when none match). Surrounding
# quotes on the stored value are stripped.
function Resolve-Key {
  param([string[]]$Keys, [string]$EnvFile)
  foreach ($key in $Keys) {
    $val = [Environment]::GetEnvironmentVariable($key)
    if (-not [string]::IsNullOrWhiteSpace($val)) { return $val.Trim() }
    if (Test-Path -LiteralPath $EnvFile) {
      foreach ($line in (Get-Content -LiteralPath $EnvFile)) {
        if ($line -match "^\s*(?:export\s+)?${key}\s*=\s*(.+)$") {
          $val = $Matches[1].Trim().Trim('"').Trim("'")
          if ($val -ne '') { return $val }
        }
      }
    }
  }
  return ''
}

if ([string]::IsNullOrWhiteSpace($EnvFile)) {
  $EnvFile = Resolve-HarnessEnvFile $MyInvocation.MyCommand.Path
}

$pat = Resolve-Key -Keys @('CONFLUENCE_PAT', 'JIRA_PAT') -EnvFile $EnvFile
if ([string]::IsNullOrWhiteSpace($pat)) {
  throw ("Missing Confluence credential: CONFLUENCE_PAT (or shared JIRA_PAT). " +
         "Set it in the process environment or in: $EnvFile. Save interactively " +
         "with the jira skill: Save-JiraCredentials.ps1 (pipeline: Jira PAT, " +
         "optional second line Confluence PAT).")
}

$baseUrl = Resolve-Key -Keys @('CONFLUENCE_BASE_URL') -EnvFile $EnvFile
if ([string]::IsNullOrWhiteSpace($baseUrl)) { $baseUrl = 'https://kb.akbars.ru' }

[PSCustomObject]@{
  BaseUrl = $baseUrl
  Pat     = $pat
  EnvFile = $EnvFile
}

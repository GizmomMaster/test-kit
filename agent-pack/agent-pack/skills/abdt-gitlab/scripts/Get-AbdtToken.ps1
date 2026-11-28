<#
.SYNOPSIS
  Reads the ABDT GitLab personal access token from the harness .env file.

.DESCRIPTION
  Returns the token value as a string for capture by other scripts.
  Do NOT print the returned value to logs, chat output, or commit it.
  Prefer Clone-AbdtRepo.ps1 / Find-AbdtRepo.ps1 which use this internally
  so the token never enters the agent context.

  The default .env path is harness-aware:
    - Claude copy of the skill (~/.claude/skills/...) -> ~/.claude/.env
    - Kilo copy of the skill (~/.config/kilo/skills/...) -> ~/.config/kilo/.env
  Override with -EnvFile if a custom location is needed.

.OUTPUTS
  System.String. The token value, or empty string if not found.
#>
[CmdletBinding()]
param(
    [string]$EnvFile = $null
)

function Get-HarnessEnvFile {
    $scriptPath = $PSCommandPath
    if ($scriptPath -match '\.claude[\\/]skills[\\/]') {
        return (Join-Path $HOME '.claude' '.env')
    }
    if ($scriptPath -match '\.pi[\\/]agent[\\/]skills[\\/]') {
        return (Join-Path $HOME '.pi' 'agent' '.env')
    }
    # pi fallback: явный маркер окружения (симлинки/кастомные пути).
    if ($env:PI_CODING_AGENT -eq 'true') {
        return (Join-Path $HOME '.pi' 'agent' '.env')
    }
    # Kilo (and any other layout) keeps the token in ~/.config/kilo/.env.
    return (Join-Path $HOME '.config' 'kilo' '.env')
}

if ([string]::IsNullOrEmpty($EnvFile)) {
    $EnvFile = Get-HarnessEnvFile
}

if (-not (Test-Path -LiteralPath $EnvFile)) {
    Write-Error "Env file not found: $EnvFile. Create it with ABDT_GITLAB_TOKEN=<token>."
    return ''
}

$line = Get-Content -LiteralPath $EnvFile -ErrorAction SilentlyContinue |
    Where-Object { $_ -match '^\s*ABDT_GITLAB_TOKEN\s*=' } |
    Select-Object -First 1

if (-not $line) {
    Write-Error "ABDT_GITLAB_TOKEN not found in $EnvFile."
    return ''
}

$token = ($line -replace '^\s*ABDT_GITLAB_TOKEN\s*=\s*', '' -replace '\s*#.*$', '').Trim()

if ([string]::IsNullOrEmpty($token)) {
    Write-Error "ABDT_GITLAB_TOKEN is empty in $EnvFile."
    return ''
}

return $token

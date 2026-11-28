<#
.SYNOPSIS
  Saves the ABDT GitLab token to the harness .env file (masked output).

.DESCRIPTION
  Reads the token from the PowerShell pipeline so the value never appears in
  the process argument list. Upserts the ABDT_GITLAB_TOKEN line in the .env
  file. Prints only a masked confirmation (last 4 characters, e.g.
  "...abcd") -- never the full token.

  The default .env path is harness-aware:
    - Claude copy of the skill (~/.claude/skills/...) -> ~/.claude/.env
    - Kilo copy of the skill (~/.config/kilo/skills/...) -> ~/.config/kilo/.env
  Override with -EnvFile if a custom location is needed.

  Usage:
    $token | & Set-AbdtToken.ps1
    'glpat-xxxxxxxxxxxx' | & Set-AbdtToken.ps1
    'glpat-...' | & Set-AbdtToken.ps1 -EnvFile C:\path\.env

.OUTPUTS
  System.String. A masked confirmation such as "Token saved (...abcd) to <path>".
#>
[CmdletBinding()]
param(
    [Parameter(ValueFromPipeline = $true)]
    [string]$InputObject,
    [string]$EnvFile = $null
)

begin {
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
    $collected = [System.Collections.Generic.List[string]]::new()
    if ([string]::IsNullOrEmpty($EnvFile)) {
        $EnvFile = Get-HarnessEnvFile
    }
}

process {
    if ($null -ne $InputObject) { $collected.Add($InputObject) }
}

end {
    $token = ($collected -join "`n").Trim()

    if ([string]::IsNullOrEmpty($token)) {
        Write-Error 'No token received on the pipeline. Pipe the token value, e.g. $token | & Set-AbdtToken.ps1'
        exit 1
    }

    $dir = Split-Path -Parent $EnvFile
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }

    $lines = @()
    if (Test-Path -LiteralPath $EnvFile) {
        $lines = @(Get-Content -LiteralPath $EnvFile -ErrorAction SilentlyContinue)
    }

    $replaced = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*ABDT_GITLAB_TOKEN\s*=') {
            $lines[$i] = "ABDT_GITLAB_TOKEN=$token"
            $replaced = $true
            break
        }
    }
    if (-not $replaced) {
        $lines += "ABDT_GITLAB_TOKEN=$token"
    }

    Set-Content -LiteralPath $EnvFile -Value $lines -Encoding UTF8

    # Print only a masked confirmation -- never the full token.
    $tail = if ($token.Length -ge 4) { $token.Substring($token.Length - 4) } else { $token }
    Write-Output "Token saved (...$tail) to $EnvFile"
}
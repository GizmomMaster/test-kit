#!/usr/bin/env pwsh
<#
.SYNOPSIS
    agent-pack: тонкая обёртка правки канона агента для людей.

.DESCRIPTION
    Открывает canon/<name>.md в редакторе, после закрытия редактора запускает
    scripts/generate.ps1 (валидаторы) и при успехе делает локальный коммит
    canon+dist одним коммитом. Push/MR — вручную или через skill pack-maintenance:
    git push -o merge_request.create -o merge_request.target=main

.EXAMPLE
    ./scripts/edit-agent.ps1 coder            # открыть canon/coder.md
    ./scripts/edit-agent.ps1 coder -NoEdit    # пропустить редактор (только generate+commit)
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Name,
    [switch]$NoEdit,
    [string]$Editor = ""
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$packRoot = Split-Path -Parent $PSScriptRoot
$canonFile = Join-Path $packRoot "canon/$Name.md"
if (-not (Test-Path -LiteralPath $canonFile)) {
    Write-Error "canon/$Name.md не найден. Доступные: $((Get-ChildItem (Join-Path $packRoot 'canon') -Filter '*.md' | ForEach-Object { $_.BaseName }) -join ', ')"
}

# 1. Редактор
if (-not $NoEdit) {
    if ([string]::IsNullOrEmpty($Editor)) {
        $Editor = if ($env:EDITOR) { $env:EDITOR } elseif (Get-Command code -ErrorAction SilentlyContinue) { "code" } else { "notepad" }
    }
    Write-Host "Открываю $canonFile в '$Editor' (правьте только canon, не dist)..."
    if ($Editor -eq "code") { & code --wait $canonFile } else { & $Editor $canonFile }
}

# 2. Генерация с валидаторами
& (Join-Path $PSScriptRoot "generate.ps1")
if ($LASTEXITCODE -ne 0) {
    Write-Error "Валидация не прошла — коммит не выполняется. Исправьте canon и повторите."
}

# 3. Коммит canon+dist одним коммитом (только если есть изменения)
git -C $packRoot add canon/ dist/
$staged = git -C $packRoot diff --cached --name-only
if (-not $staged) {
    Write-Host "Нет изменений — коммит пропущен."
    return
}
$oldBaseline = $null
try { $oldBaseline = git -C $packRoot show "HEAD:canon/baseline.json" 2>$null | ConvertFrom-Json } catch {}
$baselineNote = ""
if ($oldBaseline) {
    $newBaseline = Get-Content (Join-Path $packRoot "canon/baseline.json") -Raw | ConvertFrom-Json
    foreach ($p in $newBaseline.PSObject.Properties) {
        $old = $oldBaseline.PSObject.Properties[$p.Name]
        if ($old -and $old.Value -lt [int]$p.Value) {
            $baselineNote += "`n  baseline[$($p.Name)]: $($old.Value) -> $($p.Value)"
        }
    }
}
$msg = "agent($Name): правка канона" + $(if ($baselineNote) { "`n`nПовышение baseline:$baselineNote" })
git -C $packRoot commit -m $msg
Write-Host ""
Write-Host "Готово. Дальше (вручную или через pack-maintenance):"
Write-Host "  git pull --rebase && git push -o merge_request.create -o merge_request.target=main"

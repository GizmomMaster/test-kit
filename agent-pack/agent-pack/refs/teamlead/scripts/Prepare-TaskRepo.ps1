#!/usr/bin/env pwsh
<#
.SYNOPSIS
    agent-pack / AI SDLC (aibars): подготовка рабочей копии задачи (шаги 1, 3-4 команды /task-start).

.DESCRIPTION
    Идемпотентная подготовка репозитория с подмодулями:
      1. Preflight (read-only, до любых изменений): detached HEAD и незакоммиченные
         изменения в отслеживаемых файлах (aibars + все инициализированные подмодули)
         -> abort (exit 2), ничего не изменено.
      2. Синхронизация: git submodule update --init --recursive.
      3. Ветки feature/<KEY>-<SLUG> (идемпотентно: существующая ветка — только переход).
    Варианты:
      A - база dev: корень и все подмодули: checkout dev -> pull --ff-only origin dev -> ветка.
      B - feature-from-feature: корень остаётся на feature/*-ветке эпика (pull --ff-only),
          ветка от неё; подмодули - как в варианте A.
    Гейты варианта Б (апрув QA в Jira-родителе + подтверждение пользователя) проверяет
    человек/агент ДО запуска. Коммиты, push, MR скрипт не выполняет (human-in-the-middle).
    Повторный запуск безопасен и продолжает с прерванного места.

.PARAMETER Key
    Jira-ключ задачи, например LP-5434.

.PARAMETER Slug
    Короткий суффикс ветки, например v2-confirmation-routing.

.PARAMETER Variant
    A - база dev (канон); B - feature-from-feature (стекинг на текущую feature/*-ветку корня).

.PARAMETER RepoRoot
    Корень суперпроекта (по умолчанию - текущий каталог).

.PARAMETER DryRun
    Только preflight и план действий, без изменений.

.EXAMPLE
    ./Prepare-TaskRepo.ps1 -Key LP-5434 -Slug v2-confirmation-routing -Variant A

.EXAMPLE
    ./prepare-task-repo.sh -k LP-5434 -s v2-confirmation-routing -v B -r /repos/aibars --dry-run
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Key,
    [Parameter(Mandatory = $true)][string]$Slug,
    [Parameter(Mandatory = $true)][ValidateSet('A', 'B')][string]$Variant,
    [string]$RepoRoot = (Get-Location).Path,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

$Branch = "feature/$Key-$Slug"

function Invoke-Git([string]$Repo, [string[]]$GitArgs) {
    # EAP=Continue локально: git пишет прогресс в stderr; с 2>&1 и EAP=Stop
    # PowerShell 5.1 превращает первую stderr-строку в NativeCommandError.
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & git -C $repo @GitArgs 2>&1
    }
    finally {
        $ErrorActionPreference = $prevEap
    }
    if ($LASTEXITCODE -ne 0) {
        throw ("git {0} -> код {1}: {2}" -f ($GitArgs -join ' '), $LASTEXITCODE, (($out | Out-String).Trim()))
    }
    return ,@($out | ForEach-Object { [string]$_ })
}

function Get-SubmodulePaths([string]$root) {
    $result = New-Object System.Collections.Generic.List[string]
    if (-not (Test-Path -LiteralPath (Join-Path $root '.gitmodules'))) { return $result }
    $lines = & git -C $root config --file .gitmodules --get-regexp '\.path'
    if ($LASTEXITCODE -ne 0) { return $result }
    foreach ($line in @($lines)) {
        if ([string]::IsNullOrWhiteSpace([string]$line)) { continue }
        $rel = ($line -split '\s+', 2)[1].Trim()
        $full = Join-Path $root $rel
        if (Test-Path -LiteralPath (Join-Path $full '.git')) {
            $result.Add($full)
            foreach ($nested in (Get-SubmodulePaths $full)) { $result.Add($nested) }
        }
    }
    return $result
}

function Get-Branch([string]$repo) {
    $b = [string](& git -C $repo branch --show-current)
    if ($LASTEXITCODE -ne 0) { throw "Не удалось определить ветку в $repo" }
    return $b
}

function Test-BranchExists([string]$repo, [string]$name) {
    & git -C $repo show-ref --verify --quiet "refs/heads/$name"
    return ($LASTEXITCODE -eq 0)
}

if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot '.git'))) {
    throw "RepoRoot не git-репозиторий: $RepoRoot"
}

# ---------------------------------------------------------------- Phase 1: preflight (read-only)
$repos = @($RepoRoot) + @(Get-SubmodulePaths $RepoRoot)
# относительные пути подмодулей (для распознавания дрейфа gitlink-указателей в корне)
$rootSubsRel = @(Get-SubmodulePaths $RepoRoot | ForEach-Object { ($_.Substring($RepoRoot.Length + 1)) -replace '\\', '/' })

$detached = @()
$dirty = @()
$pointerDrift = 0
foreach ($r in $repos) {
    $b = Get-Branch $r
    if ([string]::IsNullOrWhiteSpace($b)) { $detached += $r; continue }
    $st = @(& git -C $r status --porcelain)
    $tracked = @($st | Where-Object { -not $_.StartsWith('??') })
    if ($r -eq $RepoRoot -and $rootSubsRel.Count -gt 0) {
        # Дрейф submodule-указателей (M <submodule>) — не блокирует: человек закоммитит
        # актуальные указатели на ветке задачи. Остальные изменения отслеживаемых файлов — блокируют.
        $tracked = @($tracked | Where-Object {
            if ($_.Length -lt 4) { return $true }
            $status = $_.Substring(0, 2).Trim()
            $path = $_.Substring(3).Trim()
            -not ($status -eq 'M' -and $rootSubsRel -contains ($path -replace '\\', '/'))
        })
        $pointerDrift += ($st | Where-Object { -not $_.StartsWith('??') }).Count - $tracked.Count
    }
    if ($tracked.Count -gt 0) { $dirty += $r }
}

if ($detached.Count -gt 0) {
    Write-Host "ПРЕРВАНО (ничего не изменено): detached HEAD в:" -ForegroundColor Red
    foreach ($r in $detached) { Write-Host "  - $r" }
    Write-Host "Восстановите ветки (например: git submodule foreach --recursive `"git checkout dev`") и повторите запуск."
    exit 2
}
if ($dirty.Count -gt 0) {
    Write-Host "ПРЕРВАНО (ничего не изменено): незакоммиченные изменения в отслеживаемых файлах:" -ForegroundColor Red
    foreach ($r in $dirty) {
        Write-Host "  - $r"
        & git -C $r status --porcelain | Where-Object { -not $_.StartsWith('??') } | ForEach-Object { Write-Host "      $_" }
    }
    Write-Host "Закоммитьте или откатите изменения (git-операции выполняет человек) и повторите запуск."
    exit 2
}
if ($pointerDrift -gt 0) {
    Write-Host "Примечание: в корне есть дрейф submodule-указателей ($pointerDrift) — не блокирует; человек закоммитит актуальные указатели на ветке задачи."
}
Write-Host "Preflight: OK — $($repos.Count) репозиториев, detached HEAD нет, деревья чисты."

# --- Variant B: базовая проверка корня (до любых изменений)
if ($Variant -eq 'B') {
    $rootBranch = Get-Branch $RepoRoot
    if ($rootBranch -eq 'dev') {
        throw "Вариант Б неприменим: aibars на 'dev'; стекинг требует feature/*-ветки эпика (например, feature/<EPIC>-planning)."
    }
    if ($rootBranch -ne $Branch -and $rootBranch -notlike '*-planning') {
        Write-Host ("ВНИМАНИЕ: стекинг на '{0}' без суффикса -planning — убедитесь, что это задумано (база варианта Б — ветка эпика feature/<EPIC>-planning)." -f $rootBranch) -ForegroundColor Yellow
    }
}

function Get-PlannedAction([string]$repo, [string]$current) {
    $exists = Test-BranchExists $repo $Branch
    if ($Variant -eq 'B' -and $repo -eq $RepoRoot) {
        if ($exists) { return "checkout '$Branch' (ветка уже существует)" }
        return "pull --ff-only origin '$current' -> git checkout -b $Branch (стекинг на '$current')"
    }
    if ($exists) { return "checkout '$Branch' (ветка уже существует)" }
    if ($current -eq 'dev') { return "pull --ff-only origin dev -> git checkout -b $Branch" }
    return "checkout dev -> pull --ff-only origin dev -> git checkout -b $Branch (с '$current')"
}

if ($DryRun) {
    Write-Host "DryRun: изменений не будет. План действий:"
    foreach ($r in $repos) {
        $rel = if ($r -eq $RepoRoot) { '<корень>' } else { $r.Substring($RepoRoot.Length + 1) }
        $b = Get-Branch $r
        Write-Host ("  {0} (сейчас: {1}): {2}" -f $rel, $b, (Get-PlannedAction $r $b))
    }
    Write-Host "Синхронизация подмодулей (git submodule update --init --recursive) в DryRun не выполнялась."
    exit 0
}

# ---------------------------------------------------------------- Phase 2: sync
Write-Host "Синхронизация подмодулей..."
& git -C $RepoRoot submodule update --init --recursive
if ($LASTEXITCODE -ne 0) { throw "git submodule update --init --recursive завершился с ошибкой." }
$repos = @($RepoRoot) + @(Get-SubmodulePaths $RepoRoot)   # --init мог добавить подмодули

# ---------------------------------------------------------------- Phase 3: branches
$rows = New-Object System.Collections.Generic.List[string]
$failed = New-Object System.Collections.Generic.List[string]

foreach ($r in $repos) {
    $rel = if ($r -eq $RepoRoot) { '<корень>' } else { $r.Substring($RepoRoot.Length + 1) }
    try {
        $cur = Get-Branch $r
        $exists = Test-BranchExists $r $Branch
        if ($exists) {
            Invoke-Git $r @('checkout', $Branch) | Out-Null
            $rows.Add(("{0,-45} на ветке {1} (уже существовала)" -f $rel, $Branch))
            continue
        }
        if ($Variant -eq 'B' -and $r -eq $RepoRoot) {
            Invoke-Git $r @('fetch', 'origin') | Out-Null
            Invoke-Git $r @('pull', '--ff-only', 'origin', $cur) | Out-Null
            Invoke-Git $r @('checkout', '-b', $Branch) | Out-Null
            $rows.Add(("{0,-45} ветка {1} создана от '{2}' (pull --ff-only)" -f $rel, $Branch, $cur))
            continue
        }
        # Вариант A (и подмодули варианта Б): база dev
        Invoke-Git $r @('fetch', 'origin') | Out-Null
        if ($cur -ne 'dev') {
            Invoke-Git $r @('checkout', 'dev') | Out-Null
        }
        Invoke-Git $r @('pull', '--ff-only', 'origin', 'dev') | Out-Null
        Invoke-Git $r @('checkout', '-b', $Branch) | Out-Null
        if ($cur -eq 'dev') {
            $rows.Add(("{0,-45} ветка {1} создана от dev" -f $rel, $Branch))
        } else {
            $rows.Add(("{0,-45} ветка {1} создана от dev (переключение с '{2}')" -f $rel, $Branch, $cur))
        }
    }
    catch {
        Write-Host "  ОШИБКА [$rel]: $($_.Exception.Message)" -ForegroundColor Red
        $failed.Add(("{0}: {1}" -f $rel, $_.Exception.Message))
        $rows.Add(("{0,-45} ОШИБКА: {1}" -f $rel, $_.Exception.Message))
    }
}

# ---------------------------------------------------------------- Report
Write-Host ""
Write-Host "=================== ОТЧЁТ ==================="
Write-Host ("Задача: {0}, ветка: {1}, вариант: {2}" -f $Key, $Branch, $Variant)
foreach ($line in $rows) { Write-Host "  $line" }
if ($Variant -eq 'B') {
    Write-Host ""
    Write-Host "Merge-порядок варианта Б: сначала MR эпика feature/<EPIC>-planning в dev, затем дочерний MR."
}
Write-Host ""
Write-Host "Коммиты, push и MR выполняет человек (human-in-the-middle); повторный запуск скрипта безопасен."

if ($failed.Count -gt 0) { exit 1 }
exit 0

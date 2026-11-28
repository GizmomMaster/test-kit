<#
.SYNOPSIS
    agent-pack: install/update/rollback of the pack on a machine (Windows).

.DESCRIPTION
    Idempotent:
      1. works on a repo clone at $PackPath; -Update -> git pull --ff-only; -Pin <tag> -> fetch --tags + checkout.
      2. creates NTFS junctions (no admin rights required) for the neutral anchors:
            $HOME\.agent-pack\refs     -> <pack>\refs   (neutral anchor for agent bodies)
            $HOME\.agent-pack\skills   -> <pack>\skills (stable path to skill scripts for children)
         Kilo is NOT junctioned anymore: agents/commands/skills/MCP ship via the
         Kilo plugin (see KILO-PLUGIN.md). Legacy kilo
         junctions pointing to this pack are removed automatically during migration.
         Claude Code is NOT junctioned either: agents/commands/skills/MCP ship via the
         agent-pack plugin (see CLAUDE-PLUGIN.md). Legacy claude junctions
         pointing to this pack are removed automatically during migration.
      3. copies pi/instructions/AGENTS.md -> $HOME\.pi\agent\AGENTS.md and
         templates/settings/claude-md.md -> $HOME\.claude\CLAUDE.md (native global
         context files; pack-managed markers, foreign files are backed up)
      4. junction idempotency:
           junction to the same target   -> skip
           real directory with files     -> backup <name>.backup-<date> next to it + warning
           junction to another target    -> recreate
           missing                       -> create (with parents)
      5. report: pack version, created/skipped links, backed-up files, presence
         of Claude model aliases in ~/.claude/settings.json.

.EXAMPLE
    # first install (two steps: the script ships inside the pack, there is no
    # separate distribution channel):
    git clone https://gitlab.akbars.tech/sharedprojects/abdt.llm.agentpack.git C:\tools\agent-pack
    C:\tools\agent-pack\scripts\setup.ps1

.EXAMPLE
    ./scripts/setup.ps1 -Update
    ./scripts/setup.ps1 -Pin v2026.08.28
    ./scripts/setup.ps1 -Uninstall
    ./scripts/setup.ps1 -InstallAutoUpdate
    ./scripts/setup.ps1 -SkipDeps

.NOTES
    -Pin and -InstallAutoUpdate are incompatible: the daily pull would silently drop the pin.
    Windows-only (junctions); not run in CI.
    Installs missing tool dependencies (pwsh 7, jq) via winget unless -SkipDeps;
    curl ships with Windows 10+ and Git for Windows, git is required (checked, not installed).
#>

[CmdletBinding()]
param(
    [string]$PackPath = "C:\tools\agent-pack",
    [string]$Pin = "",
    [switch]$Update,
    [switch]$Uninstall,
    [switch]$InstallAutoUpdate,
    # skip the tool-dependency preflight (pwsh/jq/curl)
    [switch]$SkipDeps
)

$ErrorActionPreference = "Stop"

if ($Pin -and $InstallAutoUpdate) {
    throw "-Pin and -InstallAutoUpdate combination is forbidden: the daily pull would silently drop the pin."
}

# ---------------------------------------------------------------- helpers
function Test-Junction([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $false }
    $item = Get-Item -LiteralPath $path -Force
    return ($item.LinkType -eq "Junction")
}

function Get-JunctionTarget([string]$path) {
    return (Get-Item -LiteralPath $path -Force).Target
}

function Remove-Junction([string]$path) {
    # deletes the reparse point itself, never recursing into the target
    [System.IO.Directory]::Delete($path, $false)
}

function New-JunctionSafe([string]$link, [string]$target) {
    $parent = Split-Path -Parent $link
    if (-not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    New-Item -ItemType Junction -Path $link -Value $target | Out-Null
}

$created = New-Object System.Collections.Generic.List[string]
$skipped  = New-Object System.Collections.Generic.List[string]
$recreated = New-Object System.Collections.Generic.List[string]
$backedUp = New-Object System.Collections.Generic.List[string]

function Install-OneJunction([string]$link, [string]$target) {
    Write-Host "--- $link"
    if (-not (Test-Path -LiteralPath $target)) { throw "junction target does not exist: $target" }

    if (Test-Junction $link) {
        $current = (Get-JunctionTarget $link)
        if ([string]$current -eq [string]$target) {
            Write-Host "    skip (junction already points to the target)"
            $script:skipped.Add("$link -> $target")
            return
        }
        Write-Host "    recreating (previous target: $current)"
        Remove-Junction $link
        New-JunctionSafe $link $target
        $script:recreated.Add("$link -> $target (was: $current)")
        return
    }

    if (Test-Path -LiteralPath $link) {
        # real directory/file
        if ((Get-Item -LiteralPath $link -Force).PSIsContainer) {
            $hasContent = @(Get-ChildItem -LiteralPath $link -Force -Recurse -File -ErrorAction SilentlyContinue).Count -gt 0
            if ($hasContent) {
                $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
                $backupPath = "$link.backup-$stamp"
                Write-Host "    REAL DIRECTORY WITH FILES -> backup: $backupPath"
                Move-Item -LiteralPath $link -Destination $backupPath -Force
                $script:backedUp.Add("$link -> $backupPath")
            } else {
                Write-Host "    empty real directory -> removing and creating junction"
                [System.IO.Directory]::Delete($link, $false)
            }
        } else {
            throw "$link exists and is a file — resolve manually."
        }
    }

    New-JunctionSafe $link $target
    Write-Host "    created -> $target"
    $script:created.Add("$link -> $target")
}

# ---------------------------------------------------------------- tool dependencies
# Skill scripts need: pwsh 7+ (PowerShell variants), jq + curl (bash variants in
# Git Bash; curl also ships with Windows). The optional .NET diagnostics layer
# (jb = headless Rider inspections, roslyn-language-server = C# LSP server for
# pi-lsp) rides dotnet global tools when dotnet is present. Missing tools are
# installed via winget when available; otherwise a manual instruction is
# printed. Non-fatal either way.
function Test-ToolDeps {
    if ($SkipDeps) { Write-Host "=== Tool deps: skipped (-SkipDeps) ==="; return }

    Write-Host "=== Tool dependencies (pwsh 7, jq, curl, dotnet tools: jb, roslyn-language-server) ==="
    $haveWinget = [bool](Get-Command winget -ErrorAction SilentlyContinue)
    $missing = @()

    $isPwsh7 = $PSVersionTable.PSVersion.Major -ge 7
    if ($isPwsh7) {
        Write-Host "  pwsh 7+      : OK ($($PSVersionTable.PSVersion.ToString()))"
    } else {
        $pwshCmd = Get-Command pwsh -ErrorAction SilentlyContinue
        if ($pwshCmd) {
            Write-Host "  pwsh 7+      : OK ($($pwshCmd.Source))"
        } else {
            Write-Host "  pwsh 7+      : MISSING (this script is running under Windows PowerShell $($PSVersionTable.PSVersion))" -ForegroundColor Yellow
            $missing += "pwsh"
        }
    }

    foreach ($t in @("jq", "curl")) {
        $c = Get-Command $t -ErrorAction SilentlyContinue
        if ($c) {
            Write-Host "  $($t.PadRight(13)): OK ($($c.Source))"
        } else {
            Write-Host "  $($t.PadRight(13)): MISSING" -ForegroundColor Yellow
            $missing += $t
        }
    }

    # Optional .NET diagnostics tools (headless inspections jb-inspect.sh and
    # the pi-lsp C# server) — dotnet global tools; the canonical
    # %USERPROFILE%\.dotnet\tools may be missing from PATH, so check it too.
    $dotnetCmd = Get-Command dotnet -ErrorAction SilentlyContinue
    if ($dotnetCmd) {
        $toolsDir = Join-Path $env:USERPROFILE ".dotnet\tools"
        foreach ($pair in @(@("jb", "JetBrains.ReSharper.GlobalTools"), @("roslyn-language-server", "roslyn-language-server"))) {
            $name = $pair[0]; $pkg = $pair[1]
            $c = Get-Command $name -ErrorAction SilentlyContinue
            if (-not $c) {
                $shim = Get-ChildItem $toolsDir -Filter "$name*" -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($shim) { $c = $shim }
            }
            if ($c) {
                Write-Host "  $($name.PadRight(22)): OK ($($c.Source))"
            } else {
                Write-Host "  $($name.PadRight(22)): MISSING (optional, diagnostics)" -ForegroundColor Yellow
                Write-Host "    install: dotnet tool install -g $pkg"
            }
        }
    } else {
        Write-Host "  [note] dotnet not found — optional .NET diagnostics tools (jb, roslyn-language-server) skipped"
    }

    if ($missing.Count -eq 0) { return }

    $wingetIds = @{ pwsh = "Microsoft.PowerShell"; jq = "jqlang.jq" }
    if (-not $haveWinget) {
        Write-Host "[warn] winget not found — install manually:" -ForegroundColor Yellow
        if ($missing -contains "pwsh") { Write-Host "  pwsh: https://aka.ms/powershell?referrer=aka.ms/install-powershell.msi or Microsoft Store" -ForegroundColor Yellow }
        if ($missing -contains "jq")   { Write-Host "  jq:   winget install --id jqlang.jq | scoop install jq | choco install jq" -ForegroundColor Yellow }
        return
    }

    foreach ($t in $missing) {
        $id = $wingetIds[$t]
        if (-not $id) { continue }
        Write-Host "  installing $t via winget ($id)..."
        & winget install --id $id -e --source winget --silent --accept-source-agreements --accept-package-agreements
        if ($LASTEXITCODE -eq 0) { Write-Host "  installed: $t" }
        else { Write-Host "  [warn] winget install failed for $t (exit $LASTEXITCODE) — install manually: winget install --id $id -e" -ForegroundColor Yellow }
    }
    Write-Host "[note] PATH is refreshed per terminal — restart the terminal (or the pi session) if tools were just installed." -ForegroundColor Cyan
}

# ---------------------------------------------------------------- git operations
function Get-PackVersion([string]$dir) {
    $v = git -C $dir describe --tags 2>$null
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($v)) {
        $v = (git -C $dir rev-parse --short HEAD 2>$null)
    }
    return $v
}

if (-not $Uninstall) {
    Test-ToolDeps
}

if (-not $Uninstall) {
    $git = Get-Command git -ErrorAction SilentlyContinue
    if (-not $git) { throw "git not found in PATH." }

    if (-not (Test-Path -LiteralPath (Join-Path $PackPath ".git"))) {
        $hint = 'first install per README: git clone https://gitlab.akbars.tech/sharedprojects/abdt.llm.agentpack.git "{0}", then rerun this script.' -f $PackPath
        throw "no pack repo clone at '$PackPath'. $hint"
    }

    $headRef = git -C $PackPath symbolic-ref -q HEAD
    $detached = ($LASTEXITCODE -ne 0)

    if ($Pin) {
        Write-Host "pinning to tag/branch: $Pin"
        git -C $PackPath fetch --tags --prune
        if ($LASTEXITCODE -ne 0) { throw "git fetch --tags failed." }
        git -C $PackPath checkout $Pin
        if ($LASTEXITCODE -ne 0) { throw "git checkout $Pin failed." }
    }
    elseif ($Update) {
        if ($detached) {
            throw "repo is in detached HEAD state (pinned). Update rejected; to unpin: git -C $PackPath checkout master"
        }
        Write-Host "updating the pack (git pull)..."
        git -C $PackPath pull --ff-only
        if ($LASTEXITCODE -ne 0) { throw "git pull failed." }
    }
}

# ---------------------------------------------------------------- junctions
$packRoot = (Resolve-Path -LiteralPath $PackPath).Path
$links = @(
    @{ link = Join-Path $HOME ".agent-pack\refs";     target = Join-Path $packRoot "refs" },
    @{ link = Join-Path $HOME ".agent-pack\skills";    target = Join-Path $packRoot "skills" }
)

# ---------------------------------------------------------------- legacy claude junction migration
# Claude delivery moved to the plugin mechanism (CLAUDE-PLUGIN.md). A claude
# junction pointing to THIS pack is removed (with an install hint); a junction
# or real directory pointing elsewhere / unmanaged files are left untouched.
$claudeTargets = @(
    @{ link = Join-Path $HOME ".claude\agents";   target = Join-Path $packRoot "dist\claude\agents" },
    @{ link = Join-Path $HOME ".claude\skills";   target = Join-Path $packRoot "skills" },
    @{ link = Join-Path $HOME ".claude\commands"; target = Join-Path $packRoot "dist\claude\commands" }
)
$removedLegacy = New-Object System.Collections.Generic.List[string]
foreach ($c in $claudeTargets) {
    if (Test-Junction $c.link) {
        $current = (Get-JunctionTarget $c.link)
        if ([string]$current -eq [string]$c.target) {
            Remove-Junction $c.link
            $removedLegacy.Add("$($c.link) -> $current")
            Write-Host "--- legacy claude junction removed: $($c.link) (was -> $current)"
        }
    }
}
if ($removedLegacy.Count -gt 0) {
    Write-Host ""
    Write-Host "MIGRATION: legacy ~/.claude junctions to this pack were removed." -ForegroundColor Cyan
    Write-Host "Install the Claude Code plugin instead (see CLAUDE-PLUGIN.md):" -ForegroundColor Cyan
    Write-Host "  claude plugin marketplace add $packRoot" -ForegroundColor Cyan
    Write-Host "  claude plugin install agent-pack@agent-pack" -ForegroundColor Cyan
    Write-Host "(or from git: claude plugin marketplace add https://gitlab.akbars.tech/sharedprojects/abdt.llm.agentpack.git)" -ForegroundColor Cyan
    Write-Host ""
}

# ---------------------------------------------------------------- legacy kilo junction migration
# Kilo delivery moved to the plugin mechanism (KILO-PLUGIN.md).
# A kilo junction pointing to THIS pack is removed (with an install hint); a
# junction or real directory pointing elsewhere / unmanaged files are left
# untouched. The plugin loader recreates the ~/.config/kilo/skills junction
# itself at the first session start (set-if-absent).
$kiloTargets = @(
    @{ link = Join-Path $HOME ".config\kilo\agent";   target = Join-Path $packRoot "dist\kilo\agent" },
    @{ link = Join-Path $HOME ".config\kilo\command"; target = Join-Path $packRoot "dist\kilo\command" },
    @{ link = Join-Path $HOME ".config\kilo\skills";  target = Join-Path $packRoot "skills" }
)
$removedKiloLegacy = New-Object System.Collections.Generic.List[string]
foreach ($k in $kiloTargets) {
    if (Test-Junction $k.link) {
        $current = (Get-JunctionTarget $k.link)
        if ([string]$current -eq [string]$k.target) {
            Remove-Junction $k.link
            $removedKiloLegacy.Add("$($k.link) -> $current")
            Write-Host "--- legacy kilo junction removed: $($k.link) (was -> $current)"
        }
    }
}
if ($removedKiloLegacy.Count -gt 0) {
    Write-Host ""
    Write-Host "MIGRATION: legacy ~/.config/kilo junctions to this pack were removed." -ForegroundColor Cyan
    Write-Host "Kilo delivery is now the Kilo plugin (KILO-PLUGIN.md)." -ForegroundColor Cyan
    $kiloPluginSpec = "file:///" + ($packRoot -replace '\\', '/') + "/dist/kilo/plugin/agent-pack"
    Write-Host "  Add to the plugin array of ~/.config/kilo/kilo.jsonc:" -ForegroundColor Cyan
    Write-Host ("  `"plugin`": [ `"{0}`" ]" -f $kiloPluginSpec) -ForegroundColor Cyan
    Write-Host '  (or from git: "plugin": [ "git:gitlab.akbars.tech/sharedprojects/abdt.llm.agentpack.git@<tag>#dist/kilo/plugin/agent-pack" ])' -ForegroundColor Cyan
    Write-Host ""
}

if ($Uninstall) {
    Write-Host "=== Uninstall ==="
    foreach ($l in $links) {
        if (Test-Junction $l.link) {
            Remove-Junction $l.link
            Write-Host "removed junction: $($l.link)"
        } elseif (Test-Path -LiteralPath $l.link) {
            Write-Host "SKIPPED (not a junction, resolve manually): $($l.link)"
        }
    }
    # legacy claude junctions (pre-plugin delivery) are removed too
    foreach ($c in @((Join-Path $HOME ".claude\agents"), (Join-Path $HOME ".claude\skills"), (Join-Path $HOME ".claude\commands"))) {
        if (Test-Junction $c) {
            $current = (Get-JunctionTarget $c)
            if ([string]$current -like "$packRoot*") {
                Remove-Junction $c
                Write-Host "removed legacy claude junction: $c"
            }
        }
    }
    # legacy kilo junctions (pre-plugin delivery) are removed too
    foreach ($c in @((Join-Path $HOME ".config\kilo\agent"), (Join-Path $HOME ".config\kilo\command"), (Join-Path $HOME ".config\kilo\skills"))) {
        if (Test-Junction $c) {
            $current = (Get-JunctionTarget $c)
            if ([string]$current -like "$packRoot*") {
                Remove-Junction $c
                Write-Host "removed legacy kilo junction: $c"
            }
        }
    }
    $task = Get-ScheduledTask -TaskName "agent-pack-autoupdate" -ErrorAction SilentlyContinue
    if ($task) {
        Unregister-ScheduledTask -TaskName "agent-pack-autoupdate" -Confirm:$false
        Write-Host "removed scheduled task: agent-pack-autoupdate"
    }
    if (Get-Command node -ErrorAction SilentlyContinue) {
        & node (Join-Path $packRoot "scripts\setup-instructions.js") $packRoot --uninstall
        & node (Join-Path $packRoot "scripts\setup-instructions-claude.js") $packRoot --uninstall
    }
    Write-Host ""
    Write-Host "Directories are no longer linked to the pack. Restore any unique files"
    Write-Host "manually from <path>.backup-<date> next to the former directories."
    Write-Host "Claude Code: also remove the plugin if installed (claude plugin uninstall agent-pack@agent-pack)."
    Write-Host "Kilo: also remove the plugin entry from the plugin array of ~/.config/kilo/kilo.jsonc"
    Write-Host "and delete the ~/.agent-pack and ~/.config/kilo/skills links if no longer needed."
    exit 0
}

Write-Host "=== Installing junctions ==="
foreach ($l in $links) { Install-OneJunction -link $l.link -target $l.target }

# ---------------------------------------------------------------- stale skills sweep (plugin cache copies)
# Link surfaces (~/.agent-pack/skills, ~/.config/kilo/skills -> <pack>/skills)
# follow the repo automatically: a skill deleted from the pack disappears from
# every linked surface. Copy surfaces do not: the Claude plugin cache holds a
# full copy of the plugin (marketplace installs), so skills deleted from the
# pack would linger there and stay discoverable. Prune every cached skills
# copy to the current pack skill set. Idempotent; no-op when the cache is
# absent (directory marketplaces load from the pack directly).
$packSkills = @(Get-ChildItem -LiteralPath (Join-Path $packRoot "skills") -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
$cacheRoot = Join-Path $HOME ".claude\plugins\cache\agent-pack"
if ((Test-Path -LiteralPath $cacheRoot) -and $packSkills.Count -gt 0) {
    Get-ChildItem -LiteralPath $cacheRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        Get-ChildItem -LiteralPath $_.FullName -Directory -ErrorAction SilentlyContinue | ForEach-Object {
            $cachedSkills = Join-Path $_.FullName "skills"
            if (-not (Test-Path -LiteralPath $cachedSkills)) { return }
            Get-ChildItem -LiteralPath $cachedSkills -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                if ($packSkills -notcontains $_.Name) {
                    Remove-Item -LiteralPath $_.FullName -Recurse -Force
                    Write-Host "--- stale skill removed from plugin cache: $($_.FullName)"
                }
            }
        }
    }
}

# ---------------------------------------------------------------- auto-update
if ($InstallAutoUpdate) {
    $pwsh = (Get-Command pwsh -ErrorAction SilentlyContinue)
    $shell = if ($pwsh) { $pwsh.Source } else { (Get-Command powershell.exe).Source }
    # git pull refreshes the clone (kilo file://-plugin / pi delivery); the claude plugin copies
    # from marketplace cache, so it needs marketplace update + plugin update too
    $updateCmd = "git -C '$packRoot' pull --ff-only; claude plugin marketplace update agent-pack; claude plugin update agent-pack@agent-pack"
    $action = New-ScheduledTaskAction -Execute $shell -Argument "-NoProfile -WindowStyle Hidden -Command `"$updateCmd`""
    $trigger = New-ScheduledTaskTrigger -Daily -At "09:17"
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -DontStopIfGoingOnBatteries -AllowStartIfOnBatteries
    Register-ScheduledTask -TaskName "agent-pack-autoupdate" -Action $action -Trigger $trigger -Settings $settings -Description "agent-pack: daily update (git pull + claude plugin update)" -Force | Out-Null
    Write-Host "=== Scheduled task 'agent-pack-autoupdate' created (daily at 09:17) ==="
}

# ---------------------------------------------------------------- node_modules patches
# local patches for third-party node_modules packages (scripts/patches/*.patch,
# unified diff with paths from the pack root); idempotent: a marker in the target
# file means "already applied"; failures never block the install.
function Invoke-PackPatches {
	$patchDir = Join-Path $packRoot "scripts\patches"
	if (-not (Test-Path -LiteralPath $patchDir)) { return }
	$git = Get-Command git -ErrorAction SilentlyContinue
	if (-not $git) { Write-Host "[warn] git not found — node_modules patches not applied" -ForegroundColor Yellow; return }
	Get-ChildItem -LiteralPath $patchDir -Filter *.patch | ForEach-Object {
		$apply = & git -C $packRoot apply --check --unsafe-paths --directory=. $_.FullName 2>&1
		if ($LASTEXITCODE -eq 0) {
			& git -C $packRoot apply --unsafe-paths --directory=. $_.FullName 2>&1 | Out-Null
			if ($LASTEXITCODE -eq 0) { Write-Host "  patch + $($_.Name)" }
			else { Write-Host "  [warn] patch failed to apply: $($_.Name)" -ForegroundColor Yellow }
		} else {
			# --check failed: already applied or version drift — skip silently
			Write-Host "  patch = $($_.Name) (already applied or version drift)"
		}
	}
}
Invoke-PackPatches

# ---------------------------------------------------------------- global pi instructions
# pi loads ~/.pi/agent/AGENTS.md natively as the global context file (a package
# manifest has no channel for it), so the pack mandate is copied there. Idempotent:
# re-run == refresh (this is how the mandate follows pack updates); foreign files
# are backed up, never clobbered (see scripts/setup-instructions.js).
if (Get-Command node -ErrorAction SilentlyContinue) {
    & node (Join-Path $packRoot "scripts\setup-instructions.js") $packRoot
    # claude: same policy — full sync of ~/.claude/CLAUDE.md from the pack template
    & node (Join-Path $packRoot "scripts\setup-instructions-claude.js") $packRoot
} else {
    Write-Host "[warn] node not found — ~/.pi/agent/AGENTS.md and ~/.claude/CLAUDE.md not refreshed" -ForegroundColor Yellow
}

# ---------------------------------------------------------------- report
Write-Host ""
Write-Host "=================== REPORT ==================="
$version = Get-PackVersion $packRoot
Write-Host "pack version     : $version"
Write-Host "pack path        : $packRoot"
Write-Host "created links    : $($created.Count)"
foreach ($c in $created) { Write-Host "  + $c" }
Write-Host "recreated        : $($recreated.Count)"
foreach ($c in $recreated) { Write-Host "  ~ $c" }
Write-Host "skipped (ok)     : $($skipped.Count)"
foreach ($c in $skipped) { Write-Host "  = $c" }
Write-Host "backed up        : $($backedUp.Count)"
foreach ($c in $backedUp) { Write-Host "  ! $c" }

if ($backedUp.Count -gt 0) {
    Write-Host ""
    Write-Host "WARNING (data loss risk): real directories with files were backed up." -ForegroundColor Yellow
    Write-Host "Compare their contents with the pack; move unique files into the pack canon" -ForegroundColor Yellow
    Write-Host "(canon/, skills/, refs/) and commit them. Repeated installs do not re-backup" -ForegroundColor Yellow
    Write-Host "junctions (they are recreated)." -ForegroundColor Yellow
}

# claude model aliases
$settingsPath = Join-Path $HOME ".claude\settings.json"
if (Test-Path -LiteralPath $settingsPath) {
    $needAliases = @{
        "ANTHROPIC_DEFAULT_HAIKU_MODEL"  = "qwen400b (explore)"
        "ANTHROPIC_DEFAULT_SONNET_MODEL" = "qwen27bx4"
        "ANTHROPIC_DEFAULT_OPUS_MODEL"   = "ds4-flash"
        "ANTHROPIC_DEFAULT_FABLE_MODEL"  = "glm52 (reviewer)"
    }
    try {
        $settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
        $missing = @()
        foreach ($k in $needAliases.Keys) {
            if (-not ($settings.env.PSObject.Properties.Name -contains $k)) { $missing += $k }
        }
        if ($missing.Count -gt 0) {
            Write-Host ""
            Write-Host "WARNING: Claude model aliases missing in ~/.claude/settings.json:" -ForegroundColor Yellow
            foreach ($m in $missing) { Write-Host "  env.$m (needed for model mapping, see README)" -ForegroundColor Yellow }
        } else {
            Write-Host "Claude model aliases: OK (haiku/sonnet/opus/fable)"
        }
    } catch {
        Write-Host "WARNING: failed to parse ~/.claude/settings.json: $($_.Exception.Message)" -ForegroundColor Yellow
    }
} else {
    # normal on a kilo-only machine: aliases only matter with Claude Code.
    Write-Host "note: ~/.claude/settings.json not found — Claude model aliases not checked (only needed with Claude Code installed)."
}

# kilo provider config (info)
$kiloConfigPath = Join-Path $HOME ".config\kilo\kilo.jsonc"
if (-not (Test-Path -LiteralPath $kiloConfigPath)) {
    # normal on a claude-only machine; without a provider kilo agents get no models.
    Write-Host 'note: ~/.config/kilo/kilo.jsonc not found — when using Kilo, configure the "abdt-all" provider (see README «Настройки Kilo/Claude»).'
}

Write-Host ""
Write-Host "done. New Claude Code sessions will pick up the pack agents via the plugin;"
Write-Host "new Kilo sessions — via the Kilo plugin (enable it in ~/.config/kilo/kilo.jsonc,"
Write-Host "see KILO-PLUGIN.md)."
Write-Host "verify: kilo agent list | Claude Code: /agents"

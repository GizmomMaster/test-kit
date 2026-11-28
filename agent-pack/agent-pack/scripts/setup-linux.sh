#!/usr/bin/env bash
# agent-pack: install/update/rollback of the pack on Linux/macOS (symlinks).
#
# POSIX counterpart of setup.ps1 (Windows, NTFS junctions): symlinks instead of
# junctions, idempotency and backup semantics are identical.
#
# Idempotent:
#   1. works on a repo clone at $PACK_PATH (--update -> git pull --ff-only); --pin <tag> -> fetch --tags + checkout.
#   2. creates symlinks for Kilo and the neutral anchors:
#        ~/.config/kilo/agent    -> <pack>/dist/kilo/agent
#        ~/.config/kilo/skills   -> <pack>/skills
#        ~/.config/kilo/command  -> <pack>/dist/kilo/command
#        ~/.agent-pack/refs      -> <pack>/refs   (neutral anchor for agent bodies)
#        ~/.agent-pack/skills    -> <pack>/skills (stable path to skill scripts for children)
#        Claude Code is NOT symlinked: agents/commands/skills/MCP ship via the
#        agent-pack plugin (see CLAUDE-PLUGIN.md); legacy claude symlinks
#        pointing to this pack are removed automatically during migration.
#   2b. copies pi/instructions/AGENTS.md -> ~/.pi/agent/AGENTS.md and
#       templates/settings/claude-md.md -> ~/.claude/CLAUDE.md (native global
#       context files; pack-managed markers, foreign files are backed up)
#   3. symlink idempotency:
#        symlink to same target     -> skip
#        real dir with files        -> backup <name>.backup-<date> next to it + warning
#        symlink to another target  -> recreate
#        missing                    -> create (with parents)
#        dangling symlink           -> recreate
#   4. report: pack version, created/skipped links, backed-up files, presence
#      of Claude model aliases in ~/.claude/settings.json.
#
# first install (two steps: the script ships inside the pack, there is no
# separate distribution channel): clone, then run from the clone:
#   git clone https://gitlab.akbars.tech/sharedprojects/abdt.llm.agentpack.git ~/.local/share/agent-pack
#   ~/.local/share/agent-pack/scripts/setup-linux.sh
#
# examples:
#   ./scripts/setup-linux.sh --update
#   ./scripts/setup-linux.sh --pin v2026.08.28
#   ./scripts/setup-linux.sh --uninstall
#   ./scripts/setup-linux.sh --with-deps    # install missing curl/jq/git without prompt
#   ./scripts/setup-linux.sh --skip-deps    # skip the tool-dependency preflight
#
# tool dependencies: curl + jq are required by the bundled bash skill scripts
# (pwsh is optional on Linux/macOS — every skill ships a bash variant). Missing
# tools are installed via the detected package manager (apt/dnf/yum/brew/apk/
# pacman/zypper) after a [y/N] prompt; --with-deps installs without prompting.

set -euo pipefail

PACK_PATH="${HOME}/.local/share/agent-pack"
PIN=""
DO_UPDATE=0
DO_UNINSTALL=0
WITH_DEPS=0
SKIP_DEPS=0

usage() {
    sed -n '2,42p' "$0" | sed 's/^# \{0,1\}//'
    exit "${1:-0}"
}

while [ $# -gt 0 ]; do
    case "$1" in
        --pack-path)  PACK_PATH="${2:-}"; shift 2 ;;
        --pin)        PIN="${2:-}"; shift 2 ;;
        --update)     DO_UPDATE=1; shift ;;
        --uninstall)  DO_UNINSTALL=1; shift ;;
        --with-deps)  WITH_DEPS=1; shift ;;
        --skip-deps)  SKIP_DEPS=1; shift ;;
        -h|--help)    usage 0 ;;
        *) echo "unknown option: $1" >&2; usage 1 ;;
    esac
done

if [ -n "$PIN" ] && [ "$DO_UPDATE" -eq 1 ]; then
    echo "error: --pin and --update are incompatible: the daily pull would silently drop the pin." >&2
    exit 1
fi

# ---------------------------------------------------------------- tool dependencies
# curl + jq are required by the bundled bash skill scripts; git is required by
# the installer itself. pwsh is optional here (bash variants cover all skills).
ensure_tool_deps() {
    if [ "$SKIP_DEPS" -eq 1 ]; then
        echo "=== Tool deps: skipped (--skip-deps) ==="
        return 0
    fi

    echo "=== Tool dependencies (curl, jq, git) ==="
    local missing=""
    local t
    for t in curl jq git; do
        if command -v "$t" >/dev/null 2>&1; then
            printf '  %-13s: OK (%s)\n' "$t" "$(command -v "$t")"
        else
            printf '  %-13s: MISSING\n' "$t" >&2
            missing="$missing $t"
        fi
    done
    if command -v pwsh >/dev/null 2>&1; then
        printf '  %-13s: OK (%s)\n' "pwsh (opt)" "$(command -v pwsh)"
    else
        echo "  pwsh (opt)   : not installed — optional, bash skill variants do not need it"
    fi
    # optional .NET diagnostics tools: jb (headless Rider inspections,
    # jb-inspect.sh) and roslyn-language-server (pi-lsp C# server) ride dotnet
    # global tools; ~/.dotnet/tools may be missing from PATH, so check it too.
    if command -v dotnet >/dev/null 2>&1; then
        for pair in "jb:JetBrains.ReSharper.GlobalTools" "roslyn-language-server:roslyn-language-server"; do
            t="${pair%%:*}"; pkg="${pair#*:}"
            if command -v "$t" >/dev/null 2>&1 || [ -x "$HOME/.dotnet/tools/$t" ]; then
                printf '  %-22s: OK\n' "$t"
            else
                printf '  %-22s: MISSING (optional, diagnostics)\n' "$t"
                if [ "$WITH_DEPS" -eq 1 ]; then
                    echo "  installing $t (dotnet tool)..."
                    dotnet tool install --global "$pkg" || echo "  [warn] dotnet tool install failed for $t" >&2
                else
                    echo "    install: dotnet tool install -g $pkg"
                fi
            fi
        done
    else
        echo "  [note] dotnet not found — optional .NET diagnostics tools (jb, roslyn-language-server) skipped"
    fi
    [ -z "$missing" ] && return 0

    local pm=""
    if command -v apt-get >/dev/null 2>&1; then pm="sudo apt-get install -y"
    elif command -v dnf >/dev/null 2>&1; then pm="sudo dnf install -y"
    elif command -v yum >/dev/null 2>&1; then pm="sudo yum install -y"
    elif command -v brew >/dev/null 2>&1; then pm="brew install"
    elif command -v apk >/dev/null 2>&1; then pm="sudo apk add"
    elif command -v pacman >/dev/null 2>&1; then pm="sudo pacman -S --noconfirm"
    elif command -v zypper >/dev/null 2>&1; then pm="sudo zypper install -y"
    fi

    if [ -z "$pm" ]; then
        echo "[warn] no known package manager found — install manually:$missing" >&2
        return 0
    fi

    if [ "$WITH_DEPS" -ne 1 ]; then
        printf "install missing tools via '%s'? [y/N] " "$pm"
        local answer
        read -r answer || answer=""
        case "$answer" in
            y|Y|yes|Yes) ;;
            *) echo "[warn] skipped. Install manually:$missing" >&2; return 0 ;;
        esac
    fi

    echo "  installing:$missing via: $pm"
    # shellcheck disable=SC2086 — words are plain tool names
    if $pm $missing; then
        echo "  installed:$missing"
    else
        echo "[warn] package manager failed — install manually:$missing" >&2
    fi
}

if [ "$DO_UNINSTALL" -eq 0 ]; then
    ensure_tool_deps
fi

CREATED=()
SKIPPED=()
RECREATED=()
BACKED_UP=()

install_one_link() {
    local link="$1" target="$2"
    echo "--- $link"
    if [ ! -e "$target" ]; then
        echo "error: symlink target does not exist: $target" >&2
        exit 1
    fi

    if [ -L "$link" ]; then
        local current
        current="$(readlink "$link")"
        if [ "$current" = "$target" ]; then
            echo "    skip (symlink already points to the target)"
            SKIPPED+=("$link -> $target")
        else
            echo "    recreating (previous target: $current)"
            rm "$link"
            mkdir -p "$(dirname "$link")"
            ln -s "$target" "$link"
            RECREATED+=("$link -> $target (was: $current)")
        fi
        return
    fi

    if [ -e "$link" ]; then
        if [ -d "$link" ]; then
            if [ -n "$(ls -A "$link" 2>/dev/null)" ]; then
                local stamp backup
                stamp="$(date +%Y%m%d-%H%M%S)"
                backup="${link}.backup-${stamp}"
                echo "    REAL DIRECTORY WITH FILES -> backup: $backup"
                mv "$link" "$backup"
                BACKED_UP+=("$link -> $backup")
            else
                echo "    empty real directory -> removing and creating symlink"
                rmdir "$link"
            fi
        else
            echo "error: $link exists and is a file — resolve manually." >&2
            exit 1
        fi
    fi

    mkdir -p "$(dirname "$link")"
    ln -s "$target" "$link"
    echo "    created -> $target"
    CREATED+=("$link -> $target")
}

if [ "$DO_UNINSTALL" -eq 1 ]; then
    echo "=== Uninstall ==="
    LINKS=(
        "${HOME}/.config/kilo/agent"
        "${HOME}/.config/kilo/skills"
        "${HOME}/.config/kilo/command"
        "${HOME}/.agent-pack/refs"
        "${HOME}/.agent-pack/skills"
    )
    for link in "${LINKS[@]}"; do
        if [ -L "$link" ]; then
            rm "$link"
            echo "removed symlink: $link"
        elif [ -e "$link" ]; then
            echo "SKIPPED (not a symlink, resolve manually): $link"
        fi
    done
    # legacy claude symlinks (pre-plugin delivery) are removed too
    for link in "${HOME}/.claude/agents" "${HOME}/.claude/skills" "${HOME}/.claude/commands"; do
        if [ -L "$link" ] && [[ "$(readlink "$link")" == "${PACK_PATH}"* ]]; then
            rm "$link"
            echo "removed legacy claude symlink: $link"
        fi
    done
    if command -v node >/dev/null 2>&1; then
        node "${PACK_PATH}/scripts/setup-instructions.js" "${PACK_PATH}" --uninstall
        node "${PACK_PATH}/scripts/setup-instructions-claude.js" "${PACK_PATH}" --uninstall
    fi
    echo ""
    echo "Directories are no longer linked to the pack. Restore any unique files"
    echo "manually from <path>.backup-<date> next to the former directories."
    echo "Claude Code: also remove the plugin if installed (claude plugin uninstall agent-pack@agent-pack)."
    exit 0
fi

# ---------------------------------------------------------------- git operations
command -v git >/dev/null 2>&1 || { echo "error: git not found in PATH." >&2; exit 1; }

if [ ! -d "$PACK_PATH/.git" ]; then
    echo "error: no pack repo clone at '$PACK_PATH'." >&2
    echo "first install per README: git clone https://gitlab.akbars.tech/sharedprojects/abdt.llm.agentpack.git \"$PACK_PATH\", then rerun this script." >&2
    exit 1
fi

head_ref="$(git -C "$PACK_PATH" symbolic-ref -q HEAD || true)"

if [ -n "$PIN" ]; then
    echo "pinning to tag/branch: $PIN"
    git -C "$PACK_PATH" fetch --tags --prune
    git -C "$PACK_PATH" checkout "$PIN"
elif [ "$DO_UPDATE" -eq 1 ]; then
    if [ -z "$head_ref" ]; then
        echo "error: repo is in detached HEAD state (pinned). Update rejected; to unpin: git -C $PACK_PATH checkout master" >&2
        exit 1
    fi
    echo "updating the pack (git pull)..."
    git -C "$PACK_PATH" pull --ff-only
fi

# ---------------------------------------------------------------- symlinks
PACK_ROOT="$(cd "$PACK_PATH" && pwd)"

LINKS=(
    "${HOME}/.config/kilo/agent|${PACK_ROOT}/dist/kilo/agent"
    "${HOME}/.config/kilo/skills|${PACK_ROOT}/skills"
    "${HOME}/.config/kilo/command|${PACK_ROOT}/dist/kilo/command"
    "${HOME}/.agent-pack/refs|${PACK_ROOT}/refs"
    "${HOME}/.agent-pack/skills|${PACK_ROOT}/skills"
)

echo "=== Installing symlinks ==="
for entry in "${LINKS[@]}"; do
    install_one_link "${entry%%|*}" "${entry#*|}"
done

# ---------------------------------------------------------------- stale skills sweep (plugin cache copies)
# Link surfaces (~/.agent-pack/skills, ~/.config/kilo/skills -> <pack>/skills)
# follow the repo automatically. Copy surfaces do not: the Claude plugin cache
# holds a full copy of the plugin (marketplace installs), so skills deleted
# from the pack would linger there and stay discoverable. Prune every cached
# skills copy to the current pack skill set. Idempotent; no-op when the cache
# is absent (directory marketplaces load from the pack directly).
CACHE_ROOT="${HOME}/.claude/plugins/cache/agent-pack"
if [ -d "$CACHE_ROOT" ]; then
    current_skills="$(ls -1 "${PACK_ROOT}/skills" 2>/dev/null)"
    if [ -n "$current_skills" ]; then
        while IFS= read -r cached_skills; do
            for child in "$cached_skills"/*/; do
                [ -d "$child" ] || continue
                name="$(basename "$child")"
                if ! printf '%s\n' "$current_skills" | grep -qx "$name"; then
                    rm -rf "$child"
                    echo "--- stale skill removed from plugin cache: ${child%/}"
                fi
            done
        done < <(find "$CACHE_ROOT" -mindepth 2 -maxdepth 4 -type d -name skills 2>/dev/null)
    fi
fi

# ---------------------------------------------------------------- legacy claude symlink migration
# Claude delivery moved to the plugin mechanism (CLAUDE-PLUGIN.md). A claude
# symlink pointing to THIS pack is removed (with an install hint); a symlink
# pointing elsewhere / real directory / unmanaged files are left untouched.
REMOVED_LEGACY=0
for link in "${HOME}/.claude/agents" "${HOME}/.claude/skills" "${HOME}/.claude/commands"; do
    if [ -L "$link" ]; then
        current="$(readlink "$link")"
        case "$current" in
            "${PACK_ROOT}/dist/claude/agents"|"${PACK_ROOT}/skills"|"${PACK_ROOT}/dist/claude/commands")
                rm "$link"
                REMOVED_LEGACY=$((REMOVED_LEGACY + 1))
                echo "--- legacy claude symlink removed: $link (was -> $current)"
                ;;
        esac
    fi
done
if [ "$REMOVED_LEGACY" -gt 0 ]; then
    echo ""
    echo "MIGRATION: legacy ~/.claude symlinks to this pack were removed."
    echo "Install the Claude Code plugin instead (see CLAUDE-PLUGIN.md):"
    echo "  claude plugin marketplace add ${PACK_ROOT}"
    echo "  claude plugin install agent-pack@agent-pack"
    echo "(or from git: claude plugin marketplace add https://gitlab.akbars.tech/sharedprojects/abdt.llm.agentpack.git)"
    echo ""
fi

# ---------------------------------------------------------------- global pi instructions
# pi loads ~/.pi/agent/AGENTS.md natively as the global context file (a package
# manifest has no channel for it), so the pack mandate is copied there. Idempotent:
# re-run == refresh (this is how the mandate follows pack updates); foreign files
# are backed up, never clobbered (see scripts/setup-instructions.js).
if command -v node >/dev/null 2>&1; then
    node "${PACK_ROOT}/scripts/setup-instructions.js" "${PACK_ROOT}"
    # claude: same policy — full sync of ~/.claude/CLAUDE.md from the pack template
    node "${PACK_ROOT}/scripts/setup-instructions-claude.js" "${PACK_ROOT}"
else
    echo "[warn] node not found — ~/.pi/agent/AGENTS.md and ~/.claude/CLAUDE.md not refreshed" >&2
fi

# ---------------------------------------------------------------- report
echo ""
echo "=================== REPORT ==================="
version="$(git -C "$PACK_ROOT" describe --tags 2>/dev/null || git -C "$PACK_ROOT" rev-parse --short HEAD 2>/dev/null || echo "unknown")"
echo "pack version     : $version"
echo "pack path        : $PACK_ROOT"
echo "created links    : ${#CREATED[@]}"
for c in "${CREATED[@]:-}"; do [ -n "$c" ] && echo "  + $c"; done
echo "recreated        : ${#RECREATED[@]}"
for c in "${RECREATED[@]:-}"; do [ -n "$c" ] && echo "  ~ $c"; done
echo "skipped (ok)     : ${#SKIPPED[@]}"
for c in "${SKIPPED[@]:-}"; do [ -n "$c" ] && echo "  = $c"; done
echo "backed up        : ${#BACKED_UP[@]}"
for c in "${BACKED_UP[@]:-}"; do [ -n "$c" ] && echo "  ! $c"; done

if [ "${#BACKED_UP[@]}" -gt 0 ]; then
    echo ""
    echo "WARNING (data loss risk): real directories with files were backed up."
    echo "Compare their contents with the pack; move unique files into the pack canon"
    echo "(canon/, skills/, refs/) and commit them."
fi

# claude model aliases
settings="${HOME}/.claude/settings.json"
if [ -f "$settings" ]; then
    missing=""
    for key in ANTHROPIC_DEFAULT_HAIKU_MODEL ANTHROPIC_DEFAULT_SONNET_MODEL ANTHROPIC_DEFAULT_OPUS_MODEL ANTHROPIC_DEFAULT_FABLE_MODEL; do
        if ! grep -q "$key" "$settings"; then
            missing="${missing} ${key}"
        fi
    done
    if [ -n "$missing" ]; then
        echo ""
        echo "WARNING: Claude model aliases missing in ~/.claude/settings.json:$missing"
        echo "(needed for model mapping, see README)"
    else
        echo "Claude model aliases: OK (haiku/sonnet/opus/fable)"
    fi
else
    # normal on a kilo-only machine: aliases only matter with Claude Code.
    echo "note: ~/.claude/settings.json not found — Claude model aliases not checked (only needed with Claude Code installed)."
fi

# kilo provider config (info)
kilo_cfg="${HOME}/.config/kilo/kilo.jsonc"
if [ ! -f "$kilo_cfg" ]; then
    # normal on a claude-only machine; without a provider kilo agents get no models.
    echo "note: ~/.config/kilo/kilo.jsonc not found — when using Kilo, configure the abdt-all provider (see README «Настройки Kilo/Claude»)."
fi

echo ""
echo "done. New Kilo/Claude Code sessions will pick up the pack agents and commands."
echo "verify: kilo agent list | Claude Code: /agents"

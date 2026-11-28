#!/usr/bin/env bash
# agent-pack / AI SDLC (aibars): подготовка рабочей копии задачи (шаги 1, 3-4 команды /task-start).
# Идемпотентно; компаньон Prepare-TaskRepo.ps1. Гейты варианта B (апрув QA в Jira-родителе
# + подтверждение пользователя) проверяет человек/агент ДО запуска.
# Коммиты, push, MR не выполняются (human-in-the-middle). Повторный запуск безопасен.
#
# Использование:
#   bash ./prepare-task-repo.sh -k <KEY> -s <slug> -v A|B [-r <repoRoot>] [--dry-run]
# Примеры:
#   bash ./prepare-task-repo.sh -k LP-5434 -s v2-confirmation-routing -v A
#   bash ./prepare-task-repo.sh -k LP-5434 -s v2-confirmation-routing -v B -r /repos/aibars --dry-run

set -euo pipefail

KEY="" SLUG="" VARIANT="" REPO_ROOT="" DRY_RUN=0

print_usage() {
    sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
    case "$1" in
        -k) KEY="$2"; shift 2 ;;
        -s) SLUG="$2"; shift 2 ;;
        -v) VARIANT="$2"; shift 2 ;;
        -r) REPO_ROOT="$2"; shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) print_usage; exit 0 ;;
        *) echo "Неизвестный аргумент: $1" >&2; exit 64 ;;
    esac
done

[ -n "$KEY" ] || { echo "Не задан -k <KEY>"; exit 64; }
[ -n "$SLUG" ] || { echo "Не задан -s <slug>"; exit 64; }
case "$VARIANT" in A|B) ;; *) echo "Не задан -v A|B"; exit 64 ;; esac
[ -n "$REPO_ROOT" ] || REPO_ROOT="$PWD"
BRANCH="feature/${KEY}-${SLUG}"

branch_of() { git -C "$1" branch --show-current; }

branch_exists() { git -C "$1" show-ref --verify --quiet "refs/heads/$2"; }

list_submodules() { # $1=root; печатает инициализированные подмодули (рекурсивно)
    local root="$1" gm="$1/.gitmodules"
    [ -f "$gm" ] || return 0
    local full
    while IFS= read -r rel; do
        [ -n "$rel" ] || continue
        full="$root/$rel"
        if [ -e "$full/.git" ]; then
            printf '%s\n' "$full"
            list_submodules "$full"
        fi
    done < <(git -C "$root" config --file .gitmodules --get-regexp '\.path' | awk '{print $2}' || true)
}

# База dev для одного репозитория (вариант A; подмодули варианта B). 0 = успех.
do_dev_base() {
    local r="$1" cur
    cur="$(branch_of "$r")" || true
    git -C "$r" fetch origin || return 1
    if [ "$cur" != "dev" ]; then git -C "$r" checkout dev || return 1; fi
    git -C "$r" pull --ff-only origin dev || return 1
    git -C "$r" checkout -b "$BRANCH" || return 1
    return 0
}

# Стекинг корня на текущую feature/*-ветку (вариант B). 0 = успех.
do_epic_base() {
    local r="$1" cur
    cur="$(branch_of "$r")" || true
    git -C "$r" fetch origin || return 1
    git -C "$r" pull --ff-only origin "$cur" || return 1
    git -C "$r" checkout -b "$BRANCH" || return 1
    return 0
}

[ -e "$REPO_ROOT/.git" ] || { echo "RepoRoot не git-репозиторий: $REPO_ROOT" >&2; exit 1; }

# ---------------------------------------------------------------- Phase 1: preflight (read-only)
REPOS=("$REPO_ROOT")
while IFS= read -r s; do [ -n "$s" ] && REPOS+=("$s"); done < <(list_submodules "$REPO_ROOT")

# относительные пути подмодулей (для распознавания дрейфа gitlink-указателей в корне)
ROOT_SUBS=()
while IFS= read -r s; do [ -n "$s" ] && ROOT_SUBS+=("${s#"$REPO_ROOT"/}"); done < <(list_submodules "$REPO_ROOT")

# отфильтровывает из porcelain-вывода дрейф submodule-указателей (" M <submodule>") в корне
root_tracked_blocking() {
    local subs_joined
    subs_joined="$(IFS='|'; printf '%s' "${ROOT_SUBS[*]}")"
    git -C "$REPO_ROOT" status --porcelain | grep -v '^??' | awk -v subs="|$subs_joined|" '
        {
            st = substr($0, 1, 2); gsub(/ /, "", st);
            p = substr($0, 3); gsub(/^ +| +$/, "", p);
            if (st == "M" && index(subs, "|" p "|") > 0) next;
            print
        }'
}

DETACHED=()
DIRTY=()
POINTER_DRIFT=0
for r in "${REPOS[@]}"; do
    b="$(branch_of "$r")" || { echo "Не удалось определить ветку в $r" >&2; exit 1; }
    if [ -z "$b" ]; then DETACHED+=("$r"); continue; fi
    if [ "$r" = "$REPO_ROOT" ] && [ "${#ROOT_SUBS[@]}" -gt 0 ]; then
        blocking="$(root_tracked_blocking || true)"
        if [ -n "$blocking" ]; then DIRTY+=("$r"); fi
        total="$(git -C "$r" status --porcelain | grep -cv '^??' || true)"
        blocking_count="$(printf '%s\n' "$blocking" | grep -c . || true)"
        POINTER_DRIFT=$((POINTER_DRIFT + total - blocking_count))
    else
        if git -C "$r" status --porcelain | grep -qv '^??'; then DIRTY+=("$r"); fi
    fi
done

if [ "${#DETACHED[@]}" -gt 0 ]; then
    echo "ПРЕРВАНО (ничего не изменено): detached HEAD в:"
    for r in "${DETACHED[@]}"; do echo "  - $r"; done
    echo "Восстановите ветки (например: git submodule foreach --recursive \"git checkout dev\") и повторите запуск."
    exit 2
fi
if [ "${#DIRTY[@]}" -gt 0 ]; then
    echo "ПРЕРВАНО (ничего не изменено): незакоммиченные изменения в отслеживаемых файлах:"
    for r in "${DIRTY[@]}"; do
        echo "  - $r"
        if [ "$r" = "$REPO_ROOT" ]; then
            root_tracked_blocking | sed 's/^/      /'
        else
            git -C "$r" status --porcelain | grep -v '^??' | sed 's/^/      /'
        fi
    done
    echo "Закоммитьте или откатите изменения (git-операции выполняет человек) и повторите запуск."
    exit 2
fi
if [ "$POINTER_DRIFT" -gt 0 ]; then
    echo "Примечание: в корне есть дрейф submodule-указателей ($POINTER_DRIFT) — не блокирует; человек закоммитит актуальные указатели на ветке задачи."
fi
echo "Preflight: OK — ${#REPOS[@]} репозиториев, detached HEAD нет, деревья чисты."

# --- Вариант B: базовая проверка корня (до любых изменений)
if [ "$VARIANT" = "B" ]; then
    ROOT_BRANCH="$(branch_of "$REPO_ROOT")"
    if [ "$ROOT_BRANCH" = "dev" ]; then
        echo "Вариант Б неприменим: aibars на 'dev'; стекинг требует feature/*-ветки эпика (например, feature/<EPIC>-planning)." >&2
        exit 1
    fi
    if [ "$ROOT_BRANCH" != "$BRANCH" ] && [[ "$ROOT_BRANCH" != *-planning ]]; then
        echo "ВНИМАНИЕ: стекинг на '$ROOT_BRANCH' без суффикса -planning — убедитесь, что это задумано (база варианта Б — ветка эпика feature/<EPIC>-planning)." >&2
    fi
fi

rel_path() { if [ "$1" = "$REPO_ROOT" ]; then printf '<корень>'; else printf '%s' "${1#"$REPO_ROOT"/}"; fi; }

planned_action() { # $1=repo $2=current branch
    local repo="$1" cur="$2"
    if branch_exists "$repo" "$BRANCH"; then printf "checkout '%s' (ветка уже существует)" "$BRANCH"; return; fi
    if [ "$VARIANT" = "B" ] && [ "$repo" = "$REPO_ROOT" ]; then
        printf "pull --ff-only origin '%s' -> git checkout -b %s (стекинг на '%s')" "$cur" "$BRANCH" "$cur"
        return
    fi
    if [ "$cur" = "dev" ]; then
        printf "pull --ff-only origin dev -> git checkout -b %s" "$BRANCH"
    else
        printf "checkout dev -> pull --ff-only origin dev -> git checkout -b %s (с '%s')" "$BRANCH" "$cur"
    fi
}

if [ "$DRY_RUN" -eq 1 ]; then
    echo "DryRun: изменений не будет. План действий:"
    for r in "${REPOS[@]}"; do
        printf '  %s (сейчас: %s): %s\n' "$(rel_path "$r")" "$(branch_of "$r")" "$(planned_action "$r" "$(branch_of "$r")")"
    done
    echo "Синхронизация подмодулей (git submodule update --init --recursive) в DryRun не выполнялась."
    exit 0
fi

# ---------------------------------------------------------------- Phase 2: sync
echo "Синхронизация подмодулей..."
git -C "$REPO_ROOT" submodule update --init --recursive || { echo "git submodule update --init --recursive завершился с ошибкой" >&2; exit 1; }
REPOS=("$REPO_ROOT")
while IFS= read -r s; do [ -n "$s" ] && REPOS+=("$s"); done < <(list_submodules "$REPO_ROOT")

# ---------------------------------------------------------------- Phase 3: branches
FAILED=0
for r in "${REPOS[@]}"; do
    rel="$(rel_path "$r")"
    cur="$(branch_of "$r")" || cur=""
    if branch_exists "$r" "$BRANCH"; then
        if ! git -C "$r" checkout "$BRANCH"; then
            printf '  %-45s ОШИБКА checkout\n' "$rel"
            FAILED=1
            continue
        fi
        printf '  %-45s на ветке %s (уже существовала)\n' "$rel" "$BRANCH"
        continue
    fi
    if [ "$VARIANT" = "B" ] && [ "$r" = "$REPO_ROOT" ]; then
        if ! do_epic_base "$r"; then
            printf '  %-45s ОШИБКА (см. выше)\n' "$rel"
            FAILED=1
            continue
        fi
        printf '  %-45s ветка %s создана от "%s" (pull --ff-only)\n' "$rel" "$BRANCH" "$cur"
        continue
    fi
    # Вариант A (и подмодули варианта Б): база dev
    if ! do_dev_base "$r"; then
        printf '  %-45s ОШИБКА (см. выше)\n' "$rel"
        FAILED=1
        continue
    fi
    if [ "$cur" = "dev" ]; then
        printf '  %-45s ветка %s создана от dev\n' "$rel" "$BRANCH"
    else
        printf '  %-45s ветка %s создана от dev (переключение с "%s")\n' "$rel" "$BRANCH" "${cur:-<detached>}"
    fi
done

echo ""
echo "=================== ОТЧЁТ ==================="
echo "Задача: $KEY, ветка: $BRANCH, вариант: $VARIANT"
if [ "$VARIANT" = "B" ]; then
    echo "Merge-порядок варианта Б: сначала MR эпика feature/<EPIC>-planning в dev, затем дочерний MR."
fi
echo ""
echo "Коммиты, push и MR выполняет человек (human-in-the-middle); повторный запуск скрипта безопасен."
exit "$FAILED"

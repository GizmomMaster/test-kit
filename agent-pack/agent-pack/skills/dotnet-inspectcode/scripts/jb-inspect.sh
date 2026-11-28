#!/usr/bin/env bash
# jb-inspect.sh — headless-инспекции Rider/ReSharper БЕЗ открытия IDE
# (JetBrains ReSharper Command Line Tools, `jb inspectcode`).
# Кроссплатформенно (Windows/Linux): нет окон, нет диалогов, нет версий IDE.
# Использование:
#   jb-inspect.sh <serviceRoot> <file1> [file2 ...]
# serviceRoot — каталог решения (в нём .sln/.slnx). Файлы — абсолютные или
# относительные к serviceRoot.
#
# Скоуп: анализ идёт по ПРОЕКТУ-владельцу запрошенных файлов (--project =
# имя .csproj, ищется вверх по дереву от файла), а не по всему решению —
# иначе jb инспектирует всё подряд. Отчёт дополнительно скоупится масками
# --include на запрошенные файлы. Если имя проекта не совпало (AssemblyName)
# или файл вне проектов — автоматический прогон по всему решению.
# Предполагается, что вызывающий гейт уже собрал решение (dotnet build) —
# анализ с --no-build; без сборочных выходов часть инспекций слабее, но
# ложных ошибок не даёт.
# Порог: JB_INSPECT_SEVERITY (SUGGESTION по умолчанию — Rider-овские
# WEAK WARNING в терминах inspectcode имеют уровень SUGGESTION; WARNING
# срежет их).
# Коды: 0 ок (отчёт выведен; пустой отчёт = чисто); 2 конфигурационная
# ошибка (нет .sln/файлов); 3 тул недоступен (вызывающий агент падает в
# fallback lsp+dotnet format, НЕ блокируя работу).
set -uo pipefail

ROOT="${1:?usage: jb-inspect.sh <serviceRoot> <file...>}"; shift
[[ $# -gt 0 ]] || { echo "files required" >&2; exit 2; }
OS="windows"; [[ "$(uname -s)" == *MINGW* || "$(uname -s)" == *MSYS* || "$(uname -s)" == *CYGWIN* ]] || OS="linux"

SLN=""; for f in "$ROOT"/*.sln "$ROOT"/*.slnx; do [[ -f "$f" ]] && { SLN="$f"; break; }; done
[[ -n "$SLN" ]] || { echo "no .sln/.slnx in $ROOT" >&2; exit 2; }

# jb: в PATH или каталог dotnet-тулов
JB="$(command -v jb 2>/dev/null || true)"
if [[ -z "$JB" ]]; then
  [[ "$OS" == windows ]] && JB="$HOME/.dotnet/tools/jb.exe"
  [[ "$OS" == linux ]] && JB="$HOME/.dotnet/tools/jb"
  [[ -x "$JB" ]] || { echo "jb not found; dotnet tool install -g JetBrains.ReSharper.GlobalTools" >&2; exit 3; }
fi

# владелец-проект: ближайший .csproj вверх по дереву от файла (в пределах ROOT)
project_of() { # $1=относительный путь -> имя проекта или пусто
  local d="$ROOT/$(dirname "$1")"
  while [[ "$d" == "$ROOT" || "$d" == "$ROOT"/* ]]; do
    local cpj
    cpj=$(ls "$d"/*.csproj 2>/dev/null | head -1)
    if [[ -n "${cpj:-}" ]]; then basename "$cpj" .csproj; return; fi
    [[ "$d" == "$ROOT" ]] && return
    d=$(dirname "$d")
  done
  return 0
}

declare -A PROJ_FILES=()   # имя проекта -> \n-разделённые маски
NO_PROJ=()
for f in "$@"; do
  case "$f" in
    /*|[A-Za-z]:*)
      rel="${f#$ROOT/}"; rel="${rel//\\//}"
      if [[ "$rel" == ..* || "$rel" == /* || "$rel" == "$f" ]]; then
        echo "skip (вне $ROOT): $f" >&2
        continue
      fi ;;
    *) rel="${f//\\//}" ;;
  esac
  proj=$(project_of "$rel" || true)
  mask="**/$rel"
  if [[ -n "${proj:-}" ]]; then
    PROJ_FILES[$proj]+="${mask}"$'\n'
  else
    NO_PROJ+=("$mask")
  fi
done

SEV="${JB_INSPECT_SEVERITY:-SUGGESTION}"

run_jb() { # $@=аргументы после базы; findings -> stdout, прогресс -> stderr
  local out; out=$(mktemp --suffix=.sarif 2>/dev/null || mktemp)
  "$JB" inspectcode "$SLN" --severity="$SEV" --no-updates --no-build "$@" -o="$out" >&2
  local rc=$?
  if [[ $rc -ne 0 ]]; then rm -f "$out"; return $rc; fi
  node -e '
const fs = require("fs");
let sarif;
try { sarif = JSON.parse(fs.readFileSync(process.argv[1], "utf8")); }
catch (e) { console.error("bad sarif: " + e.message); process.exit(1); }
const rules = {};
for (const run of sarif.runs ?? []) {
  for (const r of run.tool?.driver?.rules ?? []) {
    rules[r.id] = r.fullDescription?.text || r.shortDescription?.text || "";
  }
  for (const res of run.results ?? []) {
    for (const loc of res.locations ?? []) {
      const pl = loc.physicalLocation ?? {};
      const uri = pl.artifactLocation?.uri ?? "?";
      const line = pl.region?.startLine ?? "?";
      const level = res.level ?? "warning";
      const msg = res.message?.text ?? "";
      console.log(`${uri}:${line}: [${level}] ${msg} (${res.ruleId}${rules[res.ruleId] ? " — " + rules[res.ruleId] : ""})`);
    }
  }
}' "$out"
  local prc=$?
  rm -f "$out"
  [[ $prc -eq 0 ]] || return 3
  return 0
}

FAILED=0

# 1) файлы с найденным проектом — по прогону на проект (скоуп --project)
for proj in "${!PROJ_FILES[@]}"; do
  includes=()
  while IFS= read -r m; do [[ -n "$m" ]] && includes+=("--include=$m"); done <<< "${PROJ_FILES[$proj]}"
  if ! run_jb "--project=$proj" "${includes[@]}"; then
    # имя проекта не совпало с решенческим (AssemblyName и т.п.) — всё решение
    run_jb "${includes[@]}" || FAILED=1
  fi
done

# 2) файлы вне проектов — общий прогон без --project
if [[ ${#NO_PROJ[@]} -gt 0 ]]; then
  includes=()
  for m in "${NO_PROJ[@]}"; do includes+=("--include=$m"); done
  run_jb "${includes[@]}" || FAILED=1
fi

[[ $FAILED -eq 0 ]] || { echo "jb inspectcode failed" >&2; exit 3; }
exit 0

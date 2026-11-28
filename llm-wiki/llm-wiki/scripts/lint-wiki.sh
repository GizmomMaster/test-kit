#!/usr/bin/env bash
# lint-wiki.sh — health-check LLM Wiki (read-only).
#
# Реализует механические проверки команды /lint-wiki:
#   1. Schema integrity — frontmatter type/title/description/tags/updated/sources
#   2. Orphans — content-страницы без входящих ссылок (index.md/log.md не считаются источниками:
#      routing и append-only журнал по дизайну; log.md как источник исключён — он цитирует всё)
#   3. Broken cross-references — [[ссылки]], не резолвящиеся в страницу
#      (нормализация: алиасы |, якоря #, суффикс .md; короткое имя резолвится по basename;
#      ссылки, встречающиеся только в log.md/log-*.md — история, не активная поломка)
#   4. Счётчики страниц — фактические topics/entities/concepts vs заявленные в AGENTS.md/README.md
#   5. Lint freshness — дней с последней `## [дата] ... lint` записи в log.md
#   6. Page size — serialized-размер страниц vs бюджеты MCP-канала (вызов scripts/wiki-size.sh --gate;
#      red > 18 КиБ → FAIL, yellow → WARN; index green ≤ 12 КиБ; log green ≤ 20 КиБ; log-*.md — вне гейта)
#
# Ничего не изменяет: только печатает отчёт. Код возврата 0 — критичных находок нет,
# 1 — есть (BROKEN/SCHEMA/COUNTER). Ремонт frontmatter и правки контента — вне скрипта.
#
# Запуск:  bash scripts/lint-wiki.sh [корень-wiki]
#          (по умолчанию wiki/ рядом с каталогом scripts/)
set -euo pipefail

SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
WIKI="${1:-$SELF_DIR/../wiki}"
cd "$WIKI"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail=0

# Нормализация wiki-ссылки: снять [[..]], алиас |, якорь #, суффикс .md, ведущий ./
norm_ref() {
  sed -e 's/^\[\[//' -e 's/\]\]$//' -e 's/|.*//' -e 's/#.*//' -e 's/\.md$//' -e 's|^\./||'
}

echo "# lint-wiki.sh — $(date +%F), корень: $WIKI"

# ============================================================================
# 1. Schema integrity
# ============================================================================
echo
echo "=== 1. Schema integrity (frontmatter: type/title/description/tags/updated/sources) ==="
schema_total=0; schema_fail=0
while IFS= read -r -d '' f; do
  rel="${f#./}"
  schema_total=$((schema_total + 1))
  first="$(head -1 "$f" | tr -d '\r')"
  if [ "$first" = "---" ]; then
    fm="$(sed -n '2,${/^---\r\{0,1\}$/q; p}' "$f" | tr -d '\r')"
  else
    fm=""
  fi
  missing=""
  for key in type title description tags updated sources; do
    printf '%s\n' "$fm" | grep -q "^${key}:" || missing="$missing $key"
  done
  if [ -n "$missing" ]; then
    echo "  SCHEMA FAIL: $rel — отсутствуют:$missing"
    schema_fail=$((schema_fail + 1)); fail=1
  fi
done < <(find . -name '*.md' -print0)
echo "  страниц проверено: $schema_total, fails: $schema_fail"

# ============================================================================
# Сбор ссылок (один проход)
# ============================================================================
# incoming: "источник ссылка" со всех страниц, кроме log.md (журнал цитирует всё)
: > "$TMP/incoming.txt"
while IFS= read -r -d '' f; do
  rel="${f#./}"
  [ "$rel" = "log.md" ] && continue
  grep -ho -E '\[\[[^]]+\]\]' "$f" 2>/dev/null | norm_ref | sed "s|^|$rel |" >> "$TMP/incoming.txt" || true
  # markdown-ссылки на .md (index — routing по дизайну, они учитываются как источник)
  grep -ho -E '\]\([^)#]+\.md' "$f" 2>/dev/null \
    | sed -e 's/^\](//' -e 's/\.md$//' -e 's|^\./||' -e "s|^|$rel |" >> "$TMP/incoming.txt" || true
done < <(find . -name '*.md' -print0)

# все [[refs]] активных страниц (без log.md) — для broken-check
# и все [[refs]] вообще (включая log.md) — для классификации history-only
grep -rho --include='*.md' --exclude=log.md --exclude='log-*.md' -E '\[\[[^]]+\]\]' . | norm_ref | sort -u > "$TMP/refs_active.txt" || true
grep -rho --include='*.md' -E '\[\[[^]]+\]\]' . | norm_ref | sort -u > "$TMP/refs_all.txt" || true

# ============================================================================
# 2. Orphans
# ============================================================================
echo
echo "=== 2. Orphans (content-страницы без входящих ссылок; index/log — по дизайну) ==="
orphans=0
while IFS= read -r -d '' f; do
  rel="${f#./}"
  case "$rel" in index.md|log.md) continue ;; esac
  base="$(basename "$rel" .md)"
  path="${rel%.md}"
  hit="$(awk -v self="$rel" -v path="$path" -v base="$base" '
    $1 != self && ($2 == path || $2 == base || $2 ~ "/" base "$") { found = 1; exit }
    END { if (found) print "yes" }' "$TMP/incoming.txt")"
  if [ "$hit" != "yes" ]; then
    echo "  ORPHAN: $rel"
    orphans=$((orphans + 1)); fail=1
  fi
done < <(find . -name '*.md' -print0)
echo "  orphans: $orphans"

# ============================================================================
# 3. Broken cross-references
# ============================================================================
echo
echo "=== 3. Broken cross-references ([[ссылки]] активных страниц; log.md — история) ==="
broken=0; history_only=0
while IFS= read -r ref; do
  [ -z "$ref" ] && continue
  case "$ref" in '...') continue ;; esac            # литерал-пример синтаксиса
  [ -f "$ref.md" ] && continue                       # прямой путь: topics/abdt -> topics/abdt.md
  if find . -name "$(basename "$ref").md" -print -quit | grep -q .; then
    continue                                         # короткое имя резолвится по basename
  fi
  if grep -qxF "$ref" "$TMP/refs_active.txt"; then
    echo "  BROKEN: [[$ref]]"
    broken=$((broken + 1)); fail=1
  elif grep -qF "[[$ref" log.md log-*.md 2>/dev/null; then
    echo "  HISTORY (только в append-only журнале/архиве, не активная): [[$ref]]"
    history_only=$((history_only + 1))
  else
    echo "  BROKEN: [[$ref]]"
    broken=$((broken + 1)); fail=1
  fi
done < "$TMP/refs_all.txt"
echo "  broken: $broken, history-only: $history_only"

# ============================================================================
# 4. Счётчики страниц (topics/entities/concepts vs AGENTS.md и README.md)
# ============================================================================
echo
echo "=== 4. Счётчики страниц ==="
counter_mismatch=0
for dir in topics entities concepts; do
  actual=0
  [ -d "$dir" ] && actual="$(find "$dir" -maxdepth 1 -name '*.md' | wc -l)"
  line="  $dir: факт $actual"
  for meta_file in ../AGENTS.md ../README.md; do
    if [ -f "$meta_file" ]; then
      # структурная строка вида “topics/  # доменные стандарты (19 страниц)” —
      # прозаические упоминания dir/ без счётчика отсекаем требованием “#” после слэша
      declared="$(grep -E "$dir/[[:space:]]*#" "$meta_file" | head -1 | grep -oE '[0-9]+' | head -1 || true)"
      if [ -n "$declared" ] && [ "$declared" != "$actual" ]; then
        line="$line; MISMATCH в $(basename "$meta_file"): заявлено $declared"
        counter_mismatch=$((counter_mismatch + 1)); fail=1
      elif [ -n "$declared" ]; then
        line="$line; $(basename "$meta_file"): $declared"
      fi
    fi
  done
  echo "$line"
done
echo "  mismatches: $counter_mismatch"

# ============================================================================
# 5. Lint freshness
# ============================================================================
echo
echo "=== 5. Lint freshness ==="
if [ -f log.md ]; then
  last="$(grep '^## \[' log.md | grep -i 'lint' | tail -1 | sed -E 's/^## \[([0-9]{4}-[0-9]{2}-[0-9]{2})\].*/\1/' || true)"
  if [ -n "$last" ]; then
    days=$(( ($(date +%s) - $(date -d "$last" +%s)) / 86400 ))
    echo "  последний lint: $last ($days дн. назад)"
  else
    echo "  lint-записей в log.md нет"
  fi
else
  echo "  log.md отсутствует"
fi

# ============================================================================
# 6. Page size (serialized vs бюджеты MCP-канала — scripts/wiki-size.sh)
# ============================================================================
echo
echo "=== 6. Page size (serialized, бюджеты MCP-канала) ==="
if [ -f "$SELF_DIR/wiki-size.sh" ]; then
  if bash "$SELF_DIR/wiki-size.sh" --gate "$WIKI" > "$TMP/pagesize.txt" 2>&1; then
    grep -E '^ +[0-9]+ YELLOW' "$TMP/pagesize.txt" | sed 's/^/  WARN:/' || true
    grep 'Вердикт' "$TMP/pagesize.txt" | sed 's/^=== /  /' || true
    echo "  page-size: PASS (red: 0)"
  else
    grep -E '^ +[0-9]+ RED' "$TMP/pagesize.txt" | sed 's/^/  PAGE-SIZE FAIL:/' || true
    grep -E '^ +[0-9]+ YELLOW' "$TMP/pagesize.txt" | sed 's/^/  WARN:/' || true
    grep 'Вердикт' "$TMP/pagesize.txt" | sed 's/^/  /' || true
    echo "  page-size: FAIL (red-страницы превышают бюджет)"
    fail=1
  fi
else
  echo "  SKIP: scripts/wiki-size.sh не найден рядом с lint-wiki.sh"
fi

# ============================================================================
echo
if [ "$fail" -eq 0 ]; then
  echo "Verdict: PASS"
else
  echo "Verdict: FAIL — см. SCHEMA FAIL / ORPHAN / BROKEN / MISMATCH / PAGE-SIZE FAIL выше"
fi
exit "$fail"

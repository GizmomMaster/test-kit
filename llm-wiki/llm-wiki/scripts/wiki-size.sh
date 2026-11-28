#!/usr/bin/env bash
# wiki-size.sh — serialized-размер страниц wiki против бюджетов MCP-канала
# (harness обрезает вывод MCP-инструментов при MCP_OUTPUT_MAX_BYTES = 20 * 1024 = 20 480).
#
# Метрика: serialized = байты файла + число LF + число CR + число '"' + число '\' + 150 (обвязка
# JSON-RPC/tool-result). Каждый из перечисленных символов при JSON-экранировании удваивается
# (LF -> \n, CR -> \r, " -> \", \ -> \\), добавляя +1 байт; кириллица остаётся сырым UTF-8
# (не экранируется). Модель откалибрована на двух эмпирических точках 2026-11-04 (блобы 5e51174,
# состояние корпуса на стороне abdt-mcp):
#   topics/testing.md  19 821 Б -> serialized ~20 220 < 20 480 -> wiki_read вернул целиком
#   topics/ai-sdlc.md  20 610 Б -> serialized ~20 875 > 20 480 -> wiki_read обрезал (5216 ток.)
#
# Бюджеты (решение владельца 2026-11-04, serialized):
#   контентная страница: green <= 16 384; yellow 16 385..18 432; red > 18 432
#   index.md:            green <= 12 288; yellow 12 289..14 336; red > 14 336
#   log.md:              green <= 20 480; red > 20 480
#   log-*.md (архивы):   EXEMPT — append-only архивы целиком через MCP не читаются,
#                        гейт размера к ним неприменим (размер показывается).
#
# Реализация: find | xargs | один проход gawk (LC_ALL=C — length() в байтах); на MSYS2-подобных
# gawk (срезает CR даже с BINMODE) — fallback с побайтовым подсчётом wc/tr на файл.
#
# Запуск: bash scripts/wiki-size.sh [--gate] [корень-wiki]
#   по умолчанию — информационный режим (exit 0, вердикт в конце);
#   --gate — exit 1, если есть хоть одна red-страница (для встраивания в lint-wiki.sh).
set -euo pipefail

GATE=0
if [ "${1:-}" = "--gate" ]; then
  GATE=1
  shift
fi
ROOT="${1:-$(cd "$(dirname "$0")" && pwd)/../wiki}"
ENV_BYTES=150

cd "$ROOT"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Проба: сохраняет ли gawk байты CR (Git Bash/MSYS2 gawk читает в text-mode и срезает \r
# даже с BINMODE — тогда считаем побайтово через wc/tr, медленнее, но точно).
probe="$TMP/probe.bin"
printf 'a\r\nb\r\n' > "$probe"
cr_ok="$(gawk -v BINMODE=2 '{c += gsub(/\r/, "")} END{print c + 0}' "$probe")"

collect_rows() {
if [ "$cr_ok" = "2" ]; then
  # Быстрый путь: find | xargs | один проход gawk (LC_ALL=C — length() в байтах).
  # Логика зон и формула сера дублируются в fallback ниже — менять синхронно.
  find . -name '*.md' -print0 \
  | xargs -0 gawk -v ENV_BYTES="$ENV_BYTES" -v BINMODE=2 '
    FNR == 1 {
      b = 0; n = 0; r = 0; q = 0; s = 0
      file = FILENAME
      inited = 1
    }
    {
      b += length($0) + 1          # байты строки (с CR, если дошёл) + LF
      n += 1
      tmp = $0
      r += gsub(/\r/, "", tmp)
      q += gsub(/"/,  "&", tmp)
      s += gsub(/\\/, "&", tmp)
    }
    ENDFILE { if (inited && file == FILENAME) emit() }
    function emit() {
      inited = 0
      ser = b + n + r + q + s + ENV_BYTES
      if        (file ~ /\/log-[^\/]*\.md$/) z = "EXEMPT"
      else if   (file ~ /\/index\.md$/) {
        if (ser <= 12288) z = "GREEN"; else if (ser <= 14336) z = "YELLOW"; else z = "RED"
      }
      else if   (file ~ /\/log\.md$/) z = (ser <= 20480 ? "GREEN" : "RED")
      else {
        if (ser <= 16384) z = "GREEN"; else if (ser <= 18432) z = "YELLOW"; else z = "RED"
      }
      printf "%7d %s %7d %s\n", ser, z, b, substr(file, 3)
    }
  '
else
  # Fallback (MSYS2 gawk срезает CR): побайтовый подсчёт через od (бинарно-безопасен),
  # один gawk на весь поток (маркеры @@@путь между файлами; od-строки начинаются с пробела,
  # с маркером не совпадают). Формула сера и зоны дублируют fast path — менять синхронно.
  find . -name '*.md' -print0 | while IFS= read -r -d '' f; do
    printf '@@@%s\n' "${f#./}"
    od -An -tu1 -v "$f"
  done | LC_ALL=C gawk -v ENV_BYTES="$ENV_BYTES" '
    /^@@@/ {
      if (file != "") emit()
      file = substr($0, 4)
      b = 0; n = 0; r = 0; q = 0; s = 0
      next
    }
    {
      for (i = 1; i <= NF; i++) {
        v = $i
        b++
        if (v == 10) n++; else if (v == 13) r++; else if (v == 34) q++; else if (v == 92) s++
      }
    }
    END { if (file != "") emit() }
    function emit() {
      ser = b + n + r + q + s + ENV_BYTES
      if        (file ~ /log-[^\/]*\.md$/) z = "EXEMPT"
      else if   (file ~ /(^|\/)index\.md$/) {
        if (ser <= 12288) z = "GREEN"; else if (ser <= 14336) z = "YELLOW"; else z = "RED"
      }
      else if   (file ~ /(^|\/)log\.md$/) z = (ser <= 20480 ? "GREEN" : "RED")
      else {
        if (ser <= 16384) z = "GREEN"; else if (ser <= 18432) z = "YELLOW"; else z = "RED"
      }
      printf "%7d %s %7d %s\n", ser, z, b, file
    }
  '
fi
}

collect_rows | sort -rn > "$TMP/rows.txt"

cat "$TMP/rows.txt"
echo
read -r total green yellow red exempt < <(
  LC_ALL=C awk \
    '$2=="GREEN"{g++} $2=="YELLOW"{y++} $2=="RED"{rd++} $2=="EXEMPT"{e++} END{print NR, g+0, y+0, rd+0, e+0}' \
    "$TMP/rows.txt"
)
echo "=== Вердикт wiki-size: всего $total; GREEN $green, YELLOW $yellow, RED $red, EXEMPT $exempt; лимит канала 20480 ==="

if [ "$red" -gt 0 ] && [ "$GATE" -eq 1 ]; then
  echo "GATE: FAIL — red-страницы превышают бюджет"
  exit 1
fi
if [ "$red" -gt 0 ]; then
  echo "(информационный режим: exit 0; для гейта запустите с --gate)"
fi
exit 0

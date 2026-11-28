#!/usr/bin/env bash
# List cases across all pages in plain text or JSON

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"

load_credentials

usage() {
  echo "Usage: $0 PROJECT_ID [SECTION_ID] [--suite SUITE_ID] [--format plain|json] [--limit LIMIT]" >&2
  exit 1
}

PROJECT_ID="${1:-}"
[[ -n "$PROJECT_ID" ]] || usage
shift

SECTION_ID=""
if (($#)) && [[ "$1" != --* ]]; then
  SECTION_ID="$1"
  shift
fi

SUITE_ID=""
OUTPUT_FORMAT="plain"
PAGE_LIMIT="${TESTRAIL_PAGE_LIMIT:-250}"

while (($#)); do
  case "$1" in
    --suite)
      SUITE_ID="${2:-}"
      [[ -n "$SUITE_ID" ]] || usage
      shift 2
      ;;
    --format)
      OUTPUT_FORMAT="${2:-}"
      [[ "$OUTPUT_FORMAT" == "plain" || "$OUTPUT_FORMAT" == "json" ]] || usage
      shift 2
      ;;
    --limit)
      PAGE_LIMIT="${2:-}"
      [[ -n "$PAGE_LIMIT" ]] || usage
      shift 2
      ;;
    *)
      usage
      ;;
  esac
done

COLLECT_ARGS=(--limit "$PAGE_LIMIT")
[[ -n "$SECTION_ID" ]] && COLLECT_ARGS+=(--section "$SECTION_ID")
[[ -n "$SUITE_ID" ]] && COLLECT_ARGS+=(--suite "$SUITE_ID")

testrail_make_temp_file CASES_FILE list-cases
testrail_collect_cases "$PROJECT_ID" "${COLLECT_ARGS[@]}" > "$CASES_FILE"

if [[ "$OUTPUT_FORMAT" == "json" ]]; then
  node -e '
    const fs = require("fs");
    const [file, projectId, sectionId, suiteId] = process.argv.slice(1);
    const payload = JSON.parse(fs.readFileSync(file, "utf8"));
    const num = (v) => (v === "" ? null : Number(v));
    process.stdout.write(JSON.stringify({
      project_id: Number(projectId),
      section_id: num(sectionId),
      suite_id: num(suiteId),
      count: payload.count,
      cases: payload.cases.map((c) => ({ id: c.id, title: c.title })),
    }, null, 2));
  ' "$CASES_FILE" "$PROJECT_ID" "${SECTION_ID:-}" "${SUITE_ID:-}"
  exit 0
fi

node -e '
  const fs = require("fs");
  for (const c of JSON.parse(fs.readFileSync(process.argv[1], "utf8")).cases) {
    process.stdout.write(`C${c.id}: ${c.title}\n`);
  }
' "$CASES_FILE"

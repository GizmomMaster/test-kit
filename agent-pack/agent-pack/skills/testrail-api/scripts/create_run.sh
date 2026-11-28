#!/usr/bin/env bash
# Create a test run in TestRail

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"

load_credentials

PROJECT_ID="${1:?Usage: $0 PROJECT_ID SUITE_ID NAME [CASE_IDS]}"
SUITE_ID="${2:?}"
NAME="${3:?}"
CASE_IDS="${4:-}"  # Optional: comma-separated like "1,2,3"

testrail_require_integer SUITE_ID "$SUITE_ID"

testrail_make_temp_file PAYLOAD add-run

node -e '
  const [suiteId, name, caseIds] = process.argv.slice(1);
  const payload = caseIds
    ? {
        suite_id: Number(suiteId),
        name,
        include_all: false,
        case_ids: caseIds.split(",").map((s) => s.trim()).filter((s) => s.length > 0).map(Number),
      }
    : { suite_id: Number(suiteId), name, include_all: true };
  if (payload.case_ids && payload.case_ids.some((n) => !Number.isInteger(n))) {
    process.stderr.write("Error: case ids must be integers: " + caseIds + "\n");
    process.exit(2);
  }
  process.stdout.write(JSON.stringify(payload));
' "$SUITE_ID" "$NAME" "$CASE_IDS" > "$PAYLOAD"

testrail_api POST "add_run/${PROJECT_ID}" \
  -H "Content-Type: application/json" \
  --data @"$PAYLOAD"

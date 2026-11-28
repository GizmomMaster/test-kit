#!/usr/bin/env bash
# Update a TestRail case

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"

load_credentials

CASE_ID="${1:?Usage: $0 CASE_ID TITLE [PRIORITY_ID]}"
TITLE="${2:?Usage: $0 CASE_ID TITLE [PRIORITY_ID]}"
PRIORITY_ID="${3:-}"

[[ -z "$PRIORITY_ID" ]] || testrail_require_integer PRIORITY_ID "$PRIORITY_ID"

testrail_make_temp_file PAYLOAD update-case

node -e '
  const [title, priorityId] = process.argv.slice(1);
  const payload = priorityId ? { title, priority_id: Number(priorityId) } : { title };
  process.stdout.write(JSON.stringify(payload));
' "$TITLE" "$PRIORITY_ID" > "$PAYLOAD"

testrail_api POST "update_case/${CASE_ID}" \
  -H "Content-Type: application/json" \
  --data @"$PAYLOAD"

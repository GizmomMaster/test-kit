#!/usr/bin/env bash
# Create a test case in a TestRail section

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"

load_credentials

SECTION_ID="${1:?Usage: $0 SECTION_ID TITLE [REFS] [PRIORITY_ID] [ESTIMATE]}"
TITLE="${2:?Usage: $0 SECTION_ID TITLE [REFS] [PRIORITY_ID] [ESTIMATE]}"
REFS="${3:-}"
PRIORITY_ID="${4:-}"
ESTIMATE="${5:-}"

testrail_require_integer SECTION_ID "$SECTION_ID"
[[ -z "$PRIORITY_ID" ]] || testrail_require_integer PRIORITY_ID "$PRIORITY_ID"

testrail_make_temp_file PAYLOAD add-case

node -e '
  const [title, refs, priorityId, estimate] = process.argv.slice(1);
  const payload = { title };
  if (refs) payload.refs = refs;
  if (priorityId) payload.priority_id = Number(priorityId);
  if (estimate) payload.estimate = estimate;
  process.stdout.write(JSON.stringify(payload));
' "$TITLE" "$REFS" "$PRIORITY_ID" "$ESTIMATE" > "$PAYLOAD"

testrail_api POST "add_case/${SECTION_ID}" \
  -H "Content-Type: application/json" \
  --data @"$PAYLOAD"

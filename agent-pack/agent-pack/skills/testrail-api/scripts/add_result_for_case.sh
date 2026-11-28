#!/usr/bin/env bash
# Add a single test result to TestRail by run/case.
# Optional 6th arg: a full JSON payload file (UTF-8) used as-is instead of the
# constructed payload — use it for per-step results (custom_step_results).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"

load_credentials

RUN_ID="${1:?Usage: $0 RUN_ID CASE_ID STATUS_ID COMMENT [ELAPSED] [PAYLOAD_JSON_FILE]}"
CASE_ID="${2:?Usage: $0 RUN_ID CASE_ID STATUS_ID COMMENT [ELAPSED] [PAYLOAD_JSON_FILE]}"
STATUS_ID="${3:?Usage: $0 RUN_ID CASE_ID STATUS_ID COMMENT [ELAPSED] [PAYLOAD_JSON_FILE]}"
COMMENT="${4:?Usage: $0 RUN_ID CASE_ID STATUS_ID COMMENT [ELAPSED] [PAYLOAD_JSON_FILE]}"
ELAPSED="${5:-}"
PAYLOAD_JSON_FILE="${6:-}"

testrail_require_integer STATUS_ID "$STATUS_ID"

if [[ -n "$PAYLOAD_JSON_FILE" ]]; then
  [[ -f "$PAYLOAD_JSON_FILE" ]] || { echo "Error: payload file not found: $PAYLOAD_JSON_FILE" >&2; exit 2; }
else
  testrail_make_temp_file PAYLOAD add-result-for-case
  node -e '
    const [statusId, comment, elapsed] = process.argv.slice(1);
    const payload = { status_id: Number(statusId), comment };
    if (elapsed) payload.elapsed = elapsed;
    process.stdout.write(JSON.stringify(payload));
  ' "$STATUS_ID" "$COMMENT" "$ELAPSED" > "$PAYLOAD"
fi

[[ -z "$PAYLOAD_JSON_FILE" ]] || PAYLOAD="$PAYLOAD_JSON_FILE"

testrail_api POST "add_result_for_case/${RUN_ID}/${CASE_ID}" \
  -H "Content-Type: application/json" \
  --data @"$PAYLOAD"

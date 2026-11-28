#!/usr/bin/env bash
# Add a single test result to TestRail

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"

load_credentials

TEST_ID="${1:?Usage: $0 TEST_ID STATUS_ID COMMENT [ELAPSED]}"
STATUS_ID="${2:?}"
COMMENT="${3:?}"
ELAPSED="${4:-}"

testrail_require_integer STATUS_ID "$STATUS_ID"

testrail_make_temp_file PAYLOAD add-result

node -e '
  const [statusId, comment, elapsed] = process.argv.slice(1);
  const payload = { status_id: Number(statusId), comment };
  if (elapsed) payload.elapsed = elapsed;
  process.stdout.write(JSON.stringify(payload));
' "$STATUS_ID" "$COMMENT" "$ELAPSED" > "$PAYLOAD"

testrail_api POST "add_result/${TEST_ID}" \
  -H "Content-Type: application/json" \
  --data @"$PAYLOAD"

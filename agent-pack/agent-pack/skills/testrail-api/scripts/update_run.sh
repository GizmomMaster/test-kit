#!/usr/bin/env bash
# Update a TestRail run

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"

load_credentials

RUN_ID="${1:?Usage: $0 RUN_ID NAME [DESCRIPTION]}"
NAME="${2:?Usage: $0 RUN_ID NAME [DESCRIPTION]}"
DESCRIPTION="${3:-}"

testrail_make_temp_file PAYLOAD update-run

node -e '
  const [name, description] = process.argv.slice(1);
  const payload = description ? { name, description } : { name };
  process.stdout.write(JSON.stringify(payload));
' "$NAME" "$DESCRIPTION" > "$PAYLOAD"

testrail_api POST "update_run/${RUN_ID}" \
  -H "Content-Type: application/json" \
  --data @"$PAYLOAD"

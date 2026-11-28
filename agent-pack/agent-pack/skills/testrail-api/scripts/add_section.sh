#!/usr/bin/env bash
# Create a section in a TestRail suite (optionally nested under a parent section)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"

USAGE="Usage: $0 PROJECT_ID SUITE_ID NAME [PARENT_SECTION_ID] [DESCRIPTION]"
PROJECT_ID="${1:?$USAGE}"
SUITE_ID="${2:?$USAGE}"
NAME="${3:?$USAGE}"
PARENT_ID="${4:-}"
DESCRIPTION="${5:-}"

testrail_require_integer PROJECT_ID "$PROJECT_ID"
testrail_require_integer SUITE_ID "$SUITE_ID"
[[ -z "$PARENT_ID" ]] || testrail_require_integer PARENT_SECTION_ID "$PARENT_ID"

load_credentials

testrail_make_temp_file PAYLOAD add-section

node -e '
  const [suiteId, name, parentId, description] = process.argv.slice(1);
  const payload = { suite_id: Number(suiteId), name };
  if (parentId) payload.parent_id = Number(parentId);
  if (description) payload.description = description;
  process.stdout.write(JSON.stringify(payload));
' "$SUITE_ID" "$NAME" "$PARENT_ID" "$DESCRIPTION" > "$PAYLOAD"

testrail_api POST "add_section/${PROJECT_ID}" \
  -H "Content-Type: application/json" \
  --data @"$PAYLOAD"

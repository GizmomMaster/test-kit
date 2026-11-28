#!/usr/bin/env bash
# Bulk upload test results to TestRail

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"

load_credentials

RUN_ID="${1:?Usage: $0 RUN_ID RESULTS_FILE}"
RESULTS_FILE="${2:?}"

[[ -f "$RESULTS_FILE" ]] || { echo "Error: $RESULTS_FILE not found"; exit 1; }

node -e '
  const fs = require("fs");
  let j;
  try { j = JSON.parse(fs.readFileSync(process.argv[1], "utf8")); }
  catch { process.exit(1); }
  if (!j || typeof j !== "object" || Array.isArray(j) || !Array.isArray(j.results)) process.exit(1);
' "$RESULTS_FILE" || {
  echo "Error: $RESULTS_FILE must contain a JSON object with a results array" >&2
  exit 1
}

testrail_api POST "add_results/${RUN_ID}" \
  -H "Content-Type: application/json" \
  --data @"$RESULTS_FILE"

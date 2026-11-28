#!/usr/bin/env bash
# Get a single field from a TestRail case

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"

load_credentials

CASE_ID="${1:?Usage: $0 CASE_ID FIELD}"
FIELD="${2:?Usage: $0 CASE_ID FIELD}"

CASE_JSON="$(testrail_api GET "get_case/${CASE_ID}" -H "Content-Type: application/json")"

testrail_make_temp_file CASE_FILE get-case-field
printf '%s\n' "$CASE_JSON" > "$CASE_FILE"

node -e '
  const fs = require("fs");
  const [file, field] = process.argv.slice(1);
  const j = JSON.parse(fs.readFileSync(file, "utf8"));
  if (!Object.prototype.hasOwnProperty.call(j, field)) {
    process.stderr.write("Field not found: " + field + "\n");
    process.exit(1);
  }
  const v = j[field];
  if (typeof v === "string") process.stdout.write(v);
  else if (typeof v === "number" || typeof v === "boolean") process.stdout.write(String(v));
  else if (v === null) process.stdout.write("null");
  else process.stdout.write(JSON.stringify(v));
' "$CASE_FILE" "$FIELD"

#!/usr/bin/env bash
#
# save-kibana-credentials.sh
# Saves Kibana (OpenSearch Dashboards) credentials to the harness .env file
# (upsert). Secrets arrive on stdin, never in the argument list:
#   line 1: Kibana login     (required)
#   line 2: Kibana password  (required)
#
# Options (upsert only when given):
#   --kibana-base-url <url>       KIBANA_BASE_URL
#   --env-file <path>             explicit .env location (default: harness-aware)
#
# Behavior:
#   - Upserts KIBANA_USER and KIBANA_PASSWORD (+ KIBANA_BASE_URL when given).
#   - Preserves all unrelated keys (e.g. ABDT_GITLAB_TOKEN), comments, blanks.
#   - Tolerates CRLF input files; writes LF. Sets chmod 600 on the file.
#   - Prints the login and only a masked password confirmation (last 4 chars).
#
# Usage:
#   printf '%s\n%s\n' "$user" "$password" | bash $0
#   printf '%s\n%s\n' "$user" "$password" | bash $0 --kibana-base-url https://kibana-test.akbars.tech
#
# Exits 0 on success, 2 on usage error, 1 otherwise.

set -euo pipefail

KIBANA_URL=""
ENV_FILE_OVERRIDE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --kibana-base-url)       KIBANA_URL="${2:-}"; shift 2 ;;
    --kibana-base-url=*)     KIBANA_URL="${1#*=}"; shift ;;
    --env-file)              ENV_FILE_OVERRIDE="${2:-}"; shift 2 ;;
    --env-file=*)            ENV_FILE_OVERRIDE="${1#*=}"; shift ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

harness_env_file() {
  local script_path="$1"
  case "$script_path" in
    */.claude/skills/*)  echo "$HOME/.claude/.env" ;;
    */.pi/agent/skills/*) echo "$HOME/.pi/agent/.env" ;;
    *)
      if [[ "${PI_CODING_AGENT:-}" == "true" ]]; then
        echo "$HOME/.pi/agent/.env"
      else
        echo "$HOME/.config/kilo/.env"
      fi
      ;;
  esac
}

if [[ -z "$ENV_FILE_OVERRIDE" ]]; then
  ENV_FILE="$(harness_env_file "${BASH_SOURCE[0]}")"
else
  ENV_FILE="$ENV_FILE_OVERRIDE"
fi

IFS= read -r user || true
IFS= read -r password || true

if [[ -z "$user" || -z "$password" ]]; then
  echo "Usage: Kibana login on stdin line 1, password on line 2 + options." >&2
  echo "  printf '%s\\n%s\\n' \"\$user\" \"\$password\" | bash $0 [--kibana-base-url <url>]" >&2
  exit 2
fi

# Mask everything but the last 4 characters of the secret.
# tail -c instead of ${s: -4}: negative offsets need bash >= 4.2, macOS ships 3.2.
mask() {
  local s="$1"
  local n="${#s}"
  if (( n > 4 )); then printf '…%s' "$(printf '%s' "$s" | tail -c 4)"; else printf '••••'; fi
}

MANAGED_KEYS_RE='^[[:space:]]*(export[[:space:]]+)?(KIBANA_BASE_URL|KIBANA_USER|KIBANA_PASSWORD)[[:space:]]*='

existing=""
if [[ -f "$ENV_FILE" ]]; then
  existing="$(sed -e 's/\r$//' "$ENV_FILE")"
fi

kept="$(printf '%s\n' "$existing" | grep -vE "$MANAGED_KEYS_RE" || true)"

new_lines=()
[[ -n "$KIBANA_URL" ]] && new_lines+=("KIBANA_BASE_URL=$KIBANA_URL")
new_lines+=("KIBANA_USER=$user")
new_lines+=("KIBANA_PASSWORD=$password")

tmp="$(mktemp "${ENV_FILE}.XXXXXX")"
{
  [[ -n "$kept" ]] && printf '%s\n' "$kept"
  for l in "${new_lines[@]}"; do printf '%s\n' "$l"; done
} > "$tmp"
mv -f "$tmp" "$ENV_FILE"
chmod 600 "$ENV_FILE" 2>/dev/null || true

echo "Saved Kibana credentials to: $ENV_FILE"
[[ -n "$KIBANA_URL" ]] && echo "  KIBANA_BASE_URL = $KIBANA_URL"
echo "  KIBANA_USER = $user"
echo "  KIBANA_PASSWORD = $(mask "$password")  (masked)"
echo "Running sessions do not see new values until restarted."

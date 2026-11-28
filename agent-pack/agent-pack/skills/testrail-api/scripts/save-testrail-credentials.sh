#!/usr/bin/env bash
#
# save-testrail-credentials.sh
# Saves TestRail credentials to the harness .env file (upsert). Secrets arrive
# on stdin, never in the argument list:
#   line 1: TESTRAIL_USER (email)   (required)
#   line 2: TESTRAIL_API_KEY        (required)
#   line 3: base URL                (optional; blank -> corporate default)
#
# Options (upsert only when given):
#   --testrail-base-url <url>     TESTRAIL_BASE_URL
#   --env-file <path>             explicit .env location (default: harness-aware)
#
# Behavior:
#   - Upserts TESTRAIL_USER and TESTRAIL_API_KEY (+ TESTRAIL_BASE_URL when given).
#   - Removes the legacy TESTRAIL_URL line so base-URL mode is unambiguous
#     (the runtime default is the corporate instance).
#   - Preserves all unrelated keys (e.g. JIRA_PAT, ABDT_GITLAB_TOKEN),
#     comments, blanks.
#   - Tolerates CRLF input files; writes LF. Sets chmod 600 on the file.
#   - Prints only masked confirmations (last 4 chars of the API key).
#
# Usage (the agent captures the values via the question tool and pipes them):
#   printf '%s\n%s\n' "$TESTRAIL_USER" "$TESTRAIL_API_KEY" | bash $0
#   printf '%s\n%s\n%s\n' "$user" "$key" "$url" | bash $0 --testrail-base-url <url>
#
# Exits 0 on success, 2 on usage error, 1 otherwise.

set -euo pipefail

BASE_URL=""
ENV_FILE_OVERRIDE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --testrail-base-url)   BASE_URL="${2:-}"; shift 2 ;;
    --testrail-base-url=*) BASE_URL="${1#*=}"; shift ;;
    --env-file)            ENV_FILE_OVERRIDE="${2:-}"; shift 2 ;;
    --env-file=*)          ENV_FILE_OVERRIDE="${1#*=}"; shift ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

harness_env_file() {
  local script_path="$1"
  case "$script_path" in
    */.claude/skills/*)  echo "$HOME/.claude/.env" ;;
    */.pi/agent/*)       echo "$HOME/.pi/agent/.env" ;;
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

read -r testrail_user || true
read -r testrail_api_key || true
read -r stdin_base_url || true

if [[ -z "$testrail_user" || -z "$testrail_api_key" ]]; then
  echo "Usage: stdin line 1 = TESTRAIL_USER (email), line 2 = TESTRAIL_API_KEY, line 3 = base URL (optional) + options." >&2
  echo "  printf '%s\\n%s\\n' \"\$user\" \"\$key\" | bash $0 [--testrail-base-url <url>]" >&2
  exit 2
fi
[[ -z "$BASE_URL" && -n "$stdin_base_url" ]] && BASE_URL="$stdin_base_url"

# Mask everything but the last 4 characters of the secret.
# tail -c 4 works on macOS bash 3.2 (no ${var: -4} there — same as kibana/vault).
mask() {
  local s="$1"
  if (( ${#s} > 4 )); then printf '…%s' "$(printf '%s' "$s" | tail -c 4)"; else printf '••••'; fi
}

MANAGED_KEYS_RE='^[[:space:]]*(export[[:space:]]+)?(TESTRAIL_BASE_URL|TESTRAIL_USER|TESTRAIL_API_KEY|TESTRAIL_URL)[[:space:]]*='

existing=""
if [[ -f "$ENV_FILE" ]]; then
  existing="$(sed -e 's/\r$//' "$ENV_FILE")"
fi

kept="$(printf '%s\n' "$existing" | grep -vE "$MANAGED_KEYS_RE" || true)"

new_lines=("TESTRAIL_USER=$testrail_user" "TESTRAIL_API_KEY=$testrail_api_key")
[[ -n "$BASE_URL" ]] && new_lines=("TESTRAIL_BASE_URL=$BASE_URL" "${new_lines[@]}")

tmp="$(mktemp "${ENV_FILE}.XXXXXX")"
{
  [[ -n "$kept" ]] && printf '%s\n' "$kept"
  for l in "${new_lines[@]}"; do printf '%s\n' "$l"; done
} > "$tmp"
mv -f "$tmp" "$ENV_FILE"
chmod 600 "$ENV_FILE" 2>/dev/null || true

echo "Saved TestRail credentials to: $ENV_FILE"
echo "  TESTRAIL_USER = $testrail_user"
echo "  TESTRAIL_API_KEY = $(mask "$testrail_api_key")  (masked)"
if [[ -n "$BASE_URL" ]]; then
  echo "  TESTRAIL_BASE_URL = $BASE_URL"
else
  echo "  TESTRAIL_BASE_URL not set (the corporate default is used at runtime)."
fi
echo "Running sessions do not see new values until restarted."

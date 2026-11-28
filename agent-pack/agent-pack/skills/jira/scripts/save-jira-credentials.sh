#!/usr/bin/env bash
#
# save-jira-credentials.sh
# Saves Jira (and optionally Confluence) personal access tokens to the harness
# .env file (upsert). Secrets arrive on stdin, never in the argument list:
#   line 1: Jira PAT            (required)
#   line 2: Confluence PAT      (optional; blank -> Confluence reuses JIRA_PAT)
#
# Options (upsert only when given):
#   --jira-base-url <url>         JIRA_BASE_URL
#   --confluence-base-url <url>   CONFLUENCE_BASE_URL
#   --env-file <path>             explicit .env location (default: harness-aware)
#
# Behavior:
#   - Upserts JIRA_PAT (+ CONFLUENCE_PAT when given, + URL lines when given).
#   - Removes legacy basic-auth lines (JIRA_USERNAME/JIRA_PASSWORD/
#     JIRA_EMAIL/JIRA_API_TOKEN) so PAT mode is unambiguous.
#   - Preserves all unrelated keys (e.g. ABDT_GITLAB_TOKEN), comments, blanks.
#   - Tolerates CRLF input files; writes LF. Sets chmod 600 on the file.
#   - Prints only masked confirmations (last 4 chars of each secret).
#
# Usage:
#   printf '%s\n' "$jira_pat" | bash $0 --jira-base-url https://jira.example.com
#   printf '%s\n%s\n' "$jira_pat" "$conf_pat" | bash $0 \
#     --jira-base-url https://jira.example.com --confluence-base-url https://wiki.example.com
#
# Exits 0 on success, 2 on usage error, 1 otherwise.

set -euo pipefail

JIRA_URL=""
CONF_URL=""
ENV_FILE_OVERRIDE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --jira-base-url)          JIRA_URL="${2:-}"; shift 2 ;;
    --jira-base-url=*)        JIRA_URL="${1#*=}"; shift ;;
    --confluence-base-url)    CONF_URL="${2:-}"; shift 2 ;;
    --confluence-base-url=*)  CONF_URL="${1#*=}"; shift ;;
    --env-file)               ENV_FILE_OVERRIDE="${2:-}"; shift 2 ;;
    --env-file=*)             ENV_FILE_OVERRIDE="${1#*=}"; shift ;;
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

read -r jira_pat || true
read -r conf_pat || true

if [[ -z "$jira_pat" ]]; then
  echo "Usage: Jira PAT on stdin line 1 (Confluence PAT on line 2 is optional) + options." >&2
  echo "  printf '%s\n' \"\$jira_pat\" | bash $0 [--jira-base-url <url>] [--confluence-base-url <url>]" >&2
  exit 2
fi

# Mask everything but the last 4 characters of the secret.
mask() {
  local s="$1"
  local n="${#s}"
  if (( n > 4 )); then printf '…%s' "${s: -4}"; else printf '••••'; fi
}

MANAGED_KEYS_RE='^[[:space:]]*(export[[:space:]]+)?(JIRA_BASE_URL|CONFLUENCE_BASE_URL|JIRA_PAT|CONFLUENCE_PAT|JIRA_USERNAME|JIRA_PASSWORD|JIRA_EMAIL|JIRA_API_TOKEN)[[:space:]]*='

existing=""
if [[ -f "$ENV_FILE" ]]; then
  existing="$(sed -e 's/\r$//' "$ENV_FILE")"
fi

kept="$(printf '%s\n' "$existing" | grep -vE "$MANAGED_KEYS_RE" || true)"

new_lines=()
[[ -n "$JIRA_URL" ]] && new_lines+=("JIRA_BASE_URL=$JIRA_URL")
[[ -n "$CONF_URL" ]] && new_lines+=("CONFLUENCE_BASE_URL=$CONF_URL")
new_lines+=("JIRA_PAT=$jira_pat")
[[ -n "$conf_pat" ]] && new_lines+=("CONFLUENCE_PAT=$conf_pat")

tmp="$(mktemp "${ENV_FILE}.XXXXXX")"
{
  [[ -n "$kept" ]] && printf '%s\n' "$kept"
  for l in "${new_lines[@]}"; do printf '%s\n' "$l"; done
} > "$tmp"
mv -f "$tmp" "$ENV_FILE"
chmod 600 "$ENV_FILE" 2>/dev/null || true

echo "Saved Jira personal access token to: $ENV_FILE"
[[ -n "$JIRA_URL" ]] && echo "  JIRA_BASE_URL = $JIRA_URL"
[[ -n "$CONF_URL" ]] && echo "  CONFLUENCE_BASE_URL = $CONF_URL"
echo "  JIRA_PAT = $(mask "$jira_pat")  (masked)"
if [[ -n "$conf_pat" ]]; then
  echo "  CONFLUENCE_PAT = $(mask "$conf_pat")  (masked)"
else
  echo "  CONFLUENCE_PAT not set (the confluence skill will reuse JIRA_PAT)."
fi
echo "Running sessions do not see new values until restarted."

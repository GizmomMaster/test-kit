#!/usr/bin/env bash
#
# get-jira-credentials.sh
# Resolves Jira credentials for the jira skill. Prints exactly two KEY=VALUE
# lines (parse by splitting on the first '='):
#   JIRA_BASE_URL=<instance url>
#   JIRA_PAT=<personal access token>   <- secret; consumers must NOT print it
#
# Resolution order per variable: process environment first, then the harness
# .env file. Harness-aware default .env location:
#   Claude copy of the skill (~/.claude/skills/...)   -> ~/.claude/.env
#   anything else (e.g. Kilo ~/.config/kilo/skills/)  -> ~/.config/kilo/.env
#
# Override the .env location explicitly: get-jira-credentials.sh <env-file>
# Exits 0 on success, 1 when a required value is missing.

set -euo pipefail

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

if [[ $# -ge 1 && -n "${1:-}" ]]; then
  ENV_FILE="$1"
else
  ENV_FILE="$(harness_env_file "${BASH_SOURCE[0]}")"
fi

# Returns the first non-empty value for key $1: process env, then $ENV_FILE.
# Value cleanup: trims surrounding whitespace, strips one pair of quotes.
# (No inline-comment stripping: tokens may legally contain '#'.)
resolve_key() {
  local k="$1" val=""
  val="${!k-}"
  if [[ -z "$val" && -f "$ENV_FILE" ]]; then
    val="$(sed -nE "s/^[[:space:]]*(export[[:space:]]+)?${k}[[:space:]]*=[[:space:]]*//p" "$ENV_FILE" | head -n1 || true)"
  fi
  val="${val#"${val%%[![:space:]]*}"}"
  val="${val%"${val##*[![:space:]]}"}"
  if (( ${#val} >= 2 )); then
    case "$val" in
      \"*\") val="${val#\"}"; val="${val%\"}" ;;
      \'*\') val="${val#\'}"; val="${val%\'}" ;;
    esac
  fi
  printf '%s' "$val"
}

base_url="$(resolve_key JIRA_BASE_URL)"
# Corporate default instance — override only when pointing the skill at another Jira.
[[ -z "$base_url" ]] && base_url="https://team.akbars.ru"
pat="$(resolve_key JIRA_PAT)"

missing=""
[[ -z "$pat" ]] && missing="JIRA_PAT"

if [[ -n "$missing" ]]; then
  {
    echo "Missing Jira credentials: $missing."
    echo "Set it in the process environment or in: $ENV_FILE"
    echo "Required line:"
    echo "  JIRA_PAT=<personal-access-token>"
    echo "Create the PAT: Data Center admin -> 'Personal access tokens';"
    echo "Cloud -> atlassian.net -> Security -> 'Manage personal access tokens'."
    echo "Save interactively with save-jira-credentials.sh (stdin: token)."
  } >&2
  exit 1
fi

printf 'JIRA_BASE_URL=%s\n' "$base_url"
printf 'JIRA_PAT=%s\n' "$pat"

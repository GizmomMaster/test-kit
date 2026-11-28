#!/usr/bin/env bash
#
# get-confluence-credentials.sh
# Resolves Confluence credentials for the confluence skill. Prints exactly two
# KEY=VALUE lines (parse by splitting on the first '='):
#   CONFLUENCE_BASE_URL=<instance url>
#   CONFLUENCE_PAT=<personal access token>   <- secret; consumers must NOT print it
#
# The PAT resolves as: CONFLUENCE_PAT, falling back to JIRA_PAT (one shared
# token works when both products are issued from the same admin area).
# The base URL resolves as: process environment -> harness .env file ->
# built-in corporate default https://kb.akbars.ru. Harness-aware .env location:
#   Claude copy of the skill (~/.claude/skills/...)   -> ~/.claude/.env
#   anything else (e.g. Kilo ~/.config/kilo/skills/)  -> ~/.config/kilo/.env
#
# Override the .env location explicitly: get-confluence-credentials.sh <env-file>
# Exits 0 on success, 1 when no PAT can be resolved.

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

base_url="$(resolve_key CONFLUENCE_BASE_URL)"
[[ -z "$base_url" ]] && base_url="https://kb.akbars.ru"
pat="$(resolve_key CONFLUENCE_PAT)"
[[ -z "$pat" ]] && pat="$(resolve_key JIRA_PAT)"

if [[ -z "$pat" ]]; then
  {
    echo "Missing Confluence credential: CONFLUENCE_PAT (or shared JIRA_PAT)."
    echo "Set it in the process environment or in: $ENV_FILE"
    echo "Save interactively with the jira skill: save-jira-credentials.sh"
    echo "(stdin line 1 = Jira PAT, optional line 2 = Confluence PAT)."
  } >&2
  exit 1
fi

printf 'CONFLUENCE_BASE_URL=%s\n' "$base_url"
printf 'CONFLUENCE_PAT=%s\n' "$pat"

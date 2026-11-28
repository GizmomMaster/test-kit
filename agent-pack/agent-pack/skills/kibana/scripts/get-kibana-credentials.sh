#!/usr/bin/env bash
#
# get-kibana-credentials.sh
# Resolves Kibana (OpenSearch Dashboards) credentials for the kibana skill.
# Prints exactly three KEY=VALUE lines (parse by splitting on the first '='):
#   KIBANA_BASE_URL=<dashboards root url>
#   KIBANA_USER=<login>          <- not a secret; printed for convenience
#   KIBANA_PASSWORD=<password>   <- secret; consumers must NOT print it
#
# Resolution order per variable: process environment first, then the harness
# .env file. Harness-aware default .env location:
#   Claude copy of the skill (~/.claude/skills/...)   -> ~/.claude/.env
#   pi copy of the skill (~/.pi/agent/skills/...)     -> ~/.pi/agent/.env
#   anything else (e.g. Kilo ~/.config/kilo/skills/)  -> ~/.config/kilo/.env
#
# Override the .env location explicitly: get-kibana-credentials.sh <env-file>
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
# (No inline-comment stripping: passwords may legally contain '#'.)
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

base_url="$(resolve_key KIBANA_BASE_URL)"
# Corporate TEST instance — the safe default; override for other environments.
[[ -z "$base_url" ]] && base_url="https://kibana-test.akbars.tech"
user="$(resolve_key KIBANA_USER)"
password="$(resolve_key KIBANA_PASSWORD)"

missing=""
[[ -z "$user" ]] && missing="KIBANA_USER"
[[ -z "$password" ]] && missing="KIBANA_PASSWORD"

if [[ -n "$missing" ]]; then
  {
    echo "Missing Kibana credentials: $missing."
    echo "Set it in the process environment or in: $ENV_FILE"
    echo "Required lines:"
    echo "  KIBANA_USER=<login>"
    echo "  KIBANA_PASSWORD=<password>"
    echo "Save interactively with save-kibana-credentials.sh (stdin: user, password)."
  } >&2
  exit 1
fi

printf 'KIBANA_BASE_URL=%s\n' "$base_url"
printf 'KIBANA_USER=%s\n' "$user"
printf 'KIBANA_PASSWORD=%s\n' "$password"

#!/usr/bin/env bash
#
# get-abdt-token.sh
# Reads the ABDT GitLab personal access token from the harness .env file.
#
# Returns the token value to stdout for capture by other scripts.
# Do NOT print the returned value to logs, chat output, or commit it.
# Prefer clone-abdt-repo.sh / find-abdt-repo.sh which use this internally
# so the token never enters the agent context.
#
# The default .env path is harness-aware:
#   - Claude copy of the skill (~/.claude/skills/...) -> ~/.claude/.env
#   - Kilo copy of the skill (~/.config/kilo/skills/...) -> ~/.config/kilo/.env
# Override with $1 (an explicit .env path) if a custom location is needed.
#
# Usage:
#   token=$(bash ~/.config/kilo/skills/abdt-gitlab/scripts/get-abdt-token.sh)
#
# Exits 0 with token on stdout, or 1 with error on stderr.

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

ENV_FILE="${1:-$(harness_env_file "${BASH_SOURCE[0]}")}"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "Env file not found: $ENV_FILE. Create it with ABDT_GITLAB_TOKEN=<token>." >&2
  exit 1
fi

token=""
while IFS= read -r line || [[ -n "$line" ]]; do
  if [[ "$line" =~ ^[[:space:]]*ABDT_GITLAB_TOKEN[[:space:]]*= ]]; then
    # Strip key= prefix and trailing comments/whitespace
    token="${line#*ABDT_GITLAB_TOKEN=}"
    token="${token%%#*}"
    token="$(echo -n "$token" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    break
  fi
done < "$ENV_FILE"

if [[ -z "$token" ]]; then
  echo "ABDT_GITLAB_TOKEN not found or empty in $ENV_FILE." >&2
  exit 1
fi

printf '%s' "$token"
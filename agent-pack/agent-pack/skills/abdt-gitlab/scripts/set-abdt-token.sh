#!/usr/bin/env bash
#
# set-abdt-token.sh
# Saves the ABDT GitLab token to the harness .env file (masked output).
#
# Reads the token from stdin (never from an argument) so it does not appear
# in the process argument list. Upserts the ABDT_GITLAB_TOKEN line in the
# .env file. Prints only a masked confirmation (last 4 characters) -- never
# the full token.
#
# The default .env path is harness-aware:
#   - Claude copy of the skill (~/.claude/skills/...) -> ~/.claude/.env
#   - Kilo copy of the skill (~/.config/kilo/skills/...) -> ~/.config/kilo/.env
# Override with $1 (an explicit .env path) if a custom location is needed.
#
# Usage:
#   printf '%s' "$token" | bash .../set-abdt-token.sh
#   echo 'glpat-xxxxxxxxxxxx' | bash .../set-abdt-token.sh
#
# Exits 0 on success, 1 on failure.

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

# Guard against interactive runs without a pipe (would block on stdin).
if [[ -t 0 ]]; then
  echo "No token received on stdin (stdin is a terminal). Pipe the token value." >&2
  exit 1
fi

# Read the entire token from stdin so it never appears in the process
# argument list.
token="$(cat)"
# Trim leading/trailing whitespace.
token="${token#"${token%%[![:space:]]*}"}"
token="${token%"${token##*[![:space:]]}"}"

if [[ -z "$token" ]]; then
  echo "No token received on stdin. Pipe the token value, e.g. printf '%s' \"\$token\" | bash set-abdt-token.sh" >&2
  exit 1
fi

mkdir -p "$(dirname "$ENV_FILE")"

# Upsert the ABDT_GITLAB_TOKEN line. If the key already exists, remove the
# old line(s) and append the new value at the end (order may change). Ensure
# a trailing newline before appending so lines never concatenate.
if [[ -f "$ENV_FILE" ]] && grep -q '^[[:space:]]*ABDT_GITLAB_TOKEN[[:space:]]*=' "$ENV_FILE"; then
  tmp="$(mktemp)"
  grep -v '^[[:space:]]*ABDT_GITLAB_TOKEN[[:space:]]*=' "$ENV_FILE" > "$tmp" || true
  if [[ -s "$tmp" ]] && [[ "$(tail -c1 "$tmp")" != $'\n' ]]; then
    printf '\n' >> "$tmp"
  fi
  printf 'ABDT_GITLAB_TOKEN=%s\n' "$token" >> "$tmp"
  mv "$tmp" "$ENV_FILE"
else
  if [[ -f "$ENV_FILE" ]] && [[ -s "$ENV_FILE" ]] && [[ "$(tail -c1 "$ENV_FILE")" != $'\n' ]]; then
    printf '\n' >> "$ENV_FILE"
  fi
  printf 'ABDT_GITLAB_TOKEN=%s\n' "$token" >> "$ENV_FILE"
fi

# Print only a masked confirmation -- never the full token.
tail="${token: -4}"
echo "Token saved (...${tail}) to ${ENV_FILE}"
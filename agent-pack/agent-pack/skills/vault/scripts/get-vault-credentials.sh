#!/usr/bin/env bash
#
# get-vault-credentials.sh
# Resolves Vault credentials for the vault skill. Prints exactly three
# KEY=VALUE lines (parse by splitting on the first '='):
#   VAULT_ADDR=<vault root url>
#   VAULT_TOKEN=<token>          <- secret; consumers must NOT print it
#   VAULT_KV_MOUNT=<kv v2 mount path>
#
# Resolution order per variable: process environment first, then the harness
# .env file. Harness-aware default .env location:
#   Claude copy of the skill (~/.claude/skills/...)   -> ~/.claude/.env
#   pi copy of the skill (~/.pi/agent/skills/...)     -> ~/.pi/agent/.env
#   anything else (e.g. Kilo ~/.config/kilo/skills/)  -> ~/.config/kilo/.env
#
# Override the .env location explicitly: get-vault-credentials.sh <env-file>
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

base_url="$(resolve_key VAULT_ADDR)"
# Corporate instance — the safe default; override for other environments.
[[ -z "$base_url" ]] && base_url="https://vault.akbars.tech"
token="$(resolve_key VAULT_TOKEN)"
mount_path="$(resolve_key VAULT_KV_MOUNT)"
[[ -z "$mount_path" ]] && mount_path="secret"
# Normalize: no leading/trailing slashes on the mount path.
mount_path="${mount_path#/}"; mount_path="${mount_path%/}"

if [[ -z "$token" ]]; then
  {
    echo "Missing Vault credentials: VAULT_TOKEN."
    echo "Set it in the process environment or in: $ENV_FILE"
    echo "Required line:"
    echo "  VAULT_TOKEN=<token>"
    echo "Save interactively with save-vault-credentials.sh (stdin: token)."
  } >&2
  exit 1
fi

printf 'VAULT_ADDR=%s\n' "$base_url"
printf 'VAULT_TOKEN=%s\n' "$token"
printf 'VAULT_KV_MOUNT=%s\n' "$mount_path"

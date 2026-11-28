#!/usr/bin/env bash
#
# save-vault-credentials.sh
# Saves Vault credentials to the harness .env file (upsert). Secrets arrive on
# stdin, never in the argument list:
#   line 1: Vault token        (required)
#   line 2: Vault base url     (optional; built-in default https://vault.akbars.tech)
#
# Options (upsert only when given):
#   --vault-addr <url>          VAULT_ADDR (wins over stdin line 2 when both given)
#   --env-file <path>           explicit .env location (default: harness-aware)
#
# Behavior:
#   - Upserts VAULT_TOKEN (+ VAULT_ADDR when given).
#   - Preserves all unrelated keys (e.g. ABDT_GITLAB_TOKEN, JIRA_PAT), comments, blanks.
#   - Tolerates CRLF input files; writes LF. Sets chmod 600 on the file.
#   - Prints only a masked token confirmation (last 4 characters).
#
# Usage:
#   printf '%s\n' "$token" | bash $0
#   printf '%s\n%s\n' "$token" "$addr" | bash $0 [--vault-addr <url>]
#
# Exits 0 on success, 2 on usage error, 1 otherwise.

set -euo pipefail

VAULT_URL=""
ENV_FILE_OVERRIDE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --vault-addr)       VAULT_URL="${2:-}"; shift 2 ;;
    --vault-addr=*)     VAULT_URL="${1#*=}"; shift ;;
    --env-file)         ENV_FILE_OVERRIDE="${2:-}"; shift 2 ;;
    --env-file=*)       ENV_FILE_OVERRIDE="${1#*=}"; shift ;;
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

IFS= read -r token || true
IFS= read -r addr || true

if [[ -z "$token" ]]; then
  echo "Usage: Vault token on stdin line 1, optional base url on line 2 + options." >&2
  echo "  printf '%s\\n' \"\$token\" | bash $0 [--vault-addr <url>]" >&2
  exit 2
fi

[[ -z "$VAULT_URL" ]] && VAULT_URL="$addr"
if [[ -n "$VAULT_URL" ]]; then
  case "$VAULT_URL" in
    http://*|https://*) : ;;
    *) echo "Vault base url must start with http(s)://, got: $VAULT_URL" >&2; exit 2 ;;
  esac
fi

# Mask everything but the last 4 characters of the secret.
# tail -c instead of ${s: -4}: negative offsets need bash >= 4.2, macOS ships 3.2.
mask() {
  local s="$1"
  local n="${#s}"
  if (( n > 4 )); then printf '…%s' "$(printf '%s' "$s" | tail -c 4)"; else printf '••••'; fi
}

MANAGED_KEYS_RE='^[[:space:]]*(export[[:space:]]+)?(VAULT_ADDR|VAULT_TOKEN)[[:space:]]*='

existing=""
if [[ -f "$ENV_FILE" ]]; then
  existing="$(sed -e 's/\r$//' "$ENV_FILE")"
fi

kept="$(printf '%s\n' "$existing" | grep -vE "$MANAGED_KEYS_RE" || true)"

new_lines=()
[[ -n "$VAULT_URL" ]] && new_lines+=("VAULT_ADDR=$VAULT_URL")
new_lines+=("VAULT_TOKEN=$token")

tmp="$(mktemp "${ENV_FILE}.XXXXXX")"
{
  [[ -n "$kept" ]] && printf '%s\n' "$kept"
  for l in "${new_lines[@]}"; do printf '%s\n' "$l"; done
} > "$tmp"
mv -f "$tmp" "$ENV_FILE"
chmod 600 "$ENV_FILE" 2>/dev/null || true

echo "Saved Vault credentials to: $ENV_FILE"
[[ -n "$VAULT_URL" ]] && echo "  VAULT_ADDR = $VAULT_URL"
echo "  VAULT_TOKEN = $(mask "$token")  (masked)"
echo "Running sessions do not see new values until restarted."

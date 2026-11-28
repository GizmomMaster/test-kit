#!/usr/bin/env bash
#
# invoke-jira.sh — read-only Jira Server/Data Center client.
# Commands: read, search (JQL), attachments, download.
#
# Credentials are resolved internally by get-jira-credentials.sh (JIRA_BASE_URL
# + JIRA_PAT); the token is never printed and never appears in the process
# argument list (passed to curl through a temporary config file with 600
# permissions).
#
# Structured output requires jq; without jq the script falls back to raw
# JSON (install jq for readable output).
#
# Works in bash on Linux/macOS and in Git-Bash on Windows (the PowerShell
# variant Invoke-Jira.ps1 is preferred there).
#
# Usage:
#   invoke-jira.sh read PROJ-123
#   invoke-jira.sh search "project = PROJ AND type = Bug" [limit]
#   invoke-jira.sh attachments PROJ-123
#   invoke-jira.sh download PROJ-123 <attachment-id|filename> [output-dir]
#
# Exits: 0 success; 1 API/network/credential failure; 2 usage error.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  echo "Usage: $0 read <key> | search <jql> [limit] | attachments <key> | download <key> <id|filename> [dir]" >&2
  exit 2
}

[[ $# -ge 2 ]] || usage
command="$1"; shift
case "$command" in
  read)        key="${1:-}";               [[ -n "$key" ]] || usage ;;
  search)      jql="${1:-}"; limit="${2:-10}"
               [[ -n "$jql" ]] || usage
               [[ "$limit" =~ ^[0-9]+$ ]] || { echo "Limit must be a positive integer." >&2; exit 2; } ;;
  attachments) key="${1:-}";               [[ -n "$key" ]] || usage ;;
  download)    key="${1:-}"; target="${2:-}"; outdir="${3:-.}"
               [[ -n "$key" && -n "$target" ]] || usage ;;
  *)           usage ;;
esac

# --- credentials (JIRA_PAT is a secret: capture silently, never print) -------
creds_tmp="$(mktemp)"
chmod 600 "$creds_tmp"
auth_cfg=""
# Единый EXIT-trap чистит оба временных файла с секретом при любом завершении
# (в т.ч. прерывании между созданием creds_tmp и rm).
trap 'rm -f "$creds_tmp" "$auth_cfg"' EXIT
bash "$SCRIPT_DIR/get-jira-credentials.sh" > "$creds_tmp" || exit 1
BASE_URL=""
CRED_PAT=""
while IFS= read -r line; do
  case "$line" in
    JIRA_BASE_URL=*) BASE_URL="${line#JIRA_BASE_URL=}" ;;
    JIRA_PAT=*)      CRED_PAT="${line#JIRA_PAT=}" ;;
  esac
done < "$creds_tmp"
rm -f "$creds_tmp"
BASE_URL="${BASE_URL%/}"

# --- Bearer auth through a temp curl config file (no argv exposure) ----------
esc_cfg() { local s="$1"; s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; printf '%s' "$s"; }
auth_cfg="$(mktemp)"
chmod 600 "$auth_cfg"
printf 'header = "Authorization: Bearer %s"\n' "$(esc_cfg "$CRED_PAT")" > "$auth_cfg"
CURL_AUTH=(--config "$auth_cfg")

HAVE_JQ=0
command -v jq >/dev/null 2>&1 && HAVE_JQ=1

raw_fallback() {
  echo "(jq not found — raw JSON below; install jq for readable output.)"
  printf '%s\n' "$RESP_BODY"
}

RESP_BODY=""
HTTP_CODE=""

api_request() { # $1=METHOD $2=path [$3=payload]
  local method="$1" path="$2" payload="${3:-}"
  local body_tmp
  body_tmp="$(mktemp)"
  HTTP_CODE=""
  if [[ -n "$payload" ]]; then
    HTTP_CODE=$(curl -sS "${CURL_AUTH[@]}" -X "$method" \
      -H "Accept: application/json" -H "Content-Type: application/json" \
      --data "$payload" -o "$body_tmp" -w '%{http_code}' \
      "$BASE_URL$path" 2>/dev/null) || HTTP_CODE="000"
  else
    HTTP_CODE=$(curl -sS "${CURL_AUTH[@]}" -X "$method" \
      -H "Accept: application/json" \
      -o "$body_tmp" -w '%{http_code}' \
      "$BASE_URL$path" 2>/dev/null) || HTTP_CODE="000"
  fi
  RESP_BODY="$(cat "$body_tmp")"
  rm -f "$body_tmp"
}

die_http() {
  case "$HTTP_CODE" in
    000) echo "Network error reaching $BASE_URL — check JIRA_BASE_URL and connectivity." >&2 ;;
    401) echo "Authentication failed (HTTP 401) — check JIRA_PAT." >&2 ;;
    403) echo "Access denied (HTTP 403) — no permission for this project/issue." >&2 ;;
    404) echo "Not found (HTTP 404) — wrong issue key or no access to the project." >&2 ;;
    *)
      echo "Jira API error (HTTP $HTTP_CODE):" >&2
      printf '%s\n' "$RESP_BODY" | head -c 500 >&2
      echo >&2
      ;;
  esac
  exit 1
}

do_read() {
  api_request GET "/rest/api/2/issue/$key"
  [[ "$HTTP_CODE" == "200" ]] || die_http
  if (( HAVE_JQ )); then
    printf '%s' "$RESP_BODY" | jq -r '
      def adf(v): [v | .. | objects | (.text? // empty)] | join(" ");
      ( ["Key: " + .key,
         "Summary: " + (.fields.summary // ""),
         "Status: " + (.fields.status.name // ""),
         "Type: " + (.fields.issuetype.name // ""),
         "Project: " + (.fields.project.name // ""),
         "Assignee: " + (.fields.assignee.displayName // "Unassigned"),
         "Priority: " + (.fields.priority.name // "N/A"),
         "Description: " + adf(.fields.description),
         "Comments:"]
        + [ (.fields.comment.comments // []) | to_entries[]
            | "  \(.key + 1). " + adf(.value) ] )
      | .[]
    '
  else
    raw_fallback
  fi
}

do_search() {
  local payload esc
  if (( HAVE_JQ )); then
    payload="$(jq -cn --arg jql "$jql" --argjson max "$limit" \
      '{jql:$jql, maxResults:$max, fields:["summary","status","assignee"]}') "
  else
    esc="$(printf '%s' "$jql" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g; s/\r//g; s/\n/\\n/g')"
    payload="{\"jql\":\"$esc\",\"maxResults\":$limit,\"fields\":[\"summary\",\"status\",\"assignee\"]}"
  fi
  api_request POST "/rest/api/2/search" "$payload"
  [[ "$HTTP_CODE" == "200" ]] || die_http
  if (( HAVE_JQ )); then
    printf '%s' "$RESP_BODY" | jq -r '
      ("Total: " + (.total | tostring)),
      (.issues[]? | "\(.key) | \(.fields.status.name) | \(.fields.assignee.displayName // "Unassigned") | \(.fields.summary)")
    '
  else
    raw_fallback
  fi
}

do_attachments() {
  api_request GET "/rest/api/2/issue/$key?fields=attachment"
  [[ "$HTTP_CODE" == "200" ]] || die_http
  if (( HAVE_JQ )); then
    printf '%s' "$RESP_BODY" | jq -r '
      (.fields.attachment // []) as $a
      | if ($a | length) == 0 then "No attachments."
        else "Attachments: \($a | length)",
             ($a | to_entries[]
                | "  \(.key + 1). ID=\(.value.id) | \(.value.filename) | \((.value.size / 1024 * 10 | round / 10)) KB | \(.value.mimeType)")
        end
    '
  else
    raw_fallback
  fi
}

do_download() {
  api_request GET "/rest/api/2/issue/$key?fields=attachment"
  [[ "$HTTP_CODE" == "200" ]] || die_http
  if (( ! HAVE_JQ )); then
    echo "download requires jq (attachment resolution). Install jq and retry." >&2
    exit 1
  fi
  local info
  info="$(printf '%s' "$RESP_BODY" | jq -r --arg t "$target" '
    (.fields.attachment // []) | map(select(.id == $t or .filename == $t)) | .[0]
    | if . == null then "NOT_FOUND" else "\(.id)|\(.filename)|\(.content)" end')"
  if [[ "$info" == "NOT_FOUND" ]]; then
    echo "Attachment \"$target\" not found in $key. Run first: $0 attachments $key" >&2
    exit 1
  fi
  local att_id filename content_url safe_name size dl_url
  IFS='|' read -r att_id filename content_url <<< "$info"
  safe_name="${filename##*[\\/]}"   # guard against path separators (/ and \ on Git-Bash/Windows)
  [[ -n "$safe_name" ]] || { echo "Empty filename from API; cannot save." >&2; exit 1; }
  mkdir -p "$outdir"
  dl_url="$content_url"
  if [[ "$dl_url" == http* ]]; then
    # Абсолютный URL от сервера — Bearer отправляем только на хост самого Jira,
    # иначе токен уйдёт на произвольный хост, указанный в метаданных вложения.
    base_host="$(printf '%s' "$BASE_URL" | sed -E 's#^https?://([^/]+).*#\1#')"
    dl_host="$(printf '%s' "$dl_url" | sed -E 's#^https?://([^/]+).*#\1#')"
    if [[ -z "$base_host" || "$dl_host" != "$base_host" ]]; then
      echo "Attachment content URL points outside the Jira host — refusing to send credentials there." >&2
      exit 1
    fi
  else
    dl_url="$BASE_URL$content_url"
  fi
  curl -sS -fL "${CURL_AUTH[@]}" -H "Accept: application/octet-stream" \
    -o "$outdir/$safe_name" "$dl_url"
  size=$(( $(wc -c < "$outdir/$safe_name") ))
  echo "Saved: $outdir/$safe_name ($size bytes)"
}

case "$command" in
  read)        do_read ;;
  search)      do_search ;;
  attachments) do_attachments ;;
  download)    do_download ;;
esac

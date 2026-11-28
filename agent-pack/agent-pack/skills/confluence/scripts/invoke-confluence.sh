#!/usr/bin/env bash
#
# invoke-confluence.sh — read-only Confluence Server/Data Center client.
# Commands: search (CQL), read [--raw] [-o file], attachments, download.
#
# Credentials are resolved internally by get-confluence-credentials.sh
# (CONFLUENCE_BASE_URL + CONFLUENCE_PAT, falling back to the shared JIRA_PAT).
# The token is never printed and never appears in the process argument list
# (passed to curl through a temporary config file with 600 permissions).
#
# Structured output requires jq; without jq the script falls back to raw JSON.
# Works in bash on Linux/macOS and in Git-Bash on Windows (the PowerShell
# variant Invoke-Confluence.ps1 is preferred there).
#
# Usage:
#   invoke-confluence.sh search "title ~ 'BRD' AND space = 'ENG'" [limit]
#   invoke-confluence.sh read <page-id> [--raw] [-o out-file]
#   invoke-confluence.sh attachments <page-id>
#   invoke-confluence.sh download <page-id> <attachment-id|filename> [output-dir]
#
# Exits: 0 success; 1 API/network/credential failure; 2 usage error.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  echo "Usage: $0 search <cql> [limit] | read <page-id> [--raw] [-o file] | attachments <page-id> | download <page-id> <id|filename> [dir]" >&2
  exit 2
}

# --- argument parsing ---------------------------------------------------------
command=""
cql=""; limit=10; page_id=""; raw_mode=""; out_file=""; target=""; outdir="."

[[ $# -ge 2 ]] || usage
command="$1"; shift

case "$command" in
  search)
    cql="${1:-}"; limit="${2:-10}"
    [[ -n "$cql" ]] || usage
    [[ "$limit" =~ ^[0-9]+$ ]] || { echo "Limit must be a positive integer." >&2; exit 2; }
    ;;
  read)
    args_read=("$@")
    i=0
    while (( i < ${#args_read[@]} )); do
      a="${args_read[i]}"
      case "$a" in
        --raw) raw_mode="1" ;;
        -o)
          if (( i + 1 >= ${#args_read[@]} )); then
            echo "-o requires a file argument." >&2; exit 2
          fi
          out_file="${args_read[i+1]}"; i=$((i+1)) ;;
        -o=*) out_file="${a#-o=}" ;;
        *)
          if [[ -z "$page_id" ]]; then page_id="$a"
          else echo "Unexpected argument: $a" >&2; exit 2
          fi ;;
      esac
      i=$((i+1))
    done
    [[ -n "$page_id" ]] || usage
    ;;
  attachments) page_id="${1:-}"; [[ -n "$page_id" ]] || usage ;;
  download)    page_id="${1:-}"; target="${2:-}"; outdir="${3:-.}"
               [[ -n "$page_id" && -n "$target" ]] || usage ;;
esac

# --- credentials (CONFLUENCE_PAT is a secret: capture silently, never print) --
creds_tmp="$(mktemp)"
chmod 600 "$creds_tmp"
auth_cfg=""
# Единый EXIT-trap чистит оба временных файла с секретом при любом завершении
# (в т.ч. прерывании между созданием creds_tmp и rm).
trap 'rm -f "$creds_tmp" "$auth_cfg"' EXIT
bash "$SCRIPT_DIR/get-confluence-credentials.sh" > "$creds_tmp" || exit 1
BASE_URL=""
CRED_PAT=""
while IFS= read -r line; do
  case "$line" in
    CONFLUENCE_BASE_URL=*) BASE_URL="${line#CONFLUENCE_BASE_URL=}" ;;
    CONFLUENCE_PAT=*)      CRED_PAT="${line#CONFLUENCE_PAT=}" ;;
  esac
done < "$creds_tmp"
rm -f "$creds_tmp"
BASE_URL="${BASE_URL%/}"

# --- auth through a temp curl config file (no argv exposure) -------------------
esc_cfg() { local s="$1"; s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; printf '%s' "$s"; }
auth_cfg="$(mktemp)"
chmod 600 "$auth_cfg"
printf 'header = "Authorization: Bearer %s"\n' "$(esc_cfg "$CRED_PAT")" > "$auth_cfg"
CURL_AUTH=(--config "$auth_cfg")

HAVE_JQ=0
command -v jq >/dev/null 2>&1 && HAVE_JQ=1

RESP_BODY=""
HTTP_CODE=""

raw_fallback() {
  echo "(jq not found — raw JSON below; install jq for readable output.)"
  printf '%s\n' "$RESP_BODY"
}

is_api_error() {
  # Вызывается только после успешного HTTP 200 (см. die_http). Проверяем
  # top-level свойства JSON, а не весь текст: контент страницы может содержать
  # литерал "statusCode"/"status":"error" и давать ложные срабатывания.
  if (( HAVE_JQ )); then
    printf '%s' "$RESP_BODY" | jq -e '
      (type == "object") and ((.status == "error") or (has("statusCode")))
    ' >/dev/null 2>&1 && return 0
    return 1
  fi
  # Без jq: HTTP уже 200, а grep по всему телу даёт ложные срабатывания.
  return 1
}

require_json() {
  local trimmed
  trimmed="$(printf '%s' "$RESP_BODY" | sed 's/^[[:space:]]*//')"
  if [[ "${trimmed:0:1}" != "{" ]]; then
    echo "Response is not JSON (wrong base URL host, or an SSO/interstitial page was returned):" >&2
    printf '%s' "$RESP_BODY" | head -c 300 >&2
    echo >&2
    exit 1
  fi
}

die_http() {
  case "$HTTP_CODE" in
    000) echo "Network error reaching $BASE_URL — check CONFLUENCE_BASE_URL and connectivity." >&2 ;;
    401) echo "Authentication failed (HTTP 401) — check CONFLUENCE_PAT (or shared JIRA_PAT)." >&2 ;;
    403) echo "Access denied (HTTP 403) — no permission for this space/page." >&2 ;;
    404) echo "Not found (HTTP 404) — wrong page ID or no access to the space." >&2 ;;
    *)
      echo "Confluence API error (HTTP $HTTP_CODE):" >&2
      printf '%s\n' "$RESP_BODY" | head -c 500 >&2
      echo >&2
      ;;
  esac
  exit 1
}

api_request() { # $1=path (GET, JSON accept)
  local path="$1" body_tmp
  body_tmp="$(mktemp)"
  HTTP_CODE=$(curl -sS "${CURL_AUTH[@]}" -H "Accept: application/json" \
    -o "$body_tmp" -w '%{http_code}' "$BASE_URL$path" 2>/dev/null) || HTTP_CODE="000"
  RESP_BODY="$(cat "$body_tmp")"
  rm -f "$body_tmp"
}

# HTML body -> readable plain text: entities, structure markers, tag strip,
# per-line whitespace squeeze (newlines preserved), blank-run collapse.
html_to_text() {
  local html="$1" out
  out="$(printf '%s' "$html" \
    | sed -e 's/&nbsp;/ /g; s/&lt;/</g; s/&gt;/>/g; s/&quot;/"/g; s/&#39;/'"'"'/g; s/&amp;/\&/g' \
    | sed -e 's/<br[^>]*>/\n/g; s/<\/p>/\n/g; s/<\/div>/\n/g; s/<\/h[1-6]>/\n/g; s/<\/li>/\n/g; s/<\/tr>/\n/g; s/<\/td>/ | /g; s/<\/th>/ | /g' \
    | sed -e 's/<li[^>]*>/\n- /g; s/<h1[^>]*>/\n# /g; s/<h2[^>]*>/\n## /g; s/<h3[^>]*>/\n### /g; s/<h4[^>]*>/\n#### /g; s/<h5[^>]*>/\n##### /g; s/<h6[^>]*>/\n###### /g' \
    | sed -e 's/<[^>]*>//g')"
  out="$(printf '%s\n' "$out" \
    | sed -e 's/[ \t][ \t]*/ /g; s/^[ \t]*//; s/[ \t]*$//' \
    | awk 'NF { blank = 0 } !NF { if (blank >= 1) next; blank++ } { print }')"
  printf '%s\n' "$out"
}

# --- commands --------------------------------------------------------------------

do_search() {
  local resp_file
  resp_file="$(mktemp)"
  HTTP_CODE=$(curl -sS "${CURL_AUTH[@]}" -G \
    -H "Accept: application/json" \
    --data-urlencode "cql=$cql" \
    --data-urlencode "limit=$limit" \
    --data-urlencode "expand=space,history" \
    -o "$resp_file" -w '%{http_code}' "$BASE_URL/rest/api/content/search" 2>/dev/null) || HTTP_CODE="000"
  RESP_BODY="$(cat "$resp_file")"
  rm -f "$resp_file"
  [[ "$HTTP_CODE" == "200" ]] || die_http
  require_json
  if is_api_error "$RESP_BODY"; then
    echo "Confluence API error in search:" >&2
    printf '%s\n' "$RESP_BODY" | head -c 500 >&2
    exit 1
  fi
  if (( HAVE_JQ )); then
    printf '%s' "$RESP_BODY" | jq -r '
      ("Total: " + (.size // (.results | length) | tostring)),
      ((.results // [])[] | "\(.id) | \(.title) | space=\(.space.key // .space.id // "?") | \(._links.webui // "")")
    '
  else
    raw_fallback
  fi
}

do_read() {
  api_request "/rest/api/content/$page_id?expand=body.view,version,space"
  [[ "$HTTP_CODE" == "200" ]] || die_http
  require_json
  if is_api_error "$RESP_BODY"; then
    echo "Confluence API error reading page $page_id:" >&2
    printf '%s\n' "$RESP_BODY" | head -c 500 >&2
    exit 1
  fi
  if (( ! HAVE_JQ )); then
    raw_fallback
    return 0
  fi
  local header body_value result
  header="$(printf '%s' "$RESP_BODY" | jq -r '
    ["ID: " + .id,
     "Title: " + .title,
     "Space: " + (.space.name // ""),
     "Version: " + ((.version.number // 0) | tostring),
     "URL: " + (._links.webui // "")] | join("\n")')"
  body_value="$(printf '%s' "$RESP_BODY" | jq -r '.body.view.value // ""')"
  if [[ -z "$body_value" ]]; then
    echo "Failed to extract the body of page $page_id." >&2
    exit 1
  fi
  if [[ -n "$raw_mode" ]]; then
    result="$header"$'\n'"Content (raw HTML):"$'\n'"$body_value"
  else
    result="$header"$'\n'"Content:"$'\n'"$(html_to_text "$body_value")"
  fi
  if [[ -n "$out_file" ]]; then
    printf '%s\n' "$result" > "$out_file"
    echo "Saved: $out_file"
  else
    printf '%s\n' "$result"
  fi
}

do_attachments() {
  api_request "/rest/api/content/$page_id/child/attachment?limit=100"
  [[ "$HTTP_CODE" == "200" ]] || die_http
  require_json
  if is_api_error "$RESP_BODY"; then
    echo "Confluence API error listing attachments of page $page_id:" >&2
    printf '%s\n' "$RESP_BODY" | head -c 500 >&2
    exit 1
  fi
  if (( HAVE_JQ )); then
    printf '%s' "$RESP_BODY" | jq -r '
      (.results // []) as $r
      | if ($r | length) == 0 then "No attachments."
        else "Attachments: \($r | length)",
             ($r | to_entries[]
                | "  \(.key + 1). ID=\(.value.id) | \(.value.title) | \(((.value.extensions.fileSize // 0) / 1024 * 10 | round / 10)) KB | \(.value.metadata.mediaType // "?")")
        end
    '
  else
    raw_fallback
  fi
}

do_download() {
  api_request "/rest/api/content/$page_id/child/attachment?limit=100"
  [[ "$HTTP_CODE" == "200" ]] || die_http
  require_json
  if (( ! HAVE_JQ )); then
    echo "download requires jq (attachment resolution). Install jq and retry." >&2
    exit 1
  fi
  local info
  info="$(printf '%s' "$RESP_BODY" | jq -r --arg t "$target" '
    (.results // []) | map(select(.id == $t or .title == $t)) | .[0]
    | if . == null then "NOT_FOUND" else "\(.id)|\(.title)|\(_links.download // "")" end')"
  if [[ "$info" == "NOT_FOUND" ]]; then
    echo "Attachment \"$target\" not found on page $page_id. Run first: $0 attachments $page_id" >&2
    exit 1
  fi
  local att_id att_name att_dl safe_name dl_url bytes
  IFS='|' read -r att_id att_name att_dl <<< "$info"
  safe_name="${att_name##*[\\/]}"
  if [[ -z "$safe_name" ]]; then
    echo "Empty attachment name from API; cannot save." >&2
    exit 1
  fi
  mkdir -p "$outdir"
  if [[ -n "$att_dl" ]]; then
    dl_url="$BASE_URL$att_dl"
  else
    dl_url="$BASE_URL/download/attachments/$page_id/$(printf '%s' "$safe_name" | sed 's/ /%20/g')?api=v2"
  fi
  curl -sS -fL "${CURL_AUTH[@]}" -H "Accept: application/octet-stream" \
    -o "$outdir/$safe_name" "$dl_url" \
    || { echo "Attachment download failed (HTTP 404/405 = wrong attachment name; re-run: $0 attachments $page_id)." >&2; exit 1; }
  bytes=$(( $(wc -c < "$outdir/$safe_name") ))
  echo "Saved: $outdir/$safe_name ($bytes bytes)"
}

# --- dispatch ----------------------------------------------------------------------
case "$command" in
  search)      do_search ;;
  read)        do_read ;;
  attachments) do_attachments ;;
  download)    do_download ;;
esac


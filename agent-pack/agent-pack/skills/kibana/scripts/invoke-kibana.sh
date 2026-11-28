#!/usr/bin/env bash
#
# invoke-kibana.sh
# Read-only client for corporate Kibana (OpenSearch Dashboards): cluster
# status, index-pattern lookup, log search, tail, raw DSL via console proxy.
#
# Usage:
#   invoke-kibana.sh status
#   invoke-kibana.sh patterns <substring> [limit]
#   invoke-kibana.sh search <pattern> [text] [--last 15m] [--from ISO] [--to ISO]
#                          [--time-field F] [--filter F=V]... [--size N]
#                          [--order asc|desc] [--source f1,f2] [--full]
#   invoke-kibana.sh tail <pattern> [N] [--time-field F] [--source f1,f2] [--full]
#   invoke-kibana.sh raw <es-path> [method] [json-body]
#
# Credentials are resolved internally by get-kibana-credentials.sh
# (KIBANA_BASE_URL + KIBANA_USER + KIBANA_PASSWORD); the password is sent as a
# Basic Authorization header and is never printed or passed as an argument.
#
# Exit codes: 0 success; 1 API/network/credential failure; 2 usage error.

set -euo pipefail

usage() {
  echo "Usage: invoke-kibana.sh status | patterns <substring> [limit] | \\
  search <pattern> [text] [--last 15m] [--from ISO] [--to ISO] [--time-field F] \\
         [--filter F=V]... [--size N] [--order asc|desc] [--source f1,f2] [--full] | \\
  tail <pattern> [N] [--time-field F] [--source f1,f2] [--full] | \\
  raw <es-path> [method] [json-body]" >&2
  exit 2
}

# --- credentials ---------------------------------------------------------------
CRED_SCRIPT="$(dirname "${BASH_SOURCE[0]}")/get-kibana-credentials.sh"
CRED_OUTPUT="$(bash "$CRED_SCRIPT")"
BASE_URL="$(sed -n 's/^KIBANA_BASE_URL=//p' <<< "$CRED_OUTPUT")"
KB_USER="$(sed -n 's/^KIBANA_USER=//p' <<< "$CRED_OUTPUT")"
KB_PASSWORD="$(sed -n 's/^KIBANA_PASSWORD=//p' <<< "$CRED_OUTPUT")"
BASE_URL="${BASE_URL%/}"

# --- Basic auth through a temp curl config file (no argv exposure) --------------
esc_cfg() { local s="$1"; s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; printf '%s' "$s"; }
AUTH_CFG="$(mktemp)"
chmod 600 "$AUTH_CFG"
printf 'user = "%s:%s"\n' "$(esc_cfg "$KB_USER")" "$(esc_cfg "$KB_PASSWORD")" > "$AUTH_CFG"
trap 'rm -f "$AUTH_CFG"' EXIT

# --- JSON escaping (for user-supplied text/values) -----------------------------
# tr first: BSD sed (macOS) does not support \t escapes. Newlines become spaces
# (query_string stays valid single-line JSON).
json_escape() {
  tr '\t\n' '  ' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

# --- URL encoding (query-string values; '/' is kept raw) ------------------------
urlencode() {
  sed -e 's/%/%25/g' -e 's/ /%20/g' -e 's/"/%22/g' -e "s/'/%27/g" \
      -e 's/&/%26/g' -e 's/#/%23/g' -e 's/?/%3F/g' -e 's/+/%2B/g' <<< "$1" | tr -d '\n'
}

# --- response parser selection -------------------------------------------------
# jq only (no python dependency); raw capped JSON when jq is absent.
if command -v jq >/dev/null 2>&1; then
  PARSE=jq
else
  PARSE=raw
fi

# --- low-level call: method, path-with-query, json-body (optional) --------------
# Sets HTTP_CODE and HTTP_BODY.
kb_call() {
  local method="$1" path="$2" body="${3-}"
  local tmp code
  tmp="$(mktemp)"
  if [[ -n "$body" ]]; then
    code="$(curl -sS --max-time 60 --config "$AUTH_CFG" -H 'osd-xsrf: true' \
      -H 'Content-Type: application/json' -H 'Accept: application/json' \
      -X "$method" -d "$body" -o "$tmp" -w '%{http_code}' "$BASE_URL$path")" || {
      rm -f "$tmp"
      echo "Network error reaching $BASE_URL — check connectivity/KIBANA_BASE_URL." >&2
      exit 1
    }
  else
    code="$(curl -sS --max-time 60 --config "$AUTH_CFG" -H 'osd-xsrf: true' \
      -H 'Accept: application/json' \
      -X "$method" -o "$tmp" -w '%{http_code}' "$BASE_URL$path")" || {
      rm -f "$tmp"
      echo "Network error reaching $BASE_URL — check connectivity/KIBANA_BASE_URL." >&2
      exit 1
    }
  fi
  HTTP_CODE="$code"
  HTTP_BODY="$tmp"
}

kb_fail() {
  local code="$1" body
  body="$(head -c 500 "$HTTP_BODY" 2>/dev/null || true)"
  case "$code" in
    401) echo "Authentication failed (HTTP 401) — wrong/expired KIBANA_USER or KIBANA_PASSWORD." >&2 ;;
    403) echo "Access denied (HTTP 403) — your role has no permission for this index/path (e.g. 'no permissions for [indices:data/read/search]')." >&2 ;;
    404) echo "Not found (HTTP 404) — wrong index pattern, ES path, or no access." >&2 ;;
    429) echo "Too many requests (HTTP 429) — cluster rejected the query (circuit breaker / es_rejected_execution). Narrow it: shorter --last window, --filter, fewer indices." >&2 ;;
    400) echo "Bad request (HTTP 400) — invalid query/payload. Server says:" >&2; echo "$body" >&2 ;;
    *)   echo "Kibana API error (HTTP $code):" >&2; echo "$body" >&2 ;;
  esac
  rm -f "$HTTP_BODY"
  exit 1
}

# --- output helpers -------------------------------------------------------------
# search/tail output: Total line + per-hit header + truncated JSON source.
emit_search_output() {
  local tf="$1" lim="$2"
  if [[ "$PARSE" == "jq" ]]; then
    jq -r --arg tf "$tf" --argjson lim "$lim" '
      (.rawResponse // .) as $r |
      ($r.hits.total // "?") as $t |
      (if ($t|type)=="object"
       then (($t.value // "?")|tostring) + (if ($t.relation // "")=="gte" then "+" else "" end)
       else ($t|tostring) end) as $tot |
      "Total: " + $tot,
      (if (($r._shards.failed // 0) > 0)
       then ("Shards: " + (($r._shards.failed // 0)|tostring) + " of " + (($r._shards.total // "?")|tostring) + " failed — partial result."
             + (if (($r._shards.failures // []) | length) > 0
                then " First failure: " + ((if (($r._shards.failures[0].reason|type) == "string")
                                              then $r._shards.failures[0].reason
                                              else (($r._shards.failures[0].reason.reason // "?") end)
                                             | .[0:300])
                else "" end))
       else empty end),
      (($r.hits.hits // []) | to_entries[] |
        (("--- #" + ((.key+1)|tostring) + " " + (.value._index // "?"))
          + (if .value._source[$tf] then " | " + (.value._source[$tf]|tostring)
             elif .value._source["@timestamp"] then " | " + (.value._source["@timestamp"]|tostring)
             elif .value._source["timestamp"] then " | " + (.value._source["timestamp"]|tostring)
             else "" end)),
        ((.value._source // {}) | tostring |
          if length > $lim then .[0:$lim] + "…" else . end))
    ' "$HTTP_BODY"
  else
    # No jq: raw JSON capped, warn the user.
    echo "(install jq for compact per-hit output; showing raw JSON, capped)" >&2
    head -c 20000 "$HTTP_BODY"; echo
  fi
}

emit_patterns_output() {
  if [[ "$PARSE" == "jq" ]]; then
    jq -r '"Total: " + (.total|tostring),
           (.saved_objects // [] | .[] | .attributes.title)' "$HTTP_BODY"
  else
    echo "(install jq for compact output; showing raw JSON, capped)" >&2
    head -c 20000 "$HTTP_BODY"; echo
  fi
}

emit_status_output() {
  if [[ "$PARSE" == "jq" ]]; then
    jq -r '"Name: " + (.name // "?"),
           "Version: " + (.version.number // "?"),
           "Overall: " + (.status.overall.state // "?") + " — " + (.status.overall.title // "?")' "$HTTP_BODY"
  else
    head -c 2000 "$HTTP_BODY"; echo
  fi
}

# --- arg parsing -----------------------------------------------------------------
COMMAND="${1:-}"; [[ -n "$COMMAND" ]] || usage
shift

POS=(); FILTERS=(); LAST=""; FROM=""; TO=""; TIME_FIELD="@timestamp"; SIZE=""; ORDER="desc"; SOURCE=""; FULL=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --last)       LAST="${2:-}"; shift 2 ;;
    --last=*)     LAST="${1#*=}"; shift ;;
    --from)       FROM="${2:-}"; shift 2 ;;
    --from=*)     FROM="${1#*=}"; shift ;;
    --to)         TO="${2:-}"; shift 2 ;;
    --to=*)       TO="${1#*=}"; shift ;;
    --time-field) TIME_FIELD="${2:-}"; shift 2 ;;
    --time-field=*) TIME_FIELD="${1#*=}"; shift ;;
    --filter)     FILTERS+=("${2:-}"); shift 2 ;;
    --filter=*)   FILTERS+=("${1#*=}"); shift ;;
    --size)       SIZE="${2:-}"; shift 2 ;;
    --size=*)     SIZE="${1#*=}"; shift ;;
    --order)      ORDER="${2:-}"; shift 2 ;;
    --order=*)    ORDER="${1#*=}"; shift ;;
    --source)     SOURCE="${2:-}"; shift 2 ;;
    --source=*)   SOURCE="${1#*=}"; shift ;;
    --full)       FULL=1; shift ;;
    --help|-h)    usage ;;
    --*)          echo "Unknown option: $1" >&2; exit 2 ;;
    *)            POS+=("$1"); shift ;;
  esac
done

# --- commands ---------------------------------------------------------------------
case "$COMMAND" in
  status)
    kb_call GET "/api/status"
    [[ "$HTTP_CODE" == "200" ]] || { kb_fail "$HTTP_CODE"; }
    emit_status_output
    rm -f "$HTTP_BODY"
    ;;

  patterns)
    [[ -n "${POS[0]:-}" ]] || usage
    sub="${POS[0]}"
    limit="${POS[1]:-50}"
    [[ "$limit" =~ ^[0-9]+$ ]] || usage
    enc="$(urlencode "$sub")"
    kb_call GET "/api/saved_objects/_find?type=index-pattern&search_fields=title&search=$enc&per_page=$limit&fields=title"
    [[ "$HTTP_CODE" == "200" ]] || { kb_fail "$HTTP_CODE"; }
    emit_patterns_output
    rm -f "$HTTP_BODY"
    ;;

  search|tail)
    [[ -n "${POS[0]:-}" ]] || usage
    pattern="$(json_escape <<< "${POS[0]}")"
    [[ -n "$pattern" ]] || usage
    text=""
    if [[ "$COMMAND" == "search" && -n "${POS[1]:-}" ]]; then
      text="${POS[1]}"
    fi
    if [[ "$COMMAND" == "tail" && -n "${POS[1]:-}" ]]; then
      [[ "${POS[1]}" =~ ^[0-9]+$ ]] || usage
      SIZE="${POS[1]}"
    fi
    [[ -z "$SIZE" ]] && SIZE=20
    [[ "$SIZE" -ge 1 && "$SIZE" -le 200 ]] || usage
    [[ "$ORDER" == "asc" || "$ORDER" == "desc" ]] || usage
    limit=800; [[ "$FULL" == 1 ]] && limit=100000

    # --- build the ES DSL body
    must=""
    if [[ -n "$text" ]]; then
      q="$(json_escape <<< "$text")"
      must="{\"query_string\":{\"query\":\"$q\"}}"
    fi
    # Clauses are joined with commas: [{...},{...}].
    CLAUSES=()
    if [[ -n "$LAST" ]]; then
      case "$LAST" in
        now*) gte="$LAST" ;;
        [0-9]*[smhdwMy]) gte="now-$LAST" ;;
        *) echo "--last must be like 30m/1h/7d (or ES date math now-1h), got: $LAST" >&2; exit 2 ;;
      esac
      CLAUSES+=("{\"range\":{\"$TIME_FIELD\":{\"gte\":\"$(json_escape <<< "$gte")\"}}}")
    fi
    [[ -n "$FROM" ]] && CLAUSES+=("{\"range\":{\"$TIME_FIELD\":{\"gte\":\"$(json_escape <<< "$FROM")\"}}}")
    [[ -n "$TO" ]] && CLAUSES+=("{\"range\":{\"$TIME_FIELD\":{\"lte\":\"$(json_escape <<< "$TO")\"}}}")
    for f in "${FILTERS[@]:-}"; do
      [[ -n "$f" ]] || continue
      field="${f%%=*}"; value="${f#*=}"
      [[ "$field" != "$f" ]] || { echo "--filter must be FIELD=VALUE, got: $f" >&2; exit 2; }
      CLAUSES+=("{\"term\":{\"$(json_escape <<< "$field")\":\"$(json_escape <<< "$value")\"}}")
    done
    clauses=""
    if (( ${#CLAUSES[@]} > 0 )); then
      clauses="$(IFS=,; printf '%s' "${CLAUSES[*]}")"
    fi

    query=""
    if [[ -n "$must" || -n "$clauses" ]]; then
      query="\"query\":{\"bool\":{"
      [[ -n "$must" ]] && query="$query\"must\":[$must]"
      [[ -n "$must" && -n "$clauses" ]] && query="$query,"
      [[ -n "$clauses" ]] && query="$query\"filter\":[$clauses]"
      query="$query}}"
    fi
    source_part=""
    if [[ -n "$SOURCE" ]]; then
      arr=""
      IFS=',' read -ra _src_fields <<< "$SOURCE"
      for sf in "${_src_fields[@]}"; do
        [[ -n "$sf" ]] || continue
        arr="$arr\"$(json_escape <<< "$sf")\","
      done
      arr="${arr%,}"
      source_part=",\"_source\":[$arr]"
    fi
    body="{\"size\":$SIZE${query:+,$query},\"sort\":[{\"$TIME_FIELD\":{\"order\":\"$ORDER\",\"unmapped_type\":\"date\"}}]$source_part}"
    payload="{\"params\":{\"index\":\"$pattern\",\"body\":$body}}"

    kb_call POST "/internal/search/opensearch" "$payload"
    [[ "$HTTP_CODE" == "200" ]] || { kb_fail "$HTTP_CODE"; }
    emit_search_output "$TIME_FIELD" "$limit"
    rm -f "$HTTP_BODY"
    ;;

  raw)
    [[ -n "${POS[0]:-}" ]] || usage
    es_path="${POS[0]}"
    [[ "$es_path" == /* ]] || { echo "es-path must start with '/' (e.g. /afds-test-*/_search)" >&2; exit 2; }
    method="${POS[1]:-}"
    [[ -z "$method" || "$method" == "GET" || "$method" == "POST" ]] || { echo "Only GET/POST are allowed (read-only)." >&2; exit 2; }
    [[ -n "$method" ]] || method="GET"
    body="${POS[2]:-}"
    [[ -z "$body" || "$method" == "POST" ]] || { echo "JSON body requires method POST." >&2; exit 2; }
    enc="$(urlencode "$es_path")"
    if [[ -n "$body" ]]; then
      kb_call POST "/api/console/proxy?path=$enc&method=POST" "$body"
    else
      kb_call GET "/api/console/proxy?path=$enc&method=$method"
    fi
    [[ "$HTTP_CODE" == "200" ]] || { kb_fail "$HTTP_CODE"; }
    head -c 20000 "$HTTP_BODY"; echo
    rm -f "$HTTP_BODY"
    ;;

  *)
    usage
    ;;
esac

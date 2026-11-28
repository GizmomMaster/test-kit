#!/usr/bin/env bash
#
# invoke-vault.sh
# Read-only client for corporate HashiCorp Vault: server status, token info,
# mounts, KV v2 key-tree listing, secret reading, raw API GET/LIST.
#
# Usage:
#   invoke-vault.sh status
#   invoke-vault.sh token
#   invoke-vault.sh mounts
#   invoke-vault.sh list [path] [--depth N] [--limit N]
#   invoke-vault.sh read <key-path> [--version N] [--fields f1,f2] [--lengths] [--full]
#   invoke-vault.sh raw <api-path> [LIST]
#
# Credentials are resolved internally by get-vault-credentials.sh
# (VAULT_ADDR + VAULT_TOKEN + VAULT_KV_MOUNT); the token is sent as the
# X-Vault-Token header and is never printed.
#
# READ-ONLY BY DESIGN: only GET and LIST methods are issued; POST/PUT/PATCH/
# DELETE are refused at the script level.
#
# Exit codes: 0 success; 1 API/network/credential failure; 2 usage error.

set -euo pipefail

usage() {
  echo "Usage: invoke-vault.sh status | token | mounts | \\
  list [path] [--depth N] [--limit N] | \\
  read <key-path> [--version N] [--fields f1,f2] [--lengths] [--full] | \\
  raw <api-path> [LIST]" >&2
  exit 2
}

# --- credentials ---------------------------------------------------------------
CRED_SCRIPT="$(dirname "${BASH_SOURCE[0]}")/get-vault-credentials.sh"
cred_out="$(bash "$CRED_SCRIPT")" || exit 1
VAULT_ADDR="$(printf '%s\n' "$cred_out" | sed -n 's/^VAULT_ADDR=//p')"
VAULT_TOKEN="$(printf '%s\n' "$cred_out" | sed -n 's/^VAULT_TOKEN=//p')"
KV_MOUNT="$(printf '%s\n' "$cred_out" | sed -n 's/^VAULT_KV_MOUNT=//p')"
KV_MOUNT="${KV_MOUNT%/}"
[[ -n "$VAULT_ADDR" && -n "$VAULT_TOKEN" && -n "$KV_MOUNT" ]] || exit 1

# --- temporary work area (response bodies + node snippets) ----------------------
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
SNIPS="$WORK/snips"
mkdir -p "$SNIPS"

# --- token through a curl config file in $WORK (no argv exposure) ---------------
escape_cfg() { local s="$1"; s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; printf '%s' "$s"; }
AUTH_CFG="$WORK/auth.cfg"
printf 'header = "X-Vault-Token: %s"\n' "$(escape_cfg "$VAULT_TOKEN")" > "$AUTH_CFG"
chmod 600 "$AUTH_CFG"

# --- JSON parser selection -----------------------------------------------------
# Verify the interpreter actually runs (broken shims exit nonzero).
# jq or node only (no python dependency); raw capped JSON otherwise.
if command -v jq >/dev/null 2>&1; then
  PARSE=jq
elif command -v node >/dev/null 2>&1 && node -e '' >/dev/null 2>&1; then
  PARSE=node
else
  PARSE=raw
fi

if [[ "$PARSE" == "node" ]]; then
cat > "$SNIPS/keys.js" <<'NODEOF'
const fs = require("fs");
const j = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
if (j.errors) { console.error(String(j.errors.join(" ")).slice(0, 300)); process.exit(1); }
const ks = (j.data && j.data.keys) || [];
ks.forEach((k) => console.log(k));
NODEOF
cat > "$SNIPS/status.js" <<'NODEOF'
const fs = require("fs");
const j = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
if (j.errors) { console.error(String(j.errors.join(" ")).slice(0, 300)); process.exit(1); }
console.log("Initialized: " + j.initialized);
console.log("Sealed: " + j.sealed + (j.sealed ? "   <-- VAULT IS SEALED (unseal needed, ask admins)" : ""));
console.log("Standby: " + j.standby);
console.log("Version: " + j.version);
console.log("Cluster: " + (j.cluster_name || "-"));
NODEOF
cat > "$SNIPS/token.js" <<'NODEOF'
const fs = require("fs");
const j = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
if (j.errors) { console.error(String(j.errors.join(" ")).slice(0, 300)); process.exit(1); }
const d = j.data || {};
function hum(s) {
  s = Math.floor(s || 0);
  const D = 86400, H = 3600, M = 60;
  const dd = Math.floor(s / D), hh = Math.floor((s % D) / H), mm = Math.floor((s % H) / M), ss = s % M;
  const p = [];
  if (dd) p.push(dd + "d");
  if (hh) p.push(hh + "h");
  if (mm && !dd) p.push(mm + "m");
  if (ss && !dd && !hh && !mm) p.push(ss + "s");
  return p.length ? p.join(" ") : "0s";
}
const id = String(d.id || "");
console.log("Id: " + (id.length > 12 ? id.slice(0, 8) + "… (len " + id.length + ")" : id));
console.log("Policies: " + (d.policies || []).join(", "));
console.log("TTL left: " + hum(d.ttl) + " (" + (d.ttl || 0) + " s)" + (d.explicit_max_ttl ? " / max " + d.explicit_max_ttl + " s" : ""));
console.log("Renewable: " + d.renewable + "   Orphan: " + d.orphan);
const meta = d.meta || {};
const mk = Object.keys(meta);
if (mk.length) console.log("Meta: " + mk.map((k) => k + "=" + meta[k]).join(", "));
NODEOF
cat > "$SNIPS/mounts.js" <<'NODEOF'
const fs = require("fs");
const j = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
if (j.errors) { console.error(String(j.errors.join(" ")).slice(0, 300)); process.exit(1); }
const rows = Object.entries(j.data || {}).sort((a, b) => a[0].localeCompare(b[0]));
let tmax = 4, pmax = 6;
rows.forEach((pair) => { tmax = Math.max(tmax, (pair[1].type || "?").length); pmax = Math.max(pmax, pair[0].length); });
rows.forEach((pair) => {
  const p = pair[0], v = pair[1];
  const desc = String(v.description || "").split("\n")[0];
  console.log((v.type || "?").padEnd(tmax) + "  " + p.padEnd(pmax) + (desc ? "  " + desc : ""));
});
NODEOF
cat > "$SNIPS/read.js" <<'NODEOF'
const fs = require("fs");
const file = process.argv[2], mode = process.argv[3], fieldsCsv = process.argv[4] || "";
const cap = parseInt(process.argv[5] || "2000", 10);
const j = JSON.parse(fs.readFileSync(file, "utf8"));
if (j.errors) { console.error(String(j.errors.join(" ")).slice(0, 300)); process.exit(1); }
const w = j.warnings || [];
if (w.length) console.log("Warnings: " + w.join("; "));
const data = j.data || {};
const m = data.metadata || {};
const inner = data.data || {};
console.log("Version: " + (m.version != null ? m.version : "-") +
  "   Created: " + (m.created_time || "-") +
  "   Updated: " + (m.updated_time || "-"));
const want = fieldsCsv ? fieldsCsv.split(",").map((s) => s.trim()).filter(Boolean) : null;
const keys = Object.keys(inner).sort();
if (!keys.length) { console.log("(empty secret)"); process.exit(0); }
keys.forEach((k) => {
  if (want && want.indexOf(k) === -1) return;
  const v = inner[k];
  if (mode === "lengths") {
    const t = Array.isArray(v) ? "array[" + v.length + "]" : (v !== null && typeof v === "object" ? "object" : typeof v);
    const len = (typeof v === "string" ? v : JSON.stringify(v)).length;
    console.log(k + "\t" + t + "\tlen=" + len);
  } else {
    let s = (typeof v === "string") ? v : JSON.stringify(v);
    if (cap > 0 && s.length > cap) s = s.slice(0, cap) + "… (+ " + (s.length - cap) + " chars)";
    console.log(k + "\t" + s);
  }
});
NODEOF
fi

# --- low-level call: method, api-path (leading '/' tolerated, /v1 omitted) ------
# curl -L follows the 301 from the doubled slash, so both '/path' and 'path' work.
# Sets HTTP_CODE and HTTP_BODY (path to response file).
# Retries once after 5 s on HTTP 429 (load-balancer rate limit).
vcall() {
  local method="$1" path="$2" noretry="${3:-}" code attempt
  for attempt in 1 2; do
    code="$(curl -sSL --max-time 60 --max-redirs 3 \
      --config "$AUTH_CFG" -H 'Accept: application/json' \
      -X "$method" -o "$WORK/body.json" -w '%{http_code}' \
      "$VAULT_ADDR/v1/${path}")" || {
      echo "Network error reaching $VAULT_ADDR — check connectivity/VAULT_ADDR." >&2
      exit 1
    }
    if [[ "$code" == "429" && -z "$noretry" ]] && (( attempt == 1 )); then
      echo "(rate limited, retrying in 5 s…)" >&2
      sleep 5
      continue
    fi
    break
  done
  HTTP_CODE="$code"
  HTTP_BODY="$WORK/body.json"
}

vfail() {
  local code="$1" body
  body="$(head -c 500 "$HTTP_BODY" 2>/dev/null || true)"
  case "$code" in
    400) echo "Vault API error (HTTP 400) — invalid request or invalid/expired token. Server says:" >&2 ;;
    403) echo "Access denied (HTTP 403) — token policy does not cover this path (or it is an admin endpoint such as sys/policies/*)." >&2 ;;
    404) echo "Not found (HTTP 404) — wrong path: check folder/leaf (trailing '/'), tenant/environment names via 'list'." >&2 ;;
    429) echo "Rate limited (HTTP 429) — too many requests, wait a few seconds and retry." >&2 ;;
    *)   echo "Vault API error (HTTP $code):" >&2 ;;
  esac
  echo "$body" >&2
  exit 1
}

raw_fallback() {
  echo "(install jq or node for formatted output; showing raw JSON, capped)" >&2
  head -c 20000 "$1"; echo
}

# keys_of FILE — one key per line from a KV list response.
keys_of() {
  local f="$1"
  case "$PARSE" in
    jq)   jq -r '.data.keys[]?' "$f" ;;
    node) node "$SNIPS/keys.js" "$f" ;;
    *)    raw_fallback "$f" ;;
  esac
}

fmt_status() {
  case "$PARSE" in
    jq)   jq -r '"Initialized: " + (.initialized|tostring)
                + "\nSealed: " + (.sealed|tostring)
                + (if .sealed then "   <-- VAULT IS SEALED (unseal needed, ask admins)" else "" end)
                + "\nStandby: " + (.standby|tostring)
                + "\nVersion: " + (.version // "-")
                + "\nCluster: " + (.cluster_name // "-")' "$HTTP_BODY" ;;
    node) node "$SNIPS/status.js" "$HTTP_BODY" ;;
    *)    raw_fallback "$HTTP_BODY" ;;
  esac
}

fmt_token() {
  case "$PARSE" in
    jq)   jq -r '(.data // {}) as $d
        | (($d.ttl // 0) | floor) as $t
          | (($t / 86400) | floor) as $dd
            | (($t % 86400) / 3600 | floor) as $hh
              | (($t % 3600) / 60 | floor) as $mm
                | ([ (if $dd > 0 then "\($dd)d" else empty end),
                     (if $hh > 0 then "\($hh)h" else empty end),
                     (if $mm > 0 and $dd == 0 then "\($mm)m" else empty end) ]
                  | join(" ")) as $hum
                | ([ (if (($d.id // "") | length) > 12
                     then "Id: " + ((($d.id // "") | tostring | .[0:8]) + "… (len " + ((($d.id // "") | length) | tostring) + ")")
                     else "Id: " + ((($d.id // "") | tostring)) end),
                    "Policies: " + (($d.policies // []) | join(", ")),
                    "TTL left: " + (if $hum == "" then "0s" else $hum end) + " (" + ($t | tostring) + " s)"
                      + (if (($d.explicit_max_ttl // 0) > 0) then " / max " + (($d.explicit_max_ttl | tostring) + " s") else "" end),
                    "Renewable: \($d.renewable // false)   Orphan: \($d.orphan // false)"]
                + (if (($d.meta // {}) | length) > 0
                   then ["Meta: " + (($d.meta | to_entries | map(.key + "=" + (.value | tostring)) | join(", ")))]
                   else [] end))[]' "$HTTP_BODY" ;;
    node) node "$SNIPS/token.js" "$HTTP_BODY" ;;
    *)    raw_fallback "$HTTP_BODY" ;;
  esac
}

fmt_mounts() {
  case "$PARSE" in
    jq)   jq -r '(.data // {}) | to_entries | sort_by(.key)[] |
        .value.type + "\t" + .key + "\t" + ((.value.description // "") | gsub("\n"; " "))' "$HTTP_BODY" |
        awk -F'\t' '{ printf "%-16s %-40s %s\n", $1, $2, $3 }' ;;
    node) node "$SNIPS/mounts.js" "$HTTP_BODY" ;;
    *)    raw_fallback "$HTTP_BODY" ;;
  esac
}

fmt_read() {
  local mode="$1" fields="$2" cap="$3"
  case "$PARSE" in
    jq)
      # Emit "KEY<TAB>VALUE" pairs; VALUE truncated to $cap (0 = full).
      jq -r --arg mode "$mode" --arg fields "$fields" --argjson cap "$cap" '
        (if (.warnings // []) | length > 0 then "Warnings: " + (.warnings | join("; ")) else empty end),
        ((.data.metadata // {}) as $m |
          "Version: " + (($m.version // "-")|tostring) +
          "   Created: " + (($m.created_time // "-")|tostring) +
          "   Updated: " + (($m.updated_time // "-")|tostring)),
        ((.data.data // {}) | to_entries | sort_by(.key)[] |
          .key as $k |
          select(if ($fields | length) == 0 then true
                 else (($fields | split(",") | map(gsub("^\\s+|\\s+$";"")) | index($k)) != null) end) |
          $k + "\t" +
          (if $mode == "lengths"
           then ((if (.value|type) == "array" then "array[" + ((.value|length)|tostring) + "]"
                 elif (.value|type) == "object" then "object"
                 else (.value|type) end) + "\tlen=" + ((.value|tostring)|length|tostring))
           else (.value|tostring | if ($cap > 0 and length > $cap) then .[0:$cap] + "… (+ " + ((length - $cap)|tostring) + " chars)" else . end)
          end)),
        (if (((.data.data // {}) | length) == 0) then "(empty secret)" else empty end)' "$HTTP_BODY" ;;
    node) node "$SNIPS/read.js" "$HTTP_BODY" "$mode" "$fields" "$cap" ;;
    *)    raw_fallback "$HTTP_BODY" ;;
  esac
}

# --- list: recursive tree walk over KV metadata ---------------------------------
LIST_DEPTH=0
LIST_LIMIT=400
LIST_COUNT=0
LIST_STOP=0

indent() {
  local n="$1" s=""
  while (( n > 0 )); do s+="  "; n=$((n-1)); done
  printf '%s' "$s"
}

list_recurse() {
  # $1 = accumulated relative subpath ("", "hubs", "hubs/general", ...)
  local acc="$1" d="$2" api k
  (( LIST_STOP )) && return 0
  if [[ -n "$acc" ]]; then api="$KV_MOUNT/metadata/$acc/"; else api="$KV_MOUNT/metadata/"; fi
  vcall LIST "$api"
  if [[ "$HTTP_CODE" != "200" ]]; then
    if [[ -z "$acc" ]]; then vfail "$HTTP_CODE"; fi
    echo "$(indent "$d")(no access: ${acc}/ [HTTP $HTTP_CODE])" >&2
    return 0
  fi
  while IFS= read -r k; do
    [[ -z "$k" ]] && continue
    LIST_COUNT=$((LIST_COUNT + 1))
    printf '%s%s%s\n' "$(indent "$d")" "${acc:+$acc/}" "$k"
    if (( LIST_COUNT >= LIST_LIMIT )); then
      echo "(limit reached: $LIST_LIMIT — narrow the path or raise --limit)"
      LIST_STOP=1
      return 0
    fi
    if [[ "$k" == */ ]] && (( d < LIST_DEPTH )); then
      list_recurse "${acc:+$acc/}${k%/}" $((d + 1))
    fi
  done <<< "$(keys_of "$HTTP_BODY")"
}

# --- arg parsing -----------------------------------------------------------------
COMMAND="${1:-}"; [[ -n "$COMMAND" ]] || usage
shift

POS=()
READ_VERSION=""; READ_FIELDS=""; READ_LENGTHS=0; READ_FULL=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --depth)    LIST_DEPTH="${2:-}"; shift 2 ;;
    --depth=*)  LIST_DEPTH="${1#*=}"; shift ;;
    --limit)    LIST_LIMIT="${2:-}"; shift 2 ;;
    --limit=*)  LIST_LIMIT="${1#*=}"; shift ;;
    --version)  READ_VERSION="${2:-}"; shift 2 ;;
    --version=*) READ_VERSION="${1#*=}"; shift ;;
    --fields)   READ_FIELDS="${2:-}"; shift 2 ;;
    --fields=*) READ_FIELDS="${1#*=}"; shift ;;
    --lengths)  READ_LENGTHS=1; shift ;;
    --full)     READ_FULL=1; shift ;;
    --help|-h)  usage ;;
    --*)        echo "Unknown option: $1" >&2; exit 2 ;;
    *)          POS+=("$1"); shift ;;
  esac
done

case "$LIST_DEPTH" in (''|*[!0-9]*) echo "--depth must be an integer, got: $LIST_DEPTH" >&2; exit 2 ;; esac
case "$LIST_LIMIT" in (''|*[!0-9]*) echo "--limit must be an integer, got: $LIST_LIMIT" >&2; exit 2 ;; esac
[[ "$LIST_LIMIT" -ge 1 && "$LIST_LIMIT" -le 5000 ]] || { echo "--limit must be 1..5000" >&2; exit 2; }
if [[ -n "$READ_VERSION" ]]; then
  [[ "$READ_VERSION" =~ ^[0-9]+$ ]] || { echo "--version must be an integer, got: $READ_VERSION" >&2; exit 2; }
fi

# --- commands ---------------------------------------------------------------------
case "$COMMAND" in
  status)
    # Vault health semantics: 200 = active, 429 = standby, 472 = DR secondary,
    # 501 = performance standby — the body is a full health report in all cases.
    # noretry: a standby node answers 429 forever — retrying is pointless.
    vcall GET "/sys/health" noretry
    [[ "$HTTP_CODE" =~ ^(200|429|472|501)$ ]] || { vfail "$HTTP_CODE"; }
    [[ "$HTTP_CODE" == "200" ]] || echo "(HTTP $HTTP_CODE from /sys/health = non-active node; body below is still the health report)" >&2
    fmt_status
    ;;

  token)
    vcall GET "/auth/token/lookup-self"
    [[ "$HTTP_CODE" == "200" ]] || { vfail "$HTTP_CODE"; }
    fmt_token
    ;;

  mounts)
    vcall GET "/sys/mounts"
    [[ "$HTTP_CODE" == "200" ]] || { vfail "$HTTP_CODE"; }
    fmt_mounts
    ;;

  list)
    root="${POS[0]:-}"
    [[ -z "${POS[1]:-}" ]] || usage
    root="${root#/}"; root="${root%/}"
    list_recurse "$root" 0
    ;;

  read)
    key_path="${POS[0]:-}"
    [[ -n "$key_path" && -z "${POS[1]:-}" ]] || usage
    key_path="${key_path#/}"; key_path="${key_path%/}"
    [[ -n "$key_path" ]] || usage
    # Escape characters that break URLs (spaces mainly).
    key_path="${key_path// /%20}"
    api="$KV_MOUNT/data/$key_path"
    [[ -n "$READ_VERSION" ]] && api="$api?version=$READ_VERSION"
    vcall GET "/$api"
    [[ "$HTTP_CODE" == "200" ]] || { vfail "$HTTP_CODE"; }
    mode="values"; cap=2000
    [[ "$READ_LENGTHS" == 1 ]] && mode="lengths"
    [[ "$READ_FULL" == 1 ]] && cap=0
    fmt_read "$mode" "$READ_FIELDS" "$cap"
    ;;

  raw)
    api_path="${POS[0]:-}"
    [[ -n "$api_path" ]] || usage
    method="${POS[1]:-}"
    [[ -z "$method" || "$method" == "GET" || "$method" == "LIST" ]] || {
      echo "Only GET/LIST are allowed (this skill is read-only)." >&2; exit 2; }
    [[ -n "$method" ]] || method="GET"
    [[ -z "${POS[2]:-}" ]] || usage
    api_path="${api_path#/}"
    vcall "$method" "/$api_path"
    [[ "$HTTP_CODE" == "200" ]] || { vfail "$HTTP_CODE"; }
    head -c 20000 "$HTTP_BODY"; echo
    ;;

  *)
    usage
    ;;
esac

#!/usr/bin/env bash
# Common functions for TestRail scripts (agent-pack edition)
#
# JSON handling uses node (available wherever the agent harness runs — pi and
# Claude Code are Node.js apps) instead of jq.
#
# Credentials resolve per variable, first non-empty wins:
#   1. process environment;
#   2. TESTRAIL_ENV_FILE override;
#   3. an ancestor .env of the skill root (dev checkout convenience);
#   4. the harness .env file (same convention as the jira/confluence skills):
#        pi          -> ~/.pi/agent/.env
#        Claude Code -> ~/.claude/.env
#        Kilo        -> ~/.config/kilo/.env
#
# Required variables: TESTRAIL_USER (email), TESTRAIL_API_KEY. The base URL
# defaults to the corporate TestRail instance and can be overridden with
# TESTRAIL_BASE_URL (canonical) or the legacy TESTRAIL_URL alias.

TESTRAIL_DEFAULT_BASE_URL="https://tr.dev.akbars.ru"

TESTRAIL_REPO_ROOT=""
TESTRAIL_TEMP_ROOT=""
TESTRAIL_CLEANUP_REGISTERED=0
TESTRAIL_ENV_FILE_USED=""
TESTRAIL_ENV_SOURCE=""

testrail_repo_root() {
  cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd
}

testrail_require_command() {
  local command_name="${1:?Usage: testrail_require_command COMMAND}"

  command -v "$command_name" >/dev/null 2>&1 || {
    echo "Error: required command '$command_name' not found" >&2
    exit 1
  }
}

testrail_command_exists() {
  local command_name="${1:?Usage: testrail_command_exists COMMAND}"

  command -v "$command_name" >/dev/null 2>&1
}

testrail_cleanup() {
  local exit_code=$?

  if [[ -n "${TESTRAIL_TEMP_ROOT:-}" && -d "${TESTRAIL_TEMP_ROOT}" ]]; then
    rm -rf -- "${TESTRAIL_TEMP_ROOT}"
    rmdir "$(dirname "${TESTRAIL_TEMP_ROOT}")" 2>/dev/null || true
  fi

  return "$exit_code"
}

testrail_register_cleanup() {
  if [[ "${TESTRAIL_CLEANUP_REGISTERED}" -eq 0 ]]; then
    trap 'testrail_cleanup' EXIT
    TESTRAIL_CLEANUP_REGISTERED=1
  fi
}

testrail_ensure_temp_root() {
  if [[ -n "${TESTRAIL_TEMP_ROOT:-}" && -d "${TESTRAIL_TEMP_ROOT}" ]]; then
    return 0
  fi

  testrail_register_cleanup

  local temp_parent
  temp_parent="${TESTRAIL_REPO_ROOT}/.testrail-tmp"
  mkdir -p "$temp_parent"
  TESTRAIL_TEMP_ROOT="$(mktemp -d "${temp_parent}/run.XXXXXX")"
}

testrail_make_temp_file() {
  local result_var="${1:?Usage: testrail_make_temp_file RESULT_VAR [PREFIX]}"
  local prefix="${2:-tmp}"
  local file_path

  testrail_ensure_temp_root
  file_path="$(mktemp "${TESTRAIL_TEMP_ROOT}/${prefix}.XXXXXX")"
  printf -v "$result_var" '%s' "$file_path"
}

testrail_error_excerpt() {
  local file_path="${1:?Usage: testrail_error_excerpt FILE}"

  [[ -s "$file_path" ]] || return 0

  tr '\r\n' '  ' < "$file_path" | head -c 400
}

testrail_normalize_input_path() {
  local input_path="${1:?Usage: testrail_normalize_input_path PATH}"

  if [[ "$input_path" =~ ^[A-Za-z]:[\\/].* ]] && testrail_command_exists cygpath; then
    cygpath -u "$input_path"
    return 0
  fi

  printf '%s\n' "$input_path"
}

testrail_find_ancestor_file() {
  local start_dir="${1:?Usage: testrail_find_ancestor_file START_DIR FILE_NAME}"
  local file_name="${2:?Usage: testrail_find_ancestor_file START_DIR FILE_NAME}"
  local current_dir parent_dir

  current_dir="$(cd "$start_dir" && pwd)"

  while :; do
    if [[ -f "${current_dir}/${file_name}" ]]; then
      printf '%s\n' "${current_dir}/${file_name}"
      return 0
    fi

    parent_dir="$(dirname "$current_dir")"
    if [[ "$parent_dir" == "$current_dir" ]]; then
      return 1
    fi

    current_dir="$parent_dir"
  done
}

testrail_harness_env_file() {
  local script_path="${1:-${BASH_SOURCE[0]}}"

  case "$script_path" in
    */.claude/skills/*) echo "$HOME/.claude/.env" ;;
    */.pi/agent/*)      echo "$HOME/.pi/agent/.env" ;;
    *)
      if [[ "${PI_CODING_AGENT:-}" == "true" ]]; then
        echo "$HOME/.pi/agent/.env"
      else
        echo "$HOME/.config/kilo/.env"
      fi
      ;;
  esac
}

testrail_env_candidate_files() {
  # Candidate .env files in resolution order (after the process environment).
  if [[ -n "${TESTRAIL_ENV_FILE:-}" ]]; then
    testrail_normalize_input_path "$TESTRAIL_ENV_FILE"
    return 0
  fi

  local ancestor
  ancestor="$(testrail_find_ancestor_file "$TESTRAIL_REPO_ROOT" ".env" || true)"
  [[ -n "$ancestor" ]] && printf '%s\n' "$ancestor"
  testrail_harness_env_file "${BASH_SOURCE[0]}"
}

testrail_resolve_env_value() {
  # Resolves $1 (first non-empty wins: process env, then candidate .env files)
  # into the global TESTRAIL_RESOLVED_VALUE — without a subshell, so the
  # TESTRAIL_ENV_FILE_USED / TESTRAIL_ENV_SOURCE diagnostics survive.
  # Value cleanup: trims surrounding whitespace, strips one pair of quotes.
  # (No inline-comment stripping: tokens may legally contain '#'.)
  local key="${1:?Usage: testrail_resolve_env_value KEY}"
  local val="${!key-}" file candidate

  TESTRAIL_RESOLVED_VALUE=""
  if [[ -z "$val" ]]; then
    while IFS= read -r candidate; do
      [[ -f "$candidate" ]] || continue
      val="$(sed -nE "s/^[[:space:]]*(export[[:space:]]+)?${key}[[:space:]]*=[[:space:]]*//p" "$candidate" | head -n1 || true)"
      if [[ -n "$val" ]]; then
        file="$candidate"
        break
      fi
    done < <(testrail_env_candidate_files)
  fi

  val="${val#"${val%%[![:space:]]*}"}"
  val="${val%"${val##*[![:space:]]}"}"
  if (( ${#val} >= 2 )); then
    case "$val" in
      \"*\") val="${val#\"}"; val="${val%\"}" ;;
      \'*\') val="${val#\'}"; val="${val%\'}" ;;
    esac
  fi

  if [[ -n "$val" && -n "${file:-}" && -z "$TESTRAIL_ENV_FILE_USED" ]]; then
    TESTRAIL_ENV_FILE_USED="$file"
    case "$file" in
      "${TESTRAIL_ENV_FILE:-__none__}") TESTRAIL_ENV_SOURCE="TESTRAIL_ENV_FILE" ;;
      *ancestor*)                      TESTRAIL_ENV_SOURCE="ancestor-search" ;;
      *)                               TESTRAIL_ENV_SOURCE="harness-env" ;;
    esac
  fi

  TESTRAIL_RESOLVED_VALUE="$val"
}

testrail_emit_env_source() {
  local show_env_source="${TESTRAIL_SHOW_ENV_SOURCE:-auto}"

  if [[ "$show_env_source" == "0" || -z "${TESTRAIL_ENV_FILE_USED:-}" ]]; then
    return 0
  fi

  echo "Using env: ${TESTRAIL_ENV_FILE_USED} (${TESTRAIL_ENV_SOURCE:-harness-env})" >&2
}

testrail_require_integer() {
  local name="${1:?Usage: testrail_require_integer NAME VALUE}"
  local value="${2:?Usage: testrail_require_integer NAME VALUE}"

  case "$value" in
    ''|*[!0-9]*)
      echo "Error: $name must be a positive integer, got: '$value'" >&2
      exit 2
      ;;
  esac
}

testrail_cases_endpoint() {
  local project_id="${1:?Usage: testrail_cases_endpoint PROJECT_ID [--suite SUITE_ID] [--section SECTION_ID] [--limit LIMIT] [--offset OFFSET]}"
  shift

  local suite_id="" section_id="" limit="" offset="" endpoint
  endpoint="get_cases/${project_id}"

  while (($#)); do
    case "$1" in
      --suite)
        suite_id="${2:?Usage: testrail_cases_endpoint PROJECT_ID [--suite SUITE_ID] [--section SECTION_ID] [--limit LIMIT] [--offset OFFSET]}"
        shift 2
        ;;
      --section)
        section_id="${2:?Usage: testrail_cases_endpoint PROJECT_ID [--suite SUITE_ID] [--section SECTION_ID] [--limit LIMIT] [--offset OFFSET]}"
        shift 2
        ;;
      --limit)
        limit="${2:?Usage: testrail_cases_endpoint PROJECT_ID [--suite SUITE_ID] [--section SECTION_ID] [--limit LIMIT] [--offset OFFSET]}"
        shift 2
        ;;
      --offset)
        offset="${2:?Usage: testrail_cases_endpoint PROJECT_ID [--suite SUITE_ID] [--section SECTION_ID] [--limit LIMIT] [--offset OFFSET]}"
        shift 2
        ;;
      *)
        echo "Error: unsupported get_cases option '$1'" >&2
        return 1
        ;;
    esac
  done

  [[ -n "$suite_id" ]] && endpoint+="&suite_id=${suite_id}"
  [[ -n "$section_id" ]] && endpoint+="&section_id=${section_id}"
  [[ -n "$limit" ]] && endpoint+="&limit=${limit}"
  [[ -n "$offset" ]] && endpoint+="&offset=${offset}"

  printf '%s\n' "$endpoint"
}

testrail_accumulate_page() {
  # Merges the cases of one page ($2) into the accumulated array file ($1).
  # Prints "<page_case_count>|<next_offset>|<size>" (next_offset/size may be
  # empty): offset from _links.next when present, size from the page envelope.
  local acc_file="${1:?Usage: testrail_accumulate_page ACCUM_FILE PAGE_FILE}"
  local page_file="${2:?Usage: testrail_accumulate_page ACCUM_FILE PAGE_FILE}"

  node -e '
    const fs = require("fs");
    const [accFile, pageFile] = process.argv.slice(1);
    const acc = JSON.parse(fs.readFileSync(accFile, "utf8"));
    const page = JSON.parse(fs.readFileSync(pageFile, "utf8"));
    const cases = Array.isArray(page) ? page : (page.cases || []);
    for (const c of cases) acc.push(c);
    fs.writeFileSync(accFile, JSON.stringify(acc));
    const m = String((page._links && page._links.next) || "").match(/(^|[?&])offset=(\d+)/);
    const size = Number.isInteger(page.size) ? page.size : "";
    process.stdout.write(`${cases.length}|${m ? m[2] : ""}|${size}\n`);
  ' "$acc_file" "$page_file"
}

testrail_cases_envelope() {
  # Prints {"count": N, "cases": [...]} from an accumulated array file.
  local cases_file="${1:?Usage: testrail_cases_envelope CASES_FILE TOTAL_COUNT}"
  local total_count="${2:?Usage: testrail_cases_envelope CASES_FILE TOTAL_COUNT}"

  node -e '
    const fs = require("fs");
    const [file, count] = process.argv.slice(1);
    process.stdout.write(JSON.stringify({
      count: Number(count),
      cases: JSON.parse(fs.readFileSync(file, "utf8")),
    }));
  ' "$cases_file" "$total_count"
}

testrail_json_error() {
  # Prints the "error" field of a TestRail response file, when present.
  local response_file="${1:?Usage: testrail_json_error RESPONSE_FILE}"

  [[ -s "$response_file" ]] || return 0

  node -e '
    const fs = require("fs");
    try {
      const j = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
      if (j && typeof j === "object" && !Array.isArray(j) && typeof j.error === "string") {
        process.stdout.write(j.error);
      }
    } catch { /* not JSON — nothing to extract */ }
  ' "$response_file" 2>/dev/null || true
}

testrail_collect_cases() {
  local project_id="${1:?Usage: testrail_collect_cases PROJECT_ID [--suite SUITE_ID] [--section SECTION_ID] [--limit LIMIT]}"
  shift

  local suite_id="" section_id="" page_limit="${TESTRAIL_PAGE_LIMIT:-250}"
  local offset=0 total_cases=0
  local stats page_case_count next_offset page_size endpoint
  local cases_file page_file merged_file

  while (($#)); do
    case "$1" in
      --suite)
        suite_id="${2:?Usage: testrail_collect_cases PROJECT_ID [--suite SUITE_ID] [--section SECTION_ID] [--limit LIMIT]}"
        shift 2
        ;;
      --section)
        section_id="${2:?Usage: testrail_collect_cases PROJECT_ID [--suite SUITE_ID] [--section SECTION_ID] [--limit LIMIT]}"
        shift 2
        ;;
      --limit)
        page_limit="${2:?Usage: testrail_collect_cases PROJECT_ID [--suite SUITE_ID] [--section SECTION_ID] [--limit LIMIT]}"
        shift 2
        ;;
      *)
        echo "Error: unsupported collect_cases option '$1'" >&2
        return 1
        ;;
    esac
  done

  testrail_make_temp_file cases_file collect-cases
  printf '[]\n' > "$cases_file"

  while :; do
    local page_args=(--limit "$page_limit" --offset "$offset")
    [[ -n "$section_id" ]] && page_args+=(--section "$section_id")
    [[ -n "$suite_id" ]] && page_args+=(--suite "$suite_id")

    endpoint="$(testrail_cases_endpoint "$project_id" "${page_args[@]}")"
    page_json="$(testrail_api GET "$endpoint" -H "Content-Type: application/json")"

    testrail_make_temp_file page_file collect-cases-page
    printf '%s\n' "$page_json" > "$page_file"

    stats="$(testrail_accumulate_page "$cases_file" "$page_file")"
    IFS='|' read -r page_case_count next_offset page_size <<< "$stats"
    total_cases=$((total_cases + page_case_count))

    if [[ -n "$next_offset" ]]; then
      offset="$next_offset"
      continue
    fi

    if [[ "$page_size" =~ ^[0-9]+$ ]] && (( offset + page_case_count < page_size )); then
      offset=$((offset + page_case_count))
      continue
    fi

    break
  done

  testrail_cases_envelope "$cases_file" "$total_cases"
}

testrail_api() {
  local method="${1:?Usage: testrail_api METHOD ENDPOINT [curl_args...]}"
  local endpoint="${2:?Usage: testrail_api METHOD ENDPOINT [curl_args...]}"
  shift 2

  local response_file curl_error_file url http_code attempt max_attempts status api_error excerpt
  testrail_make_temp_file response_file response
  testrail_make_temp_file curl_error_file curl-error
  url="${TESTRAIL_URL}/index.php?/api/v2/${endpoint}"
  max_attempts="${TESTRAIL_CURL_RETRIES:-3}"
  attempt=1

  while :; do
    : > "$curl_error_file"

    # NOTE: status must be captured from the curl substitution itself — "$?"
    # after an else-less `if` is always 0 and would mask network failures.
    status=0
    http_code="$(curl -sS --config "$auth_cfg" -X "$method" -o "$response_file" -w "%{http_code}" "$@" "$url" 2>"$curl_error_file")" || status=$?
    if (( status == 0 )); then
      if [[ "$http_code" =~ ^(429|5[0-9][0-9])$ ]] && (( attempt < max_attempts )); then
        sleep "$((2 ** (attempt - 1)))"
        ((attempt++))
        continue
      fi
      break
    fi

    if (( attempt >= max_attempts )); then
      echo "Error: curl failed for ${method} ${endpoint} (exit ${status})." >&2
      [[ -s "$curl_error_file" ]] && cat "$curl_error_file" >&2
      return "$status"
    fi

    sleep "$((2 ** (attempt - 1)))"
    ((attempt++))
  done

  if [[ ! "$http_code" =~ ^2[0-9][0-9]$ ]]; then
    api_error="$(testrail_json_error "$response_file")"

    echo "TestRail request failed: ${method} ${endpoint} (HTTP ${http_code})." >&2
    if [[ -n "$api_error" ]]; then
      echo "API Error: ${api_error}" >&2
    else
      excerpt="$(testrail_error_excerpt "$response_file")"
      [[ -n "$excerpt" ]] && echo "Response: ${excerpt}" >&2
    fi
    return 1
  fi

  if [[ -s "$response_file" ]]; then
    api_error="$(testrail_json_error "$response_file")"
    if [[ -n "$api_error" ]]; then
      echo "TestRail API error for ${method} ${endpoint}: ${api_error}" >&2
      return 1
    fi
  fi

  cat "$response_file"
}

load_credentials() {
  TESTRAIL_REPO_ROOT="$(testrail_repo_root)"
  TESTRAIL_ENV_FILE_USED=""
  TESTRAIL_ENV_SOURCE=""

  if [[ -n "${TESTRAIL_ENV_FILE:-}" ]]; then
    env_override="$(testrail_normalize_input_path "$TESTRAIL_ENV_FILE")"

    if [[ ! -f "$env_override" ]]; then
      echo "Error: TESTRAIL_ENV_FILE points to missing file '$TESTRAIL_ENV_FILE'" >&2
      exit 1
    fi
  fi

  testrail_resolve_env_value TESTRAIL_BASE_URL
  TESTRAIL_BASE_URL="$TESTRAIL_RESOLVED_VALUE"
  testrail_resolve_env_value TESTRAIL_URL
  TESTRAIL_URL="$TESTRAIL_RESOLVED_VALUE"  # legacy alias
  testrail_resolve_env_value TESTRAIL_USER
  TESTRAIL_USER="$TESTRAIL_RESOLVED_VALUE"
  testrail_resolve_env_value TESTRAIL_API_KEY
  TESTRAIL_API_KEY="$TESTRAIL_RESOLVED_VALUE"

  local missing=()
  [[ -z "$TESTRAIL_USER" ]] && missing+=("TESTRAIL_USER (email)")
  [[ -z "$TESTRAIL_API_KEY" ]] && missing+=("TESTRAIL_API_KEY")

  if ((${#missing[@]})); then
    {
      echo "Missing TestRail credentials: ${missing[*]}."
      echo "Ask the user for the TestRail email and API key (TestRail -> My Settings -> API Keys),"
      echo "then save them without exposing the secret on the command line (stdin, masked output):"
      echo "  printf '%s\\n%s\\n' \"\$TESTRAIL_USER\" \"\$TESTRAIL_API_KEY\" | bash \"${TESTRAIL_REPO_ROOT}/scripts/save-testrail-credentials.sh\""
      echo "or add the lines to the harness .env yourself:"
      echo "  TESTRAIL_USER=<email>"
      echo "  TESTRAIL_API_KEY=<api-key>"
      echo "Running sessions must be restarted to pick up new .env values."
    } >&2
    exit 1
  fi

  TESTRAIL_URL="${TESTRAIL_BASE_URL:-${TESTRAIL_URL:-${TESTRAIL_DEFAULT_BASE_URL}}}"
  TESTRAIL_URL="${TESTRAIL_URL%/}"

  testrail_require_command curl
  testrail_require_command node

  # Basic auth through a temp curl config file (no argv exposure — the secret
  # must not appear in `ps` output; same pattern as the jira skill).
  # NOTE: the variable must be named `auth_cfg` — testrail_api() references
  # exactly this name inside curl --config.
  testrail_ensure_temp_root
  auth_cfg="$(mktemp "${TESTRAIL_TEMP_ROOT}/auth.XXXXXX")"
  chmod 600 "$auth_cfg"
  local esc_user="${TESTRAIL_USER//\\/\\\\}" esc_key="${TESTRAIL_API_KEY//\\/\\\\}"
  esc_user="${esc_user//\"/\\\"}"
  esc_key="${esc_key//\"/\\\"}"
  printf 'user = "%s:%s"\n' "$esc_user" "$esc_key" > "$auth_cfg"

  testrail_emit_env_source
}

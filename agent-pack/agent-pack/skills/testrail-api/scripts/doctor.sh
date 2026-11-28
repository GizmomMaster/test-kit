#!/usr/bin/env bash
# Validate the local TestRail skill setup and API access

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"

load_credentials

PROJECTS_JSON="$(testrail_api GET "get_projects" -H "Content-Type: application/json")"

testrail_make_temp_file PROJECTS_FILE doctor-projects
printf '%s\n' "$PROJECTS_JSON" > "$PROJECTS_FILE"

CURL_VERSION="$(curl --version | head -n 1)"
NODE_VERSION="$(node --version)"
ENV_FILE_LABEL="${TESTRAIL_ENV_FILE_USED:-environment variables only}"
ENV_SOURCE_LABEL="${TESTRAIL_ENV_SOURCE:-environment}"

node -e '
  const fs = require("fs");
  const [file, repoRoot, apiUrl, envFile, envSource, bashVersion, curlVersion, nodeVersion] = process.argv.slice(1);
  const projects = JSON.parse(fs.readFileSync(file, "utf8"));
  const list = Array.isArray(projects) ? projects : (projects.projects || []);
  process.stdout.write(JSON.stringify({
    ok: true,
    repo_root: repoRoot,
    env: { source: envSource, file: envFile },
    tools: { bash: bashVersion, curl: curlVersion, node: nodeVersion },
    api: {
      url: apiUrl,
      authenticated: true,
      project_count: list.length,
      project_ids: list.map((p) => p.id),
      projects: list.map((p) => ({ id: p.id, name: p.name })),
    },
  }, null, 2));
' "$PROJECTS_FILE" "$TESTRAIL_REPO_ROOT" "$TESTRAIL_URL" \
  "$ENV_FILE_LABEL" "$ENV_SOURCE_LABEL" "${BASH_VERSION:-unknown}" "$CURL_VERSION" "$NODE_VERSION"

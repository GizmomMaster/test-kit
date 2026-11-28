#!/usr/bin/env bash
#
# find-abdt-repo.sh
# Searches corporate GitLab projects by name via the API (READ-ONLY).
#
# Reads ABDT_GITLAB_TOKEN internally and queries
# https://gitlab.akbars.tech/api/v4/projects?search=<term>.
# Prints id, name, path_with_namespace, default_branch, web_url.
# The token is never printed.
#
# Usage:
#   bash .../find-abdt-repo.sh <Search> [PerPage] [--search-namespaces]
#   bash .../find-abdt-repo.sh Abdt.Infrastructure
#   bash .../find-abdt-repo.sh Abdt.Infrastructure 100 --search-namespaces
#
# Exits 0 on success, 1 on failure.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <Search> [PerPage] [--search-namespaces]" >&2
  exit 1
fi

SEARCH="$1"
PER_PAGE="${2:-100}"
SEARCH_NS="false"

for arg in "$@"; do
  if [[ "$arg" == "--search-namespaces" ]]; then
    SEARCH_NS="true"
  fi
done

token="$(bash "$SCRIPT_DIR/get-abdt-token.sh")" || exit 1

# URL-encode the search term
encoded_search=$(printf '%s' "$SEARCH" | jq -sRr @uri 2>/dev/null || printf '%s' "$SEARCH" | sed 's/ /%20/g; s/&/%26/g')

query="search=${encoded_search}&per_page=${PER_PAGE}"
if [[ "$SEARCH_NS" == "true" ]]; then
  query="${query}&search_namespaces=true"
fi
URI="https://gitlab.akbars.tech/api/v4/projects?${query}"

# Query API; scrub token from any error output.
if response=$(curl -sf --header "PRIVATE-TOKEN: ${token}" "$URI" 2>&1); then
  if [[ "$response" == "[]" ]] || [[ -z "$response" ]]; then
    echo "No projects found for '$SEARCH'."
    exit 0
  fi
  # Parse with jq if available, otherwise print raw JSON.
  if command -v jq >/dev/null 2>&1; then
    echo "$response" | jq -r '.[] | "\(.id)\t\(.name)\t\(.path_with_namespace)\t\(.default_branch)\t\(.web_url)"' | column -t -s $'\t'
  else
    echo "$response"
    echo "(Install jq for formatted output.)"
  fi
  exit 0
else
  code=$?
  scrubbed="${response//$token/***}"
  echo "GitLab API request failed (exit $code):" >&2
  echo "$scrubbed" >&2
  exit "$code"
fi
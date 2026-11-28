#!/usr/bin/env bash
#
# clone-abdt-repo.sh
# Clones an Abdt* library repository from the corporate GitLab (READ-ONLY).
#
# Reads the ABDT_GITLAB_TOKEN internally and clones
# https://gitlab.akbars.tech/sharedprojects/<Name>.git using oauth2 auth.
# The token is never printed and is scrubbed from any error output.
#
# The token scopes (read_api, read_repository) enforce read-only access at
# the GitLab level: push will fail. The clone is for reading/analysis only.
#
# Usage:
#   bash .../clone-abdt-repo.sh <Name> [Destination] [Branch]
#   bash .../clone-abdt-repo.sh Abdt.Infrastructure
#   bash .../clone-abdt-repo.sh Abdt.Infrastructure ./src v1.2.3
#
# Exits 0 on success, 1 on failure.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <Name> [Destination] [Branch]" >&2
  exit 1
fi

NAME="$1"
DEST="${2:-$NAME}"
BRANCH="${3:-}"

token="$(bash "$SCRIPT_DIR/get-abdt-token.sh")" || exit 1

URL="https://oauth2:${token}@gitlab.akbars.tech/sharedprojects/${NAME}.git"

# Build git clone args
clone_args=("clone")
if [[ -n "$BRANCH" ]]; then
  clone_args+=("--branch" "$BRANCH")
fi
clone_args+=("$URL" "$DEST")

# Clone, capturing output, then scrub the token from any error text.
if out=$(git "${clone_args[@]}" 2>&1); then
  echo "Cloned $NAME -> $DEST (READ-ONLY: do not push or modify)"
  echo "Token scopes (read_api, read_repository) enforce read-only at GitLab level."
  exit 0
else
  code=$?
  scrubbed="${out//$token/***}"
  echo "git clone failed for $NAME (exit $code)." >&2
  echo "$scrubbed" >&2
  exit "$code"
fi
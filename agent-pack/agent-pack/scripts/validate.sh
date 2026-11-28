#!/bin/sh
# agent-pack CI: verify canon/dist against the checksum manifest written by
# scripts/generate.ps1 (covers canon, the generator itself and dist); runs in
# a trusted alpine image. red build = dist hand-edited, sources changed without
# regeneration, or a partial commit; fix by running scripts/generate.ps1 locally
# and committing canon+dist+manifest together.
set -eu
cd "$(dirname "$0")/.."

if [ ! -f dist-manifest.sha256 ]; then
    echo "error: dist-manifest.sha256 missing — run scripts/generate.ps1 from the pack root" >&2
    exit 1
fi

sha256sum -c dist-manifest.sha256
echo "validate: OK — canon and dist match the manifest."

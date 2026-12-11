#!/usr/bin/env bash
# Update this checkout (git pull --ff-only). Installed links point here, so nothing else changes.
#   ./update.sh --check    only report whether an update is available (exit 1 if there is one)
set -euo pipefail
exec "$(cd "$(dirname "$0")" && pwd -P)/bin/hand-it-off" update "$@"

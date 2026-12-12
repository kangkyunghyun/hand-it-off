#!/usr/bin/env bash
# Runs tests/muse-send.js: the Muse send rules (adapters/muse/send-rules.js) under node. Never touches Muse.
# Skipped when node is missing.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
if ! command -v node >/dev/null; then echo "muse send rules: skipped (node not found)"; exit 0; fi
node "$here/muse-send.js"

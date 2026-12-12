#!/usr/bin/env bash
# Runs tests/pickle-send.js: the Pickle send rules (adapters/pickle/send-rules.js) under node. Never touches Pickle.
# Skipped when node is missing.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
if ! command -v node >/dev/null; then echo "pickle send rules: skipped (node not found)"; exit 0; fi
node "$here/pickle-send.js"

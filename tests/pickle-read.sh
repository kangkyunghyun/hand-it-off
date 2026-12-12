#!/usr/bin/env bash
# Runs tests/pickle-read.js: the Pickle reply picker (adapters/pickle/reply.js) on made-up chat rows, under node.
# Never touches Pickle. Skipped when node is missing.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
if ! command -v node >/dev/null; then echo "pickle reader: skipped (node not found)"; exit 0; fi
node "$here/pickle-read.js"

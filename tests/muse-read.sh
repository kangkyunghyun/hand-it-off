#!/usr/bin/env bash
# Runs tests/muse-read.js: the Muse reply picker (adapters/muse/reply.js) on made-up accessibility trees, under node.
# Never touches Muse. Skipped when node is missing.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
if ! command -v node >/dev/null; then echo "muse reader: skipped (node not found)"; exit 0; fi
node "$here/muse-read.js"

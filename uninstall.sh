#!/usr/bin/env bash
# Remove the links install.sh made. Only links that point into this checkout are removed.
# Takes the same options as install.sh (for example --dry-run, --bin <dir>).
set -euo pipefail
exec "$(cd "$(dirname "$0")" && pwd -P)/bin/hand-it-off" install-skill --uninstall "$@"

#!/usr/bin/env bash
# hand-it-off adapter for the Muse Mac app by Meta (bundle id com.meta.endo). Placeholder: not implemented yet.
# Unofficial; not affiliated with Meta. Interface: docs/adapters.md.
set -euo pipefail
case ${1:-} in
  about) echo "Muse by Meta (unofficial): planned, not implemented yet" ;;
  check) echo "muse: not implemented yet"; exit 1 ;;
  explain) echo "Muse support is not implemented yet. Use --app duet, or see docs/adapters.md to add it." ;;
  *) echo "error:not-implemented" ;;
esac

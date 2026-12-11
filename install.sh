#!/usr/bin/env bash
# Install hand-it-off from this checkout: link the skill into the skill folder of every coding agent
# found on this Mac (or the ones you name) and put the hand-it-off command in ~/.local/bin.
# Thin entry point; the logic is `bin/hand-it-off install-skill`.
#   ./install.sh                     agents found here
#   ./install.sh --claude-only       or --codex-only, --gemini-only, --agy-only, --grok-only, --copilot-only (combinable)
#   ./install.sh --all --dry-run     every known agent, show what would happen
#   ./install.sh --no-bin            skip the command link; --bin <dir> to put it elsewhere
set -euo pipefail
exec "$(cd "$(dirname "$0")" && pwd -P)/bin/hand-it-off" install-skill "$@"

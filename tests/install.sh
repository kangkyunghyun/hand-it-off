#!/usr/bin/env bash
# Install into a temporary HOME and check that both agents can open SKILL.md through the links.
# shellcheck disable=SC2015  # "test && test || fail" is intended: fail exits
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
HOME=$(mktemp -d); export HOME; trap 'rm -rf "$HOME"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
"$repo/install.sh" --dry-run >/dev/null; [ ! -e "$HOME/.claude" ] || fail "dry run wrote files"
"$repo/install.sh" >/dev/null
for d in .claude/skills .agents/skills; do
  head -n 2 "$HOME/$d/hand-it-off/SKILL.md" | grep -q '^name: hand-it-off$' || fail "SKILL.md not readable in $d"
  [ -x "$HOME/$d/hand-it-off/scripts/hand-it-off.sh" ] || fail "script not executable in $d"
  help=$("$HOME/$d/hand-it-off/scripts/hand-it-off.sh" help)
  grep -q '^  duet: ' <<<"$help" && grep -q '^  muse: ' <<<"$help" || fail "adapters not found through the link in $d"
done
grep -q unchanged <<<"$("$repo/install.sh")" || fail "second run should be a no-op"
rm "$HOME/.agents/skills/hand-it-off"; mkdir "$HOME/.agents/skills/hand-it-off"
set +e; "$repo/install.sh" >/dev/null 2>&1; c=$?; set -e
[ "$c" = 1 ] && [ -d "$HOME/.agents/skills/hand-it-off" ] && [ ! -L "$HOME/.agents/skills/hand-it-off" ] || fail "overwrote a real folder"
rmdir "$HOME/.agents/skills/hand-it-off"
"$repo/install.sh" --uninstall >/dev/null
[ ! -e "$HOME/.claude/skills/hand-it-off" ] || fail "uninstall left the link"
echo "install checks passed"

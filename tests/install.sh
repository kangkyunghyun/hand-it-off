#!/usr/bin/env bash
# Install into a temporary HOME and check targets, the PATH command, dry run, refusals, and uninstall.
# shellcheck disable=SC2015  # "test && test || fail" is intended: fail exits
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
HOME=$(mktemp -d); export HOME; trap 'rm -rf "$HOME"' EXIT
i="$repo/install.sh"
fail() { echo "FAIL: $*" >&2; exit 1; }
n=0; ok() { n=$((n + 1)); }

# dry run writes nothing
out=$("$i" --dry-run --bin); [ ! -e "$HOME/.claude" ] && [ ! -e "$HOME/.local" ] && grep -q 'would run' <<<"$out" || fail "dry run wrote files"; ok

# default: claude and agents always; antigravity only when ~/.gemini exists; grok only with --only
"$i" >/dev/null
for d in .claude/skills .agents/skills; do
  head -n 2 "$HOME/$d/hand-it-off/SKILL.md" | grep -q '^name: hand-it-off$' || fail "SKILL.md not readable in $d"
  help=$("$HOME/$d/hand-it-off/scripts/hand-it-off.sh" help)
  grep -q '^  duet: ' <<<"$help" && grep -q '^  muse: ' <<<"$help" || fail "adapters not found through the link in $d"
done; ok
[ ! -e "$HOME/.gemini/config/skills/hand-it-off" ] && [ ! -e "$HOME/.grok/skills/hand-it-off" ] || fail "linked for agents that are not set up"; ok
mkdir -p "$HOME/.gemini"; "$i" >/dev/null
[ -L "$HOME/.gemini/config/skills/hand-it-off" ] || fail "antigravity target missing with ~/.gemini present"; ok
"$i" --only grok >/dev/null; [ -L "$HOME/.grok/skills/hand-it-off" ] || fail "--only grok"; ok
grep -q '^ok ' <<<"$("$i")" || fail "second run should report ok"; ok
set +e; "$i" --only nope >/dev/null 2>&1; c=$?; set -e; [ "$c" = 2 ] || fail "unknown target accepted"; ok
grep -q '^antigravity ' <<<"$("$i" --list)" || fail "--list"; ok

# the PATH command works through its symlink
"$i" --bin "$HOME/bin" >/dev/null
[ -L "$HOME/bin/hand-it-off" ] && grep -q '^  duet: ' <<<"$("$HOME/bin/hand-it-off" help)" || fail "PATH command"; ok
grep -q 'not on PATH' <<<"$("$i" --bin "$HOME/bin")" || fail "PATH note"; ok

# never overwrite: a real folder, and a link that points elsewhere
rm "$HOME/.agents/skills/hand-it-off"; mkdir "$HOME/.agents/skills/hand-it-off"
ln -sfn /tmp "$HOME/.claude/skills/other"; rm "$HOME/.claude/skills/hand-it-off"; ln -s /tmp "$HOME/.claude/skills/hand-it-off"
set +e; out=$("$i" 2>&1); c=$?; set -e
[ "$c" = 1 ] && [ -d "$HOME/.agents/skills/hand-it-off" ] && [ ! -L "$HOME/.agents/skills/hand-it-off" ] || fail "overwrote a real folder"; ok
[ "$(readlink "$HOME/.claude/skills/hand-it-off")" = /tmp ] && grep -q 'links to /tmp' <<<"$out" || fail "overwrote a foreign link"; ok

# uninstall removes only links to this checkout, including the command in ~/.local/bin
"$i" --bin >/dev/null 2>&1 || true
"$i" --uninstall >/dev/null
[ ! -e "$HOME/.gemini/config/skills/hand-it-off" ] && [ ! -e "$HOME/.grok/skills/hand-it-off" ] && [ ! -e "$HOME/.local/bin/hand-it-off" ] || fail "uninstall left links"; ok
[ -d "$HOME/.agents/skills/hand-it-off" ] && [ "$(readlink "$HOME/.claude/skills/hand-it-off")" = /tmp ] || fail "uninstall removed something that was not ours"; ok
"$i" --uninstall --bin "$HOME/bin" >/dev/null; [ ! -e "$HOME/bin/hand-it-off" ] || fail "uninstall --bin dir"; ok

echo "install: all $n checks passed"

#!/usr/bin/env bash
# install-skill, install.sh, uninstall.sh, update.sh in a temporary HOME with a controlled PATH.
# shellcheck disable=SC2015  # "test && test || fail" is intended: fail exits
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
HOME=$(mktemp -d); export HOME; trap 'rm -rf "$HOME"' EXIT
mkdir -p "$HOME/fakebin"
export PATH="$HOME/fakebin:/usr/bin:/bin"   # no agents installed unless a test adds one
fail() { echo "FAIL: $*" >&2; exit 1; }
n=0; ok() { n=$((n + 1)); }
agent() { printf '#!/bin/sh\n' > "$HOME/fakebin/$1"; chmod +x "$HOME/fakebin/$1"; }
skill="$repo/skills/hio"

# an empty, blank, relative, or root --bin is refused before anything is linked (run from an empty folder,
# so a relative path would show up there)
mkdir "$HOME/cwd"
for b in "" "   " "rel/dir" "/"; do
  set +e; out=$(cd "$HOME/cwd" && "$repo/install.sh" --claude-only --bin "$b" 2>&1); c=$?; set -e
  [ "$c" = 2 ] && grep -q -- '--bin' <<<"$out" || fail "--bin '$b' accepted: $c $out"
done
set +e; (cd "$HOME/cwd" && "$repo/install.sh" --claude-only --bin= >/dev/null 2>&1); c=$?; set -e; [ "$c" = 2 ] || fail "--bin= accepted"
[ -z "$(ls -A "$HOME/cwd")" ] && [ ! -e "$HOME/.claude" ] || fail "a refused --bin still linked something"; ok
rmdir "$HOME/cwd"

# dry run writes nothing
out=$("$repo/install.sh" --all --dry-run); [ ! -e "$HOME/.claude" ] && [ ! -e "$HOME/.local" ] && grep -q 'would link' <<<"$out" || fail "dry run wrote files"; ok
# no agents found: only the command is linked, and the user is told how to choose
out=$("$repo/install.sh" 2>&1); [ -L "$HOME/.local/bin/hio" ] && [ ! -e "$HOME/.claude" ] && grep -q 'no agents found' <<<"$out" || fail "no agents: $out"; ok
grep -q 'not on PATH' <<<"$out" && grep -qF "echo 'export PATH=\"\$HOME/.local/bin:\$PATH\"' >> ~/.zshrc" <<<"$out" || fail "PATH note: $out"; ok
# the command works through its link
grep -q '^  duet: ' <<<"$("$HOME/.local/bin/hio" help)" || fail "command through link"; ok
[ "$("$HOME/.local/bin/hio" version)" = "hio $(cat "$repo/VERSION")" ] || fail "version"; ok

# detection: by command on PATH or by the agent's folder
agent claude; agent codex; mkdir -p "$HOME/.grok"
"$repo/install.sh" >/dev/null
[ "$(readlink "$HOME/.claude/skills/hio")" = "$skill" ] && [ "$(readlink "$HOME/.agents/skills/hio")" = "$skill" ] && [ -L "$HOME/.grok/skills/hio" ] || fail "detected agents not linked"; ok
[ ! -e "$HOME/.gemini" ] && [ ! -e "$HOME/.copilot" ] || fail "linked agents that are not here"; ok
head -n 2 "$HOME/.agents/skills/hio/SKILL.md" | grep -q '^name: hio$' || fail "SKILL.md through link"; ok
# the skill finds the command two folders above SKILL.md, even through the link
"$HOME/.claude/skills/hio/../../bin/hio" version >/dev/null || fail "bin/ relative to the linked skill"; ok
# --<agent>-only picks just that one
"$repo/install.sh" --agy-only --no-bin >/dev/null; [ -L "$HOME/.gemini/config/skills/hio" ] && [ ! -e "$HOME/.gemini/skills" ] || fail "--agy-only"; ok
"$repo/install.sh" --gemini --copilot --no-bin >/dev/null; [ -L "$HOME/.gemini/skills/hio" ] && [ -L "$HOME/.copilot/skills/hio" ] || fail "--gemini --copilot"; ok
grep -q '^ok ' <<<"$("$repo/install.sh" --claude-only)" || fail "second run should report ok"; ok
set +e; "$repo/install.sh" --nope >/dev/null 2>&1; c=$?; set -e; [ "$c" = 2 ] || fail "unknown option accepted"; ok

# never overwrite: a real folder, and a link that points elsewhere
rm "$HOME/.agents/skills/hio"; mkdir "$HOME/.agents/skills/hio"
rm "$HOME/.claude/skills/hio"; ln -s /tmp "$HOME/.claude/skills/hio"
set +e; out=$("$repo/install.sh" 2>&1); c=$?; set -e
[ "$c" = 1 ] && [ -d "$HOME/.agents/skills/hio" ] && [ ! -L "$HOME/.agents/skills/hio" ] && grep -q 'real file or folder' <<<"$out" || fail "overwrote a real folder"; ok
[ "$(readlink "$HOME/.claude/skills/hio")" = /tmp ] && grep -q 'links to /tmp' <<<"$out" || fail "overwrote a foreign link"; ok

# uninstall removes only links into this checkout, for every agent, plus the command
"$repo/uninstall.sh" --dry-run >/dev/null; [ -L "$HOME/.grok/skills/hio" ] || fail "uninstall dry run removed links"; ok
"$repo/uninstall.sh" >/dev/null
for d in .grok/skills .gemini/config/skills .gemini/skills .copilot/skills .local/bin; do [ ! -e "$HOME/$d/hio" ] || fail "uninstall left $d"; done; ok
[ -d "$HOME/.agents/skills/hio" ] && [ "$(readlink "$HOME/.claude/skills/hio")" = /tmp ] || fail "uninstall removed something that was not ours"; ok
"$repo/install.sh" --no-bin --bin "$HOME/x" >/dev/null 2>&1 || true; [ ! -e "$HOME/x" ] || fail "--no-bin"; ok

# links made under the old name hand-it-off into this checkout: install replaces the skill link and keeps the old
# command link (it still works); uninstall removes both. A link elsewhere under the old name is left alone.
rm -f "$HOME/.claude/skills/hio"; ln -s "$repo/skills/hand-it-off" "$HOME/.claude/skills/hand-it-off"
mkdir -p "$HOME/.gemini/skills"; ln -s /tmp "$HOME/.gemini/skills/hand-it-off"
ln -s "$repo/bin/hand-it-off" "$HOME/.local/bin/hand-it-off"
out=$("$repo/install.sh" --claude --gemini 2>&1)
[ ! -L "$HOME/.claude/skills/hand-it-off" ] && [ "$(readlink "$HOME/.claude/skills/hio")" = "$skill" ] && grep -q 'removed .*hand-it-off (old name)' <<<"$out" || fail "old skill link not replaced: $out"; ok
[ "$(readlink "$HOME/.gemini/skills/hand-it-off")" = /tmp ] || fail "removed an old-name link that was not ours"; ok
[ -L "$HOME/.local/bin/hand-it-off" ] && "$HOME/.local/bin/hand-it-off" version 2>/dev/null | grep -q '^hio ' || fail "old command link should stay and work"; ok
ln -s "$repo/skills/hand-it-off" "$HOME/.claude/skills/hand-it-off"
"$repo/uninstall.sh" >/dev/null
[ ! -e "$HOME/.local/bin/hand-it-off" ] && [ ! -L "$HOME/.claude/skills/hand-it-off" ] && [ ! -e "$HOME/.claude/skills/hio" ] || fail "uninstall left old-name links"; ok
rm "$HOME/.gemini/skills/hand-it-off"

# update --check on a clone that is behind its upstream, then update
git -c init.defaultBranch=main init -q "$HOME/origin"; git -C "$HOME/origin" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m one
git clone -q "$HOME/origin" "$HOME/clone"; cp -R "$repo/bin" "$repo/adapters" "$repo/VERSION" "$HOME/clone/"
git -C "$HOME/origin" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m two
set +e; out=$("$HOME/clone/bin/hio" update --check 2>&1); c=$?; set -e
[ "$c" = 1 ] && grep -q '1 new commit' <<<"$out" || fail "update --check: $c $out"; ok
"$HOME/clone/bin/hio" update >/dev/null && [ "$(git -C "$HOME/clone" rev-list --count HEAD)" = 2 ] || fail "update"; ok
grep -q 'up to date' <<<"$("$HOME/clone/bin/hio" update --check)" || fail "up to date"; ok

echo "install: all $n checks passed"

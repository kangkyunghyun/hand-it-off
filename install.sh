#!/usr/bin/env bash
# Link the skill into the folders agents read skills from:
#   ~/.claude/skills (Claude Code) and ~/.agents/skills (Codex and other agents that read SKILL.md).
# Only symlinks are created or updated. Real files or folders are never overwritten. No network.
# Usage: ./install.sh [--dry-run] [--uninstall]
set -euo pipefail
name=hand-it-off
src="$(cd "$(dirname "$0")" && pwd -P)/skills/$name"
dry=0; un=0
for a in "$@"; do
  case $a in --dry-run) dry=1 ;; --uninstall) un=1 ;; *) echo "usage: $0 [--dry-run] [--uninstall]" >&2; exit 2 ;; esac
done
do_() { if [ "$dry" = 1 ]; then echo "would run: $*"; else "$@"; fi; }
status=0
for dir in "$HOME/.claude/skills" "$HOME/.agents/skills"; do
  dst="$dir/$name"
  if [ "$un" = 1 ]; then
    if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then do_ rm "$dst"; echo "removed $dst"; else echo "skipped $dst (not our link)"; fi
    continue
  fi
  if [ -L "$dst" ]; then
    if [ "$(readlink "$dst")" = "$src" ]; then echo "unchanged $dst"; continue; fi
    echo "relinked $dst ($(readlink "$dst") -> $src)"
  elif [ -e "$dst" ]; then
    echo "skipped $dst: a real file or folder is there; move it away and run again" >&2; status=1; continue
  else
    echo "linked $dst -> $src"
  fi
  do_ mkdir -p "$dir"
  do_ ln -sfn "$src" "$dst"
done
[ "$un" = 1 ] || echo "next: $src/scripts/$name.sh init && $src/scripts/$name.sh open && $src/scripts/$name.sh check"
exit "$status"

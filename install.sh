#!/usr/bin/env bash
# Link the hand-it-off skill into the folders coding agents read SKILL.md skills from,
# and optionally put the hand-it-off command on PATH. Only symlinks are created or removed.
# Existing files, folders, and links that point elsewhere are never overwritten; they are reported.
# No network, no settings changes.
#
# Usage: ./install.sh [--dry-run] [--uninstall] [--only <targets>] [--bin [dir]] [--list]
#   --only claude,agents   install only these targets (comma separated); default: every target below
#                          whose agent folder already exists (claude and agents are always included)
#   --bin [dir]            also link the command as <dir>/hand-it-off (default ~/.local/bin)
#   --list                 show the targets and exit
set -euo pipefail
name=hand-it-off
repo=$(cd "$(dirname "$0")" && pwd -P)
src="$repo/skills/$name"
cmd_src="$src/scripts/$name.sh"

# target | skill folder | agents that read it | folder that must exist for the default install
targets() {
  cat <<EOF
claude|$HOME/.claude/skills|Claude Code|
agents|$HOME/.agents/skills|Codex, Gemini CLI, Grok Build|
antigravity|$HOME/.gemini/config/skills|Antigravity (app, CLI, IDE)|$HOME/.gemini
grok|$HOME/.grok/skills|Grok Build (also reads ~/.agents/skills)|-
EOF
}

dry=0; un=0; only=""; bin=""; list=0
while [ $# -gt 0 ]; do
  case $1 in
    --dry-run) dry=1 ;;
    --uninstall) un=1 ;;
    --only) only=${2:?--only needs a list}; shift ;;
    --only=*) only=${1#--only=} ;;
    --bin) bin="$HOME/.local/bin"; if [ $# -gt 1 ] && [[ $2 != --* ]]; then bin=$2; shift; fi ;;
    --bin=*) bin=${1#--bin=} ;;
    --list) list=1 ;;
    *) echo "usage: $0 [--dry-run] [--uninstall] [--only <targets>] [--bin [dir]] [--list]" >&2; exit 2 ;;
  esac
  shift
done

if [ "$list" = 1 ]; then
  targets | while IFS='|' read -r t dir who _; do printf '%-12s %-40s %s\n' "$t" "${dir/#$HOME/~}" "$who"; done
  exit 0
fi
if [ -n "$only" ]; then
  for t in ${only//,/ }; do targets | cut -d'|' -f1 | grep -qx "$t" || { echo "unknown target: $t (see --list)" >&2; exit 2; }; done
fi

run() { if [ "$dry" = 1 ]; then echo "  would run: $*"; else "$@"; fi; }
status=0

link() { # link <source> <destination>
  local s=$1 d=$2
  if [ "$un" = 1 ]; then
    if [ -L "$d" ] && [ "$(readlink "$d")" = "$s" ]; then run rm "$d"; echo "removed  $d"
    elif [ -e "$d" ] || [ -L "$d" ]; then echo "kept     $d (not a link to this checkout)"
    fi
    return 0
  fi
  if [ -L "$d" ]; then
    if [ "$(readlink "$d")" = "$s" ]; then echo "ok       $d"; return 0; fi
    echo "skipped  $d: it links to $(readlink "$d"). Remove it yourself if it should point here." >&2; status=1; return 0
  elif [ -e "$d" ]; then
    echo "skipped  $d: a real file or folder is there. Move it away yourself and run again." >&2; status=1; return 0
  fi
  run mkdir -p "$(dirname "$d")"
  run ln -s "$s" "$d"
  echo "linked   $d -> $s"
}

while IFS='|' read -r t dir who need; do
  if [ -n "$only" ]; then
    [[ ",$only," == *",$t,"* ]] || continue
  elif [ "$un" = 0 ]; then
    case $need in
      "") ;;                                  # always
      -) continue ;;                          # only with --only
      *) [ -d "$need" ] || continue ;;        # only when the agent is set up here
    esac
  fi
  echo "# $t: $who"
  link "$src" "$dir/$name"
done < <(targets)

if [ -n "$bin" ] || { [ "$un" = 1 ] && [ -L "$HOME/.local/bin/$name" ]; }; then
  [ -n "$bin" ] || bin="$HOME/.local/bin"
  echo "# command"
  link "$cmd_src" "$bin/$name"
  if [ "$un" = 0 ]; then
    case ":$PATH:" in *":$bin:"*) ;; *) echo "note: $bin is not on PATH. Add it, or run $cmd_src directly." ;; esac
  fi
fi

if [ "$un" = 0 ]; then
  echo "next: $name init && $name open --app duet && $name check --app duet   (or $cmd_src ...)"
fi
exit "$status"

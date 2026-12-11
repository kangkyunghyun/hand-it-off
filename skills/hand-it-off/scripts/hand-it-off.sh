#!/usr/bin/env bash
# hand-it-off: hand a task to the Claude Duet Mac app and save its tagged chat reply. macOS only.
# Unofficial; not affiliated with Anthropic.
#
# Settings (environment first, then the config file, then defaults):
#   HAND_IT_OFF_WORKDIR    work folder for requests and results   default ~/.local/share/hand-it-off
#   HAND_IT_OFF_CHANNEL    dedicated Duet channel (window title)    default hand-it-off
#   HAND_IT_OFF_APP_ID     Duet bundle id                           default com.anthropic.aibo.macOS
#   HAND_IT_OFF_BUSY_WAIT  seconds to wait while Duet is in use     default 300
#   HAND_IT_OFF_CONFIG     config file with KEY=VALUE lines         default ~/.config/hand-it-off/config
#
# Files in the work folder:
#   inbox/<id>.md        request
#   outbox/<id>.sending  send in progress (a directory, so only one sender wins)
#   outbox/<id>.sent     sent; holds the tag of this attempt
#   outbox/<id>.md       result
#   outbox/<id>.done     result complete (always written after the result)
#   outbox/<id>.failed   Duet could not do it; one line with the reason
set -euo pipefail

NAME=hand-it-off
VAR=HAND_IT_OFF   # prefix of the setting names above

hint=""
die() { echo "$NAME: $*" >&2; [ -z "$hint" ] || echo "$NAME: $hint" >&2; exit 2; }
note() { echo "$NAME: $*" >&2; }

setting() { # setting <KEY> <default>: environment, else config file, else default
  local env="${VAR}_$1" v
  v=${!env-}
  if [ -z "$v" ] && [ -f "$CONFIG" ]; then
    v=$(sed -n "s/^${VAR}_$1=//p" "$CONFIG" | tail -n 1)
    v=${v%\"}; v=${v#\"}; v=${v%\'}; v=${v#\'}
  fi
  v=${v:-$2}
  case $v in \~/*) v="$HOME/${v#\~/}" ;; esac
  printf '%s' "$v"
}
cfg_env="${VAR}_CONFIG"
CONFIG=${!cfg_env:-$HOME/.config/$NAME/config}
WORKDIR=$(setting WORKDIR "$HOME/.local/share/$NAME")
CHANNEL=$(setting CHANNEL "$NAME")
APP_ID=$(setting APP_ID com.anthropic.aibo.macOS)
BUSY_WAIT=$(setting BUSY_WAIT 300)
BUSY_POLL=$(setting BUSY_POLL 5)
osa_env="${VAR}_OSASCRIPT"
OSA=${!osa_env:-osascript}   # tests replace osascript with a fake
here=$(cd "$(dirname "$0")" && pwd -P)
IN="$WORKDIR/inbox"; OUT="$WORKDIR/outbox"

valid_id() { [[ $1 =~ ^[A-Za-z0-9._-]+$ ]] || die "an id may contain only letters, digits, '.', '_' and '-': $1"; }

state() { # state <id> -> done | failed | sent | sending | new | none
  if [ -e "$OUT/$1.done" ]; then echo "done"
  elif [ -e "$OUT/$1.failed" ]; then echo failed
  elif [ -e "$OUT/$1.sent" ]; then echo sent
  elif [ -e "$OUT/$1.sending" ]; then echo sending
  elif [ -e "$IN/$1.md" ]; then echo new
  else echo none; fi
}

render() { # render <tag> <request file>: the message typed into Duet
  local body; body=$(mktemp)
  awk 'NR==1 && $0=="---" {fm=1; next} fm && $0=="---" {fm=0; next} !fm' "$2" > "$body"
  awk -v tag="$1" -v bf="$body" '
    function rep(s, a, b,   i, o) { o = ""; while ((i = index(s, a)) > 0) { o = o substr(s, 1, i - 1) b; s = substr(s, i + length(a)) } return o s }
    $0 == "{{BODY}}" { while ((getline l < bf) > 0) print l; close(bf); next }
    { print rep($0, "{{TAG}}", tag) }' "$here/../templates/reply.md"
  rm -f "$body"
}

tab_help() {
  echo "the window \"$CHANNEL\" is attached as a tab of another Duet window, so nothing was sent or read. Either turn off window tabbing for Duet and restart it (defaults write $APP_ID AppleWindowTabbingMode manual), or choose Window > Move Tab to New Window once in that tab."
}

explain() { # explain <osascript output>: print the next step for a failure and exit 2
  case $1 in
    *"-1743"*) die "this app may not control System Events. Allow it in System Settings > Privacy & Security > Automation, then run again. ($1)" ;;
    *"-1719"*|*"-25211"*|*"assistive"*|*"보조 접근"*|*"손쉬운 사용"*)
      die "Accessibility permission is missing. Enable the app that runs this command (Terminal, iTerm, your agent app) in System Settings > Privacy & Security > Accessibility, then run again. ($1)" ;;
    error:app-not-running) die "Duet is not running. Open Duet and sign in, then run again. (bundle id $APP_ID; change it with ${VAR}_APP_ID)" ;;
    error:no-window) die "Duet has no window. Click Duet in the Dock to open one, then run again." ;;
    error:channel-not-found) die "no channel named \"$CHANNEL\" in the Duet sidebar. Create it once in Duet (New channel), or set ${VAR}_CHANNEL to an existing channel used only for this skill. Nothing was sent to the main conversation." ;;
    error:channel-window-not-found) die "the window \"$CHANNEL\" is not open, so nothing was sent or read (the main conversation is never used). Run: $NAME.sh open" ;;
    error:ambiguous-window) die "more than one Duet window is titled \"$CHANNEL\", so nothing was sent or read. Close the extra one (for example, the main window showing that channel) and run again." ;;
    error:channel-tabbed) die "$(tab_help)" ;;
    error:open-action-not-found|error:window-not-opened) die "could not open \"$CHANNEL\" in its own window ($1). In the Duet sidebar, right-click the channel and choose Open in New Window, then run again." ;;
    error:input-not-found) die "the input box (identifier chat-input) was not found in \"$CHANNEL\". Make sure the window shows the conversation. If it keeps failing, a Duet update may have changed the identifiers." ;;
    error:set-value-failed) die "could not type into the Duet input box. Check that Duet responds, then run again." ;;
    error:send-button-not-found|error:send-not-button) die "the Send button (identifier Send) was not found; the typed text was cleared and nothing was sent ($1). A Duet update may have changed the identifiers." ;;
    error:mail-button-refused) die "the button found carries an email recipient or draft marker, so it was not pressed and the typed text was cleared. Look at the Duet window." ;;
    error:messages-not-found) die "the message list (identifier chat-collection-view) was not found in \"$CHANNEL\"." ;;
    busy:*|error:duet-in-use) die "Duet stayed in use for ${BUSY_WAIT}s (it was the frontmost app, or its input box had text), so nothing was sent. Run again later." ;;
    *) die "unexpected result: $1" ;;
  esac
}

osa() { "$OSA" "$here/$1" "${@:2}" 2>&1 || true; }

until_free() { # until_free <script> <args...>: rerun while Duet is in use, up to BUSY_WAIT seconds
  local r start; start=$(date +%s)
  while :; do
    r=$(osa "$@")
    case $r in busy:*|error:duet-in-use) ;; *) printf '%s' "$r"; return 0 ;; esac
    if [ $(( $(date +%s) - start )) -ge "$BUSY_WAIT" ]; then printf '%s' "$r"; return 0; fi
    [ -n "${waited-}" ] || { note "Duet is in use (${r#*:}); waiting up to ${BUSY_WAIT}s"; waited=1; }
    sleep "$BUSY_POLL"
  done
}

open_window() { # open the dedicated window if it is missing; never close it
  local r; r=$(until_free open.applescript "$APP_ID" "$CHANNEL")
  case $r in
    already-open) ;;
    opened) note "opened \"$CHANNEL\" in its own window. It stays open; minimize it or move it aside." ;;
    *) explain "$r" ;;
  esac
}

next_attempt() { # 1 + number of earlier sends of this id (.sent and the .sent.old-* left by retry)
  local n=0 f
  for f in "$OUT/$1.sent" "$OUT/$1".sent.old-*; do [ -e "$f" ] && n=$((n + 1)); done
  echo $((n + 1))
}
sent_tag() { sed -n 's/^tag=//p' "$OUT/$1.sent" 2>/dev/null | tail -n 1; }

reserved=""
release() { [ -z "$reserved" ] || rmdir "$reserved" 2>/dev/null || true; reserved=""; }
trap release EXIT

post() { # post <id>: send inbox/<id>.md to the dedicated window
  local id=$1 tag msg r
  valid_id "$id"
  [ -f "$IN/$id.md" ] || die "inbox/$id.md does not exist. Create it with: $NAME.sh new"
  [ "$(state "$id")" = new ] || die "$id was already sent or finished (state $(state "$id")). Use wait or status."
  mkdir "$OUT/$id.sending" 2>/dev/null || die "another process is sending $id"
  reserved="$OUT/$id.sending"   # released on any exit unless the send is recorded below
  hint="inbox/$id.md is kept; after fixing this, run: $NAME.sh post $id"
  tag="$id-$(next_attempt "$id")"   # a new tag per attempt, so an older attempt's reply is never read as this one
  open_window
  msg=$(mktemp)
  render "$tag" "$IN/$id.md" > "$msg"
  r=$(until_free send.applescript "$msg" "$APP_ID" "$CHANNEL")
  rm -f "$msg"
  case $r in
    sent|error:still-in-input)
      printf 'sent=%s\ntag=%s\n' "$(date +%Y-%m-%dT%H:%M:%S%z)" "$tag" > "$OUT/$id.sent"
      release; hint=""
      if [ "$r" = sent ]; then note "sent $id (tag $tag)"; return 0; fi
      # Send was pressed but the text stayed. It may have gone out, so it is recorded as sent and never resent here.
      echo "uncertain=1" >> "$OUT/$id.sent"
      die "Send was pressed but the input box still holds the text; it may or may not have been sent, so it is not resent. wait $id reads the reply if one arrives. Otherwise look at the Duet window, clear the input, and run retry $id then post $id." ;;
    *) explain "$r" ;;
  esac
}

last_read=""
read_reply() { # read the reply once; 0 when a result or failure was saved, 1 when still waiting
  local id=$1 tag r head body tmp
  tag=$(sent_tag "$id"); [ -n "$tag" ] || tag=$id
  r=$(osa read.applescript "$tag" "$APP_ID" "$CHANNEL")
  head=${r%%$'\n'*}; last_read=$head
  case $head in
    done|failed) body=${r#*"$head"}; body=${body#$'\n'} ;;
    waiting|partial|error:start-not-visible) return 1 ;;
    error:reply-split|error:reply-boundary|error:duplicate-tag)
      die "the reply for $tag did not end inside one Duet message, so nothing was saved ($head). Duet may have split it (code blocks do this) or another message got in between. Ask for a reply without code blocks, then run retry $id and post $id." ;;
    *) explain "$r" ;;
  esac
  tmp=$(mktemp)
  # bullets ("<tab>•<tab>") become Markdown list items; trailing spaces and leading blank lines go
  printf '%s\n' "$body" | sed -E $'s/^\t•\t/- /; s/^\t([0-9]+\\.)\t/\\1 /; s/[[:space:]]+$//' | sed '/./,$!d' > "$tmp"
  if [ "$head" = failed ]; then
    head -n 1 "$tmp" > "$OUT/$id.failed"; rm -f "$tmp"
  else
    mv "$tmp" "$OUT/$id.md"; : > "$OUT/$id.done"
  fi
}

wait_id() { # wait <id> [limit] [interval]: 0 done, 1 failed, 3 timeout, 4 done marker without result
  local id=$1 limit=${2:-1800} every=${3:-15} start left
  valid_id "$id"; start=$(date +%s)
  while :; do
    case $(state "$id") in
      done)
        [ -f "$OUT/$id.md" ] || { echo "$NAME: $OUT/$id.done exists but $OUT/$id.md does not. Run retry $id." >&2; exit 4; }
        echo "done: $OUT/$id.md ($(( $(date +%s) - start ))s)"; cat "$OUT/$id.md"; exit 0 ;;
      failed) echo "failed: $(cat "$OUT/$id.failed")"; exit 1 ;;
      none) die "unknown id: $id. See status." ;;
      new) die "$id has not been sent. Run: $NAME.sh post $id" ;;
      sending) ;;
      sent) if read_reply "$id"; then continue; fi ;;
    esac
    left=$(( limit - ($(date +%s) - start) ))
    if [ "$left" -le 0 ]; then
      echo "timeout after ${limit}s: state $(state "$id")${last_read:+, last read $last_read}. Files are kept; run wait $id again later. If it stays at waiting, look at the Duet window. On error:start-not-visible, scroll the channel window up to the start of the reply, then wait again."
      exit 3
    fi
    sleep $(( left < every ? left : every ))
  done
}

new_id() { # new [id] < request: write inbox/<id>.md and print the id
  local id=${1:-} f
  [ -n "$id" ] || id="$(date +%Y%m%d-%H%M%S)-$(od -An -N2 -tx1 /dev/urandom | tr -d ' \n')"
  valid_id "$id"
  [ "$(state "$id")" = none ] || die "id already exists: $id"
  mkdir -p "$IN" "$OUT"
  f=$(mktemp)
  { printf -- '---\nid: %s\ncreated: %s\n---\n' "$id" "$(date +%Y-%m-%dT%H:%M:%S%z)"; cat; } > "$f"
  [ "$(sed '1,4d' "$f" | tr -d '[:space:]')" != "" ] || { rm -f "$f"; die "the request is empty. Pass it on standard input."; }
  mv "$f" "$IN/$id.md"; echo "$id"
}

usage() {
  cat <<EOF
$NAME: hand a task to the Claude Duet Mac app and save the reply. Unofficial; not affiliated with Anthropic.

  $NAME.sh check                          check Duet, the dedicated window, and the settings
  $NAME.sh init                           create the work folder
  $NAME.sh open                           open the dedicated channel window if it is missing
  $NAME.sh ask [id|-] [limit] [interval]  new + post + wait; the request comes on standard input
  $NAME.sh new [id]                       save a request (standard input) and print its id
  $NAME.sh post <id>                      send a saved request
  $NAME.sh wait <id> [limit] [interval]   wait for the reply (defaults 1800s, every 15s)
  $NAME.sh status                         list requests and their state
  $NAME.sh retry <id>                     move the last attempt aside so the id can be posted again
  $NAME.sh prompt <id>                    print the message that post would type

Exit codes: 0 done, 1 Duet reported failure, 2 error (the message says what to do), 3 timeout, 4 done marker without result.
Work folder: $WORKDIR   Channel: $CHANNEL
EOF
}

cmd=${1:-help}; shift || true
case $cmd in
  check)
    ok=0
    if [ -d "$WORKDIR" ]; then echo "work folder: $WORKDIR"; else echo "work folder: $WORKDIR (missing; run $NAME.sh init)"; ok=1; fi
    if command -v defaults >/dev/null; then
      tm=$(defaults read "$APP_ID" AppleWindowTabbingMode 2>/dev/null || echo "not set")
      if [ "$tm" = manual ]; then echo "window tabbing: manual"
      else echo "window tabbing: $tm (recommended: defaults write $APP_ID AppleWindowTabbingMode manual, then restart Duet)"; fi
    fi
    ws=$(osa open.applescript "$APP_ID" "$CHANNEL" status)
    case $ws in
      standalone) echo "Duet: running; window \"$CHANNEL\": open as its own window" ;;
      not-open) echo "Duet: running; window \"$CHANNEL\": not open (run $NAME.sh open; create the channel in Duet first if needed)"; ok=1 ;;
      tabbed) echo "Duet: running; window \"$CHANNEL\": attached as a tab. $(tab_help)"; ok=1 ;;
      ambiguous) echo "Duet: running; window \"$CHANNEL\": more than one window has this title"; ok=1 ;;
      error:app-not-running) echo "Duet: not running ($APP_ID)"; ok=1 ;;
      *) echo "Duet: could not check ($ws)"; ok=1 ;;
    esac
    exit $ok ;;
  init) mkdir -p "$IN" "$OUT"; echo "created $IN and $OUT. Next: $NAME.sh open, then $NAME.sh check" ;;
  open) open_window; echo "window \"$CHANNEL\": open" ;;
  new) new_id "${1:-}" ;;
  post) post "${1:?usage: post <id>}" ;;
  ask)
    req=${1:--}; [ "$req" = - ] && req=""
    id=$(new_id "$req")
    note "id $id (if this times out, continue with: $NAME.sh wait $id)"
    post "$id"
    wait_id "$id" "${2:-1800}" "${3:-15}" ;;
  wait) wait_id "${1:?usage: wait <id> [limit] [interval]}" "${2:-1800}" "${3:-15}" ;;
  status)
    for f in "$IN"/*.md; do [ -e "$f" ] || continue; id=$(basename "$f" .md); echo "$id $(state "$id")"; done ;;
  retry)
    id=${1:?usage: retry <id>}; valid_id "$id"; ts=$(date +%Y%m%d%H%M%S)
    [ -e "$OUT/$id.sending" ] && die "$id is being sent right now"
    [ -e "$OUT/$id.done" ] && [ -f "$OUT/$id.md" ] && die "$id already has a result: $OUT/$id.md"
    for s in failed sent "done"; do [ -e "$OUT/$id.$s" ] && mv "$OUT/$id.$s" "$OUT/$id.$s.old-$ts"; done
    echo "$id $(state "$id")" ;;
  prompt)
    id=${1:?usage: prompt <id>}; valid_id "$id"; [ -f "$IN/$id.md" ] || die "inbox/$id.md does not exist"
    render "$id-$(next_attempt "$id")" "$IN/$id.md" ;;
  help|-h|--help) usage ;;
  *) usage >&2; exit 2 ;;
esac

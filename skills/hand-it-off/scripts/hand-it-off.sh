#!/usr/bin/env bash
# hand-it-off: hand a task to an agent app on this Mac and save its tagged reply. macOS only.
# App-neutral core. Each app is an adapter in ../adapters/<app>/adapter.sh (see docs/adapters.md).
# Unofficial; not affiliated with any app vendor.
#
# Settings (environment first, then the config file, then defaults):
#   HAND_IT_OFF_APP        adapter to use when --app is not given          default duet
#   HAND_IT_OFF_WORKDIR    work folder for requests and results             default ~/.local/share/hand-it-off
#   HAND_IT_OFF_BUSY_WAIT  seconds to wait while the app is in use          default 300
#   HAND_IT_OFF_CONFIG     config file with KEY=VALUE lines (never run)     default ~/.config/hand-it-off/config
#   HAND_IT_OFF_<APP>_*    adapter settings, for example HAND_IT_OFF_DUET_CHANNEL
#
# Files in the work folder:
#   inbox/<id>.md        request
#   outbox/<id>.sending  send in progress (a directory, so only one sender wins)
#   outbox/<id>.sent     sent; records the app and the tag of this attempt
#   outbox/<id>.md       result
#   outbox/<id>.done     result complete (always written after the result)
#   outbox/<id>.failed   the app could not do it; one line with the reason
set -euo pipefail

NAME=hand-it-off
VAR=HAND_IT_OFF   # prefix of every setting name

hint=""
die() { echo "$NAME: $*" >&2; [ -z "$hint" ] || echo "$NAME: $hint" >&2; exit 2; }
note() { echo "$NAME: $*" >&2; }

# Export config file values that the environment does not set. The file is read, never executed.
cfg_env="${VAR}_CONFIG"
CONFIG=${!cfg_env:-$HOME/.config/$NAME/config}
if [ -f "$CONFIG" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    key=${line%%=*}; val=${line#*=}
    [[ $line == *=* && $key =~ ^${VAR}_[A-Z0-9_]+$ ]] || continue
    [ -z "${!key+x}" ] || continue
    val=${val%\"}; val=${val#\"}; val=${val%\'}; val=${val#\'}
    case $val in \~/*) val="$HOME/${val#\~/}" ;; esac
    export "$key=$val"
  done < "$CONFIG"
fi
setting() { local k="${VAR}_$1"; printf '%s' "${!k:-$2}"; }
WORKDIR=$(setting WORKDIR "$HOME/.local/share/$NAME")
BUSY_WAIT=$(setting BUSY_WAIT 300)
BUSY_POLL=$(setting BUSY_POLL 5)
APP=$(setting APP duet)
here=$(cd "$(dirname "$0")" && pwd -P)
ADAPTERS=$(setting ADAPTER_DIR "$here/../adapters")   # tests point this at fake adapters
IN="$WORKDIR/inbox"; OUT="$WORKDIR/outbox"
ADAPTER=""

valid_id() { [[ $1 =~ ^[A-Za-z0-9._-]+$ ]] || die "an id may contain only letters, digits, '.', '_' and '-': $1"; }

apps() { local d; for d in "$ADAPTERS"/*/adapter.sh; do [ -x "$d" ] && basename "$(dirname "$d")"; done; return 0; }
use_app() { # use_app <name>: select the adapter
  if ! [[ $1 =~ ^[a-z0-9-]+$ ]] || [ ! -x "$ADAPTERS/$1/adapter.sh" ]; then
    die "unknown app \"$1\". Available: $(apps | paste -sd, -)"
  fi
  APP=$1; ADAPTER="$ADAPTERS/$1/adapter.sh"
}
adapter() { "$ADAPTER" "$@" 2>&1 || true; }

explain() { # explain <result code>: print the adapter's next step and exit 2
  local m; m=$(adapter explain "$1" | head -n 1)
  die "${m:-the $APP adapter returned $1}"
}

until_free() { # until_free <adapter args...>: rerun while the app is busy, up to BUSY_WAIT seconds
  local r start waited=""; start=$(date +%s)
  while :; do
    r=$(adapter "$@")
    case $r in busy:*) ;; *) printf '%s' "$r"; return 0 ;; esac
    if [ $(( $(date +%s) - start )) -ge "$BUSY_WAIT" ]; then printf '%s' "$r"; return 0; fi
    [ -n "$waited" ] || { note "$APP is in use (${r#busy:}); waiting up to ${BUSY_WAIT}s"; waited=1; }
    sleep "$BUSY_POLL"
  done
}
busy_die() { die "$APP stayed in use for ${BUSY_WAIT}s, so nothing was sent. $(adapter explain "$1" | head -n 1)"; }

open_window() { # make the dedicated window ready; adapters never close it
  local r; r=$(until_free open)
  case $r in
    ready) ;;
    opened) note "opened the dedicated $APP window. It stays open; minimize it or move it aside." ;;
    busy:*) busy_die "$r" ;;
    *) explain "${r%%$'\n'*}" ;;
  esac
}

state() { # state <id> -> done | failed | sent | sending | new | none
  if [ -e "$OUT/$1.done" ]; then echo "done"
  elif [ -e "$OUT/$1.failed" ]; then echo failed
  elif [ -e "$OUT/$1.sent" ]; then echo sent
  elif [ -e "$OUT/$1.sending" ]; then echo sending
  elif [ -e "$IN/$1.md" ]; then echo new
  else echo none; fi
}

render() { # render <tag> <request file> <template file>
  local body; body=$(mktemp)
  awk 'NR==1 && $0=="---" {fm=1; next} fm && $0=="---" {fm=0; next} !fm' "$2" > "$body"
  awk -v tag="$1" -v bf="$body" '
    function rep(s, a, b,   i, o) { o = ""; while ((i = index(s, a)) > 0) { o = o substr(s, 1, i - 1) b; s = substr(s, i + length(a)) } return o s }
    $0 == "{{BODY}}" { while ((getline l < bf) > 0) print l; close(bf); next }
    { print rep($0, "{{TAG}}", tag) }' "$3"
  rm -f "$body"
}
template() { # template <file>: write the adapter's template to a file, or stop
  local c
  adapter template > "$1"
  c=$(head -n 1 "$1")
  case $c in error:*) explain "$c" ;; esac
}

next_attempt() { # 1 + number of earlier sends of this id (.sent and the .sent.old-* left by retry)
  local n=0 f
  for f in "$OUT/$1.sent" "$OUT/$1".sent.old-*; do [ -e "$f" ] && n=$((n + 1)); done
  echo $((n + 1))
}
sent_field() { [ -f "$OUT/$1.sent" ] || return 0; sed -n "s/^$2=//p" "$OUT/$1.sent" | tail -n 1; }

reserved=""
release() { [ -z "$reserved" ] || rmdir "$reserved" 2>/dev/null || true; reserved=""; }
scratch=$(mktemp -d)
trap 'release; rm -rf "$scratch"' EXIT

post() { # post <id>: send inbox/<id>.md through the selected app
  local id=$1 tag tpl msg r
  valid_id "$id"
  [ -f "$IN/$id.md" ] || die "inbox/$id.md does not exist. Create it with: $NAME.sh new"
  [ "$(state "$id")" = new ] || die "$id was already sent or finished (state $(state "$id")). Use wait or status."
  mkdir "$OUT/$id.sending" 2>/dev/null || die "another process is sending $id"
  reserved="$OUT/$id.sending"   # released on any exit unless the send is recorded below
  hint="inbox/$id.md is kept; after fixing this, run: $NAME.sh post $id --app $APP"
  tag="$id-$(next_attempt "$id")"   # a new tag per attempt, so an older attempt's reply is never read as this one
  tpl="$scratch/template"; msg="$scratch/message"
  template "$tpl"
  render "$tag" "$IN/$id.md" "$tpl" > "$msg"
  open_window
  r=$(until_free send "$msg")
  case $r in
    sent|uncertain)
      printf 'sent=%s\napp=%s\ntag=%s\n' "$(date +%Y-%m-%dT%H:%M:%S%z)" "$APP" "$tag" > "$OUT/$id.sent"
      release; hint=""
      if [ "$r" = sent ]; then note "sent $id to $APP (tag $tag)"; return 0; fi
      # It may have gone out, so it is recorded as sent and never resent here.
      echo "uncertain=1" >> "$OUT/$id.sent"
      die "send was pressed but $APP did not confirm it; the message may or may not have gone out, so it is not resent. wait $id reads the reply if one arrives. Otherwise look at the $APP window, clear its input, and run retry $id then post $id." ;;
    busy:*) busy_die "$r" ;;
    *) explain "${r%%$'\n'*}" ;;
  esac
}

last_read=""
read_reply() { # read the reply once; 0 when a result or failure was saved, 1 when still waiting
  local id=$1 tag r head body tmp
  tag=$(sent_field "$id" tag); [ -n "$tag" ] || tag=$id
  r=$(adapter read "$tag")
  head=${r%%$'\n'*}; last_read=$head
  case $head in
    done|failed) body=${r#"$head"}; body=${body#$'\n'} ;;
    waiting|waiting:*|partial) return 1 ;;
    *) hint="files are kept. To send again: $NAME.sh retry $id, then $NAME.sh post $id"; explain "$head" ;;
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
  local id=$1 limit=${2:-1800} every=${3:-15} start left app
  valid_id "$id"; start=$(date +%s)
  app=$(sent_field "$id" app); [ -z "$app" ] || use_app "$app"   # read from the app it was sent to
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
      echo "timeout after ${limit}s: state $(state "$id")${last_read:+, last read $last_read}. Files are kept; run wait $id again later. If it stays at waiting, look at the $APP window. On waiting:start-not-visible, scroll the dedicated window up to the start of the reply, then wait again."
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
$NAME: hand a task to an agent app on this Mac and save its reply. Unofficial; not affiliated with any app vendor.

  $NAME.sh check                          check the app, its dedicated window, and the settings
  $NAME.sh init                           create the work folder
  $NAME.sh open                           open the app's dedicated window if it is missing
  $NAME.sh ask [id|-] [limit] [interval]  new + post + wait; the request comes on standard input
  $NAME.sh new [id]                       save a request (standard input) and print its id
  $NAME.sh post <id>                      send a saved request
  $NAME.sh wait <id> [limit] [interval]   wait for the reply (defaults 1800s, every 15s)
  $NAME.sh status                         list requests and their state
  $NAME.sh retry <id>                     move the last attempt aside so the id can be posted again
  $NAME.sh prompt <id>                    print the message that post would type

Every command takes --app <app> (default: ${VAR}_APP, else duet). wait uses the app the id was sent to.
Exit codes: 0 done, 1 the app reported failure, 2 error (the message says what to do), 3 timeout, 4 done marker without result.
Work folder: $WORKDIR
Apps:
EOF
  local a; for a in $(apps); do echo "  $a: $("$ADAPTERS/$a/adapter.sh" about 2>/dev/null | head -n 1)"; done
}

# --app <app> or --app=<app> may appear anywhere
args=()
while [ $# -gt 0 ]; do
  case $1 in
    --app) [ $# -ge 2 ] || die "--app needs a value"; APP=$2; shift 2 ;;
    --app=*) APP=${1#--app=}; shift ;;
    *) args+=("$1"); shift ;;
  esac
done
set -- ${args[@]+"${args[@]}"}
cmd=${1:-help}; shift || true
case $cmd in help|-h|--help) ;; *) use_app "$APP" ;; esac

case $cmd in
  check)
    ok=0
    if [ -d "$WORKDIR" ]; then echo "work folder: $WORKDIR"; else echo "work folder: $WORKDIR (missing; run $NAME.sh init)"; ok=1; fi
    echo "app: $APP ($(adapter about | head -n 1))"
    "$ADAPTER" check || ok=1
    exit $ok ;;
  init) mkdir -p "$IN" "$OUT"; echo "created $IN and $OUT. Next: $NAME.sh open, then $NAME.sh check" ;;
  open) open_window; echo "$APP: dedicated window ready" ;;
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
    for f in "$IN"/*.md; do
      [ -e "$f" ] || continue; id=$(basename "$f" .md)
      a=$(sent_field "$id" app); echo "$id $(state "$id")${a:+ $a}"
    done ;;
  retry)
    id=${1:?usage: retry <id>}; valid_id "$id"; ts=$(date +%Y%m%d%H%M%S)
    [ -e "$OUT/$id.sending" ] && die "$id is being sent right now"
    [ -e "$OUT/$id.done" ] && [ -f "$OUT/$id.md" ] && die "$id already has a result: $OUT/$id.md"
    for s in failed sent "done"; do [ -e "$OUT/$id.$s" ] && mv "$OUT/$id.$s" "$OUT/$id.$s.old-$ts"; done
    echo "$id $(state "$id")" ;;
  prompt)
    id=${1:?usage: prompt <id>}; valid_id "$id"; [ -f "$IN/$id.md" ] || die "inbox/$id.md does not exist"
    template "$scratch/template"; render "$id-$(next_attempt "$id")" "$IN/$id.md" "$scratch/template" ;;
  help|-h|--help) usage ;;
  *) usage >&2; exit 2 ;;
esac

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
    # what runs as osascript, and test-only knobs, come from the environment only, never from a file
    case $key in "${VAR}_OSASCRIPT"|"${VAR}_BUSY_POLL") continue ;; esac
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
src=$0   # follow symlinks (for example ~/.local/bin/hand-it-off) to find the adapters next to the real script
while [ -L "$src" ]; do
  d=$(cd "$(dirname "$src")" && pwd -P); src=$(readlink "$src")
  case $src in /*) ;; *) src="$d/$src" ;; esac
done
here=$(cd "$(dirname "$src")" && pwd -P)
# Only adapters bundled in this checkout are loaded: never from PATH, a setting, or a user folder.
ADAPTERS=$(cd "$here/../adapters" 2>/dev/null && pwd -P || echo "$here/../adapters")   # missing: no app loads
IN="$WORKDIR/inbox"; OUT="$WORKDIR/outbox"
ADAPTER=""

valid_id() { [[ $1 =~ ^[A-Za-z0-9._-]+$ ]] || die "an id may contain only letters, digits, '.', '_' and '-': $1"; }

bundled() { # bundled <name>: a real adapters/<name>/adapter.sh inside this checkout (no symlinks out)
  local d="$ADAPTERS/$1"
  [[ $1 =~ ^[a-z0-9-]+$ ]] && [ -d "$d" ] && [ ! -L "$d" ] && [ -f "$d/adapter.sh" ] && [ ! -L "$d/adapter.sh" ] && [ -x "$d/adapter.sh" ] &&
    [ "$(cd "$d" && pwd -P)" = "$ADAPTERS/$1" ]
}
apps() { local d a; for d in "$ADAPTERS"/*/; do a=$(basename "$d"); bundled "$a" && echo "$a"; done; return 0; }
use_app() { # use_app <name>: select a bundled adapter
  bundled "$1" || die "unknown app \"$1\". Available: $(apps | paste -sd, -)"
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
# gate: the core's own check right before every send, from the adapter's status. The app must not be
# frontmost (busy, so wait) and the input box must be empty (otherwise stop: it may be someone's draft).
gate() {
  local r first fm inp
  r=$(adapter status); first=${r%%$'\n'*}
  case $first in
    ready) ;;
    not-open) echo "error:window-not-open"; return ;;
    error:*|busy:*) echo "$first"; return ;;
    *) echo "error:status-unexpected"; return ;;
  esac
  fm=$(printf '%s\n' "$r" | sed -n 's/^frontmost=//p' | head -n 1)
  inp=$(printf '%s\n' "$r" | sed -n 's/^input=//p' | head -n 1)
  case $fm in yes) echo "busy:frontmost"; return ;; no) ;; *) echo "error:status-incomplete"; return ;; esac
  case $inp in empty) echo ready ;; text) echo "error:input-not-empty" ;; *) echo "error:status-incomplete" ;; esac
}
send_checked() { # send_checked <message file>: gate then send, again while busy, up to BUSY_WAIT seconds
  local r start waited=""; start=$(date +%s)
  while :; do
    r=$(gate)
    [ "$r" != ready ] || r=$(adapter send "$1")
    case $r in busy:*) ;; *) printf '%s' "$r"; return 0 ;; esac
    if [ $(( $(date +%s) - start )) -ge "$BUSY_WAIT" ]; then printf '%s' "$r"; return 0; fi
    [ -n "$waited" ] || { note "$APP is in use (${r#busy:}); waiting up to ${BUSY_WAIT}s"; waited=1; }
    sleep "$BUSY_POLL"
  done
}
core_error() { # messages for codes the core itself makes
  case $1 in
    error:status-incomplete|error:status-unexpected) die "the $APP adapter did not report whether the app is in use and its input box is empty, so nothing was sent." ;;
    error:window-not-open) die "the dedicated $APP window is not open, so nothing was sent. Run: $NAME.sh open --app $APP" ;;
    *) explain "$1" ;;
  esac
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

attempts() { # number of sends of this id so far, from outbox/<id>.attempt
  local n; n=$(cat "$OUT/$1.attempt" 2>/dev/null || echo 0)
  [[ $n =~ ^[0-9]+$ ]] || die "outbox/$1.attempt is not a number; fix or remove it"
  echo "$n"
}
next_attempt() { local n; n=$(attempts "$1") || exit 2; echo $(( n + 1 )); }   # (command substitutions do not inherit set -e)
bump_attempt() { # bump_attempt <id>: count one more send; atomic (write then rename), and only the reservation holder calls it
  local n; n=$(next_attempt "$1") || exit 2
  printf '%s\n' "$n" > "$OUT/$1.attempt.tmp" && mv "$OUT/$1.attempt.tmp" "$OUT/$1.attempt"
  echo "$n"
}
sent_field() { [ -f "$OUT/$1.sent" ] || return 0; sed -n "s/^$2=//p" "$OUT/$1.sent" | tail -n 1; }

reserved=""
release() { [ -z "$reserved" ] || rmdir "$reserved" 2>/dev/null || true; reserved=""; }
scratch=$(mktemp -d)
trap 'release; rm -rf "$scratch"' EXIT

record_sent() { # record_sent <id> <tag> [uncertain]: the id now counts as sent; the reservation is no longer needed
  { printf 'sent=%s\napp=%s\ntag=%s\n' "$(date +%Y-%m-%dT%H:%M:%S%z)" "$APP" "$2"; [ -z "${3:-}" ] || echo "uncertain=1"; } > "$OUT/$1.sent"
  release; hint=""
}

post() { # post <id>: send inbox/<id>.md through the selected app
  local id=$1 tag tpl msg r
  valid_id "$id"
  [ -f "$IN/$id.md" ] || die "inbox/$id.md does not exist. Create it with: $NAME.sh new"
  [ "$(state "$id")" = new ] || die "$id was already sent or finished (state $(state "$id")). Use wait or status."
  mkdir "$OUT/$id.sending" 2>/dev/null || die "another process is sending $id"
  reserved="$OUT/$id.sending"   # released on any exit unless the send is recorded below
  # look again now that we hold the reservation: another post may have finished between the check and mkdir
  if [ -e "$OUT/$id.sent" ] || [ -e "$OUT/$id.done" ] || [ -e "$OUT/$id.failed" ]; then
    die "$id was sent by another process just now. Use wait or status."
  fi
  hint="inbox/$id.md is kept; after fixing this, run: $NAME.sh post $id --app $APP"
  tpl="$scratch/template"; msg="$scratch/message"
  template "$tpl"
  open_window
  # a new tag per attempt from a counter that only grows, so an older attempt's reply is never read as this one
  tag="$id-$(bump_attempt "$id")"
  render "$tag" "$IN/$id.md" "$tpl" > "$msg"
  r=$(send_checked "$msg"); r=${r%%$'\n'*}
  case $r in
    sent) record_sent "$id" "$tag"; note "sent $id to $APP (tag $tag)"; return 0 ;;
    busy:*) busy_die "$r" ;;
    error:*) core_error "$r" ;;   # the adapter reports error only when nothing was pressed
    *)
      # uncertain, or anything the core does not recognize: the message may have gone out.
      # Record it as sent so it is never sent again by accident; keep the id reserved.
      record_sent "$id" "$tag" uncertain
      echo "$NAME: the send for $id may or may not have gone out ($APP answered ${r:-nothing})." >&2
      echo "$NAME: Do not send it again until the user has checked the dedicated $APP window. If a reply comes, wait $id saves it. Only if the user confirms it was not sent: clear the input, then retry $id --force and post $id." >&2
      exit 5 ;;
  esac
}

last_read=""
read_reply() { # read the reply once; 0 when a result or failure was saved, 1 when still waiting
  local id=$1 tag r head body tmp
  tag=$(sent_field "$id" tag); [ -n "$tag" ] || tag=$id
  r=$(adapter read "$tag")
  head=${r%%$'\n'*}; last_read=$head
  hint="files are kept. To send again: $NAME.sh retry $id, then $NAME.sh post $id"
  case $head in
    reply) ;;
    waiting|waiting:*|partial) return 1 ;;
    *) explain "$head" ;;
  esac
  # The core checks the markers again instead of trusting the adapter: the first non-blank line is exactly
  # this attempt's start marker, the last non-blank line is exactly its end marker, and no marker of this tag
  # stands on any other line. Bullets ("<tab>•<tab>") become Markdown list items; trailing spaces go.
  tmp="$scratch/reply"
  printf '%s\n' "${r#reply}" | sed -E $'s/^\t•\t/- /; s/^\t([0-9]+\\.)\t/\\1 /; s/[[:space:]]+$//' > "$tmp"
  local verdict
  verdict=$(awk -v ok="[result:$tag]" -v bad="[failed:$tag]" -v end="[end:$tag]" '
    { t = $0; sub(/^[ \t]+/, "", t); line[NR] = t }
    END {
      first = 0; last = 0
      for (i = 1; i <= NR; i++) if (line[i] != "") { if (!first) first = i; last = i }
      if (!first || (line[first] != ok && line[first] != bad)) { print "bad-start"; exit }
      if (last == first || line[last] != end) { print "bad-end"; exit }
      for (i = first + 1; i < last; i++) if (line[i] == ok || line[i] == bad || line[i] == end) { print "extra-marker"; exit }
      print (line[first] == ok ? "done" : "failed"), first, last
    }' "$tmp")
  case $verdict in
    done*|failed*) ;;
    *) die "the reply for $tag failed the core's marker check ($verdict), so nothing was saved. The adapter returned text that does not start with the start marker and end with the end marker line." ;;
  esac
  local kind from to
  read -r kind from to <<<"$verdict"
  : > "$tmp.body"   # (sed prints the first line of a backwards range, so an empty range is handled here)
  [ $(( to - from )) -lt 2 ] || sed -n "$(( from + 1 )),$(( to - 1 ))p" "$tmp" | sed '/./,$!d' > "$tmp.body"
  if [ -z "$(tr -d '[:space:]' < "$tmp.body")" ]; then
    # an empty reply is never a result
    if [ "$kind" = "done" ]; then echo "the reply was empty" > "$OUT/$id.failed"; else echo "no reason given" > "$OUT/$id.failed"; fi
  elif [ "$kind" = failed ]; then
    head -n 1 "$tmp.body" > "$OUT/$id.failed"
  else
    mv "$tmp.body" "$OUT/$id.md"; : > "$OUT/$id.done"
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

  $NAME check                          check the app, its dedicated window, and the settings
  $NAME.sh init                           create the work folder
  $NAME.sh open                           open the app's dedicated window if it is missing
  $NAME.sh ask [id|-] [limit] [interval]  new + post + wait; the request comes on standard input
  $NAME.sh new [id]                       save a request (standard input) and print its id
  $NAME.sh post <id>                      send a saved request
  $NAME.sh wait <id> [limit] [interval]   wait for the reply (defaults 1800s, every 15s)
  $NAME.sh status                         list requests and their state
  $NAME.sh retry <id> [--force]           move the last attempt aside so the id can be posted again
                                          (--force only after the user confirmed an uncertain send did not go out)
  $NAME.sh prompt <id>                    print the message that post would type

Every command takes --app <app> (default: ${VAR}_APP, else duet). wait uses the app the id was sent to.
Exit codes: 0 done, 1 the app reported failure, 2 error (the message says what to do), 3 timeout, 4 done marker without result,
5 the send may have gone out (uncertain): never send again without the user checking the app first.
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
      a=$(sent_field "$id" app); u=""
      [ "$(state "$id")" != sent ] || [ "$(sent_field "$id" uncertain)" != 1 ] || u=" (uncertain: check the app before resending)"
      echo "$id $(state "$id")${a:+ $a}$u"
    done ;;
  retry)
    id=${1:?usage: retry <id> [--force]}; valid_id "$id"; n=$(attempts "$id")
    if [ "$(sent_field "$id" uncertain)" = 1 ] && [ "${2:-}" != --force ]; then
      echo "$NAME: $id was recorded as uncertain: the last send may have gone out. Ask the user to check the dedicated $APP window first." >&2
      echo "$NAME: Only if the user confirms it was not sent, run: $NAME.sh retry $id --force" >&2
      exit 5
    fi
    [ -e "$OUT/$id.sending" ] && die "$id is being sent right now"
    [ -e "$OUT/$id.done" ] && [ -f "$OUT/$id.md" ] && die "$id already has a result: $OUT/$id.md"
    # archive names carry the attempt number, which only grows, so two quick retries never collide
    for s in failed sent "done"; do
      [ -e "$OUT/$id.$s" ] || continue
      [ ! -e "$OUT/$id.$s.attempt-$n" ] || die "$OUT/$id.$s.attempt-$n already exists; move it away first"
      mv "$OUT/$id.$s" "$OUT/$id.$s.attempt-$n"
    done
    echo "$id $(state "$id")" ;;
  prompt)
    id=${1:?usage: prompt <id>}; valid_id "$id"; [ -f "$IN/$id.md" ] || die "inbox/$id.md does not exist"
    n=$(next_attempt "$id"); template "$scratch/template"; render "$id-$n" "$IN/$id.md" "$scratch/template" ;;
  help|-h|--help) usage ;;
  *) usage >&2; exit 2 ;;
esac

#!/usr/bin/env bash
# hand-it-off adapter for the Claude Duet Mac app (unofficial; not affiliated with Anthropic).
# Interface: docs/adapters.md. Settings (environment only; the core exports config file values):
#   HAND_IT_OFF_DUET_CHANNEL  dedicated Duet channel, used as its window title   default hand-it-off
#   HAND_IT_OFF_DUET_APP_ID   Duet bundle id                                    default com.anthropic.aibo.macOS
#   HAND_IT_OFF_OSA_TIMEOUT   seconds one AppleScript may run before it is killed  default 30
#   HAND_IT_OFF_OSASCRIPT     replaces osascript in tests
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
CHANNEL=${HAND_IT_OFF_DUET_CHANNEL:-hand-it-off}
APP_ID=${HAND_IT_OFF_DUET_APP_ID:-com.anthropic.aibo.macOS}
OSA=${HAND_IT_OFF_OSASCRIPT:-osascript}

TIMEOUT=${HAND_IT_OFF_OSA_TIMEOUT:-30}
[[ $TIMEOUT =~ ^[1-9][0-9]*$ ]] || TIMEOUT=30   # 0 or anything but a positive whole number would turn the limit off

# osa <script> <args...>: run one AppleScript with a time limit. Prints its output; on the limit prints
# error:timeout. The script runs in its own process group, and the whole group is killed when time is up.
osa() {
  local out rc
  set +e
  # shellcheck disable=SC2016  # perl code, not shell
  out=$(perl -e '
    my $t = shift; my $p = fork; defined $p or exit 127;
    if (!$p) { setpgrp(0, 0); exec @ARGV or exit 127 }
    $SIG{ALRM} = sub { kill "KILL", -$p; kill "KILL", $p; exit 142 };
    alarm $t; waitpid($p, 0); alarm 0;
    exit($? & 127 ? 128 + ($? & 127) : $? >> 8);' "$TIMEOUT" "$OSA" "$here/$1" "${@:2}" 2>&1)
  rc=$?
  set -e
  if [ "$rc" = 142 ]; then echo "error:timeout"; else printf '%s\n' "$out"; fi
}

code() { # map the AppleScript output (first line) to an interface result code
  case $1 in
    *"-1743"*) echo error:automation ;;
    *"-1719"*|*"-25211"*|*assistive*|*"보조 접근"*|*"손쉬운 사용"*) echo error:accessibility ;;
    error:duet-in-use|busy:duet-in-use) echo busy:frontmost ;;
    busy:slow) echo busy:slow ;;
    busy:input-not-empty) echo error:input-not-empty ;;
    already-open|standalone) echo ready ;;
    tabbed) echo error:channel-tabbed ;;
    ambiguous) echo error:ambiguous-window ;;
    unknown) echo error:window-state-unknown ;;
    error:start-not-visible) echo waiting:start-not-visible ;;
    opened|not-open|sent|uncertain|waiting|partial|error:*) echo "$1" ;;
    *) echo "error:unexpected" ;;
  esac
}

tab_fix="turn off window tabbing for Duet and restart it (defaults write $APP_ID AppleWindowTabbingMode manual), or choose Window > Move Tab to New Window once in that tab"

cmd=${1:-}; shift || true
case $cmd in
  about) echo "Claude Duet (unofficial): supported; channel \"$CHANNEL\"; AppleScript time limit ${TIMEOUT}s" ;;
  template) cat "$here/reply.md" ;;
  status)
    r=$(osa open.applescript "$APP_ID" "$CHANNEL" status)
    c=$(code "${r%%$'\n'*}")
    echo "$c"
    # for a usable window, pass on the frontmost and input lines the core checks before every send
    [ "$c" != ready ] || printf '%s\n' "$r" | grep -E '^(frontmost|input)=' || true ;;
  open) r=$(osa open.applescript "$APP_ID" "$CHANNEL"); code "${r%%$'\n'*}" ;;
  send)
    # send.applescript writes "pressing" to the marker right before it presses Send. After that point any
    # failure, including a timeout or a crash, is uncertain: the message may have gone out. It gets the time
    # limit too, and presses only with time to spare, so the limit never stops it right after the press.
    mark=$(mktemp); trap 'rm -f "$mark"' EXIT
    r=$(osa send.applescript "${1:?send <file>}" "$APP_ID" "$CHANNEL" "$mark" "$TIMEOUT")
    c=$(code "${r%%$'\n'*}")
    if [ -s "$mark" ] && [ "$c" != sent ]; then c=uncertain; fi
    echo "$c" ;;
  read)
    r=$(osa read.applescript "${1:?read <tag>}" "$APP_ID" "$CHANNEL")
    head=${r%%$'\n'*}
    case $head in
      reply) printf '%s\n' "$r" ;;   # the raw reply follows on the next lines
      *) code "$head" ;;
    esac ;;
  preflight)
    # Everything Duet needs before anything is typed, in order. One line per check: "ok <check>" or
    # "fail <check> <what the person does next>". Looks only; the core caches a full pass for a short time.
    if [ "$OSA" = osascript ] && { [ "$(uname -s)" != Darwin ] || ! command -v osascript >/dev/null; }; then
      echo "fail macos hand-it-off drives Mac apps; run it on macOS."; exit 0
    fi
    echo "ok macos"
    r=$(osa preflight.applescript "$APP_ID" "$CHANNEL")
    case ${r%%$'\n'*} in
      ok\ *|fail\ *) ;;
      *) echo "fail check could not run the Duet check ($(code "${r%%$'\n'*}")): $("$0" explain "$(code "${r%%$'\n'*}")")"; exit 0 ;;
    esac
    printf '%s\n' "$r" | while read -r st name detail; do
      if [ "$st" = ok ]; then echo "ok $name${detail:+ ($detail)}"; continue; fi
      case $name in
        installed) echo "fail installed Install the Claude Duet Mac app and sign in (bundle id $APP_ID; another id: set HAND_IT_OFF_DUET_APP_ID)." ;;
        running) echo "fail running Open Claude Duet and sign in. hand-it-off never starts it for you." ;;
        automation) echo "fail automation Allow this app to control System Events: System Settings > Privacy & Security > Automation, turn on System Events under the app that runs hand-it-off (Terminal, iTerm, or your agent app). ($detail)" ;;
        accessibility) echo "fail accessibility Turn on Accessibility for the app that runs hand-it-off (Terminal, iTerm, or your agent app): System Settings > Privacy & Security > Accessibility. Restart that app afterwards." ;;
        main-window) echo "fail main-window Duet has no main window. Click Duet in the Dock to open it, and sign in if it asks." ;;
        tabbing) echo "fail tabbing Keep Duet from opening windows as tabs: run  defaults write $APP_ID AppleWindowTabbingMode manual  then quit and reopen Duet." ;;
        channel) echo "fail channel Create a channel named \"$CHANNEL\" in the Duet sidebar (or set HAND_IT_OFF_DUET_CHANNEL to a channel you use only for this).${detail:+ ($detail)}" ;;
        window)
          case $detail in
            tabbed) echo "fail window The \"$CHANNEL\" window is attached as a tab. In that tab choose Window > Move Tab to New Window, or close the tab." ;;
            ambiguous) echo "fail window More than one Duet window is titled \"$CHANNEL\". Close the extra one." ;;
            *) echo "fail window Could not tell the state of the \"$CHANNEL\" window. Look at Duet, then run hand-it-off check again." ;;
          esac ;;
        *) echo "fail $name $detail" ;;
      esac
    done ;;
  explain)
    case ${1:-} in
      busy:slow|slow) echo "Duet answered too slowly to press Send with time to spare, so nothing was pressed and the typed text was cleared. Wait until Duet responds (it may be busy with another reply), then run again." ;;
      busy:*|frontmost) echo "Duet stayed the frontmost app, so nothing was typed. Switch to another app and run again." ;;
      error:*) "$0" explain "${1#error:}" ;;
      automation) echo "this app may not control System Events. Allow it in System Settings > Privacy & Security > Automation, then run again." ;;
      accessibility) echo "Accessibility permission is missing. Enable the app that runs this command (Terminal, iTerm, your agent app) in System Settings > Privacy & Security > Accessibility, then run again." ;;
      app-not-running) echo "Duet is not running. Open Duet and sign in, then run again (bundle id $APP_ID; change it with HAND_IT_OFF_DUET_APP_ID)." ;;
      no-window) echo "Duet has no window. Click Duet in the Dock to open one, then run again." ;;
      channel-not-found) echo "no channel named \"$CHANNEL\" in the Duet sidebar. Create it once in Duet, or set HAND_IT_OFF_DUET_CHANNEL to an existing channel used only for this skill. Nothing was sent to the main conversation." ;;
      channel-window-not-found) echo "the window \"$CHANNEL\" is not open, so nothing was sent or read (the main conversation is never used). Run: hand-it-off open --app duet" ;;
      ambiguous-window) echo "more than one Duet window (other than the main window) is titled \"$CHANNEL\", so nothing was sent or read. Close the extra one and run again." ;;
      channel-tabbed) echo "the window \"$CHANNEL\" is attached as a tab of another Duet window, so nothing was sent or read. To fix it, $tab_fix." ;;
      open-action-not-found|window-not-opened) echo "could not open \"$CHANNEL\" in its own window. In the Duet sidebar, right-click the channel and choose Open in New Window, then run again." ;;
      input-not-found) echo "the input box (identifier chat-input) was not found in \"$CHANNEL\". Make sure the window shows the conversation. If it keeps failing, a Duet update may have changed the identifiers." ;;
      input-not-empty) echo "the input box in \"$CHANNEL\" already has text, which may be someone's draft, so nothing was typed. Ask the user to send or clear it, then run again." ;;
      set-value-failed) echo "could not type into the Duet input box. Check that Duet responds, then run again." ;;
      send-button-not-found|send-not-button) echo "the Send button (identifier Send) was not found; the typed text was cleared and nothing was sent. A Duet update may have changed the identifiers." ;;
      mail-button-refused) echo "the button found carries an email recipient or draft marker, so it was not pressed and the typed text was cleared. Look at the Duet window." ;;
      messages-not-found) echo "the message list (identifier chat-collection-view) was not found in \"$CHANNEL\"." ;;
      window-state-unknown) echo "could not tell whether the window \"$CHANNEL\" is a window of its own or a tab, so nothing was sent or read. Look at the Duet window and run again." ;;
      timeout) echo "a Duet script did not finish within ${TIMEOUT}s and was stopped; nothing was pressed. Check that Duet responds (HAND_IT_OFF_OSA_TIMEOUT sets the limit), then run again." ;;
      input-unreadable) echo "could not read the input box in \"$CHANNEL\", so nothing was typed (an unreadable box is never taken as empty). Check that Duet responds, then run again." ;;
      send-button-not-unique) echo "the \"$CHANNEL\" window's composer has more than one Send button, so none was pressed and the typed text was cleared. A Duet update may have changed the window; look at it before running again." ;;
      input-changed) echo "the text in the input box changed between typing and sending, so Send was not pressed. Someone may be typing in the \"$CHANNEL\" window. Look at it, then run again." ;;
      end-not-last) echo "Duet wrote more after the end marker line, so the reply was not saved. Duet did answer: the reply is in the \"$CHANNEL\" window." ;;
      reply-split) echo "Duet's reply runs over more than one message (Duet splits replies with code blocks), so it was not saved. Duet did answer: the reply is in the \"$CHANNEL\" window." ;;
      reply-boundary) echo "a message from someone else, another request's marker, or an element that cannot be read came between the reply's start and end markers, so the reply was not saved. Duet did answer: the reply is in the \"$CHANNEL\" window." ;;
      duplicate-tag) echo "two replies in the \"$CHANNEL\" window start with the same marker, so neither was saved. Duet did answer: look at the replies in that window." ;;
      unexpected) echo "the Duet scripts returned something unexpected. Look at the Duet window and run again." ;;
      *) echo "" ;;
    esac ;;
  *) echo "error:unknown-command" ;;
esac

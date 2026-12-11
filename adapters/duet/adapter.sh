#!/usr/bin/env bash
# hand-it-off adapter for the Claude Duet Mac app (unofficial; not affiliated with Anthropic).
# Interface: docs/adapters.md. Settings (environment only; the core exports config file values):
#   HAND_IT_OFF_DUET_CHANNEL  dedicated Duet channel, used as its window title   default hand-it-off
#   HAND_IT_OFF_DUET_APP_ID   Duet bundle id                                    default com.anthropic.aibo.macOS
#   HAND_IT_OFF_OSA_TIMEOUT   seconds one AppleScript may run before it is killed  default 30, at least 20
#   HAND_IT_OFF_OSASCRIPT     replaces osascript in tests
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
CHANNEL=${HAND_IT_OFF_DUET_CHANNEL:-hand-it-off}
APP_ID=${HAND_IT_OFF_DUET_APP_ID:-com.anthropic.aibo.macOS}
OSA=${HAND_IT_OFF_OSASCRIPT:-osascript}

TIMEOUT=${HAND_IT_OFF_OSA_TIMEOUT:-30}
[[ $TIMEOUT =~ ^[1-9][0-9]*$ ]] || TIMEOUT=30   # 0 or anything but a positive whole number would turn the limit off
# At least 20 s with the real osascript: send.applescript presses only with 10 s to spare, and a shorter limit
# would leave it no time to type and check first. (A fake osascript in tests keeps short limits.)
MIN_TIMEOUT=20; raised=""
if [ "$OSA" = osascript ] && [ "$TIMEOUT" -lt "$MIN_TIMEOUT" ]; then raised=$TIMEOUT; TIMEOUT=$MIN_TIMEOUT; fi
raised_note() { [ -z "$raised" ] || printf 'HAND_IT_OFF_OSA_TIMEOUT=%s is below the minimum of %ss; using %ss' "$raised" "$MIN_TIMEOUT" "$TIMEOUT"; }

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
    opened|not-open|sent|uncertain|uncertain:*|waiting|waiting:*|partial|error:*) echo "$1" ;;
    *) echo "error:unexpected" ;;
  esac
}

tab_fix="turn off window tabbing for Duet and restart it (defaults write $APP_ID AppleWindowTabbingMode manual), or choose Window > Move Tab to New Window once in that tab"

cmd=${1:-}; shift || true
case $cmd in
  about) echo "Claude Duet (unofficial): supported; channel \"$CHANNEL\"; AppleScript time limit ${TIMEOUT}s${raised:+ ($(raised_note))}" ;;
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
    # (keep the reason for the log: uncertain:<what went wrong after the press>)
    if [ -s "$mark" ] && [ "$c" != sent ]; then case $c in uncertain*) ;; *) c="uncertain:${c#error:}" ;; esac; fi
    echo "$c"
    # for sent, pass on what showed that it went out (by=input-cleared or by=new-message), for the record
    [ "$c" != sent ] || printf '%s\n' "$r" | grep -E '^by=[a-z-]+$' | head -n 1 || true ;;
  read)
    tag=${1:?read <tag>}
    r=$(osa read.applescript "$tag" "$APP_ID" "$CHANNEL")
    head=${r%%$'\n'*}
    if [ "$head" = error:start-not-visible ] || [ "$head" = error:off-screen ]; then
      # The reply does not fit on screen. collect.js scrolls the dedicated window's list (never the main window)
      # from its start to its end, collects what it saw, and scrolls back to the bottom; the reader then reads the
      # saved records. Scrolling through a long reply takes a while, so it gets twice the time limit, and it stops
      # scrolling through early enough to leave time for scrolling back. Its first line carries tab-separated fields
      # (scroll-steps=, scroll-restore=), which go on with whatever the answer is, so the core can record them.
      recs=$(mktemp); trap 'rm -f "$recs"' EXIT
      c=$(TIMEOUT=$((TIMEOUT * 2)) osa collect.js "$tag" "$APP_ID" "$CHANNEL" "$((TIMEOUT * 2))")
      chead=${c%%$'\n'*}; ccode=${chead%%$'\t'*}; fields=${chead#"$ccode"}
      if [ "$ccode" = records ]; then
        printf '%s\n' "$c" | sed 1d > "$recs"
        r=$(osa read.applescript "$tag" "$APP_ID" "$CHANNEL" "$recs")
        head=${r%%$'\n'*}
        case $head in
          reply|reply$'\t'*) printf '%s\n' "$head$fields" "${r#*$'\n'}"; exit 0 ;;
          *) echo "$(code "$head")$fields"; exit 0 ;;
        esac
      fi
      echo "$(code "$ccode")$fields"; exit 0
    fi
    case $head in
      reply|reply$'\t'*) printf '%s\n' "$r" ;;   # the raw reply follows on the next lines
      *)
        c=$(code "$head")
        # -1719 also comes when an element vanishes while Duet is still writing. Only if Accessibility is really
        # missing is it a permission problem; otherwise the next poll reads again.
        if [ "$c" = error:accessibility ] && [ "$(osa collect.js --trusted | head -n 1)" = trusted ]; then c=waiting:read-interrupted; fi
        echo "$c" ;;
    esac ;;
  preflight)
    # Everything Duet needs before anything is typed, in order. One line per check: "ok <check>" or
    # "fail <check> <what the person does next>". Looks only; the core caches a full pass for a short time.
    if [ "$OSA" = osascript ] && { [ "$(uname -s)" != Darwin ] || ! command -v osascript >/dev/null; }; then
      echo "fail macos hand-it-off drives Mac apps; run it on macOS."; exit 0
    fi
    echo "ok macos"
    [ -z "$raised" ] || echo "ok time-limit ($(raised_note))"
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
    # explain <code> read: the error came while reading a request that was already sent. Never say that nothing was
    # sent, and never ask to send again; after the fix the core's wait picks up the reply.
    if [ "${2:-}" = read ]; then
      sent="The request was already sent; do not send it again."
      case ${1#error:} in
        automation) echo "this app may not control System Events, so the reply could not be read. $sent Allow it in System Settings > Privacy & Security > Automation, then wait for the reply." ;;
        accessibility) echo "Accessibility permission is missing, so the reply could not be read. $sent Enable the app that runs this command in System Settings > Privacy & Security > Accessibility, then wait for the reply." ;;
        app-not-running) echo "Duet is not running, so the reply could not be read. $sent Open Duet, then wait for the reply; it may be lost if Duet quit while answering." ;;
        no-window) echo "Duet has no window, so the reply could not be read. $sent Click Duet in the Dock, open the \"$CHANNEL\" window (hand-it-off open --app duet), then wait for the reply." ;;
        channel-not-found) echo "no channel named \"$CHANNEL\" in the Duet sidebar, so the reply could not be read. $sent Check HAND_IT_OFF_DUET_CHANNEL; it must be the channel the request went to." ;;
        channel-window-not-found) echo "the window \"$CHANNEL\" is not open, so the reply could not be read. $sent Open it with: hand-it-off open --app duet, then wait for the reply." ;;
        ambiguous-window) echo "more than one Duet window is titled \"$CHANNEL\", so the reply could not be read. $sent Close the extra one, then wait for the reply." ;;
        channel-tabbed) echo "the window \"$CHANNEL\" is attached as a tab, so the reply could not be read. $sent To fix it, $tab_fix; then wait for the reply." ;;
        window-state-unknown) echo "could not tell whether the window \"$CHANNEL\" is a window of its own, so the reply could not be read. $sent Look at the Duet window, then wait for the reply." ;;
        messages-not-found) echo "the message list was not found in \"$CHANNEL\", so the reply could not be read. $sent Make sure the window shows the conversation, then wait for the reply." ;;
        timeout) echo "reading the \"$CHANNEL\" window did not finish within ${TIMEOUT}s. $sent Check that Duet responds, then wait for the reply." ;;
        unexpected) echo "the Duet reader returned something unexpected. $sent Look at the \"$CHANNEL\" window; the reply is there." ;;
        *) "$0" explain "$1" ;;   # reply-split, reply-boundary, duplicate-tag, end-not-last, reply-gap-up, ...: written for reading already
      esac
      exit 0
    fi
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
      reply-gap-up) echo "while scrolling up the \"$CHANNEL\" window to the start of the reply, it could not tell how far the list moved, so the reply was not saved. Duet did answer: the reply is in that window." ;;
      reply-gap-down) echo "the start of the reply was found, but going down the \"$CHANNEL\" window to its end, some part in between could not be seen, so the reply was not saved. Duet did answer: the reply is in that window." ;;
      start-too-far) echo "scrolling up the \"$CHANNEL\" window to the start of the reply did not reach it in time, so the reply was not saved. Duet did answer: the reply is in that window. A higher HAND_IT_OFF_OSA_TIMEOUT gives the reader more time (it scrolls for twice that, less the time kept for scrolling back); then wait for the reply again." ;;
      end-too-far) echo "the start of the reply was found, but scrolling down the \"$CHANNEL\" window to its end did not finish in time, so the reply was not saved. Duet did answer: the reply is in that window. A higher HAND_IT_OFF_OSA_TIMEOUT gives the reader more time; then wait for the reply again." ;;
      scroll-up-failed) echo "the message list in the \"$CHANNEL\" window could not be scrolled up while looking for the start of the reply, so the reply was not saved. Duet did answer: the reply is in that window." ;;
      scroll-down-failed) echo "the start of the reply was found, but the message list in the \"$CHANNEL\" window could not be scrolled down to its end, so the reply was not saved. Duet did answer: the reply is in that window." ;;
      duplicate-tag) echo "two replies in the \"$CHANNEL\" window start with the same marker, so neither was saved. Duet did answer: look at the replies in that window." ;;
      unexpected) echo "the Duet scripts returned something unexpected. Look at the Duet window and run again." ;;
      *) echo "" ;;
    esac ;;
  *) echo "error:unknown-command" ;;
esac

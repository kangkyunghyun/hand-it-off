#!/usr/bin/env bash
# hand-it-off adapter for the Claude Duet Mac app (unofficial; not affiliated with Anthropic).
# Interface: docs/adapters.md. Settings (environment only; the core exports config file values):
#   HAND_IT_OFF_DUET_CHANNEL  dedicated Duet channel, used as its window title   default hand-it-off
#   HAND_IT_OFF_DUET_APP_ID   Duet bundle id                                    default com.anthropic.aibo.macOS
#   HAND_IT_OFF_OSASCRIPT     replaces osascript in tests
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
CHANNEL=${HAND_IT_OFF_DUET_CHANNEL:-hand-it-off}
APP_ID=${HAND_IT_OFF_DUET_APP_ID:-com.anthropic.aibo.macOS}
OSA=${HAND_IT_OFF_OSASCRIPT:-osascript}

osa() { "$OSA" "$here/$1" "${@:2}" 2>&1 || true; }

code() { # map the AppleScript output (first line) to an interface result code
  case $1 in
    *"-1743"*) echo error:automation ;;
    *"-1719"*|*"-25211"*|*assistive*|*"보조 접근"*|*"손쉬운 사용"*) echo error:accessibility ;;
    error:duet-in-use|busy:duet-in-use) echo busy:frontmost ;;
    busy:input-not-empty) echo error:input-not-empty ;;
    error:still-in-input) echo uncertain ;;
    already-open|standalone) echo ready ;;
    tabbed) echo error:channel-tabbed ;;
    ambiguous) echo error:ambiguous-window ;;
    error:start-not-visible) echo waiting:start-not-visible ;;
    opened|not-open|sent|waiting|partial|error:*) echo "$1" ;;
    *) echo "error:unexpected" ;;
  esac
}

tab_fix="turn off window tabbing for Duet and restart it (defaults write $APP_ID AppleWindowTabbingMode manual), or choose Window > Move Tab to New Window once in that tab"

cmd=${1:-}; shift || true
case $cmd in
  about) echo "Claude Duet (unofficial): supported; channel \"$CHANNEL\"" ;;
  template) cat "$here/reply.md" ;;
  status) r=$(osa open.applescript "$APP_ID" "$CHANNEL" status); code "${r%%$'\n'*}" ;;
  open) r=$(osa open.applescript "$APP_ID" "$CHANNEL"); code "${r%%$'\n'*}" ;;
  send) r=$(osa send.applescript "${1:?send <file>}" "$APP_ID" "$CHANNEL"); code "${r%%$'\n'*}" ;;
  read)
    r=$(osa read.applescript "${1:?read <tag>}" "$APP_ID" "$CHANNEL")
    head=${r%%$'\n'*}
    case $head in
      done|failed) printf '%s\n' "$r" ;;   # body follows on the next lines
      *) code "$head" ;;
    esac ;;
  check)
    ok=0
    if command -v defaults >/dev/null; then
      tm=$(defaults read "$APP_ID" AppleWindowTabbingMode 2>/dev/null || echo "not set")
      if [ "$tm" = manual ]; then echo "duet: window tabbing manual"
      else echo "duet: window tabbing $tm (recommended: defaults write $APP_ID AppleWindowTabbingMode manual, then restart Duet)"; fi
    fi
    r=$(osa open.applescript "$APP_ID" "$CHANNEL" status); c=$(code "${r%%$'\n'*}")
    case $c in
      ready) echo "duet: running; channel window \"$CHANNEL\" is open as its own window" ;;
      not-open) echo "duet: running; channel window \"$CHANNEL\" is not open (run: hand-it-off.sh open --app duet)"; ok=1 ;;
      *) echo "duet: $("$0" explain "${c#error:}")"; ok=1 ;;
    esac
    exit $ok ;;
  explain)
    case ${1:-} in
      busy:*|frontmost) echo "Duet stayed the frontmost app, so nothing was typed. Switch to another app and run again." ;;
      error:*) "$0" explain "${1#error:}" ;;
      automation) echo "this app may not control System Events. Allow it in System Settings > Privacy & Security > Automation, then run again." ;;
      accessibility) echo "Accessibility permission is missing. Enable the app that runs this command (Terminal, iTerm, your agent app) in System Settings > Privacy & Security > Accessibility, then run again." ;;
      app-not-running) echo "Duet is not running. Open Duet and sign in, then run again (bundle id $APP_ID; change it with HAND_IT_OFF_DUET_APP_ID)." ;;
      no-window) echo "Duet has no window. Click Duet in the Dock to open one, then run again." ;;
      channel-not-found) echo "no channel named \"$CHANNEL\" in the Duet sidebar. Create it once in Duet, or set HAND_IT_OFF_DUET_CHANNEL to an existing channel used only for this skill. Nothing was sent to the main conversation." ;;
      channel-window-not-found) echo "the window \"$CHANNEL\" is not open, so nothing was sent or read (the main conversation is never used). Run: hand-it-off.sh open --app duet" ;;
      ambiguous-window) echo "more than one Duet window is titled \"$CHANNEL\", so nothing was sent or read. Close the extra one (for example, the main window showing that channel) and run again." ;;
      channel-tabbed) echo "the window \"$CHANNEL\" is attached as a tab of another Duet window, so nothing was sent or read. To fix it, $tab_fix." ;;
      open-action-not-found|window-not-opened) echo "could not open \"$CHANNEL\" in its own window. In the Duet sidebar, right-click the channel and choose Open in New Window, then run again." ;;
      input-not-found) echo "the input box (identifier chat-input) was not found in \"$CHANNEL\". Make sure the window shows the conversation. If it keeps failing, a Duet update may have changed the identifiers." ;;
      input-not-empty) echo "the input box in \"$CHANNEL\" already has text, which may be someone's draft, so nothing was typed. Ask the user to send or clear it, then run again." ;;
      set-value-failed) echo "could not type into the Duet input box. Check that Duet responds, then run again." ;;
      send-button-not-found|send-not-button) echo "the Send button (identifier Send) was not found; the typed text was cleared and nothing was sent. A Duet update may have changed the identifiers." ;;
      mail-button-refused) echo "the button found carries an email recipient or draft marker, so it was not pressed and the typed text was cleared. Look at the Duet window." ;;
      messages-not-found) echo "the message list (identifier chat-collection-view) was not found in \"$CHANNEL\"." ;;
      reply-split|reply-boundary|duplicate-tag) echo "the reply did not end inside one Duet message, so nothing was saved. Duet splits replies with code blocks, or another message got in between. Ask for a reply without code blocks, then run retry and post again." ;;
      unexpected) echo "the Duet scripts returned something unexpected. Look at the Duet window and run again." ;;
      *) echo "" ;;
    esac ;;
  *) echo "error:unknown-command" ;;
esac

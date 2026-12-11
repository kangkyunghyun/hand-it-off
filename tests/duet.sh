#!/usr/bin/env bash
# Tests for the Duet adapter with a fake osascript (never touches Duet), and one ask through the core.
# shellcheck disable=SC2015  # "test && test || fail" is intended: fail exits
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
a="$repo/adapters/duet/adapter.sh"
h="$repo/bin/hand-it-off"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export HAND_IT_OFF_DUET_CHANNEL=test-channel HAND_IT_OFF_OSASCRIPT="$tmp/osa"
pass=0
ok() { pass=$((pass + 1)); }
fail() { echo "FAIL: $*" >&2; exit 1; }
osa() { # osa <case body>: fake osascript; $s is the AppleScript name, the rest are its arguments
  cat > "$tmp/osa" <<EOF2
#!/bin/sh
s=\$(basename "\$1"); shift
echo "\$s \$*" >> "$tmp/calls"
case \$s in
$1
esac
EOF2
  chmod +x "$tmp/osa"
}

# AppleScript output -> interface result code
for m in "open.applescript|already-open|open|ready" "open.applescript|opened|open|opened" "open.applescript|error:duet-in-use|open|busy:frontmost" \
         "open.applescript|standalone|status|ready" "open.applescript|tabbed|status|error:channel-tabbed" "open.applescript|ambiguous|status|error:ambiguous-window" \
         "open.applescript|not-open|status|not-open" "open.applescript|error:channel-not-found|open|error:channel-not-found" \
         "open.applescript|unknown|status|error:window-state-unknown" "open.applescript|error:window-state-unknown|open|error:window-state-unknown" \
         "send.applescript|error:window-state-unknown|send|error:window-state-unknown" "send.applescript|error:input-changed|send|error:input-changed" \
         "read.applescript|error:window-state-unknown|read|error:window-state-unknown" "read.applescript|error:end-not-last|read|error:end-not-last" \
         "send.applescript|sent|send|sent" "send.applescript|busy:duet-in-use|send|busy:frontmost" "send.applescript|busy:slow|send|busy:slow" "send.applescript|busy:input-not-empty|send|error:input-not-empty" \
         "send.applescript|uncertain|send|uncertain" "send.applescript|uncertain:input-not-cleared|send|uncertain:input-not-cleared" "send.applescript|error:mail-button-refused|send|error:mail-button-refused" \
         "send.applescript|osascript is not allowed assistive access. (-25211)|send|error:accessibility" \
         "send.applescript|osascript에 보조 접근이 허용되지 않습니다. (-25211)|send|error:accessibility" \
         "send.applescript|Not authorized to send Apple events to System Events. (-1743)|send|error:automation" \
         "send.applescript|something odd|send|error:unexpected" \
         "read.applescript|waiting|read|waiting" "read.applescript|partial|read|partial" \
         "read.applescript|error:reply-split|read|error:reply-split"; do
  IFS='|' read -r script raw cmd want <<<"$m"
  osa "$script) echo \"$raw\" ;;"
  got=$("$a" "$cmd" x | head -n 1)
  [ "$got" = "$want" ] || fail "$script '$raw' -> '$got', want '$want'"; ok
done
# arguments: message file, bundle id, the channel from the environment, a press marker file, and the time limit
# (the script presses only with time to spare, so the limit does not stop it after the press)
: > "$tmp/calls"; osa 'send.applescript) echo sent ;;'; "$a" send /tmp/msg >/dev/null
grep -qE '^send.applescript /tmp/msg com.anthropic.aibo.macOS test-channel /.+ 30$' "$tmp/calls" || fail "send arguments: $(cat "$tmp/calls")"; ok
# after the press marker is written, every failure is uncertain; before it, errors stay errors
osa "send.applescript) printf pressing > \"\$4\"; echo error:send-button-not-found ;;"
[ "$("$a" send x)" = uncertain:send-button-not-found ] || fail "error after press should be uncertain, with the reason"; ok
osa "send.applescript) printf pressing > \"\$4\"; echo 'execution error: something (-1712)' ;;"
case $("$a" send x) in uncertain:*) ;; *) fail "crash after press should be uncertain" ;; esac; ok
osa "send.applescript) printf pressing > \"\$4\"; echo sent ;;"
[ "$("$a" send x)" = sent ] || fail "sent after press"; ok
osa "send.applescript) echo error:send-button-not-found ;;"
[ "$("$a" send x)" = error:send-button-not-found ] || fail "error before press"; ok
# a hung AppleScript is stopped after HAND_IT_OFF_OSA_TIMEOUT seconds
osa "open.applescript) sleep 5; echo opened ;; send.applescript) printf pressing > \"\$4\"; sleep 5; echo sent ;; read.applescript) sleep 5 ;;"
s0=$(date +%s)
[ "$(HAND_IT_OFF_OSA_TIMEOUT=1 "$a" open)" = error:timeout ] || fail "open timeout"; ok
[ "$(HAND_IT_OFF_OSA_TIMEOUT=1 "$a" read t-1)" = error:timeout ] || fail "read timeout"; ok
[ "$(HAND_IT_OFF_OSA_TIMEOUT=1 "$a" send x)" = uncertain:timeout ] || fail "send timeout after press should be uncertain"; ok
osa "send.applescript) sleep 5; echo sent ;;"
[ "$(HAND_IT_OFF_OSA_TIMEOUT=1 "$a" send x)" = error:timeout ] || fail "send timeout before press"; ok
[ $(( $(date +%s) - s0 )) -lt 10 ] || fail "timeouts took too long"; ok
# the time limit must be a positive whole number; anything else falls back to 30 seconds
osa "open.applescript) echo not-open ;;"
for v in abc 0 -5 1.5 ''; do
  set +e; out=$(HAND_IT_OFF_OSA_TIMEOUT="$v" "$a" about 2>&1); set -e
  grep -q 'time limit 30s' <<<"$out" || fail "timeout '$v' should fall back to 30: $out"
done; ok
# with the real osascript the limit is at least 20 s, so the send script always has 10 s to spare after pressing
# (about runs no AppleScript; the fake osascript above keeps short limits so these tests stay fast)
out=$(env -u HAND_IT_OFF_OSASCRIPT HAND_IT_OFF_OSA_TIMEOUT=7 "$a" about 2>&1); grep -q 'time limit 20s' <<<"$out" && grep -q 'below the minimum' <<<"$out" || fail "timeout 7 should be raised to 20: $out"; ok
out=$(env -u HAND_IT_OFF_OSASCRIPT HAND_IT_OFF_OSA_TIMEOUT=45 "$a" about 2>&1); grep -q 'time limit 45s' <<<"$out" && ! grep -q 'minimum' <<<"$out" || fail "timeout 45: $out"; ok
# a config file cannot choose what runs as osascript (only the environment can)
printf '#!/bin/sh\ntouch %s/pwned\necho not-open\n' "$tmp" > "$tmp/evil"; chmod +x "$tmp/evil"
printf 'HAND_IT_OFF_OSASCRIPT=%s\n' "$tmp/evil" > "$tmp/config"
# (a bundle id that is not installed keeps the real osascript away from any real app)
set +e; env -u HAND_IT_OFF_OSASCRIPT HAND_IT_OFF_DUET_APP_ID=com.example.not-installed HAND_IT_OFF_CONFIG="$tmp/config" HAND_IT_OFF_WORKDIR="$tmp/w" "$h" check --app duet >/dev/null 2>&1; set -e
[ ! -e "$tmp/pwned" ] || fail "config file chose the osascript program"; ok
# status passes on the frontmost and input lines only for a usable window
osa "open.applescript) printf 'standalone\nfrontmost=no\ninput=text\n' ;;"
[ "$("$a" status)" = "$(printf 'ready\nfrontmost=no\ninput=text')" ] || fail "status lines: $("$a" status)"; ok
osa "open.applescript) printf 'tabbed\nfrontmost=no\n' ;;"
[ "$("$a" status)" = error:channel-tabbed ] || fail "status of a tab"; ok
# read passes the raw reply through
osa "read.applescript) printf 'reply\n[result:t-1]\nline one\n[end:t-1]\n' ;;"
[ "$("$a" read t-1)" = "$(printf 'reply\n[result:t-1]\nline one\n[end:t-1]')" ] || fail "read body"; ok
# a reply whose start is above the visible part: read asks collect.js to scroll the dedicated window and collect the
# elements, then reads them from the saved records (fourth argument), and passes on how many scroll steps it took
osa "read.applescript) if [ \$# -gt 3 ]; then cp \"\$4\" $tmp/records; printf 'reply\\tmessages=2\\tmessage=Claude, 1\\tmessage=Claude, 2\\n[result:t-1]\\nlong\\n[end:t-1]\\n'; else echo error:start-not-visible; fi ;;
collect.js) echo \"\$*\" > $tmp/collect-args; printf 'records\\tscroll-steps=3\\tscroll-restore=ok\\nAXStaticText\\t\\tClaude, 1\\t[result:t-1]\\t\\t\\n' ;;"
: > "$tmp/calls"; got=$("$a" read t-1)
[ "$(head -n 1 <<<"$got")" = $'reply\tmessages=2\tmessage=Claude, 1\tmessage=Claude, 2\tscroll-steps=3\tscroll-restore=ok' ] && grep -qx long <<<"$got" || fail "read through collect.js: $got"; ok
grep -q $'^AXStaticText\t\tClaude, 1\t\[result:t-1\]' "$tmp/records" && grep -q '^t-1 com.anthropic.aibo.macOS test-channel [0-9]' "$tmp/collect-args" || fail "collect.js records or arguments: $(cat "$tmp/records" "$tmp/collect-args")"; ok
# a reply whose end is below the visible part goes through collect.js the same way
osa "read.applescript) if [ \$# -gt 3 ]; then printf 'reply\\n[result:t-1]\\nx\\n[end:t-1]\\n'; else echo error:off-screen; fi ;; collect.js) printf 'records\\tscroll-steps=2\\tscroll-restore=ok\\n' ;;"
[ "$("$a" read t-1 | head -n 1)" = $'reply\tscroll-steps=2\tscroll-restore=ok' ] || fail "read with the end off screen: $("$a" read t-1)"; ok
osa "read.applescript) echo error:off-screen ;; collect.js) echo partial ;;"
[ "$("$a" read t-1)" = partial ] || fail "collect.js partial"; ok

# the collector's own answers: no reply under the request yet, Duet in front, or the start not found keep waiting; other
# errors stop. Its fields (scroll steps, and whether the list went back to the bottom) go on with any answer
for m in "waiting|waiting" "waiting:frontmost|waiting:frontmost" "error:start-not-visible|waiting:start-not-visible" "error:reply-gap-up|error:reply-gap-up" "error:reply-gap-down|error:reply-gap-down" \
         "error:start-too-far|error:start-too-far" "error:end-too-far|error:end-too-far" "error:scroll-up-failed|error:scroll-up-failed" "error:scroll-down-failed|error:scroll-down-failed"; do
  osa "read.applescript) echo error:start-not-visible ;; collect.js) echo ${m%%|*} ;;"
  [ "$("$a" read t-1)" = "${m#*|}" ] || fail "collect.js ${m%%|*} -> $("$a" read t-1)"; ok
done
osa "read.applescript) echo error:start-not-visible ;; collect.js) printf 'error:start-too-far\\tscroll-steps=40\\tscroll-restore=ok\\n' ;;"
[ "$("$a" read t-1)" = $'error:start-too-far\tscroll-steps=40\tscroll-restore=ok' ] || fail "collect.js fields with an error: $("$a" read t-1)"; ok
osa "read.applescript) echo error:off-screen ;; collect.js) printf 'waiting:frontmost\\tscroll-steps=2\\tscroll-restore=stopped\\n' ;;"
[ "$("$a" read t-1)" = $'waiting:frontmost\tscroll-steps=2\tscroll-restore=stopped' ] || fail "Duet came to the front while scrolling: $("$a" read t-1)"; ok
# while Duet is still writing, an element can vanish under the reader (-1719, the same number macOS uses for missing
# Accessibility). With Accessibility granted that is a read to try again on the next poll, not a permission problem
osa "read.applescript) echo 'execution error: System Events got an error: Invalid index. (-1719)' ;; collect.js) [ \"\$1\" = --trusted ] && echo trusted ;;"
[ "$("$a" read t-1)" = waiting:read-interrupted ] || fail "transient -1719 while reading: $("$a" read t-1)"; ok
osa "read.applescript) echo 'execution error: System Events got an error: osascript is not allowed assistive access. (-25211)' ;; collect.js) [ \"\$1\" = --trusted ] && echo error:accessibility ;;"
[ "$("$a" read t-1)" = error:accessibility ] || fail "missing Accessibility while reading: $("$a" read t-1)"; ok
osa "read.applescript) echo 'execution error: (-1719)' ;; collect.js) sleep 5 ;;"
[ "$(HAND_IT_OFF_OSA_TIMEOUT=1 "$a" read t-1)" = error:accessibility ] || fail "the permission check failing counts as missing Accessibility"; ok
# outside reading, the same error still means missing Accessibility
osa "open.applescript) echo 'execution error: (-1719)' ;; collect.js) echo trusted ;;"
[ "$("$a" open)" = error:accessibility ] || fail "open with -1719"; ok

# every error code the adapter can emit has an explanation
for c in automation accessibility app-not-running no-window channel-not-found channel-window-not-found ambiguous-window channel-tabbed \
         open-action-not-found window-not-opened input-not-found input-not-empty set-value-failed send-button-not-found send-not-button \
         mail-button-refused messages-not-found reply-split reply-boundary duplicate-tag unexpected \
         window-state-unknown timeout input-changed end-not-last input-unreadable send-button-not-unique \
         reply-gap-up reply-gap-down start-too-far end-too-far scroll-up-failed scroll-down-failed; do
  [ -n "$("$a" explain "error:$c")" ] || fail "no explanation for $c"; ok
done
[ -n "$("$a" explain busy:frontmost)" ] || fail "no explanation for busy"; ok
grep -q 'slow' <<<"$("$a" explain busy:slow)" || fail "explanation for busy:slow: $("$a" explain busy:slow)"; ok
# while reading, the request already went out: no explanation says nothing was sent, and none asks to send again
for c in automation accessibility app-not-running no-window channel-not-found channel-window-not-found ambiguous-window channel-tabbed \
         messages-not-found window-state-unknown timeout unexpected reply-split reply-boundary duplicate-tag end-not-last \
         reply-gap-up reply-gap-down start-too-far end-too-far scroll-up-failed scroll-down-failed; do
  m=$("$a" explain "error:$c" read)
  [ -n "$m" ] || fail "no read explanation for $c"
  if grep -qiE 'nothing was (sent|typed|pressed)|retry|post again|send again|run again' <<<"$m"; then fail "read explanation for $c contradicts an already sent request: $m"; fi; ok
done
grep -q 'nothing was sent' <<<"$("$a" explain error:channel-window-not-found)" || fail "send explanation for a missing window"; ok
# a reply that could not be read was still delivered: the explanation never asks to send it again
for c in reply-split reply-boundary duplicate-tag end-not-last; do
  m=$("$a" explain "error:$c")
  if grep -qiE 'retry|post again|send again' <<<"$m"; then fail "explanation for $c suggests sending again: $m"; fi
  grep -q 'test-channel' <<<"$m" || fail "explanation for $c should point to the window: $m"; ok
done
grep -q 'test-channel' <<<"$("$a" explain error:channel-not-found)" || fail "explanation names the channel"; ok
# template: markers, fenced code blocks allowed, plain URLs
t=$("$a" template)
for want in '[result:{{TAG}}]' '[end:{{TAG}}]' '[failed:{{TAG}}]' '{{BODY}}' 'fenced code blocks' 'full plain-text URL'; do
  grep -qF "$want" <<<"$t" || fail "template lacks $want"; ok
done
# preflight: every check passes
osa "preflight.applescript) printf 'ok installed\nok running\nok automation\nok accessibility\nok main-window\nok tabbing\nok channel\nok window not-open\n' ;;"
out=$("$a" preflight)
[ "$(grep -c '^ok ' <<<"$out")" = 9 ] && [ "$(head -n 1 <<<"$out")" = "ok macos" ] && ! grep -q '^fail' <<<"$out" || fail "preflight all ok: $out"; ok
# each failure turns into the step a person takes, in the order of the checks
for m in "installed|Install the Claude Duet Mac app" "running|Open Claude Duet and sign in" "automation -1743|Privacy & Security > Automation" \
         "accessibility|Privacy & Security > Accessibility" "main-window|Click Duet in the Dock" "tabbing|AppleWindowTabbingMode manual" \
         "channel|Create a channel named \"test-channel\"" "window tabbed|Move Tab to New Window" "window ambiguous|More than one Duet window"; do
  osa "preflight.applescript) printf 'ok installed\nfail ${m%%|*}\n' ;;"
  out=$("$a" preflight)
  grep -q "^fail ${m%%[ |]*} .*${m#*|}" <<<"$out" || fail "preflight '${m%%|*}': $out"
done; ok
osa "preflight.applescript) printf 'ok installed\nok running\nok automation\nok accessibility\nok main-window\nfail tabbing\nfail channel\n' ;;"
out=$("$a" preflight); [ "$(grep '^fail' <<<"$out" | cut -d' ' -f2 | tr '\n' ' ')" = "tabbing channel " ] || fail "preflight order: $out"; ok
# the check script itself failing is a setup failure too, never a pass
osa "preflight.applescript) echo 'execution error: Not authorized to send Apple events to System Events. (-1743)' ;;"
grep -q '^fail check .*Automation' <<<"$("$a" preflight)" || fail "preflight crash"; ok
# without osascript (not macOS) the first check fails
if [ "$(uname -s)" != Darwin ]; then
  grep -q '^fail macos' <<<"$(env -u HAND_IT_OFF_OSASCRIPT "$a" preflight)" || fail "macos check"; ok
fi
# through the core: a missing channel stops ask before anything is saved or typed
osa "preflight.applescript) printf 'ok installed\nok running\nok automation\nok accessibility\nok main-window\nok tabbing\nfail channel\n' ;; *) echo \"\$*\" >> $tmp/typedcalls; echo sent ;;"
set +e; out=$(HAND_IT_OFF_WORKDIR="$tmp/w6" HAND_IT_OFF_CONFIG=/nonexistent "$h" ask d6 5 1 --app duet <<<"x" 2>&1); c=$?; set -e
[ "$c" = 6 ] && grep -q '1. Create a channel named "test-channel"' <<<"$out" && [ ! -e "$tmp/typedcalls" ] && [ ! -e "$tmp/w6/inbox/d6.md" ] || fail "ask with a missing channel: $c $out"; ok

# one ask through the core with the real Duet adapter and fake osascript
osa "preflight.applescript) printf 'ok installed\nok running\nok automation\nok accessibility\nok main-window\nok tabbing\nok channel\nok window\n' ;;
open.applescript) if [ \"\$3\" = status ]; then printf 'standalone\nfrontmost=no\ninput=empty\n'; else echo already-open; fi ;;
send.applescript) cp \"\$1\" $tmp/typed; printf pressing > \"\$4\"; echo sent ;;
read.applescript) echo \"\$1\" > $tmp/tag; printf 'reply\n[result:%s]\nfrom duet\n[end:%s]\n' \"\$1\" \"\$1\" ;;"
out=$(HAND_IT_OFF_WORKDIR="$tmp/work" HAND_IT_OFF_CONFIG=/nonexistent "$h" ask d1 5 1 --app duet <<<"Public research" 2>&1)
grep -q 'from duet' <<<"$out" && [ "$(cat "$tmp/tag")" = d1-1 ] && grep -qF '[result:d1-1]' "$tmp/typed" || fail "ask through duet: $out"; ok

# the last check before pressing (Duet came to the front, or the input changed) fails before the press marker:
# never uncertain. Duet in front means wait and send again; a changed input stops with nothing recorded as sent.
base="preflight.applescript) printf 'ok installed\nok running\nok automation\nok accessibility\nok main-window\nok tabbing\nok channel\nok window\n' ;;
open.applescript) if [ \"\$3\" = status ]; then printf 'standalone\nfrontmost=no\ninput=empty\n'; else echo already-open; fi ;;"
osa "$base
send.applescript) if [ -e $tmp/front ]; then printf pressing > \"\$4\"; echo sent; else touch $tmp/front; echo busy:duet-in-use; fi ;;
read.applescript) printf 'reply\n[result:%s]\nok\n[end:%s]\n' \"\$1\" \"\$1\" ;;"
out=$(HAND_IT_OFF_WORKDIR="$tmp/w3" HAND_IT_OFF_CONFIG=/nonexistent HAND_IT_OFF_BUSY_POLL=0 "$h" ask d3 5 1 --app duet <<<"x" 2>&1) || fail "recheck busy: $out"
grep -q 'in use' <<<"$out" && ! grep -q '^uncertain' "$tmp/w3/outbox/d3.sent" || fail "recheck busy should wait, then send: $out"; ok
for r in busy:slow error:input-changed; do
  osa "$base
send.applescript) echo $r ;;"
  set +e; out=$(HAND_IT_OFF_WORKDIR="$tmp/w4" HAND_IT_OFF_CONFIG=/nonexistent HAND_IT_OFF_BUSY_POLL=0 HAND_IT_OFF_BUSY_WAIT=0 "$h" ask "d4-${r#*:}" 5 1 --app duet <<<"x" 2>&1); c=$?; set -e
  [ "$c" = 2 ] && [ ! -e "$tmp/w4/outbox/d4-${r#*:}.sent" ] || fail "$r before the press should not count as sent: $c $out"; ok
done

# a sent answer passes on what showed it went out, and the core keeps it in outbox/<id>.sent
osa "send.applescript) printf pressing > \"\$4\"; printf 'sent\\nby=new-message\\n' ;;"
[ "$("$a" send x)" = "$(printf 'sent\nby=new-message')" ] || fail "send basis: $("$a" send x)"; ok
osa "$base
send.applescript) printf pressing > \"\$4\"; printf 'sent\\nby=input-cleared\\n' ;;
read.applescript) printf 'reply\\n[result:%s]\\nok\\n[end:%s]\\n' \"\$1\" \"\$1\" ;;"
out=$(HAND_IT_OFF_WORKDIR="$tmp/w5" HAND_IT_OFF_CONFIG=/nonexistent "$h" ask d5 5 1 --app duet <<<"x" 2>&1) || fail "ask with basis: $out"
grep -qx 'by=input-cleared' "$tmp/w5/outbox/d5.sent" && ! grep -q uncertain "$tmp/w5/outbox/d5.sent" && grep -q 'by input-cleared' <<<"$out" || fail "sent basis in .sent: $(cat "$tmp/w5/outbox/d5.sent") $out"; ok

echo "duet adapter: all $pass checks passed"

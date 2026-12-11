#!/usr/bin/env bash
# Tests for skills/hand-it-off/scripts/hand-it-off.sh. A fake osascript stands in for Duet,
# so this runs anywhere bash runs (macOS or Linux) and never touches the Duet app.
# shellcheck disable=SC2015  # "test && test || fail" is intended: fail exits
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
h="$repo/skills/hand-it-off/scripts/hand-it-off.sh"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export HAND_IT_OFF_WORKDIR="$tmp/work" HAND_IT_OFF_CONFIG="$tmp/none" HAND_IT_OFF_BUSY_POLL=0
W=$HAND_IT_OFF_WORKDIR
pass=0
ok() { pass=$((pass + 1)); }
fail() { echo "FAIL: $*" >&2; exit 1; }

# fake <name> <shell case body>: a fake osascript; $s is the script name, the other arguments follow
fake() {
  cat > "$tmp/$1" <<EOF
#!/bin/sh
s=\$(basename "\$1"); shift
echo "\$s \$*" >> "$tmp/calls"
case \$s in
$2
esac
EOF
  chmod +x "$tmp/$1"
}
run() { # run <fake> <args...>: sets $out and $code
  set +e; out=$(HAND_IT_OFF_OSASCRIPT="$tmp/$1" "$h" "${@:2}" 2>&1); code=$?; set -e
}
fake ok 'open.applescript) echo already-open ;; send.applescript) echo sent ;; read.applescript) echo waiting ;;'

# new: id, front matter, duplicates, empty input
[ "$(echo "Summarize a public page" | "$h" new t1)" = t1 ] || fail "new did not print the id"; ok
grep -q '^id: t1$' "$W/inbox/t1.md" || fail "front matter missing"; ok
if echo x | "$h" new t1 2>/dev/null; then fail "duplicate id accepted"; fi; ok
if printf '\n  \n' | "$h" new t2 2>/dev/null; then fail "empty request accepted"; fi; ok
if echo x | "$h" new 'bad id' 2>/dev/null; then fail "invalid id accepted"; fi; ok

# prompt: body and markers for the next attempt, no front matter
p=$("$h" prompt t1)
grep -qF '[result:t1-1]' <<<"$p" && grep -qF '[end:t1-1]' <<<"$p" && grep -qF '[failed:t1-1]' <<<"$p" || fail "markers missing"; ok
grep -q 'Summarize a public page' <<<"$p" || fail "body missing"; ok
if grep -q '^id: t1' <<<"$p"; then fail "front matter in prompt"; fi; ok
grep -q 'Do not use code blocks' <<<"$p" || fail "code block rule missing"; ok
grep -q 'full plain-text URL' <<<"$p" || fail "plain URL rule missing"; ok

# ask: new + post + wait; first read waits, the second returns the reply
fake reply "open.applescript) echo already-open ;; send.applescript) cp \"\$1\" $tmp/typed; echo sent ;;
read.applescript) if [ -e $tmp/seen ]; then printf 'done\nResult line\n\t•\tan item\n'; else touch $tmp/seen; echo waiting; fi ;;"
run reply ask a1 10 1 <<<"Public research"
[ "$code" = 0 ] || fail "ask exit $code: $out"; ok
grep -q 'Result line' <<<"$out" && grep -q '^id a1\|hand-it-off: id a1' <<<"$out" || fail "ask output: $out"; ok
grep -q '^tag=a1-1$' "$W/outbox/a1.sent" && [ -f "$W/outbox/a1.done" ] || fail "state files"; ok
grep -q '^- an item$' "$W/outbox/a1.md" || fail "bullet not converted"; ok
grep -q 'Public research' "$tmp/typed" && grep -qF '[end:a1-1]' "$tmp/typed" || fail "typed message"; ok
grep -q "read.applescript a1-1 com.anthropic.aibo.macOS hand-it-off" "$tmp/calls" || fail "read arguments"; ok

# Duet reports failure: .failed and exit 1
fake rfail 'open.applescript) echo already-open ;; send.applescript) echo sent ;; read.applescript) printf "failed\nCannot do this\n" ;;'
run rfail ask a3 5 1 <<<"x"; [ "$code" = 1 ] && grep -q 'Cannot do this' "$W/outbox/a3.failed" || fail "failed reply: $code"; ok

# no end marker: timeout (3) and the last read state
fake rpart 'open.applescript) echo already-open ;; send.applescript) echo sent ;; read.applescript) echo partial ;;'
run rpart ask a5 2 1 <<<"x"; [ "$code" = 3 ] && grep -q 'last read partial' <<<"$out" || fail "timeout: $code $out"; ok

# send fails: exit 2, request kept, reservation released, next step printed
fake nofield 'open.applescript) echo already-open ;; send.applescript) echo error:input-not-found ;;'
run nofield ask a2 5 1 <<<"x"
[ "$code" = 2 ] && [ -f "$W/inbox/a2.md" ] && [ ! -e "$W/outbox/a2.sent" ] && [ ! -e "$W/outbox/a2.sending" ] || fail "send failure state"; ok
grep -q 'post a2' <<<"$out" && grep -q 'chat-input' <<<"$out" || fail "send failure message: $out"; ok
# ...and the same id can be posted again
run ok post a2; [ "$code" = 0 ] && grep -q '^tag=a2-1$' "$W/outbox/a2.sent" || fail "repost: $out"; ok
run ok post a2; [ "$code" = 2 ] || fail "second post of a sent id accepted"; ok

# a reservation held by another sender blocks posting
echo x | "$h" new s2 >/dev/null; mkdir "$W/outbox/s2.sending"
run ok post s2; [ "$code" = 2 ] && grep -q 'state sending' <<<"$out" || fail "reservation"; ok

# retry: the next attempt uses a new tag and the old tag's reply is never read
fake tagged "open.applescript) echo already-open ;; send.applescript) echo sent ;;
read.applescript) echo \"\$1\" >> $tmp/readtags; if [ \"\$1\" = r1-2 ]; then printf 'done\nsecond attempt\n'; elif [ \"\$1\" = r1-1 ]; then printf 'done\nfirst attempt\n'; else echo waiting; fi ;;"
echo x | "$h" new r1 >/dev/null
run tagged post r1; grep -q '^tag=r1-1$' "$W/outbox/r1.sent" || fail "first tag"; ok
grep -q 'r1 new' <<<"$("$h" retry r1)" || fail "retry state"; ok
run tagged post r1; grep -q '^tag=r1-2$' "$W/outbox/r1.sent" || fail "second tag"; ok
run tagged wait r1 5 1; grep -q 'second attempt' <<<"$out" || fail "wait read: $out"; ok
if grep -qx 'r1-1' "$tmp/readtags"; then fail "read the old tag"; fi; ok

# a reply split over several messages is not saved
fake split 'open.applescript) echo already-open ;; send.applescript) echo sent ;; read.applescript) echo error:reply-split ;;'
run split ask s9 5 1 <<<"x"; [ "$code" = 2 ] && [ ! -e "$W/outbox/s9.md" ] && grep -q 'nothing was saved' <<<"$out" || fail "split: $code $out"; ok

# Duet in use: wait, then send
fake busy "open.applescript) echo already-open ;; read.applescript) echo waiting ;;
send.applescript) n=\$(cat $tmp/n 2>/dev/null || echo 0); echo \$((n + 1)) > $tmp/n; if [ \$n -lt 2 ]; then echo busy:duet-in-use; else echo sent; fi ;;"
echo x | "$h" new b1 >/dev/null
run busy post b1; [ "$code" = 0 ] && [ "$(cat "$tmp/n")" = 3 ] && grep -q 'waiting up to' <<<"$out" || fail "busy wait: $code $out"; ok
fake busyforever 'open.applescript) echo already-open ;; send.applescript) echo busy:input-not-empty ;;'
echo x | "$h" new b2 >/dev/null
set +e; out=$(HAND_IT_OFF_BUSY_WAIT=1 HAND_IT_OFF_BUSY_POLL=1 HAND_IT_OFF_OSASCRIPT="$tmp/busyforever" "$h" post b2 2>&1); code=$?; set -e
[ "$code" = 2 ] && grep -q 'stayed in use' <<<"$out" && [ ! -e "$W/outbox/b2.sent" ] || fail "busy timeout: $code $out"; ok
# opening the window also waits while Duet is in use
fake openbusy "open.applescript) n=\$(cat $tmp/m 2>/dev/null || echo 0); echo \$((n + 1)) > $tmp/m; if [ \$n -lt 1 ]; then echo error:duet-in-use; else echo opened; fi ;; send.applescript) echo sent ;;"
echo x | "$h" new b3 >/dev/null
run openbusy post b3; [ "$code" = 0 ] && grep -q 'stays open' <<<"$out" || fail "open busy: $code $out"; ok

# pressed Send but the text stayed: recorded as sent (uncertain) so it is not sent twice
fake stuck 'open.applescript) echo already-open ;; send.applescript) echo error:still-in-input ;;'
echo x | "$h" new u1 >/dev/null
run stuck post u1; [ "$code" = 2 ] && grep -q '^uncertain=1$' "$W/outbox/u1.sent" || fail "uncertain: $code $out"; ok
run stuck post u1; [ "$code" = 2 ] || fail "uncertain resent"; ok

# every failure names the next step (permission errors in English and Korean)
for r in "error:channel-window-not-found|main conversation is never used" "error:channel-not-found|Nothing was sent to the main conversation" \
         "error:channel-tabbed|AppleWindowTabbingMode manual" "error:ambiguous-window|more than one" "error:app-not-running|Open Duet" \
         "error:send-button-not-found|text was cleared" "error:mail-button-refused|not pressed" \
         "osascript is not allowed assistive access. (-25211)|Accessibility" "osascript에 보조 접근이 허용되지 않습니다. (-25211)|Accessibility" \
         "Not authorized to send Apple events to System Events. (-1743)|Automation"; do
  fake e "open.applescript) echo already-open ;; send.applescript) echo \"${r%%|*}\" ;;"
  echo x | "$h" new "e$pass" >/dev/null
  run e post "e$pass"
  [ "$code" = 2 ] && grep -q "${r#*|}" <<<"$out" || fail "no next step for ${r%%|*}: $out"
  ok
done
# opening errors stop before anything is typed
fake noch 'open.applescript) echo error:channel-not-found ;; send.applescript) echo sent ;;'
: > "$tmp/calls"; echo x | "$h" new c1 >/dev/null
run noch post c1; [ "$code" = 2 ] && ! grep -q '^send.applescript' "$tmp/calls" && [ ! -e "$W/outbox/c1.sending" ] || fail "sent without a window"; ok

# .done without a result: exit 4, then retry
echo x | "$h" new t4 >/dev/null; touch "$W/outbox/t4.done"
run ok wait t4 5 1; [ "$code" = 4 ] || fail "done without result: $code"; ok
grep -q 't4 new' <<<"$("$h" retry t4)" || fail "retry after done"; ok
# waiting on an unsent id says how to send it
run ok wait t4 1 1; [ "$code" = 2 ] && grep -q 'post t4' <<<"$out" || fail "wait on new id"; ok

# an interval longer than the limit still ends near the limit
echo x | "$h" new t5 >/dev/null; run ok post t5
s0=$(date +%s); run ok wait t5 2 60; [ "$code" = 3 ] && [ $(( $(date +%s) - s0 )) -lt 10 ] || fail "limit"; ok

# settings: config file values, environment wins, the file is never executed
mkdir -p "$tmp/cfg"
printf '%s\n' "HAND_IT_OFF_CHANNEL=from-config" "HAND_IT_OFF_WORKDIR=\"$tmp/work\"" "\$(touch $tmp/pwned)" > "$tmp/cfg/config"
: > "$tmp/calls"
set +e; HAND_IT_OFF_CONFIG="$tmp/cfg/config" HAND_IT_OFF_OSASCRIPT="$tmp/ok" "$h" open >/dev/null 2>&1; set -e
grep -q 'open.applescript com.anthropic.aibo.macOS from-config$' "$tmp/calls" || fail "config channel: $(cat "$tmp/calls")"; ok
[ ! -e "$tmp/pwned" ] || fail "config file was executed"; ok
: > "$tmp/calls"
set +e; HAND_IT_OFF_CHANNEL=from-env HAND_IT_OFF_CONFIG="$tmp/cfg/config" HAND_IT_OFF_OSASCRIPT="$tmp/ok" "$h" open >/dev/null 2>&1; set -e
grep -q 'from-env$' "$tmp/calls" || fail "environment should win"; ok

# check: exit 0 with a standalone window, 1 otherwise
fake st 'open.applescript) echo standalone ;;'
run st check; [ "$code" = 0 ] && grep -q 'open as its own window' <<<"$out" || fail "check standalone: $out"; ok
fake nst 'open.applescript) echo not-open ;;'
run nst check; [ "$code" = 1 ] && grep -q 'hand-it-off.sh open' <<<"$out" || fail "check not-open"; ok
fake down 'open.applescript) echo error:app-not-running ;;'
run down check; [ "$code" = 1 ] && grep -q 'not running' <<<"$out" || fail "check app down"; ok

# status lists every request
grep -q '^a1 done$' <<<"$("$h" status)" || fail "status"; ok

echo "all $pass checks passed"

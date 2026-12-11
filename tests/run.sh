#!/usr/bin/env bash
# Tests for the app-neutral core, skills/hand-it-off/scripts/hand-it-off.sh.
# A fake adapter stands in for the app, so this runs anywhere bash runs and never touches an app.
# shellcheck disable=SC2015  # "test && test || fail" is intended: fail exits
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
h="$repo/skills/hand-it-off/scripts/hand-it-off.sh"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export HAND_IT_OFF_WORKDIR="$tmp/work" HAND_IT_OFF_CONFIG="$tmp/none" HAND_IT_OFF_BUSY_POLL=0
export HAND_IT_OFF_ADAPTER_DIR="$tmp/adapters" HAND_IT_OFF_APP=fake
W=$HAND_IT_OFF_WORKDIR
pass=0
ok() { pass=$((pass + 1)); }
fail() { echo "FAIL: $*" >&2; exit 1; }

# fake [name] <case body>: an adapter whose behaviour is the given case body, then defaults.
# Every call is logged to $tmp/calls as "<name> <command> <args>".
fake() {
  local name=fake; [ $# -lt 2 ] || { name=$1; shift; }
  mkdir -p "$tmp/adapters/$name"
  cat > "$tmp/adapters/$name/adapter.sh" <<EOF
#!/bin/sh
echo "$name \$*" >> "$tmp/calls"
case \$1 in
$1
about) echo "Fake app" ;;
template) printf '[req {{TAG}}]\n{{BODY}}\nstart [result:{{TAG}}] end [end:{{TAG}}] or [failed:{{TAG}}]\n' ;;
explain) echo "next step for \$2" ;;
check) echo "$name: fine" ;;
open|status) echo ready ;;
send) cp "\$2" "$tmp/typed"; echo sent ;;
read) echo waiting ;;
*) echo error:unknown-command ;;
esac
EOF
  chmod +x "$tmp/adapters/$name/adapter.sh"
}
run() { set +e; out=$("$h" "$@" 2>&1); code=$?; set -e; }
fake ''

# new: id, front matter, duplicates, empty input, invalid id
[ "$(echo "Summarize a public page" | "$h" new t1)" = t1 ] || fail "new did not print the id"; ok
grep -q '^id: t1$' "$W/inbox/t1.md" || fail "front matter missing"; ok
if echo x | "$h" new t1 2>/dev/null; then fail "duplicate id accepted"; fi; ok
if printf '\n  \n' | "$h" new t2 2>/dev/null; then fail "empty request accepted"; fi; ok
if echo x | "$h" new 'bad id' 2>/dev/null; then fail "invalid id accepted"; fi; ok

# prompt: the adapter template with body and the next attempt's tag, no front matter
p=$("$h" prompt t1)
grep -qF '[req t1-1]' <<<"$p" && grep -qF '[end:t1-1]' <<<"$p" && grep -q 'Summarize a public page' <<<"$p" || fail "prompt: $p"; ok
if grep -q '^id: t1' <<<"$p"; then fail "front matter in prompt"; fi; ok

# ask: new + post + wait; the first read waits, the second returns the reply
fake "read) if [ -e $tmp/seen ]; then printf 'done\nResult line\n\t•\tan item\n'; else touch $tmp/seen; echo waiting; fi ;;"
run ask a1 10 1 <<<"Public research"
[ "$code" = 0 ] && grep -q 'Result line' <<<"$out" && grep -q 'id a1' <<<"$out" || fail "ask: $code $out"; ok
grep -q '^tag=a1-1$' "$W/outbox/a1.sent" && grep -q '^app=fake$' "$W/outbox/a1.sent" && [ -f "$W/outbox/a1.done" ] || fail "state files"; ok
grep -q '^- an item$' "$W/outbox/a1.md" || fail "bullet not converted"; ok
grep -q 'Public research' "$tmp/typed" && grep -qF '[end:a1-1]' "$tmp/typed" || fail "typed message"; ok
grep -q '^fake read a1-1$' "$tmp/calls" || fail "read arguments"; ok
grep -q '^fake open$' "$tmp/calls" || fail "open was not called before send"; ok
fake ''

# the app reports failure: .failed and exit 1
fake "read) printf 'failed\nCannot do this\n' ;;"
run ask a3 5 1 <<<"x"; [ "$code" = 1 ] && grep -q 'Cannot do this' "$W/outbox/a3.failed" || fail "failed reply: $code"; ok
# no end marker: timeout (3) with the last read state; waiting:<reason> also keeps polling
fake "read) echo partial ;;"
run ask a5 2 1 <<<"x"; [ "$code" = 3 ] && grep -q 'last read partial' <<<"$out" || fail "timeout: $code $out"; ok
fake "read) echo waiting:start-not-visible ;;"
run ask a6 2 1 <<<"x"; [ "$code" = 3 ] && grep -q 'last read waiting:start-not-visible' <<<"$out" || fail "waiting reason: $out"; ok

# a send error: exit 2, request kept, reservation released, adapter's next step and the core's hint printed
fake "send) echo error:input-not-empty ;;"
run ask a2 5 1 <<<"x"
[ "$code" = 2 ] && [ -f "$W/inbox/a2.md" ] && [ ! -e "$W/outbox/a2.sent" ] && [ ! -e "$W/outbox/a2.sending" ] || fail "send error state"; ok
grep -q 'next step for error:input-not-empty' <<<"$out" && grep -q 'post a2 --app fake' <<<"$out" || fail "send error message: $out"; ok
fake ''
run post a2; [ "$code" = 0 ] && grep -q '^tag=a2-1$' "$W/outbox/a2.sent" || fail "repost: $out"; ok
run post a2; [ "$code" = 2 ] || fail "second post of a sent id accepted"; ok
# an adapter error with no explanation still says which adapter
fake "send) echo error:weird ;; explain) echo '' ;;"
echo x | "$h" new a7 >/dev/null; run post a7
[ "$code" = 2 ] && grep -q 'the fake adapter returned error:weird' <<<"$out" || fail "unexplained error: $out"; ok
fake ''

# a reservation held by another sender blocks posting
echo x | "$h" new s2 >/dev/null; mkdir "$W/outbox/s2.sending"
run post s2; [ "$code" = 2 ] && grep -q 'state sending' <<<"$out" || fail "reservation"; ok

# retry: the next attempt uses a new tag and the old tag's reply is never read
fake "read) if [ \"\$2\" = r1-2 ]; then printf 'done\nsecond attempt\n'; elif [ \"\$2\" = r1-1 ]; then printf 'done\nfirst attempt\n'; else echo waiting; fi ;;"
echo x | "$h" new r1 >/dev/null
run post r1; grep -q '^tag=r1-1$' "$W/outbox/r1.sent" || fail "first tag"; ok
grep -q 'r1 new' <<<"$("$h" retry r1)" || fail "retry state"; ok
run post r1; grep -q '^tag=r1-2$' "$W/outbox/r1.sent" || fail "second tag"; ok
: > "$tmp/calls"; run wait r1 5 1; grep -q 'second attempt' <<<"$out" || fail "wait read: $out"; ok
if grep -q 'read r1-1' "$tmp/calls"; then fail "read the old tag"; fi; ok

# a read error stops without saving and says how to send again
fake "read) echo error:reply-split ;;"
run ask s9 5 1 <<<"x"
[ "$code" = 2 ] && [ ! -e "$W/outbox/s9.md" ] && grep -q 'next step for error:reply-split' <<<"$out" && grep -q 'retry s9' <<<"$out" || fail "read error: $code $out"; ok

# busy: wait, then send; busy for too long: exit 2 and nothing recorded
fake "send) n=\$(cat $tmp/n 2>/dev/null || echo 0); echo \$((n + 1)) > $tmp/n; if [ \$n -lt 2 ]; then echo busy:frontmost; else echo sent; fi ;;"
echo x | "$h" new b1 >/dev/null
run post b1; [ "$code" = 0 ] && [ "$(cat "$tmp/n")" = 3 ] && grep -q 'fake is in use (frontmost); waiting up to' <<<"$out" || fail "busy wait: $code $out"; ok
fake "send) echo busy:frontmost ;;"
echo x | "$h" new b2 >/dev/null
set +e; out=$(HAND_IT_OFF_BUSY_WAIT=1 HAND_IT_OFF_BUSY_POLL=1 "$h" post b2 2>&1); code=$?; set -e
[ "$code" = 2 ] && grep -q 'stayed in use' <<<"$out" && [ ! -e "$W/outbox/b2.sent" ] && [ ! -e "$W/outbox/b2.sending" ] || fail "busy timeout: $code $out"; ok
# opening also waits while the app is busy
fake "open) n=\$(cat $tmp/m 2>/dev/null || echo 0); echo \$((n + 1)) > $tmp/m; if [ \$n -lt 1 ]; then echo busy:frontmost; else echo opened; fi ;;"
echo x | "$h" new b3 >/dev/null
run post b3; [ "$code" = 0 ] && grep -q 'stays open' <<<"$out" || fail "open busy: $code $out"; ok
# an open error stops before anything is typed
fake "open) echo error:channel-not-found ;;"
: > "$tmp/calls"; echo x | "$h" new c1 >/dev/null
run post c1; [ "$code" = 2 ] && ! grep -q '^fake send' "$tmp/calls" && [ ! -e "$W/outbox/c1.sending" ] || fail "sent without a window"; ok

# uncertain send: recorded as sent so it is never sent twice
fake "send) echo uncertain ;;"
echo x | "$h" new u1 >/dev/null
run post u1; [ "$code" = 2 ] && grep -q '^uncertain=1$' "$W/outbox/u1.sent" || fail "uncertain: $code $out"; ok
run post u1; [ "$code" = 2 ] || fail "uncertain resent"; ok
fake ''

# --app picks the adapter (before or after the command); wait uses the app recorded at send time
fake other ''
echo x | "$h" new p1 >/dev/null; : > "$tmp/calls"
run post p1 --app other; [ "$code" = 0 ] && grep -q '^app=other$' "$W/outbox/p1.sent" && grep -q '^other send' "$tmp/calls" || fail "--app after: $out"; ok
echo x | "$h" new p2 >/dev/null
run --app=other post p2; [ "$code" = 0 ] && grep -q '^app=other$' "$W/outbox/p2.sent" || fail "--app= before"; ok
: > "$tmp/calls"; run wait p1 1 1
grep -q '^other read p1-1$' "$tmp/calls" && ! grep -q '^fake read' "$tmp/calls" || fail "wait used the wrong app: $(cat "$tmp/calls")"; ok
run post p1 --app nope; [ "$code" = 2 ] && grep -q 'unknown app "nope". Available: fake,other' <<<"$out" || fail "unknown app: $out"; ok
run post p1 --app '../x'; [ "$code" = 2 ] && grep -q 'unknown app' <<<"$out" || fail "path as app"; ok
# an adapter that is not implemented stops before anything is reserved or typed
fake later "template) echo error:not-implemented ;; explain) echo 'Later is not implemented yet.' ;;"
echo x | "$h" new l1 >/dev/null
run post l1 --app later; [ "$code" = 2 ] && grep -q 'not implemented yet' <<<"$out" && [ ! -e "$W/outbox/l1.sending" ] && [ ! -e "$W/outbox/l1.sent" ] || fail "not implemented: $out"; ok

# .done without a result: exit 4, then retry
echo x | "$h" new t4 >/dev/null; touch "$W/outbox/t4.done"
run wait t4 5 1; [ "$code" = 4 ] || fail "done without result: $code $out"; ok
grep -q 't4 new' <<<"$("$h" retry t4)" || fail "retry after done"; ok
run wait t4 1 1; [ "$code" = 2 ] && grep -q 'post t4' <<<"$out" || fail "wait on an unsent id"; ok

# an interval longer than the limit still ends near the limit
echo x | "$h" new t5 >/dev/null; run post t5
s0=$(date +%s); run wait t5 2 60; [ "$code" = 3 ] && [ $(( $(date +%s) - s0 )) -lt 10 ] || fail "limit"; ok

# settings: the config file is read, never run; the environment wins; values reach the adapter
fake "about) echo \"channel=\${HAND_IT_OFF_FAKE_CHANNEL:-unset}\" ;;"
printf '%s\n' "HAND_IT_OFF_FAKE_CHANNEL=\"from-config\"" "HAND_IT_OFF_WORKDIR=$tmp/work" "\$(touch $tmp/pwned)" "NOT_OURS=1" > "$tmp/config"
set +e; out=$(HAND_IT_OFF_CONFIG="$tmp/config" "$h" check 2>&1); set -e
grep -q 'channel=from-config' <<<"$out" || fail "config value: $out"; ok
[ ! -e "$tmp/pwned" ] || fail "config file was executed"; ok
set +e; out=$(HAND_IT_OFF_FAKE_CHANNEL=from-env HAND_IT_OFF_CONFIG="$tmp/config" "$h" check 2>&1); set -e
grep -q 'channel=from-env' <<<"$out" || fail "environment should win"; ok
printf 'HAND_IT_OFF_APP=other\n' > "$tmp/config2"; : > "$tmp/calls"
set +e; env -u HAND_IT_OFF_APP HAND_IT_OFF_CONFIG="$tmp/config2" "$h" open >/dev/null 2>&1; set -e
grep -q '^other open' "$tmp/calls" || fail "default app from config"; ok
fake ''

# check: work folder plus the adapter's own lines and exit code
run check; [ "$code" = 0 ] && grep -q 'fake: fine' <<<"$out" && grep -q 'app: fake (Fake app)' <<<"$out" || fail "check: $out"; ok
fake "check) echo 'fake: not ready'; exit 1 ;;"
run check; [ "$code" = 1 ] && grep -q 'not ready' <<<"$out" || fail "check not ready"; ok
fake ''

# help lists the adapters; status lists requests with their app
grep -q 'other: Fake app' <<<"$("$h" help)" || fail "help apps"; ok
grep -q '^a1 done fake$' <<<"$("$h" status)" || fail "status"; ok

echo "core: all $pass checks passed"

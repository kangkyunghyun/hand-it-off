#!/usr/bin/env bash
# Tests for the app-neutral core, bin/hio.
# The core loads only adapters bundled next to it, so the tests copy bin/ and adapters/ into a temporary folder
# and put fake adapters into that copy's adapters/. No app is ever touched.
# shellcheck disable=SC2015  # "test && test || fail" is intended: fail exits
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/skill"; cp -R "$repo/bin" "$repo/adapters" "$repo/VERSION" "$tmp/skill/"
h="$tmp/skill/bin/hio"
A="$tmp/skill/adapters"
export HIO_WORKDIR="$tmp/work" HIO_CONFIG="$tmp/none" HIO_BUSY_POLL=0 HIO_APP=fake
W=$HIO_WORKDIR
pass=0
ok() { pass=$((pass + 1)); }
fail() { echo "FAIL: $*" >&2; exit 1; }

# fake [name] <case body>: a bundled adapter whose behaviour is the given case body, then defaults.
# Every call is logged to $tmp/calls as "<name> <command> <args>". $2 of read is the tag.
fake() {
  local name=fake; [ $# -lt 2 ] || { name=$1; shift; }
  mkdir -p "$A/$name"
  cat > "$A/$name/adapter.sh" <<EOF
#!/bin/sh
echo "$name \$*" >> "$tmp/calls"
case \$1 in
$1
about) echo "Fake app" ;;
template) printf '[req {{TAG}}]\n{{BODY}}\nstart [result:{{TAG}}] end [end:{{TAG}}] or [failed:{{TAG}}]\n' ;;
explain) echo "next step for \$2\${3:+ (\$3)}" ;;
preflight) printf 'ok macos\nok channel\n' ;;
open) echo ready ;;
status) printf 'ready\nfrontmost=no\ninput=empty\n' ;;
send) cp "\$2" "$tmp/typed"; echo sent ;;
read) echo waiting ;;
*) echo error:unknown-command ;;
esac
EOF
  chmod +x "$A/$name/adapter.sh"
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
fake "read) if [ -e $tmp/seen ]; then printf 'reply\n[result:%s]\nResult line\n\t•\tan item\n[end:%s]\n' \"\$2\" \"\$2\"; else touch $tmp/seen; echo waiting; fi ;;"
run ask a1 10 1 <<<"Public research"
[ "$code" = 0 ] && grep -q 'Result line' <<<"$out" && grep -q 'id a1' <<<"$out" || fail "ask: $code $out"; ok
grep -q '^tag=a1-1$' "$W/outbox/a1.sent" && grep -q '^app=fake$' "$W/outbox/a1.sent" && [ -f "$W/outbox/a1.done" ] || fail "state files"; ok
[ "$(cat "$W/outbox/a1.attempt")" = 1 ] || fail "attempt counter"; ok
grep -q '^- an item$' "$W/outbox/a1.md" && ! grep -qF '[result:' "$W/outbox/a1.md" && ! grep -qF '[end:' "$W/outbox/a1.md" || fail "saved result: $(cat "$W/outbox/a1.md")"; ok
grep -q 'Public research' "$tmp/typed" && grep -qF '[end:a1-1]' "$tmp/typed" || fail "typed message"; ok
grep -q '^fake read a1-1$' "$tmp/calls" || fail "read arguments"; ok
# order: open, then status (the core's own gate), then send
grep -E '^fake (open|status|send)' "$tmp/calls" | head -n 3 | tr '\n' ' ' | grep -q '^fake open fake status fake send' || fail "open, status, send order: $(cat "$tmp/calls")"; ok
fake ''

# the adapter may add tab-separated key=value fields to the reply line; the core keeps them, with the size of the
# saved result, in outbox/<id>.read, written before .done
fake "read) printf 'reply\tmessages=3\tmessage=Claude, 1 of 3\tmessage=Claude, 3 of 3\n[result:%s]\nl\303\251ger\n[end:%s]\n' \"\$2\" \"\$2\" ;;"
run ask rf1 5 1 <<<"x"
[ "$code" = 0 ] && [ "$(cat "$W/outbox/rf1.md")" = léger ] || fail "reply with fields: $code $out"; ok
[ "$(cat "$W/outbox/rf1.read")" = "$(printf 'messages=3\nmessage=Claude, 1 of 3\nmessage=Claude, 3 of 3\nchars=5\nlines=1')" ] || fail "read record: $(cat "$W/outbox/rf1.read")"; ok
[ ! "$W/outbox/rf1.done" -ot "$W/outbox/rf1.read" ] || fail "read record after .done"; ok
fake "read) printf 'reply\n[result:%s]\nplain\n[end:%s]\n' \"\$2\" \"\$2\" ;;"
run ask rf2 5 1 <<<"x"; [ "$code" = 0 ] && [ "$(cat "$W/outbox/rf2.read")" = "$(printf 'chars=5\nlines=1')" ] || fail "read record without fields: $(cat "$W/outbox/rf2.read")"; ok

# a failed read with fields: exit 7, and the error and the fields go to outbox/<id>.read (Duet: the window went back
# to the bottom after a long scroll that did not reach the start); a waiting answer with fields keeps polling
fake "read) printf 'error:start-too-far\tscroll-steps=40\tscroll-restore=ok\n' ;;"
run ask rf3 5 1 <<<"x"
[ "$code" = 7 ] && [ "$(cat "$W/outbox/rf3.read")" = "$(printf 'error=start-too-far\nscroll-steps=40\nscroll-restore=ok')" ] && grep -q 'next step for error:start-too-far (read)' <<<"$out" || fail "failed read record: $code $out $(cat "$W/outbox/rf3.read" 2>&1)"; ok
fake "read) printf 'waiting:frontmost\tscroll-steps=2\tscroll-restore=stopped\n' ;;"
run ask rf4 2 1 <<<"x"; [ "$code" = 3 ] && grep -q 'last read waiting:frontmost\.' <<<"$out" && [ ! -e "$W/outbox/rf4.read" ] || fail "waiting with fields: $code $out"; ok

# the app reports failure: .failed and exit 1
fake "read) printf 'reply\n[failed:%s]\nCannot do this\n[end:%s]\n' \"\$2\" \"\$2\" ;;"
run ask a3 5 1 <<<"x"; [ "$code" = 1 ] && grep -q 'Cannot do this' "$W/outbox/a3.failed" || fail "failed reply: $code"; ok
# an empty or blank reply is a failure, never a result
fake "read) printf 'reply\n[result:%s]\n   \n\n[end:%s]\n' \"\$2\" \"\$2\" ;;"
run ask e1 5 1 <<<"x"; [ "$code" = 1 ] && grep -q 'reply was empty' "$W/outbox/e1.failed" && [ ! -e "$W/outbox/e1.md" ] || fail "empty reply: $code $out"; ok
fake "read) printf 'reply\n[failed:%s]\n[end:%s]\n' \"\$2\" \"\$2\" ;;"
run ask e2 5 1 <<<"x"; [ "$code" = 1 ] && grep -q 'no reason given' "$W/outbox/e2.failed" || fail "empty failure: $code"; ok

# the core checks the markers itself
check_markers() { # check_markers <id> <body after "reply\n", with \n escapes and %s for the tag> <expect: ok|bad> [verdict]
  fake "read) printf 'reply\n'; printf '%b' '$2' | sed \"s/%s/\$2/g\" ;;"
  run ask "$1" 3 1 <<<"x"
  if [ "$3" = ok ]; then [ "$code" = 0 ] || fail "$1 should pass: $out"
  else [ "$code" = 7 ] && [ ! -e "$W/outbox/$1.md" ] && grep -q "marker check (${4:-}" <<<"$out" || fail "$1 should fail the marker check${4:+ ($4)}: $code $out"; fi
}
check_markers m1 '[result:%s]\nbody\nsee [end:%s] inline\n[end:%s]\n' ok          # an inline end marker is just text
check_markers m2 '[result:%s]\nbody\n[end:%s]\nmore after the end\n' bad    # the end marker must be the last line
check_markers m3 '[result:%s]\npart one\n[end:%s]\npart two\n[end:%s]\n' bad  # a second end marker line
check_markers m4 '[result:other-1]\nbody\n[end:%s]\n' bad                   # another tag's start
check_markers m5 '[result:%s]\nbody without an end\n' bad                    # no end marker
check_markers m6 'preface\n[result:%s]\nbody\n[end:%s]\n' bad               # start marker is not the first line
check_markers m7 '[result:%s]\nbody\n[end:other-1]\nmore\n[end:%s]\n' bad foreign-marker        # another tag's end marker line
check_markers m8 '[result:%s]\nbody\n  [result:m8-0]\n[end:%s]\n' bad foreign-marker            # an earlier attempt's start line
check_markers m9 '[result:%s]\n[file:old-f0-1.md]\nolder\n[end-file:old-f0-1.md]\n[end:%s]\n' bad foreign-marker   # another tag's file section
check_markers m10 '[result:%s]\n[file:x-other-1.png;base64]\n[end:%s]\n' bad foreign-marker      # another tag's image section
check_markers m11 '[result:%s]\n[file:dot-m11-1.png;base64]\niVBO\n[end-file:dot-m11-1.png;base64]\n[end:%s]\n' ok  # this attempt's
check_markers m12 '[result:%s]\nsee [file:x-other-1.md] and [end:other-1] inline\n[end:%s]\n' ok   # inside a sentence: text
# markers are told as save_files tells them: also as a table row, indented, or inside a code fence
check_markers m13 '[result:%s]\n| a |\n| --- |\n| [file:old-f0-1.md] |\nx\n| [end-file:old-f0-1.md] |  |\n[end:%s]\n' bad foreign-marker
check_markers m14 '[result:%s]\n \t| [end:other-1] |\n[end:%s]\n' bad foreign-marker
check_markers m15 '[result:%s]\n    [file:pic-m14-1.png;base64]\n[end:%s]\n' bad foreign-marker   # another attempt (m14), indented
check_markers m16 '[result:%s]\n| [result:%s] |\n[end:%s]\n' bad extra-marker
ok

# no end marker yet: timeout (3) with the last read state; waiting:<reason> also keeps polling
fake "read) echo partial ;;"
run ask a5 2 1 <<<"x"; [ "$code" = 3 ] && grep -q 'last read partial' <<<"$out" || fail "timeout: $code $out"; ok
fake "read) echo waiting:start-not-visible ;;"
run ask a6 2 1 <<<"x"; [ "$code" = 3 ] && grep -q 'last read waiting:start-not-visible' <<<"$out" || fail "waiting reason: $out"; ok
# the old "done" read answer is not accepted
fake "read) printf 'done\nsomething\n' ;;"
run ask a8 3 1 <<<"x"; [ "$code" = 7 ] && [ ! -e "$W/outbox/a8.md" ] || fail "old read format accepted"; ok

# a send error (nothing pressed): exit 2, request kept, reservation released, next step and hint printed
fake "send) echo error:send-button-not-found ;;"
run ask a2 5 1 <<<"x"
[ "$code" = 2 ] && [ -f "$W/inbox/a2.md" ] && [ ! -e "$W/outbox/a2.sent" ] && [ ! -e "$W/outbox/a2.sending" ] || fail "send error state"; ok
grep -q 'next step for error:send-button-not-found' <<<"$out" && grep -q 'post a2 --app fake' <<<"$out" || fail "send error message: $out"; ok
fake ''
run post a2; [ "$code" = 0 ] && grep -q '^tag=a2-2$' "$W/outbox/a2.sent" || fail "repost uses the next attempt: $out $(cat "$W/outbox/a2.sent")"; ok
run post a2; [ "$code" = 2 ] || fail "second post of a sent id accepted"; ok
# an adapter error with no explanation still says which adapter
fake "send) echo error:weird ;; explain) echo '' ;;"
echo x | "$h" new a7 >/dev/null; run post a7
[ "$code" = 2 ] && grep -q 'the fake adapter returned error:weird' <<<"$out" || fail "unexplained error: $out"; ok

# after a press, anything but "sent" is uncertain: recorded as sent, never sent again
for r in uncertain 'garbage' ''; do
  fake "send) echo '$r' ;;"
  id="u$pass"; echo x | "$h" new "$id" >/dev/null
  run post "$id"
  [ "$code" = 5 ] && grep -q '^uncertain=1$' "$W/outbox/$id.sent" && grep -qx "answer=$r" "$W/outbox/$id.sent" && grep -q 'may or may not have gone out' <<<"$out" && grep -q 'Do not send it again' <<<"$out" && grep -q "wait $id 300" <<<"$out" || fail "send answer '$r' should be uncertain (exit 5): $code $out"
  run post "$id"; [ "$code" = 2 ] || fail "uncertain resent"
  ok
done
# an uncertain send: status says so, and retry refuses without --force
grep -q "^$id sent fake (uncertain" <<<"$("$h" status)" || fail "status should show uncertain: $("$h" status | grep "^$id")"; ok
run retry "$id"; [ "$code" = 5 ] && [ -e "$W/outbox/$id.sent" ] && grep -q 'retry '"$id"' --force' <<<"$out" || fail "retry of an uncertain send: $code $out"; ok
run retry "$id" --force; [ "$code" = 0 ] && [ ! -e "$W/outbox/$id.sent" ] && grep -q "$id new" <<<"$out" || fail "retry --force: $code $out"; ok
fake ''

# the core's gate before every send: status must say not frontmost and an empty input
fake "status) printf 'ready\nfrontmost=no\ninput=text\n' ;;"
: > "$tmp/calls"; echo x | "$h" new g1 >/dev/null; run post g1
[ "$code" = 2 ] && ! grep -q '^fake send' "$tmp/calls" && [ ! -e "$W/outbox/g1.sending" ] && grep -q 'input-not-empty' <<<"$out" || fail "gate input: $code $out"; ok
fake "status) echo ready ;;"
: > "$tmp/calls"; echo x | "$h" new g2 >/dev/null; run post g2
[ "$code" = 2 ] && ! grep -q '^fake send' "$tmp/calls" && grep -q 'did not report' <<<"$out" || fail "gate incomplete status: $code $out"; ok
fake "status) echo not-open ;;"
: > "$tmp/calls"; echo x | "$h" new g3 >/dev/null; run post g3
[ "$code" = 2 ] && ! grep -q '^fake send' "$tmp/calls" || fail "gate not-open"; ok
fake "status) n=\$(cat $tmp/n 2>/dev/null || echo 0); echo \$((n + 1)) > $tmp/n; if [ \$n -lt 2 ]; then printf 'ready\nfrontmost=yes\ninput=empty\n'; else printf 'ready\nfrontmost=no\ninput=empty\n'; fi ;;"
: > "$tmp/calls"; echo x | "$h" new b1 >/dev/null
run post b1; [ "$code" = 0 ] && [ "$(cat "$tmp/n")" = 3 ] && [ "$(grep -c '^fake send' "$tmp/calls")" = 1 ] && grep -q 'fake is in use (frontmost); waiting up to' <<<"$out" || fail "gate frontmost wait: $code $out"; ok
fake "status) printf 'ready\nfrontmost=yes\ninput=empty\n' ;;"
: > "$tmp/calls"; echo x | "$h" new b2 >/dev/null
set +e; out=$(HIO_BUSY_WAIT=1 HIO_BUSY_POLL=1 "$h" post b2 2>&1); code=$?; set -e
[ "$code" = 2 ] && grep -q 'stayed in use' <<<"$out" && ! grep -q '^fake send' "$tmp/calls" && [ ! -e "$W/outbox/b2.sent" ] && [ ! -e "$W/outbox/b2.sending" ] || fail "busy timeout: $code $out"; ok
# busy from send itself also waits and goes through the gate again
rm -f "$tmp/n"
fake "send) n=\$(cat $tmp/n 2>/dev/null || echo 0); echo \$((n + 1)) > $tmp/n; if [ \$n -lt 1 ]; then echo busy:frontmost; else echo sent; fi ;;"
: > "$tmp/calls"; echo x | "$h" new b4 >/dev/null
run post b4; [ "$code" = 0 ] && [ "$(grep -c '^fake status' "$tmp/calls")" = 2 ] || fail "busy from send: $code $out"; ok
# only the busy kinds known to be safe to retry are retried (nothing typed is left behind); any other busy
# answer stops at once with nothing recorded as sent
rm -f "$tmp/n"
fake "send) n=\$(cat $tmp/n 2>/dev/null || echo 0); echo \$((n + 1)) > $tmp/n; if [ \$n -lt 1 ]; then echo busy:slow; else echo sent; fi ;;"
echo x | "$h" new b5 >/dev/null
run post b5; [ "$code" = 0 ] && [ "$(cat "$tmp/n")" = 2 ] || fail "busy:slow should be retried: $code $out"; ok
rm -f "$tmp/n"
fake "send) n=\$(cat $tmp/n 2>/dev/null || echo 0); echo \$((n + 1)) > $tmp/n; echo busy:something-new ;;"
echo x | "$h" new b6 >/dev/null
HIO_BUSY_WAIT=2 run post b6; [ "$code" = 2 ] && [ "$(cat "$tmp/n")" = 1 ] && [ ! -e "$W/outbox/b6.sent" ] && [ ! -e "$W/outbox/b6.sending" ] || fail "unknown busy should not be retried: $code $out"; ok
fake "open) n=\$(cat $tmp/m2 2>/dev/null || echo 0); echo \$((n + 1)) > $tmp/m2; echo busy:something-new ;;"
echo x | "$h" new b7 >/dev/null
HIO_BUSY_WAIT=2 run post b7; [ "$code" = 2 ] && [ "$(cat "$tmp/m2")" = 1 ] || fail "unknown busy from open should not be retried: $code $out"; ok
fake ''
# opening also waits while the app is busy
fake "open) n=\$(cat $tmp/m 2>/dev/null || echo 0); echo \$((n + 1)) > $tmp/m; if [ \$n -lt 1 ]; then echo busy:frontmost; else echo opened; fi ;;"
echo x | "$h" new b3 >/dev/null
run post b3; [ "$code" = 0 ] && grep -q 'stays open' <<<"$out" || fail "open busy: $code $out"; ok
# an open error stops before anything is typed
fake "open) echo error:window-state-unknown ;;"
: > "$tmp/calls"; echo x | "$h" new c1 >/dev/null
run post c1; [ "$code" = 2 ] && ! grep -q '^fake send' "$tmp/calls" && [ ! -e "$W/outbox/c1.sending" ] || fail "sent without a window"; ok
fake ''

# a reservation held by another sender blocks posting
echo x | "$h" new s2 >/dev/null; mkdir "$W/outbox/s2.sending"
run post s2; [ "$code" = 2 ] && grep -q 'state sending' <<<"$out" || fail "reservation"; ok

# retry: every attempt gets a new tag from the counter, quick retries never collide, old replies are never read
fake "read) case \"\$2\" in r1-3) printf 'reply\n[result:%s]\nthird attempt\n[end:%s]\n' \"\$2\" \"\$2\" ;; r1-*) printf 'reply\n[result:%s]\nold attempt\n[end:%s]\n' \"\$2\" \"\$2\" ;; *) echo waiting ;; esac ;;"
echo x | "$h" new r1 >/dev/null
run post r1; grep -q '^tag=r1-1$' "$W/outbox/r1.sent" || fail "first tag"; ok
grep -q 'r1 new' <<<"$("$h" retry r1)" && [ -f "$W/outbox/r1.sent.attempt-1" ] || fail "retry archive name"; ok
run post r1; "$h" retry r1 >/dev/null; run post r1    # two retries within the same second
grep -q '^tag=r1-3$' "$W/outbox/r1.sent" && [ -f "$W/outbox/r1.sent.attempt-2" ] || fail "quick retries: $(echo "$W"/outbox/r1.*)"; ok
: > "$tmp/calls"; run wait r1 5 1; grep -q 'third attempt' <<<"$out" || fail "wait read: $out"; ok
if grep -qE 'read r1-[12]$' "$tmp/calls"; then fail "read an old tag"; fi; ok
echo 'x' > "$W/outbox/r1.attempt"; run prompt r1; [ "$code" = 2 ] || fail "bad attempt file accepted"; echo 3 > "$W/outbox/r1.attempt"; ok

# a read error after the send: exit 7, nothing saved, the id stays sent, and the message points to wait and the
# user, never to sending the request again (the app already did the work)
fake "read) echo error:end-not-last ;;"
run ask s9 5 1 <<<"x"
[ "$code" = 7 ] && [ ! -e "$W/outbox/s9.md" ] && [ "$("$h" status | grep '^s9 ')" = "s9 sent fake" ] || fail "read error: $code $out"; ok
grep -q 'next step for error:end-not-last (read)' <<<"$out" && grep -q 'already sent' <<<"$out" && grep -q 'Do not post it again' <<<"$out" && grep -q 'wait s9' <<<"$out" || fail "read error message: $out"; ok
if grep -qE 'retry s9|post s9' <<<"$out"; then fail "a read error should not suggest sending again: $out"; fi; ok
run wait s9 2 1; [ "$code" = 7 ] || fail "wait after a read error: $code $out"; ok
fake ''
run wait s9 2 1; [ "$code" = 3 ] || fail "wait again once the reply is readable: $code $out"; ok
# an app error while reading (for example the window closed) is exit 7 too: the request is already out
fake "read) echo error:channel-window-not-found ;;"
run ask s8 5 1 <<<"x"; [ "$code" = 7 ] && grep -q 'wait s8' <<<"$out" && grep -q 'next step for error:channel-window-not-found (read)' <<<"$out" || fail "app error while reading: $code $out"; ok
fake ''

# only bundled adapters: no setting, symlink, or odd name can load another one
mkdir -p "$tmp/outside/evil"; printf '#!/bin/sh\necho sent\n' > "$tmp/outside/evil/adapter.sh"; chmod +x "$tmp/outside/evil/adapter.sh"
echo x | "$h" new x1 >/dev/null
set +e; out=$(HIO_ADAPTER_DIR="$tmp/outside" "$h" post x1 --app evil 2>&1); code=$?; set -e
[ "$code" = 2 ] && grep -q 'unknown app "evil"' <<<"$out" || fail "adapter dir setting honoured: $out"; ok
ln -s "$tmp/outside/evil" "$A/evil"
run post x1 --app evil; [ "$code" = 2 ] && grep -q 'unknown app' <<<"$out" || fail "symlinked adapter folder loaded"; ok
rm "$A/evil"; mkdir "$A/evil"; ln -s "$tmp/outside/evil/adapter.sh" "$A/evil/adapter.sh"
run post x1 --app evil; [ "$code" = 2 ] && grep -q 'unknown app' <<<"$out" || fail "symlinked adapter.sh loaded"; ok
rm -r "$A/evil"; fake Upper ''
run post x1 --app Upper; [ "$code" = 2 ] && grep -q 'unknown app' <<<"$out" || fail "uppercase name loaded"; ok
rm -r "$A/Upper"
run post x1 --app '../x'; [ "$code" = 2 ] && grep -q 'unknown app' <<<"$out" || fail "path as app"; ok

# --app picks the adapter (before or after the command); wait uses the app recorded at send time
fake other ''
echo x | "$h" new p1 >/dev/null; : > "$tmp/calls"
run post p1 --app other; [ "$code" = 0 ] && grep -q '^app=other$' "$W/outbox/p1.sent" && grep -q '^other send' "$tmp/calls" || fail "--app after: $out"; ok
echo x | "$h" new p2 >/dev/null
run --app=other post p2; [ "$code" = 0 ] && grep -q '^app=other$' "$W/outbox/p2.sent" || fail "--app= before"; ok
: > "$tmp/calls"; run wait p1 1 1
grep -q '^other read p1-1$' "$tmp/calls" && ! grep -q '^fake read' "$tmp/calls" || fail "wait used the wrong app: $(cat "$tmp/calls")"; ok
run post p1 --app nope; [ "$code" = 2 ] && grep -q 'unknown app "nope". Available:' <<<"$out" || fail "unknown app: $out"; ok
# an adapter that is not implemented stops before anything is typed
fake later "template) echo error:not-implemented ;; explain) echo 'Later is not implemented yet.' ;;"
echo x | "$h" new l1 >/dev/null
run post l1 --app later; [ "$code" = 2 ] && grep -q 'not implemented yet' <<<"$out" && [ ! -e "$W/outbox/l1.sending" ] && [ ! -e "$W/outbox/l1.sent" ] || fail "not implemented: $out"; ok

# .done without a result: exit 4, then retry
echo x | "$h" new t4 >/dev/null; touch "$W/outbox/t4.done"
run wait t4 5 1; [ "$code" = 4 ] || fail "done without result: $code"; ok
# the app already finished the work: the message points to the outbox and the user, never to sending again
grep -q 'Do not send it again' <<<"$out" && grep -q "$W/outbox" <<<"$out" && ! grep -qE 'retry t4|post t4' <<<"$out" || fail "done without result message: $out"; ok
grep -q 't4 new' <<<"$("$h" retry t4)" || fail "retry after done"; ok
run wait t4 1 1; [ "$code" = 2 ] && grep -q 'post t4' <<<"$out" || fail "wait on an unsent id"; ok

# an interval longer than the limit still ends near the limit
echo x | "$h" new t5 >/dev/null; run post t5
s0=$(date +%s); run wait t5 2 60; [ "$code" = 3 ] && [ $(( $(date +%s) - s0 )) -lt 10 ] || fail "limit"; ok

# settings: what runs as osascript, and test-only knobs, never come from the config file
fake "about) echo \"osa=\${HIO_OSASCRIPT:-unset} poll=\${HIO_BUSY_POLL:-unset}\" ;;"
printf '%s\n' "HIO_OSASCRIPT=$tmp/evil" "HIO_BUSY_POLL=99" > "$tmp/config3"
set +e; out=$(env -u HIO_BUSY_POLL HIO_CONFIG="$tmp/config3" "$h" check 2>&1); set -e
grep -q 'osa=unset poll=unset' <<<"$out" || fail "config set osascript or a test knob: $out"; ok
# settings: the config file is read, never run; the environment wins; values reach the adapter
fake "about) echo \"channel=\${HIO_FAKE_CHANNEL:-unset}\" ;;"
printf '%s\n' "HIO_FAKE_CHANNEL=\"from-config\"" "HIO_WORKDIR=$tmp/work" "\$(touch $tmp/pwned)" "NOT_OURS=1" > "$tmp/config"
set +e; out=$(HIO_CONFIG="$tmp/config" "$h" check 2>&1); set -e
grep -q 'channel=from-config' <<<"$out" || fail "config value: $out"; ok
[ ! -e "$tmp/pwned" ] || fail "config file was executed"; ok
set +e; out=$(HIO_FAKE_CHANNEL=from-env HIO_CONFIG="$tmp/config" "$h" check 2>&1); set -e
grep -q 'channel=from-env' <<<"$out" || fail "environment should win"; ok
printf 'HIO_APP=other\n' > "$tmp/config2"; : > "$tmp/calls"
set +e; env -u HIO_APP HIO_CONFIG="$tmp/config2" "$h" open >/dev/null 2>&1; set -e
grep -q '^other open' "$tmp/calls" || fail "default app from config"; ok
fake ''

# setup checks (preflight): check shows every line; a failure stops every command before anything is sent
run check; [ "$code" = 0 ] && grep -q 'ok    macos' <<<"$out" && grep -q 'app: fake (Fake app)' <<<"$out" && grep -q 'ready: nothing to set up' <<<"$out" || fail "check: $out"; ok
run setup; [ "$code" = 0 ] || fail "setup alias"; ok
fake "preflight) printf 'ok macos\nfail running Open the app.\nok tabbing\nfail channel Create the channel.\n' ;;"
run check; [ "$code" = 6 ] && grep -q 'todo  running' <<<"$out" || fail "check with failures: $code $out"; ok
# the guide lists only the missing steps, numbered, in the adapter's order
grep -q '1. Open the app.' <<<"$out" && grep -q '2. Create the channel.' <<<"$out" && ! grep -q '3\.' <<<"$out" \
  && [ "$(grep -n 'Open the app' <<<"$out" | cut -d: -f1)" -lt "$(grep -n 'Create the channel' <<<"$out" | cut -d: -f1)" ] || fail "guide order: $out"; ok
inbox_count() { find "$W/inbox" -type f | wc -l | tr -d ' '; }
for c in "ask pf1 3 1" "post t1" "open" "wait t5 1 1"; do
  : > "$tmp/calls"; n_in=$(inbox_count); read -ra cmd <<<"$c"
  set +e; out=$(echo x | "$h" "${cmd[@]}" 2>&1); code=$?; set -e
  [ "$code" = 6 ] && grep -q 'nothing was sent' <<<"$out" && ! grep -qE '^fake (open|status|send|read|template)' "$tmp/calls" && [ "$(inbox_count)" = "$n_in" ] \
    || fail "$c with setup missing: $code $out $(cat "$tmp/calls")"
done; ok
[ ! -e "$W/inbox/pf1.md" ] || fail "ask saved a request although setup is missing"; ok
# wait on a finished id needs no setup (nothing is read from the app)
run wait a1 1 1; [ "$code" = 0 ] || fail "wait on a done id should not need setup: $code"; ok
# an adapter error result is not a setup check
fake "preflight) echo error:not-implemented ;; explain) echo 'not implemented here' ;;"
run check; [ "$code" = 2 ] && grep -q 'not implemented here' <<<"$out" || fail "preflight error: $code $out"; ok
# cache: a full pass is remembered, so the next command does not check again ...
fake ''
rm -f "$W/.preflight-fake"; run check
: > "$tmp/calls"; echo x | "$h" new c2 >/dev/null; run post c2
[ "$code" = 0 ] && ! grep -q '^fake preflight' "$tmp/calls" || fail "cached pass not used: $(cat "$tmp/calls")"; ok
# ... but changed app settings, a zero TTL, a different version, or an app error check again
: > "$tmp/calls"; echo x | "$h" new c3 >/dev/null
set +e; HIO_FAKE_CHANNEL=other "$h" post c3 >/dev/null 2>&1; set -e
grep -q '^fake preflight' "$tmp/calls" || fail "changed setting did not check again"; ok
: > "$tmp/calls"; echo x | "$h" new c4 >/dev/null
set +e; HIO_PREFLIGHT_TTL=0 "$h" post c4 >/dev/null 2>&1; set -e
grep -q '^fake preflight' "$tmp/calls" || fail "TTL 0 did not check again"; ok
run check; sed -i.bak '1s/^[^ ]*/0.0.0/' "$W/.preflight-fake"; : > "$tmp/calls"; echo x | "$h" new c5 >/dev/null; run post c5
grep -q '^fake preflight' "$tmp/calls" || fail "a different version did not check again"; ok
run check; fake "send) echo error:send-button-not-found ;;"; echo x | "$h" new c6 >/dev/null; run post c6
[ "$code" = 2 ] && [ ! -e "$W/.preflight-fake" ] || fail "an app error should forget the cached pass"; ok
fake '' 
fake ''

# files in the reply: text files of this attempt's tag are saved to outbox/<id>/, never over an existing file;
# other names, unclosed sections, and attachments are listed; sections leave the result
fake "read) printf 'reply\n'; sed \"s/TAG/\$2/g\" $tmp/reply.txt ;;"
cat > "$tmp/reply.txt" <<'EOF'
[result:TAG]
Here are the files.

[file:weather-TAG.md]

# Weather APIs

| API | Key |
| --- | --- |
| Open-Meteo | no |
| [end-file:weather-TAG.md] |  |

[file:data-TAG.csv]

```
api,limit
open-meteo,10000
```

[end-file:data-TAG.csv]

[file:../escape-TAG.md]
x
[end-file:../escape-TAG.md]

[attachment:chart-TAG.png]

[end:TAG]
EOF
run ask f1 5 1 <<<"Make two files"
[ "$code" = 0 ] || fail "files ask: $code $out"; ok
printf '# Weather APIs\n\n| API | Key |\n| --- | --- |\n| Open-Meteo | no |\n' | cmp -s - "$W/outbox/f1/weather-f1-1.md" || fail "md file: $(cat "$W/outbox/f1/weather-f1-1.md")"; ok
printf 'api,limit\nopen-meteo,10000\n' | cmp -s - "$W/outbox/f1/data-f1-1.csv" || fail "csv file (fence kept?): $(cat "$W/outbox/f1/data-f1-1.csv")"; ok
[ "$(ls "$W/outbox/f1")" = "$(printf 'data-f1-1.csv\nweather-f1-1.md')" ] && [ ! -e "$W/outbox/escape-f1-1.md" ] || fail "only this tag's files: $(ls -R "$W/outbox")"; ok
r="$W/outbox/f1.md"
grep -q '^Here are the files.$' "$r" && ! grep -qF '[file:weather' "$r" && ! grep -q 'open-meteo,10000' "$r" && ! grep -qF '[attachment:' "$r" || fail "sections left the result: $(cat "$r")"; ok
grep -q "^- saved: $W/outbox/f1/weather-f1-1.md (" "$r" && grep -q "^- saved: $W/outbox/f1/data-f1-1.csv (27 bytes)$" "$r" &&
  grep -q '^- not saved: ../escape-f1-1.md is not' "$r" &&
  grep -q '^- not received: chart-f1-1.png was attached' "$r" || fail "files list: $(cat "$r")"; ok
# the same inside a code fence: another attempt's section there is refused, and this attempt's sections written as a
# table row, indented, or inside a fence are saved
cat > "$tmp/reply.txt" <<'EOF'
[result:TAG]
```
[file:old-f0-1.md]
older attempt
[end-file:old-f0-1.md]
```
[end:TAG]
EOF
run ask fx2 5 1 <<<"x"
[ "$code" = 7 ] && grep -q 'foreign-marker' <<<"$out" && [ ! -e "$W/outbox/fx2.md" ] && [ ! -e "$W/outbox/fx2" ] || fail "another attempt's section in a fence: $code $out"; ok
cat > "$tmp/reply.txt" <<'EOF'
[result:TAG]
| [file:row-TAG.md] |
row file
| [end-file:row-TAG.md] |  |

    [file:indent-TAG.csv]
a,b
    [end-file:indent-TAG.csv]

```
[file:fence-TAG.md]
fenced file
[end-file:fence-TAG.md]
```
[end:TAG]
EOF
run ask fx3 5 1 <<<"x"
[ "$code" = 0 ] && [ "$(cat "$W/outbox/fx3/row-fx3-1.md")" = "row file" ] && [ "$(cat "$W/outbox/fx3/indent-fx3-1.csv")" = "a,b" ] &&
  [ "$(cat "$W/outbox/fx3/fence-fx3-1.md")" = "fenced file" ] || fail "this attempt's sections as a row, indented, in a fence: $code $out $(ls -R "$W/outbox/fx3" 2>&1)"; ok
# an existing file is kept, a second file with the same name is not saved, an unclosed section stays as text
mkdir -p "$W/outbox/f2"; echo keep > "$W/outbox/f2/a-f2-1.md"
cat > "$tmp/reply.txt" <<'EOF'
[result:TAG]
[file:a-TAG.md]
new
[end-file:a-TAG.md]
[file:b-TAG.csv]
first
[end-file:b-TAG.csv]
[file:b-TAG.csv]
second
[end-file:b-TAG.csv]
[file:c-TAG.md]
never closed
[end:TAG]
EOF
run ask f2 5 1 <<<"x"
[ "$code" = 0 ] && [ "$(cat "$W/outbox/f2/a-f2-1.md")" = keep ] && [ "$(cat "$W/outbox/f2/b-f2-1.csv")" = first ] && [ ! -e "$W/outbox/f2/c-f2-1.md" ] || fail "conflicts: $code $(ls "$W/outbox/f2")"; ok
r="$W/outbox/f2.md"
grep -q "already exists and was kept" "$r" && grep -q 'two files named b-f2-1.csv' "$r" && grep -q '^- not saved: c-f2-1.md has no' "$r" && grep -q '^never closed$' "$r" || fail "conflict list: $(cat "$r")"; ok
# images as text: an SVG is saved as it is (with a warning for scripts and external references); a small PNG or JPEG
# comes as base64 and is saved only if it decodes, carries the right signature, and fits HIO_MAX_IMAGE_BYTES
big=$({ printf '\211PNG\r\n\032\n'; head -c 200 /dev/zero; } | base64 | tr -d '\n')
png='iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=='
cat > "$tmp/reply.txt" <<EOF
[result:TAG]
[file:bars-TAG.svg]
<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect width="3" height="9"/></svg>
[end-file:bars-TAG.svg]
[file:risky-TAG.svg]
<svg xmlns="http://www.w3.org/2000/svg"><image href="https://example.com/a.png"/></svg>
[end-file:risky-TAG.svg]
[file:dot-TAG.png;base64]

${png:0:40}
${png:40}

[end-file:dot-TAG.png;base64]
[file:fake-TAG.jpg;base64]
$png
[end-file:fake-TAG.jpg;base64]
[file:bad-TAG.png;base64]
not*base64
[end-file:bad-TAG.png;base64]
[file:big-TAG.png;base64]
$big
[end-file:big-TAG.png;base64]
[file:enc-TAG.svg;base64]
$(printf '<?xml version="1.0"?>\n<svg xmlns="http://www.w3.org/2000/svg"/>\n' | base64 | tr -d '\n')
[end-file:enc-TAG.svg;base64]
[file:notsvg-TAG.svg;base64]
$png
[end-file:notsvg-TAG.svg;base64]
[end:TAG]
EOF
HIO_MAX_IMAGE_BYTES=100 run ask img1 5 1 <<<"x"
[ "$code" = 0 ] || fail "images ask: $code $out"; ok
r="$W/outbox/img1.md"
grep -qF '<rect width="3" height="9"/>' "$W/outbox/img1/bars-img1-1.svg" && grep -q '^- saved: .*/bars-img1-1.svg ([0-9]* bytes)$' "$r" || fail "svg: $(cat "$r")"; ok
[ -f "$W/outbox/img1/risky-img1-1.svg" ] && grep -q 'risky-img1-1.svg (.*warning: it contains an external href or src. Do not open it in a browser; check it in an image viewer first$' "$r" || fail "svg warning: $(cat "$r")"; ok
printf '%s' "$png" | base64 --decode | cmp -s - "$W/outbox/img1/dot-img1-1.png" && grep -q '^- saved: .*/dot-img1-1.png (70 bytes)$' "$r" || fail "png: $(cat "$r")"; ok
[ ! -e "$W/outbox/img1/fake-img1-1.jpg" ] && grep -q '^- not saved: fake-img1-1.jpg does not start with the JPEG signature$' "$r" || fail "signature: $(cat "$r")"; ok
[ ! -e "$W/outbox/img1/bad-img1-1.png" ] && grep -q '^- not saved: bad-img1-1.png is not valid base64$' "$r" || fail "invalid base64: $(cat "$r")"; ok
[ ! -e "$W/outbox/img1/big-img1-1.png" ] && grep -q '^- not saved: big-img1-1.png is too large (more than 100 bytes)' "$r" || fail "size limit: $(cat "$r")"; ok
grep -q '^<svg xmlns' "$W/outbox/img1/enc-img1-1.svg" && grep -q '^- saved: .*/enc-img1-1.svg ([0-9]* bytes)$' "$r" || fail "base64 svg: $(cat "$r")"; ok
[ ! -e "$W/outbox/img1/notsvg-img1-1.svg" ] && grep -q '^- not saved: notsvg-img1-1.svg does not start with an <svg' "$r" || fail "svg check: $(cat "$r")"; ok
! grep -qF 'dot-img1-1.png;base64' "$r" || fail "image section left in the result: $(cat "$r")"; ok
# an SVG warning sees through entities, case, and line breaks; fragments and embedded raster data: URLs are fine
svgcase() { # svgcase <name> <svg text> <expected warning part, or "none">
  printf '[result:TAG]\n[file:%s-TAG.svg]\n%s\n[end-file:%s-TAG.svg]\n[end:TAG]\n' "$1" "$2" "$1" > "$tmp/reply.txt"
  run ask "sv-$1" 5 1 <<<"x"
  local line; line=$(grep "/$1-sv-$1-1.svg (" "$W/outbox/sv-$1.md") || fail "svg $1 not saved: $(cat "$W/outbox/sv-$1.md")"
  if [ "$3" = none ]; then grep -qv 'warning' <<<"$line" || fail "svg $1 false warning: $line"
  else grep -qF "warning: it contains $3" <<<"$line" || fail "svg $1: want $3, got: $line"; fi
}
svgcase hex '<svg><image href="&#x68;ttps://e.example/a.png"/></svg>' 'an external href or src'
svgcase dec '<svg><image href="&#104;ttps://e.example/a.png"/></svg>' 'an external href or src'
svgcase amp '<svg><image href="&amp;#x68;ttps://e.example/a.png"/></svg>' 'an external href or src'
svgcase upper '<SVG><IMAGE XLINK:HREF="//e.example/a.png"/></SVG>' 'an external href or src'
svgcase js '<svg><a href="java&#9;script&colon;alert(1)">x</a></svg>' 'an external href or src'
svgcase rel '<svg><image src="a.png"/></svg>' 'an external href or src'
svgcase datahtml '<svg><a href="data:text/html,x">x</a></svg>' 'an external href or src'
svgcase onload '<svg OnLoad="x()"></svg>' 'an event handler'
svgcase script '<svg><ScRiPt>x</script></svg>' 'a script'
svgcase url '<svg><rect style="fill:url( &quot;https://e.example/p&quot;)"/></svg>' 'an external url()'
svgcase import '<svg><style>@import "x.css";</style></svg>' '@import'
svgcase fo '<svg><foreignObject><iframe src="#x"></iframe></foreignObject></svg>' '<foreignobject>, <iframe>'
svgcase embed '<svg><embed/><object></object></svg>' '<embed>, <object>'
svgcase clean '<svg><defs><linearGradient id="g"/></defs><rect fill="url(#g)"/><use href="#g"/><image href="data:image/png;base64,iVBO"/></svg>' none

# an id never leads out of inbox/ or outbox/: no ".", "..", leading dot, or slash, in any command
for bad in . .. .hidden a/b ../x; do
  run ask "$bad" 5 1 <<<"x"; [ "$code" = 2 ] && grep -q 'may not start with' <<<"$out" || fail "ask accepted id '$bad': $code $out"; ok
done
for c in post wait retry prompt; do run "$c" ..; [ "$code" = 2 ] || fail "$c accepted id ..: $code $out"; ok; done
[ ! -e "$W/inbox/..md" ] && [ ! -e "$W/outbox/..md" ] && [ ! -e "$W/inbox/.hidden.md" ] && [ -z "$(find "$W" -name '*.done' -path '*/.*')" ] || fail "a dot id left files"; ok
# outbox/<id> that is a link to somewhere else is never written through
mkdir "$tmp/elsewhere"; ln -s "$tmp/elsewhere" "$W/outbox/ln1"
printf '[result:TAG]\n[file:a-TAG.md]\nx\n[end-file:a-TAG.md]\n[end:TAG]\n' > "$tmp/reply.txt"
run ask ln1 5 1 <<<"x"
[ -z "$(ls "$tmp/elsewhere")" ] && grep -q "^- not saved: $W/outbox/ln1 is not a folder inside" "$W/outbox/ln1.md" && [ -L "$W/outbox/ln1" ] || fail "linked outbox folder: $(cat "$W/outbox/ln1.md")"; ok

# base64 size: decoded at most HIO_MAX_IMAGE_BYTES; a longer section is dropped while it is read, so the
# decoder never sees more than the longest allowed base64 (here (100 + 2) / 3 * 4 + 4 = 140 characters)
mkdir "$tmp/bin"; real64=$(command -v base64)
printf '#!/bin/sh\ntee "%s/b64.in" | "%s" "$@"\n' "$tmp" "$real64" > "$tmp/bin/base64"; chmod +x "$tmp/bin/base64"
pngof() { { printf '\211PNG\r\n\032\n'; head -c $(( $1 - 8 )) /dev/zero; } | "$real64" | tr -d '\n'; }
sizecase() { # sizecase <id> <base64 text> <saved|too large> [lines]
  { printf '[result:TAG]\n[file:s-TAG.png;base64]\n'; if [ -n "${4:-}" ]; then fold -w 76 <<<"$2"; else printf '%s\n' "$2"; fi
    printf '[end-file:s-TAG.png;base64]\n[end:TAG]\n'; } > "$tmp/reply.txt"
  rm -f "$tmp/b64.in"
  PATH="$tmp/bin:$PATH" HIO_MAX_IMAGE_BYTES=100 run ask "$1" 30 1 <<<"x"
  [ "$code" = 0 ] && grep -q "s-$1-1.png.*$3" <<<"$(sed 's/(.*bytes)/saved/' "$W/outbox/$1.md")" || fail "size $1: $code $(cat "$W/outbox/$1.md")"; ok
  [ ! -e "$tmp/b64.in" ] || [ "$(wc -c < "$tmp/b64.in")" -le 140 ] || fail "size $1: the decoder got $(wc -c < "$tmp/b64.in") bytes"; ok
}
sizecase z100 "$(pngof 100)" saved
sizecase z101 "$(pngof 101)" 'too large'
sizecase z103 "$(pngof 103)" 'too large'
sizecase z200 "$(pngof 200)" 'too large'
huge=$(head -c 3000000 /dev/zero | "$real64" | tr -d '\n')
sizecase zhuge "$huge" 'too large'
sizecase zhugel "$huge" 'too large' lines
grep -q 'dropped while reading' "$W/outbox/zhugel.md" && [ ! -e "$tmp/b64.in" ] || fail "a huge section reached the decoder"; ok
# padding only at the end
printf '[result:TAG]\n[file:p-TAG.png;base64]\nAA==\nAAAA\n[end-file:p-TAG.png;base64]\n[end:TAG]\n' > "$tmp/reply.txt"
run ask pad1 5 1 <<<"x"; grep -q '^- not saved: p-pad1-1.png is not valid base64$' "$W/outbox/pad1.md" || fail "padding: $(cat "$W/outbox/pad1.md")"; ok

# a reply without sections is saved as it is, with no folder and no list
printf '[result:TAG]\nplain answer\n[end:TAG]\n' > "$tmp/reply.txt"
run ask f3 5 1 <<<"x"
[ "$(cat "$W/outbox/f3.md")" = "plain answer" ] && [ ! -e "$W/outbox/f3" ] || fail "no sections: $(cat "$W/outbox/f3.md")"; ok
fake ''

# help lists the bundled adapters (the real ones too); status lists requests with their app
help=$("$h" help); grep -q 'other: Fake app' <<<"$help" && grep -q '  duet: ' <<<"$help" || fail "help apps"; ok
grep -q '^a1 done fake$' <<<"$("$h" status)" || fail "status"; ok

# list items as Duet shows them become Markdown (Duet puts a space after a number), but not inside a code fence
fake "read) printf 'reply\\n[result:%s]\\n# Title\\n\\t1. \\tfirst\\n\\t2.\\tsecond\\n\\t\\342\\200\\242\\tdot\\n\\140\\140\\140\\n\\t1. \\tcode stays\\n\\t\\342\\200\\242\\tcode stays\\n\\140\\140\\140\\n\\t3. \\tthird\\n[end:%s]\\n' \"\$2\" \"\$2\" ;;"
run ask lists1 10 1 <<<"Lists"
want=$(printf '%s\n' '# Title' '1. first' '2. second' '- dot' '```' $'\t1. \tcode stays' $'\t\342\200\242\tcode stays' '```' '3. third')
[ "$code" = 0 ] && [ "$(sed '/^$/d' "$W/outbox/lists1.md")" = "$want" ] || fail "lists: $code $(cat "$W/outbox/lists1.md" 2>/dev/null) $out"; ok

# fences close as in CommonMark: same character, at least as long, nothing after it. A ``` line inside a ```` fence and
# a ``` line inside a ~~~ fence do not close it, so the list-like code lines after them stay as they are.
printf '%s\n' '[result:TAG]' '````' '```markdown' $'\t1. \tcode one' '```' $'\t2. \tcode two' '````' $'\t1. \tafter four' \
  '~~~' '```' $'\t1. \ttilde code' '~~~~' $'\t2. \tafter tilde' '```js' $'\t\342\200\242\tjs code' '``` ' $'\t\342\200\242\tafter js' '[end:TAG]' > "$tmp/fences"
fake "read) printf 'reply\\n'; sed \"s/TAG/\$2/g\" $tmp/fences ;;"
run ask fences1 10 1 <<<"Fences"
want=$(printf '%s\n' '````' '```markdown' $'\t1. \tcode one' '```' $'\t2. \tcode two' '````' '1. after four' \
  '~~~' '```' $'\t1. \ttilde code' '~~~~' '2. after tilde' '```js' $'\t\342\200\242\tjs code' '```' '- after js')
[ "$code" = 0 ] && [ "$(sed '/^$/d' "$W/outbox/fences1.md")" = "$want" ] || fail "fences: $code $(cat "$W/outbox/fences1.md" 2>/dev/null) $out"; ok

# a fence indented with a tab (Duet indents a code block inside a list item that way) is still a fence
printf '%s\n' '[result:TAG]' $'\t```' $'\t1. \tinside' $'\t```' $'\t2. \tafter' '[end:TAG]' > "$tmp/tabfence"
fake "read) printf 'reply\\n'; sed \"s/TAG/\$2/g\" $tmp/tabfence ;;"
run ask tabfence1 10 1 <<<"Tab fence"
want=$(printf '%s\n' $'\t```' $'\t1. \tinside' $'\t```' '2. after')
[ "$code" = 0 ] && [ "$(sed '/^$/d' "$W/outbox/tabfence1.md")" = "$want" ] || fail "tab-indented fence: $code $(cat "$W/outbox/tabfence1.md" 2>/dev/null) $out"; ok

echo "core: all $pass checks passed"

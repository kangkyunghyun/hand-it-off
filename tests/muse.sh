#!/usr/bin/env bash
# Tests for the Muse adapter's shell part with a fake osascript (never touches Muse), and one ask through the core.
# shellcheck disable=SC2015  # "test && test || fail" is intended: fail exits
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
a="$repo/adapters/muse/adapter.sh"
h="$repo/bin/hio"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export HIO_OSASCRIPT="$tmp/osa" HIO_OSA_TIMEOUT=3
unset HIO_MUSE_MAIN_CHAT HAND_IT_OFF_MUSE_MAIN_CHAT
pass=0
ok() { pass=$((pass + 1)); }
fail() { echo "FAIL: $*" >&2; exit 1; }
osa() { # osa <case body>: fake osascript; $c is the muse.js command, the rest are its arguments
  cat > "$tmp/osa" <<EOF2
#!/bin/sh
shift 3   # -l JavaScript <path to muse.js>
c=\$1; shift
echo "\$c \$*" >> "$tmp/calls"
case \$c in
$1
esac
EOF2
  chmod +x "$tmp/osa"
}

# Off unless HIO_MUSE_MAIN_CHAT=yes: nothing runs, every command says so, and preflight explains why
: > "$tmp/calls"; osa 'status) printf "ready\nfrontmost=no\ninput=empty\n" ;; send) echo sent ;; read) echo waiting ;;'
for c in status open send read; do
  [ "$("$a" "$c" x)" = error:main-chat-off ] || fail "$c should refuse while off"; ok
done
[ ! -s "$tmp/calls" ] || fail "the app was touched while off: $(cat "$tmp/calls")"; ok
"$a" preflight | grep -q '^fail main-chat .*HIO_MUSE_MAIN_CHAT=yes' || fail "preflight while off"; ok
"$a" explain error:main-chat-off | grep -q 'HIO_MUSE_MAIN_CHAT=yes' || fail "explain main-chat-off"; ok
for v in no 1 true YES Yes on ' yes' 'yes ' ''; do
  [ "$(HIO_MUSE_MAIN_CHAT="$v" "$a" status)" = error:main-chat-off ] || fail "HIO_MUSE_MAIN_CHAT='$v' must leave it off"; ok
  [ "$(HIO_MUSE_MAIN_CHAT="$v" "$a" send x)" = error:main-chat-off ] || fail "send with HIO_MUSE_MAIN_CHAT='$v'"; ok
  HIO_MUSE_MAIN_CHAT="$v" "$a" preflight | grep -q '^fail main-chat ' || fail "preflight with HIO_MUSE_MAIN_CHAT='$v'"; ok
done
[ ! -s "$tmp/calls" ] || fail "the app was touched while off: $(cat "$tmp/calls")"; ok
"$a" about | grep -q 'off until HIO_MUSE_MAIN_CHAT=yes' || fail "about while off"; ok

export HIO_MUSE_MAIN_CHAT=yes
# muse.js output -> interface result code
for m in "status|ready|ready" "status|busy:slow|busy:slow" "status|error:no-window|error:no-window" \
         "send|sent|sent" "send|busy:frontmost|busy:frontmost" "send|busy:user-active|busy:slow" "send|busy:slow|busy:slow" \
         "send|error:input-not-empty|error:input-not-empty" "send|error:paste-failed|error:paste-failed" \
         "send|uncertain:input-not-cleared|uncertain:input-not-cleared" "send|osascript is not allowed assistive access. (-25211)|error:accessibility" \
         "send|something odd|error:unexpected" "read|waiting|waiting" "read|partial|partial" "read|error:reply-split|error:reply-split" \
         "read|error:duplicate-tag	messages=2|error:duplicate-tag	messages=2"; do
  IFS='|' read -r cmd raw want <<<"$m"
  osa "$cmd) printf '%s\n' \"$raw\" ;; trusted) echo trusted ;;"
  got=$("$a" "$cmd" x | head -n 1)
  [ "$got" = "$want" ] || fail "$cmd '$raw' -> '$got', want '$want'"; ok
done
# every error and busy answer has an explanation
for c in busy:slow busy:frontmost error:main-chat-off error:accessibility error:app-not-running error:no-window error:input-not-found \
         error:input-not-unique error:input-not-empty error:input-unreadable error:activate-failed error:focus-not-input error:paste-failed \
         error:input-changed error:clipboard-unsaveable error:clipboard-changed error:clipboard-write-failed error:clipboard-not-restored error:paste-failed-not-cleared error:input-changed-not-cleared \
         error:user-active-not-cleared error:slow-not-cleared error:message-unreadable error:script-error error:timeout \
         error:duplicate-tag error:reply-split error:end-not-last error:reply-too-large error:reader-missing error:unexpected; do
  [ -n "$("$a" explain "$c")" ] || fail "no explanation for $c"; ok
  [ -n "$("$a" explain "$c" read)" ] || fail "no read explanation for $c"; ok
done
"$a" explain error:no-window read | grep -q 'do not send it again' || fail "a read error must say not to send again"; ok

# arguments: bundle id, message file, a press marker file, the time limit
: > "$tmp/calls"; osa 'send) echo sent ;;'; "$a" send /tmp/msg >/dev/null
grep -qE '^send com.meta.endo /tmp/msg /.+ 3 real /.+/adapters/muse$' "$tmp/calls" || fail "send arguments: $(cat "$tmp/calls")"; ok
: > "$tmp/calls"; HIO_MUSE_DRY_RUN=1 "$a" send /tmp/msg >/dev/null
grep -qE ' 3 dry /.+/adapters/muse$' "$tmp/calls" || fail "dry-run arguments: $(cat "$tmp/calls")"; ok
# record lines after sent are passed on; anything else is not
osa "send) printf 'sent\nby=input-cleared\nclipboard=restored\nfront=restored\nfocus-ms=900\nnoise line\n' ;;"
out=$("$a" send x)
[ "$out" = "$(printf 'sent\nby=input-cleared\nclipboard=restored\nfront=restored\nfocus-ms=900')" ] || fail "send record lines: $out"; ok
# after the press marker is written, every failure is uncertain; before it, errors stay errors
osa "send) printf pressing > \"\$3\"; echo error:script-error ;;"
[ "$("$a" send x | head -n 1)" = uncertain:script-error ] || fail "error after press should be uncertain"; ok
osa "send) echo error:script-error ;;"
[ "$("$a" send x | head -n 1)" = error:script-error ] || fail "error before press"; ok
# a hung script is stopped at the time limit; after the press marker that is uncertain
osa "send) printf pressing > \"\$3\"; sleep 30 ;; read) sleep 30 ;;"
s0=$(date +%s)
[ "$("$a" send x | head -n 1)" = uncertain:timeout ] || fail "timeout after press should be uncertain"; ok
[ "$("$a" read t-1)" = error:timeout ] || fail "read timeout"; ok
[ $(( $(date +%s) - s0 )) -lt 15 ] || fail "time limit not applied"; ok
# read passes the reply on as it is, with its fields
osa "read) printf 'reply\tskipped=1\tsource=drawn\n[result:%s]\nbody\n[end:%s]\n' \"\$2\" \"\$2\" ;;"
[ "$("$a" read t-1)" = "$(printf 'reply\tskipped=1\tsource=drawn\n[result:t-1]\nbody\n[end:t-1]')" ] || fail "read reply"; ok
# an accessibility error while reading is only final if the permission is really missing
osa "read) echo 'error -1719' ;; trusted) echo trusted ;;"
[ "$("$a" read t-1)" = waiting:read-interrupted ] || fail "transient -1719 while reading"; ok
osa "read) echo 'error -1719' ;; trusted) echo not-trusted ;;"
[ "$("$a" read t-1)" = error:accessibility ] || fail "missing accessibility while reading"; ok

# one ask through the core: preflight, open, status gate, send, read; the record keeps the send fields
work="$tmp/work"; mkdir -p "$work"
osa "preflight) printf 'ok installed\nok running\nok accessibility\nok window\nok input\nok messages\n' ;;
status) printf 'ready\nfrontmost=no\ninput=empty\n' ;;
send) cp \"\$2\" \"$tmp/sent-message\"; printf 'sent\nby=input-cleared\nclipboard=restored\nfront=restored\nfocus-ms=812\n' ;;
read) printf 'reply\tskipped=1\tsource=drawn\n[result:%s]\n| a | b |\n| --- | --- |\n| 1 | 2 |\n\n[end:%s]\n' \"\$2\" \"\$2\" ;;"
out=$(printf 'Compare two public APIs.\n' | HIO_WORKDIR="$work" HIO_CONFIG=/dev/null "$h" ask q1 30 1 --app muse 2>"$tmp/err") || fail "ask failed: $(cat "$tmp/err")"
[ "$(cat "$work/outbox/q1.md")" = "$(printf '| a | b |\n| --- | --- |\n| 1 | 2 |')" ] || fail "ask result: $out"; ok
grep -qF '| 1 | 2 |' <<<"$out" || fail "ask prints the result: $out"; ok
head -n 1 "$tmp/sent-message" | grep -qx '\[hio request q1-1\]' || fail "the message starts with the request line"; ok
grep -qx 'clipboard=restored' "$work/outbox/q1.sent" && grep -qx 'focus-ms=812' "$work/outbox/q1.sent" || fail "record: $(cat "$work/outbox/q1.sent")"; ok
grep -qx 'source=drawn' "$work/outbox/q1.read" || fail "read record: $(cat "$work/outbox/q1.read")"; ok
# post only (hand it over without waiting): sent, and nothing read
: > "$tmp/calls"
printf 'Fire and forget.\n' | HIO_WORKDIR="$work" HIO_CONFIG=/dev/null "$h" new q2 --app muse >/dev/null 2>&1
HIO_WORKDIR="$work" HIO_CONFIG=/dev/null "$h" post q2 --app muse 2>/dev/null || fail "post failed"
grep -q '^send ' "$tmp/calls" && ! grep -q '^read ' "$tmp/calls" || fail "post should send and not read: $(cat "$tmp/calls")"; ok
# while off, ask stops at the setup check (exit 6) and sends nothing
: > "$tmp/calls"
set +e; printf 'x\n' | HIO_MUSE_MAIN_CHAT='' HIO_WORKDIR="$work" HIO_CONFIG=/dev/null "$h" ask q3 --app muse >/dev/null 2>"$tmp/err"; rc=$?; set -e
[ "$rc" = 6 ] || fail "ask while off: exit $rc"; ok
grep -q 'HIO_MUSE_MAIN_CHAT=yes' "$tmp/err" || fail "ask while off should say how to turn it on"; ok
! grep -q '^send ' "$tmp/calls" || fail "nothing is sent while off"; ok
echo "muse adapter: all $pass checks passed"

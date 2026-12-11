#!/usr/bin/env bash
# Tests for the Duet adapter with a fake osascript (never touches Duet), and one ask through the core.
# shellcheck disable=SC2015  # "test && test || fail" is intended: fail exits
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
a="$repo/skills/hand-it-off/adapters/duet/adapter.sh"
h="$repo/skills/hand-it-off/scripts/hand-it-off.sh"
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
         "send.applescript|sent|send|sent" "send.applescript|busy:duet-in-use|send|busy:frontmost" "send.applescript|busy:input-not-empty|send|error:input-not-empty" \
         "send.applescript|error:still-in-input|send|uncertain" "send.applescript|error:mail-button-refused|send|error:mail-button-refused" \
         "send.applescript|osascript is not allowed assistive access. (-25211)|send|error:accessibility" \
         "send.applescript|osascript에 보조 접근이 허용되지 않습니다. (-25211)|send|error:accessibility" \
         "send.applescript|Not authorized to send Apple events to System Events. (-1743)|send|error:automation" \
         "send.applescript|something odd|send|error:unexpected" \
         "read.applescript|waiting|read|waiting" "read.applescript|partial|read|partial" "read.applescript|error:start-not-visible|read|waiting:start-not-visible" \
         "read.applescript|error:reply-split|read|error:reply-split"; do
  IFS='|' read -r script raw cmd want <<<"$m"
  osa "$script) echo \"$raw\" ;;"
  got=$("$a" "$cmd" x)
  [ "$got" = "$want" ] || fail "$script '$raw' -> '$got', want '$want'"; ok
done
# arguments: bundle id and the channel from the environment
: > "$tmp/calls"; osa 'send.applescript) echo sent ;;'; "$a" send /tmp/msg >/dev/null
grep -q '^send.applescript /tmp/msg com.anthropic.aibo.macOS test-channel$' "$tmp/calls" || fail "send arguments: $(cat "$tmp/calls")"; ok
# read passes the body through
osa "read.applescript) printf 'done\nline one\nline two\n' ;;"
[ "$("$a" read t-1)" = "$(printf 'done\nline one\nline two')" ] || fail "read body"; ok
# every error code the adapter can emit has an explanation
for c in automation accessibility app-not-running no-window channel-not-found channel-window-not-found ambiguous-window channel-tabbed \
         open-action-not-found window-not-opened input-not-found input-not-empty set-value-failed send-button-not-found send-not-button \
         mail-button-refused messages-not-found reply-split reply-boundary duplicate-tag unexpected; do
  [ -n "$("$a" explain "error:$c")" ] || fail "no explanation for $c"; ok
done
[ -n "$("$a" explain busy:frontmost)" ] || fail "no explanation for busy"; ok
grep -q 'test-channel' <<<"$("$a" explain error:channel-not-found)" || fail "explanation names the channel"; ok
# template: markers, one message, no code blocks, plain URLs
t=$("$a" template)
for want in '[result:{{TAG}}]' '[end:{{TAG}}]' '[failed:{{TAG}}]' '{{BODY}}' 'Do not use code blocks' 'full plain-text URL'; do
  grep -qF "$want" <<<"$t" || fail "template lacks $want"; ok
done
# check: not-open exits 1 with the next step
osa 'open.applescript) echo not-open ;;'
set +e; out=$("$a" check 2>&1); c=$?; set -e
[ "$c" = 1 ] && grep -q 'open --app duet' <<<"$out" || fail "check: $out"; ok

# one ask through the core with the real Duet adapter and fake osascript
osa "open.applescript) echo already-open ;; send.applescript) cp \"\$1\" $tmp/typed; echo sent ;;
read.applescript) echo \"\$1\" > $tmp/tag; printf 'done\nfrom duet\n' ;;"
out=$(HAND_IT_OFF_WORKDIR="$tmp/work" HAND_IT_OFF_CONFIG=/nonexistent "$h" ask d1 5 1 --app duet <<<"Public research" 2>&1)
grep -q 'from duet' <<<"$out" && [ "$(cat "$tmp/tag")" = d1-1 ] && grep -qF '[result:d1-1]' "$tmp/typed" || fail "ask through duet: $out"; ok

echo "duet adapter: all $pass checks passed"

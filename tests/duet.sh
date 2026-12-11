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
         "open.applescript|unknown|status|error:window-state-unknown" "open.applescript|error:window-state-unknown|open|error:window-state-unknown" \
         "send.applescript|error:window-state-unknown|send|error:window-state-unknown" "send.applescript|error:input-changed|send|error:input-changed" \
         "read.applescript|error:window-state-unknown|read|error:window-state-unknown" "read.applescript|error:end-not-last|read|error:end-not-last" \
         "send.applescript|sent|send|sent" "send.applescript|busy:duet-in-use|send|busy:frontmost" "send.applescript|busy:input-not-empty|send|error:input-not-empty" \
         "send.applescript|uncertain|send|uncertain" "send.applescript|error:mail-button-refused|send|error:mail-button-refused" \
         "send.applescript|osascript is not allowed assistive access. (-25211)|send|error:accessibility" \
         "send.applescript|osascript에 보조 접근이 허용되지 않습니다. (-25211)|send|error:accessibility" \
         "send.applescript|Not authorized to send Apple events to System Events. (-1743)|send|error:automation" \
         "send.applescript|something odd|send|error:unexpected" \
         "read.applescript|waiting|read|waiting" "read.applescript|partial|read|partial" "read.applescript|error:start-not-visible|read|waiting:start-not-visible" \
         "read.applescript|error:reply-split|read|error:reply-split"; do
  IFS='|' read -r script raw cmd want <<<"$m"
  osa "$script) echo \"$raw\" ;;"
  got=$("$a" "$cmd" x | head -n 1)
  [ "$got" = "$want" ] || fail "$script '$raw' -> '$got', want '$want'"; ok
done
# arguments: message file, bundle id, the channel from the environment, and a press marker file
: > "$tmp/calls"; osa 'send.applescript) echo sent ;;'; "$a" send /tmp/msg >/dev/null
grep -qE '^send.applescript /tmp/msg com.anthropic.aibo.macOS test-channel /.+$' "$tmp/calls" || fail "send arguments: $(cat "$tmp/calls")"; ok
# after the press marker is written, every failure is uncertain; before it, errors stay errors
osa "send.applescript) printf pressing > \"\$4\"; echo error:send-button-not-found ;;"
[ "$("$a" send x)" = uncertain ] || fail "error after press should be uncertain"; ok
osa "send.applescript) printf pressing > \"\$4\"; echo 'execution error: something (-1712)' ;;"
[ "$("$a" send x)" = uncertain ] || fail "crash after press should be uncertain"; ok
osa "send.applescript) printf pressing > \"\$4\"; echo sent ;;"
[ "$("$a" send x)" = sent ] || fail "sent after press"; ok
osa "send.applescript) echo error:send-button-not-found ;;"
[ "$("$a" send x)" = error:send-button-not-found ] || fail "error before press"; ok
# a hung AppleScript is stopped after HAND_IT_OFF_OSA_TIMEOUT seconds
osa "open.applescript) sleep 5; echo opened ;; send.applescript) printf pressing > \"\$4\"; sleep 5; echo sent ;; read.applescript) sleep 5 ;;"
s0=$(date +%s)
[ "$(HAND_IT_OFF_OSA_TIMEOUT=1 "$a" open)" = error:timeout ] || fail "open timeout"; ok
[ "$(HAND_IT_OFF_OSA_TIMEOUT=1 "$a" read t-1)" = error:timeout ] || fail "read timeout"; ok
[ "$(HAND_IT_OFF_OSA_TIMEOUT=1 "$a" send x)" = uncertain ] || fail "send timeout after press should be uncertain"; ok
osa "send.applescript) sleep 5; echo sent ;;"
[ "$(HAND_IT_OFF_OSA_TIMEOUT=1 "$a" send x)" = error:timeout ] || fail "send timeout before press"; ok
[ $(( $(date +%s) - s0 )) -lt 10 ] || fail "timeouts took too long"; ok
# the time limit must be a positive whole number; anything else falls back to 30 seconds
osa "open.applescript) echo not-open ;;"
for v in abc 0 -5 1.5 ''; do
  set +e; out=$(HAND_IT_OFF_OSA_TIMEOUT="$v" "$a" check 2>&1); set -e
  grep -q 'time limit 30s' <<<"$out" || fail "timeout '$v' should fall back to 30: $out"
done; ok
set +e; out=$(HAND_IT_OFF_OSA_TIMEOUT=7 "$a" check 2>&1); set -e; grep -q 'time limit 7s' <<<"$out" || fail "timeout 7"; ok
# a config file cannot choose what runs as osascript (only the environment can)
printf '#!/bin/sh\ntouch %s/pwned\necho not-open\n' "$tmp" > "$tmp/evil"; chmod +x "$tmp/evil"
printf 'HAND_IT_OFF_OSASCRIPT=%s\n' "$tmp/evil" > "$tmp/config"
set +e; env -u HAND_IT_OFF_OSASCRIPT HAND_IT_OFF_CONFIG="$tmp/config" HAND_IT_OFF_WORKDIR="$tmp/w" "$h" check --app duet >/dev/null 2>&1; set -e
[ ! -e "$tmp/pwned" ] || fail "config file chose the osascript program"; ok
# status passes on the frontmost and input lines only for a usable window
osa "open.applescript) printf 'standalone\nfrontmost=no\ninput=text\n' ;;"
[ "$("$a" status)" = "$(printf 'ready\nfrontmost=no\ninput=text')" ] || fail "status lines: $("$a" status)"; ok
osa "open.applescript) printf 'tabbed\nfrontmost=no\n' ;;"
[ "$("$a" status)" = error:channel-tabbed ] || fail "status of a tab"; ok
# read passes the raw reply through
osa "read.applescript) printf 'reply\n[result:t-1]\nline one\n[end:t-1]\n' ;;"
[ "$("$a" read t-1)" = "$(printf 'reply\n[result:t-1]\nline one\n[end:t-1]')" ] || fail "read body"; ok
# every error code the adapter can emit has an explanation
for c in automation accessibility app-not-running no-window channel-not-found channel-window-not-found ambiguous-window channel-tabbed \
         open-action-not-found window-not-opened input-not-found input-not-empty set-value-failed send-button-not-found send-not-button \
         mail-button-refused messages-not-found reply-split reply-boundary duplicate-tag unexpected \
         window-state-unknown timeout input-changed end-not-last input-unreadable send-button-not-unique; do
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
osa "open.applescript) if [ \"\$3\" = status ]; then printf 'standalone\nfrontmost=no\ninput=empty\n'; else echo already-open; fi ;;
send.applescript) cp \"\$1\" $tmp/typed; printf pressing > \"\$4\"; echo sent ;;
read.applescript) echo \"\$1\" > $tmp/tag; printf 'reply\n[result:%s]\nfrom duet\n[end:%s]\n' \"\$1\" \"\$1\" ;;"
out=$(HAND_IT_OFF_WORKDIR="$tmp/work" HAND_IT_OFF_CONFIG=/nonexistent "$h" ask d1 5 1 --app duet <<<"Public research" 2>&1)
grep -q 'from duet' <<<"$out" && [ "$(cat "$tmp/tag")" = d1-1 ] && grep -qF '[result:d1-1]' "$tmp/typed" || fail "ask through duet: $out"; ok

echo "duet adapter: all $pass checks passed"

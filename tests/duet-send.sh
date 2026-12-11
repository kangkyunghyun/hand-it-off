#!/usr/bin/env bash
# Tests for the Duet send script's decision after pressing Send (adapters/duet/send.applescript, pure handlers
# bubbleCount and pressedResult). Never touches Duet: the compiled script is loaded and only those handlers run.
# macOS only (needs osacompile); skipped elsewhere.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
if [ "$(uname -s)" != Darwin ] || ! command -v osacompile >/dev/null; then echo "duet send: skipped (macOS only)"; exit 0; fi
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
osacompile -o "$tmp/send.scpt" "$repo/adapters/duet/send.applescript"
pass=0
fail() { echo "FAIL: $*" >&2; exit 1; }
# check <name> <want> <AppleScript expression using s, the loaded script>
check() {
  got=$(osascript -e "set s to load script (POSIX file \"$tmp/send.scpt\")" -e "return ($3) as text" 2>&1 | tr '\r' '\n' || true)
  [ "$got" = "$2" ] || fail "$1: got '$got', want '$2'"
  pass=$((pass + 1))
}
R='"[hand-it-off request t-1]"'
old='{"나: [hand-it-off request t-1]\nrest, 3 of 4", ""}'
other='{"나: [hand-it-off request x-1]", ""}'

# counting user messages that carry this attempt's first line (description or value)
check "count none" 0 "s's bubbleCount({$other}, $R)"
check "count one old" 1 "s's bubbleCount({$old, $other}, $R)"
check "count two" 2 "s's bubbleCount({$old, {\"\", \"[hand-it-off request t-1]\"}}, $R)"

# after the press: the input is empty again -> sent
check "input cleared" by=input-cleared "s's pressedResult(\"\", 1, 1)"
check "input missing value" by=input-cleared "s's pressedResult(missing value, -1, -1)"
# an older message with the same marker was already there (baseline 1) and the send failed (input still holds the
# text): no new message, so it is not sent
check "old bubble, send failed" "" "s's pressedResult(\"[hand-it-off request t-1] ...\", 1, 1)"
check "old bubble, input unreadable" "" "s's pressedResult(\"?\", 1, 1)"
# one more message with the marker than before the press -> sent
check "new bubble" by=new-message "s's pressedResult(\"[hand-it-off request t-1] ...\", 1, 2)"
check "first bubble" by=new-message "s's pressedResult(\"?\", 0, 1)"
# no baseline (the list could not be read before the press): the message check is not used
check "no baseline" "" "s's pressedResult(\"text\", -1, 1)"
# the list could not be read after the press
check "no count after" "" "s's pressedResult(\"text\", 0, -1)"

echo "duet send: all $pass checks passed"

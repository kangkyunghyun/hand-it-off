#!/usr/bin/env bash
# Checks every adapter in skills/hand-it-off/adapters against the interface in docs/adapters.md.
# Apps are never touched: osascript is replaced by a fake that reports the app as not running.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
printf '#!/bin/sh\necho error:app-not-running\n' > "$tmp/osa"; chmod +x "$tmp/osa"
export HAND_IT_OFF_OSASCRIPT="$tmp/osa"
echo request > "$tmp/msg"
fail() { echo "FAIL: $*" >&2; exit 1; }
n=0
code_re='^(ready|opened|not-open|sent|uncertain|waiting|waiting:[a-z0-9-]+|partial|done|failed|busy:[a-z0-9-]+|error:[a-z0-9-]+)$'
for dir in "$repo"/skills/hand-it-off/adapters/*/; do
  app=$(basename "$dir"); ad="$dir/adapter.sh"
  [[ $app =~ ^[a-z0-9-]+$ ]] || fail "$app: adapter folder names are lowercase letters, digits, and -"
  [ -x "$ad" ] || fail "$app: adapter.sh missing or not executable"
  [ "$("$ad" about | wc -l | tr -d ' ')" = 1 ] || fail "$app: about must print one line"
  t=$("$ad" template)
  if [[ ${t%%$'\n'*} != error:* ]]; then
    for m in '{{BODY}}' '{{TAG}}' '[result:{{TAG}}]' '[end:{{TAG}}]' '[failed:{{TAG}}]'; do grep -qF "$m" <<<"$t" || fail "$app: template lacks $m"; done
  fi
  for c in status open send read; do
    case $c in send) arg=$tmp/msg ;; read) arg="t-1" ;; *) arg="" ;; esac
    set +e; out=$("$ad" "$c" ${arg:+"$arg"}); rc=$?; set -e
    [ "$rc" = 0 ] || fail "$app $c: exit $rc (commands exit 0 and report in the result line)"
    first=${out%%$'\n'*}
    [[ $first =~ $code_re ]] || fail "$app $c: bad result line '$first'"
    case $first in
      error:*|busy:*) [ -n "$("$ad" explain "$first")" ] || fail "$app: no explanation for $first" ;;
    esac
    n=$((n + 1))
  done
  set +e; "$ad" check >/dev/null 2>&1; rc=$?; set -e
  [ "$rc" = 0 ] || [ "$rc" = 1 ] || fail "$app check: exit $rc"
  echo "adapter $app: ok"
done
[ "$n" -gt 0 ] || fail "no adapters found"
echo "adapters: $n interface checks passed"

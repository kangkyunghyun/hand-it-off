#!/usr/bin/env bash
# Checks every adapter in adapters/ against the interface in docs/adapters.md.
# shellcheck disable=SC2015  # "test && test || fail" is intended: fail exits
# Apps are never touched: osascript is replaced by a fake. It first reports the app as not running, then
# a usable window, so status, send, and read are checked on both paths.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
printf '#!/bin/sh\necho error:app-not-running\n' > "$tmp/osa"; chmod +x "$tmp/osa"
export HIO_OSASCRIPT="$tmp/osa"
echo request > "$tmp/msg"
fail() { echo "FAIL: $*" >&2; exit 1; }
n=0
code_re='^(ready|opened|not-open|sent|uncertain|waiting|waiting:[a-z0-9-]+|partial|reply|busy:[a-z0-9-]+|error:[a-z0-9-]+)$'
for mode in down up; do
if [ "$mode" = up ]; then
  export HIO_MUSE_MAIN_CHAT=yes HIO_PICKLE_MAIN_CHAT=yes   # these adapters refuse everything until the user turns them on
  cat > "$tmp/osa" <<'EOF2'
#!/bin/sh
[ "$1" != -l ] || shift 2   # osascript -l JavaScript <script> ...
case $(basename "$1") in
  pickle.js)
    case $2 in
      status) printf 'ready\nfrontmost=no\ninput=empty\n' ;;
      preflight) printf 'ok installed\nok running\nok accessibility\nok window\nok main-chat\nok input\nok messages\n' ;;
      send) echo sent ;;
      read) printf 'reply\n[result:%s]\nbody\n[end:%s]\n' "$4" "$4" ;;
    esac ;;
  muse.js)
    case $2 in
      status) printf 'ready\nfrontmost=no\ninput=empty\n' ;;
      preflight) printf 'ok installed\nok running\nok accessibility\nok window\nok input\nok messages\n' ;;
      send) echo sent ;;
      read) printf 'reply\n[result:%s]\nbody\n[end:%s]\n' "$4" "$4" ;;
    esac ;;
  preflight.applescript) printf 'ok installed\nok running\nok automation\nok accessibility\nok main-window\nok tabbing\nok channel\nok window\n' ;;
  open.applescript) if [ "$4" = status ]; then printf 'standalone\nfrontmost=no\ninput=empty\n'; else echo already-open; fi ;;
  send.applescript) echo sent ;;
  read.applescript) printf 'reply\n[result:%s]\nbody\n[end:%s]\n' "$2" "$2" ;;
esac
EOF2
fi
for dir in "$repo"/adapters/*/; do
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
    # status adds frontmost= and input= lines only after ready; other commands print one line, except a read reply
    if [ "$c" = status ] && [ "$first" = ready ]; then
      grep -qE '^frontmost=(yes|no)$' <<<"$out" && grep -qE '^input=(empty|text|unknown)$' <<<"$out" || fail "$app status: ready without frontmost= and input= lines"
    elif [ "$first" != reply ] && [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" != 1 ]; then
      fail "$app $c: more than one line after $first"
    fi
    case $first in
      error:*|busy:*) [ -n "$("$ad" explain "$first")" ] || fail "$app: no explanation for $first" ;;
    esac
    n=$((n + 1))
  done
  # preflight: exit 0 and either one error line, or "ok <check>" / "fail <check> <step>" lines only
  set +e; out=$("$ad" preflight); rc=$?; set -e
  [ "$rc" = 0 ] || fail "$app preflight: exit $rc"
  if [[ ${out%%$'\n'*} != error:* ]]; then
    bad=$(printf '%s\n' "$out" | grep -vE '^(ok [a-z-]+( .*)?|fail [a-z-]+ .+)$' || true)
    [ -z "$bad" ] || fail "$app preflight: bad lines: $bad"
  fi
  echo "adapter $app ($mode): ok"
done
done
[ "$n" -gt 0 ] || fail "no adapters found"
echo "adapters: $n interface checks passed"

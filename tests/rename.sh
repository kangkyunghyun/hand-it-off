#!/usr/bin/env bash
# The rename from hand-it-off to hio: the old command name, old settings, and moving the old config file and work
# folder. Each case runs in its own temporary HOME. No app is touched (status and version do not call an adapter).
# shellcheck disable=SC2015  # "test && test || fail" is intended: fail exits
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
top=$(mktemp -d); trap 'chmod -R u+w "$top"; rm -rf "$top"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
n=0; ok() { n=$((n + 1)); }
for v in $(compgen -e); do case $v in HIO_*|HAND_IT_OFF_*) unset "$v" ;; esac; done
fresh() { HOME="$top/$1"; export HOME; mkdir -p "$HOME"; }
old_files() { # an install of hand-it-off 0.1.x: a config file and a work folder with one request
  mkdir -p "$HOME/.config/hand-it-off" "$HOME/.local/share/hand-it-off/inbox" "$HOME/.local/share/hand-it-off/outbox"
  printf 'HAND_IT_OFF_BUSY_WAIT=7\n' > "$HOME/.config/hand-it-off/config"
  printf -- '---\nid: old1\n---\nold request\n' > "$HOME/.local/share/hand-it-off/inbox/old1.md"
}
run() { set +e; out=$("$@" 2>"$top/err"); code=$?; err=$(cat "$top/err"); set -e; }
h="$repo/bin/hio"

# old config file and work folder, nothing new yet: both are moved, and the old request is still there
fresh move; old_files
run "$h" status
[ "$code" = 0 ] && [ "$out" = "old1 new" ] || fail "status after move: $code $out $err"; ok
[ -f "$HOME/.config/hio/config" ] && [ -f "$HOME/.local/share/hio/inbox/old1.md" ] || fail "not moved"; ok
[ ! -e "$HOME/.config/hand-it-off" ] && [ ! -e "$HOME/.local/share/hand-it-off" ] || fail "old paths left after a move"; ok
grep -q "moved $HOME/.config/hand-it-off/config to $HOME/.config/hio/config" <<<"$err" &&
  grep -q "moved $HOME/.local/share/hand-it-off to $HOME/.local/share/hio" <<<"$err" || fail "move not reported: $err"; ok
[ -z "$(find "$HOME/.local/share" "$HOME/.config" -maxdepth 1 -name "*moving*")" ] || fail "temporary folder left"; ok
# a second run moves nothing and says nothing
run "$h" status; [ "$out" = "old1 new" ] && [ -z "$err" ] || fail "second run: $out $err"; ok
# the old HAND_IT_OFF_* key in the moved file still counts
printf 'HAND_IT_OFF_APP=nope\n' >> "$HOME/.config/hio/config"
run "$h" status; [ "$code" = 2 ] && grep -q 'unknown app "nope"' <<<"$err" || fail "old key in config: $code $err"; ok
# an HIO_* line wins over an HAND_IT_OFF_* line, wherever it is in the file
printf 'HIO_APP=duet\n' >> "$HOME/.config/hio/config"
run "$h" status; [ "$code" = 0 ] || fail "HIO_ line should win: $code $err"; ok

# new paths already there: the old ones are left alone and not used
fresh both; old_files
mkdir -p "$HOME/.local/share/hio/inbox" "$HOME/.config/hio"; : > "$HOME/.config/hio/config"; printf -- '---\nid: new1\n---\nx\n' > "$HOME/.local/share/hio/inbox/new1.md"
run "$h" status
[ "$out" = "new1 new" ] && [ -z "$err" ] || fail "new paths should win: $out $err"; ok
[ -f "$HOME/.config/hand-it-off/config" ] && [ -f "$HOME/.local/share/hand-it-off/inbox/old1.md" ] || fail "old paths touched"; ok

# the move fails (the new parent folder is read-only): nothing old is removed, and the old folder is used
fresh fail; old_files
mkdir -p "$HOME/.local/share"; chmod 555 "$HOME/.local/share"
run "$h" status
[ "$code" = 0 ] && [ "$out" = "old1 new" ] || fail "status after a failed move: $code $out $err"; ok
grep -q "could not move $HOME/.local/share/hand-it-off" <<<"$err" || fail "failed move not reported: $err"; ok
[ -f "$HOME/.local/share/hand-it-off/inbox/old1.md" ] && [ ! -e "$HOME/.local/share/hio" ] || fail "old work folder changed"; ok
[ -z "$(find "$HOME/.local/share" -maxdepth 1 -name "*moving*")" ] || fail "temporary copy left after a failed move"; ok
chmod 755 "$HOME/.local/share"

# temporary folders left by an interrupted run (the old fixed name, and this version's name) do not change where the
# data goes: it lands directly in the new folder, and nothing is nested inside a leftover
fresh leftover; old_files
mkdir -p "$HOME/.local/share/hio.moving-123/hand-it-off" "$HOME/.local/share/.hio-moving.AAAAAA/copy"
# the leftover carries the very PID hio runs with (exec keeps it), which is how a fixed "<new>.moving-<pid>" broke
# shellcheck disable=SC2016  # $$ and $1 belong to the inner shell
run bash -c 'mkdir -p "$1.moving-$$/hand-it-off" "$1.moving-$$/inbox"; exec "$2" status' _ "$HOME/.local/share/hio" "$h"
[ "$code" = 0 ] && [ "$out" = "old1 new" ] || fail "status with leftovers: $code $out $err"; ok
[ -f "$HOME/.local/share/hio/inbox/old1.md" ] && [ ! -e "$HOME/.local/share/hio/hand-it-off" ] && [ ! -e "$HOME/.local/share/hio/copy" ] || fail "nested copy: $(find "$HOME/.local/share/hio")"; ok
diff -r <(cd "$HOME/.local/share/hio" && find . | sort) <(printf '.\n./inbox\n./inbox/old1.md\n./outbox\n') >/dev/null || fail "new folder structure: $(find "$HOME/.local/share/hio")"; ok
[ ! -e "$HOME/.local/share/hand-it-off" ] || fail "old folder left after a good move"; ok

# the copy fails part way (a file it cannot read): nothing old is removed, no partial copy is used or left
fresh partial; old_files
printf 'secret-free test\n' > "$HOME/.local/share/hand-it-off/outbox/unreadable.md"; chmod 000 "$HOME/.local/share/hand-it-off/outbox/unreadable.md"
run "$h" status
[ "$code" = 0 ] && [ "$out" = "old1 new" ] && grep -q "could not move $HOME/.local/share/hand-it-off" <<<"$err" || fail "partial copy: $code $out $err"; ok
[ ! -e "$HOME/.local/share/hio" ] && [ -f "$HOME/.local/share/hand-it-off/inbox/old1.md" ] || fail "partial copy used or old folder changed"; ok
[ -z "$(find "$HOME/.local/share" -maxdepth 1 -name "*moving*")" ] || fail "temporary folder left after a partial copy"; ok
chmod 644 "$HOME/.local/share/hand-it-off/outbox/unreadable.md"

# a work folder or config file set explicitly is never moved
fresh explicit; old_files
HIO_WORKDIR="$HOME/.local/share/hand-it-off" HIO_CONFIG="$HOME/.config/hand-it-off/config" run "$h" status
[ "$out" = "old1 new" ] && [ ! -e "$HOME/.local/share/hio" ] && [ ! -e "$HOME/.config/hio" ] || fail "explicit paths moved: $out $err"; ok

# old environment names still work; the HIO_* name wins
fresh env; mkdir -p "$HOME/w1/inbox" "$HOME/w2/inbox"
printf -- '---\nid: e1\n---\nx\n' > "$HOME/w1/inbox/e1.md"; printf -- '---\nid: e2\n---\nx\n' > "$HOME/w2/inbox/e2.md"
HAND_IT_OFF_WORKDIR="$HOME/w1" run "$h" status; [ "$out" = "e1 new" ] || fail "HAND_IT_OFF_WORKDIR: $out $err"; ok
HAND_IT_OFF_WORKDIR="$HOME/w1" HIO_WORKDIR="$HOME/w2" run "$h" status; [ "$out" = "e2 new" ] || fail "HIO_WORKDIR should win: $out"; ok
HAND_IT_OFF_APP=nope run "$h" status; [ "$code" = 2 ] && grep -q 'unknown app "nope"' <<<"$err" || fail "HAND_IT_OFF_APP: $code $err"; ok

# the old command name runs hio with the same arguments and says so on standard error, also through a link
fresh alias
run "$repo/bin/hand-it-off" version
[ "$code" = 0 ] && [ "$out" = "hio $(cat "$repo/VERSION")" ] && grep -q 'renamed to hio' <<<"$err" || fail "alias: $code $out $err"; ok
[ "$(wc -l <<<"$err" | tr -d ' ')" = 1 ] || fail "alias should add one line: $err"; ok
mkdir -p "$HOME/bin"; ln -s "$repo/bin/hand-it-off" "$HOME/bin/hand-it-off"
run "$HOME/bin/hand-it-off" nosuchcommand; [ "$code" = 2 ] || fail "alias exit code: $code"; ok
run "$HOME/bin/hand-it-off" --app=nope status; [ "$code" = 2 ] && grep -q 'unknown app "nope"' <<<"$err" || fail "alias arguments: $code $err"; ok

echo "rename: all $n checks passed"

#!/usr/bin/env bash
# Tests for the Duet reply reader's boundary rules (adapters/duet/read.applescript, handler replyFrom), with fake
# message-list elements. Never touches Duet: the compiled script is loaded and only its pure handler is called.
# macOS only (needs osacompile); skipped elsewhere.
# shellcheck disable=SC2015  # "test && test || fail" is intended: fail exits
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
if [ "$(uname -s)" != Darwin ] || ! command -v osacompile >/dev/null; then echo "duet reader: skipped (macOS only)"; exit 0; fi
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
osacompile -o "$tmp/read.scpt" "$repo/adapters/duet/read.applescript"
# harness: element lines "role<TAB>identifier<TAB>description<TAB>value" in screen order; "\n" in a value is a line break
cat > "$tmp/harness.applescript" <<'AS'
on run argv
	set s to load script (POSIX file (item 1 of argv))
	set src to read (POSIX file (item 2 of argv)) as «class utf8»
	set recs to {}
	set AppleScript's text item delimiters to tab
	repeat with l in paragraphs of src
		if (contents of l) is not "" then
			set f to text items of (contents of l)
			set v to item 4 of f
			set AppleScript's text item delimiters to "\\n"
			set ps to text items of v
			set AppleScript's text item delimiters to linefeed
			set v to ps as text
			set AppleScript's text item delimiters to tab
			-- optional fifth column: the element's own text when its value is empty (a table's rows, a group's text)
			set t to v
			if (count of f) > 4 then set t to item 5 of f
			set AppleScript's text item delimiters to "\\n"
			set ps to text items of t
			set AppleScript's text item delimiters to linefeed
			set t to ps as text
			set AppleScript's text item delimiters to tab
			set end of recs to {role:item 1 of f, ident:item 2 of f, desc:item 3 of f, val:v, tbl:t, title:""}
		end if
	end repeat
	set AppleScript's text item delimiters to ""
	return s's replyFrom(recs, "t-1")
end run
AS
ok() { echo >> "$tmp/passed"; }   # check runs at the end of a pipeline (a subshell), so count in a file
fail() { echo "FAIL: $*" >&2; exit 1; }
el() { printf '%s\t%s\t%s\t%s' "$1" "$2" "$3" "$4"; [ $# -lt 5 ] || printf '\t%s' "$5"; echo; }   # el <role> <identifier> <description> <value> [text]
check() { # check <name> <want first line> [want body]; elements come on standard input
  cat > "$tmp/els"
  got=$(osascript "$tmp/harness.applescript" "$tmp/read.scpt" "$tmp/els" 2>&1 | tr '\r' '\n' || true)
  [ "${got%%$'\n'*}" = "$2" ] || fail "$1: got '$got', want '$2'"
  [ -z "${3:-}" ] || grep -qF "$3" <<<"$got" || fail "$1: body lacks '$3': $got"
  ok
}
bubble() { el AXStaticText aibo-user-bubble "나: [hand-it-off request t-1]" "[hand-it-off request t-1]\\n... [result:t-1] ... [end:t-1]"; }

# one message: start, text, table, end
{ bubble; el AXStaticText "" "Claude, 20:22, 3 of 4" "[result:t-1]"; el AXStaticText "" "" "Intro"
  el AXStaticText "" "" "Table"; el AXScrollArea "" "" "| a | b |"; el AXButton "" "Copy table" ""
  el AXStaticText "" "" "[end:t-1]"; el AXButton "" "Copy" ""; } | check "one message" reply "| a | b |"
# seen live: Duet sent the table in one message and the end marker line alone as the next message. That next
# message counts as the end only if it holds nothing but the end marker
{ bubble; el AXStaticText "" "Claude, 21:35, 20 of 21" "[result:t-1]"; el AXScrollArea "" "" "" "| a | b |\\n| --- | --- |\\n| 1 | 2 |"
  el AXStaticText "" "" "Table"; el AXButton "" "Copy table" ""; el AXStaticText "" "Claude, 21:35, 21 of 21" "[end:t-1]"; } | check "end marker alone in the next message" reply "| 1 | 2 |"
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXStaticText "" "" "Body"; el AXStaticText "" "Claude, 2" "[end:t-1]"; el AXStaticText "" "" "PS"; } | check "text after an end-marker message" error:end-not-last
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXStaticText "" "" "Body"; el AXStaticText "" "Claude, 2" "More\\n[end:t-1]"; } | check "next message with more than the end marker" error:reply-split
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXStaticText aibo-user-bubble "나: [end:t-1]" "[end:t-1]"; } | check "end marker typed by the user" error:reply-boundary
# a reply over two Duet messages is never joined
{ bubble; el AXStaticText "" "Claude, 20:22, 3 of 4" "[result:t-1]"; el AXStaticText "" "" "Intro"
  el AXStaticText "" "Claude, 20:22, 4 of 4" "Rest"; el AXStaticText "" "" "[end:t-1]"; } | check "split reply" error:reply-split
# Duet's Markdown took the end marker line into the table right above it, as the table's last row (seen live): the
# row is the end marker, and the table above it is kept
{ bubble; el AXStaticText "" "Claude, 20:24, 4 of 4" "[result:t-1]"; el AXButton "" "Copy table" ""; el AXStaticText "" "" "Table"
  el AXScrollArea "" "" "| h1 | h2 |\\n| --- | --- |\\n| a | b |\\n| [end:t-1] |  |\\n"; } | check "end marker as the table's last row" reply "| a | b |"
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXScrollArea "" "" "| h1 | h2 |\\n| --- | --- |\\n| [end:t-1] |  |\\n"; } | check "end row right under the header" reply "| h1 | h2 |"
# anywhere else in a table the end marker is still a boundary error
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXScrollArea "" "" "| h |\\n| --- |\\n| [end:t-1] |\\n| more |\\n"; } | check "end marker in a middle row" error:reply-boundary
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXScrollArea "" "" "| h | h2 |\\n| --- | --- |\\n| [end:t-1] | text |\\n"; } | check "end marker row with other cells" error:reply-boundary
# nothing but buttons and labels may follow that row inside the message
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXScrollArea "" "" "| h |\\n| --- |\\n| [end:t-1] |\\n"; el AXStaticText "" "" "PS"; } | check "text after the end row" error:end-not-last

# a second table after the end row, inside the same message: the end marker is not the last line
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXScrollArea "" "" "| h |\\n| --- |\\n| [end:t-1] |\\n"
  el AXScrollArea "" "" "" "| x |\\n| --- |\\n| more |\\n"; } | check "second table after the end row" error:end-not-last
# an element whose value is empty but that holds text (a table) after the end marker
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXStaticText "" "" "[end:t-1]"; el AXScrollArea "" "" "" "| late | table |"; } | check "table with empty value after the end" error:end-not-last
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXStaticText "" "" "[end:t-1]"; el AXGroup "" "a note" ""; } | check "described element after the end" error:end-not-last

# a user message between the start and the end
{ bubble; el AXStaticText "" "Claude, 20:22, 3 of 5" "[result:t-1]"; el AXStaticText aibo-user-bubble "나: hello" "hello"
  el AXStaticText "" "Claude, 20:23, 5 of 5" "[end:t-1]"; } | check "user message between" error:reply-boundary
# another tag's reply between the start and the end
{ bubble; el AXStaticText "" "Claude, 20:22, 3 of 5" "[result:t-1]"; el AXStaticText "" "" "[result:x-1]"
  el AXStaticText "" "" "[end:t-1]"; } | check "other tag between" error:reply-boundary
{ bubble; el AXStaticText "" "Claude, 20:22, 3 of 5" "[result:t-1]"; el AXStaticText "" "" "[end:x-1]"; el AXStaticText "" "" "[end:t-1]"; } | check "other end marker between" error:reply-boundary
# the same tag starts twice
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXStaticText "" "" "[end:t-1]"; el AXStaticText "" "Claude, 2" "[result:t-1]"; el AXStaticText "" "" "[end:t-1]"; } | check "duplicate tag" error:duplicate-tag
# text after the end marker inside the same message
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXStaticText "" "" "[end:t-1]"; el AXStaticText "" "" "PS"; } | check "end not last" error:end-not-last
# text after the end marker in the next message is fine
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXStaticText "" "" "Body"; el AXStaticText "" "" "[end:t-1]"; el AXStaticText "" "Claude, 2" "Anything else?"; } | check "next message after end" reply "Body"
# an unknown container between the markers
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXGroup "" "" ""; el AXStaticText "" "" "[end:t-1]"; } | check "unknown container" error:reply-boundary
# the request bubble alone never counts as a start; only the end marker visible
bubble | check "request only" waiting
{ el AXStaticText "" "" "Body"; el AXStaticText "" "" "[end:t-1]"; } | check "start scrolled out" error:start-not-visible

echo "duet reader: all $(wc -l < "$tmp/passed" | tr -d ' ') checks passed"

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
  head=${got%%$'\n'*}   # "reply" may carry tab-separated fields about the read (messages=<n>, ...)
  [ "${head%%$'\t'*}" = "$2" ] || fail "$1: got '$got', want '$2'"
  [ -z "${3:-}" ] || grep -qF "$3" <<<"$got" || fail "$1: body lacks '$3': $got"
  printf '%s\n' "$got" > "$tmp/got"   # for more checks after the pipeline: got=$(last)
  ok
}
last() { cat "$tmp/got"; }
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
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXStaticText "" "" "Body"; el AXStaticText "" "Claude, 2" "More\\n[end:t-1]"; } | check "next message with more than the end marker" reply "More"
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXStaticText aibo-user-bubble "나: [end:t-1]" "[end:t-1]"; } | check "end marker typed by the user" error:reply-boundary
# a reply over several Duet messages is joined in order, as long as only Claude messages come between the markers
{ bubble; el AXStaticText "" "Claude, 20:22, 3 of 4" "[result:t-1]"; el AXStaticText "" "" "Intro"
  el AXStaticText "" "Claude, 20:22, 4 of 4" "Rest"; el AXStaticText "" "" "[end:t-1]"; } | check "split reply" reply "Intro"
got=$(last)
grep -q $'^reply\tmessages=2\t' <<<"$got" && grep -qx 'Rest' <<<"$got" || fail "split reply: $got"
# seen live: Duet put each code block of one reply into a message of its own. A code message starts with a tiny element
# whose value is the message header, then a copy button, a language label, and a scroll area holding the code
code_reply() {
  bubble; el AXStaticText "" "Claude, 22:23, 27 of 31" "[result:t-1]\\nPython's hashlib can hash a file."
  el AXStaticText "" "Text" "Claude, 22:23, 28 of 31"; el AXButton "" "코드 복사" ""; el AXStaticText "" "Text" "python"
  el AXCodeBlock "" "" "" "import hashlib\\n\\ndef f(path):\\n    return hashlib.sha256(open(path, 'rb').read()).hexdigest()"
  el AXStaticText "" "Claude, 22:23, 29 of 31" "On macOS, shasum does the same."
  el AXStaticText "" "Text" "Claude, 22:23, 30 of 31"; el AXButton "" "Copy code" ""; el AXStaticText "" "Text" "bash"; el AXCodeBlock "" "" "" "shasum -a 256 example.txt"
}
{ code_reply; el AXStaticText "" "Claude, 22:23, 31 of 31" "[end:t-1]"; } | check "code blocks over five messages" reply
got=$(last)
want=$(printf '%s\n' "[result:t-1]" "Python's hashlib can hash a file." "" '```python' "import hashlib" "" "def f(path):" \
  "    return hashlib.sha256(open(path, 'rb').read()).hexdigest()" '```' "" "On macOS, shasum does the same." "" '```bash' "shasum -a 256 example.txt" '```' "" "[end:t-1]")
[ "$(sed 1d <<<"$got" | sed '/^$/N;/^\n$/D')" = "$want" ] || fail "code blocks: got
$got"
head=${got%%$'\n'*}
grep -qF $'messages=5\t' <<<"$head" && grep -qF 'Claude, 22:23, 27 of 31' <<<"$head" && grep -qF 'Claude, 22:23, 31 of 31' <<<"$head" || fail "message boundaries: $head"
# a code block without a language label
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXStaticText "" "Text" "Claude, 2"; el AXButton "" "Copy code" ""
  el AXCodeBlock "" "" "" "echo hi"; el AXStaticText "" "Claude, 3" "[end:t-1]"; } | check "code block without a label" reply $'```\necho hi\n```'
# a marker inside a code block is never taken as a boundary of this reply, but it is not allowed either
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXStaticText "" "Text" "Claude, 2"; el AXButton "" "Copy code" ""
  el AXCodeBlock "" "" "" "x\\n[end:t-1]"; el AXStaticText "" "Claude, 3" "[end:t-1]"; } | check "end marker inside a code block" error:reply-boundary
# never joined across someone else's message, another tag, or another attempt of the same request
{ code_reply; el AXStaticText aibo-user-bubble "나: wait" "wait"; el AXStaticText "" "Claude, 22:24, 33 of 33" "[end:t-1]"; } | check "user bubble between joined messages" error:reply-boundary
{ code_reply; el AXStaticText "" "Claude, 22:24, 32 of 33" "[result:x-1]\\nother"; el AXStaticText "" "Claude, 22:24, 33 of 33" "[end:t-1]"; } | check "another tag between joined messages" error:reply-boundary
{ code_reply; el AXStaticText "" "Claude, 22:24, 32 of 33" "[end:t-2]"; el AXStaticText "" "Claude, 22:24, 33 of 33" "[end:t-1]"; } | check "another attempt's marker between joined messages" error:reply-boundary
{ code_reply; el AXStaticText "" "Claude, 22:24, 32 of 33" "[result:t-1]"; el AXStaticText "" "" "[end:t-1]"; } | check "same start twice" error:duplicate-tag
# an earlier attempt of the same request, complete or not, above this attempt's reply is ignored
{ el AXStaticText aibo-user-bubble "나: [hand-it-off request t-0]" "[hand-it-off request t-0]"; el AXStaticText "" "Claude, 1" "[result:t-0]"; el AXStaticText "" "" "old"
  el AXStaticText "" "Claude, 2" "[end:t-0]"; bubble; el AXStaticText "" "Claude, 3" "[result:t-1]"; el AXStaticText "" "" "new"; el AXStaticText "" "Claude, 4" "[end:t-1]"; } | check "earlier attempt above" reply "new"
got=$(last)
! grep -q old <<<"$got" || fail "earlier attempt leaked: $got"
{ el AXStaticText "" "Claude, 1" "[result:t-0]"; el AXStaticText "" "" "half"; bubble; el AXStaticText "" "Claude, 3" "[result:t-1]"; el AXStaticText "" "Claude, 4" "[end:t-1]"; } | check "unfinished earlier attempt above" reply
# a reply still being written stays partial while more messages come
code_reply | check "joined reply still being written" partial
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

# a date line (no value, a description like "Today 22:01") before the next user message does not count as text after the end
{ bubble; el AXStaticText "" "Claude, 1" "[result:t-1]"; el AXStaticText "" "" "Body"; el AXStaticText "" "Claude, 2" "[end:t-1]"
  el AXStaticText "" "오늘 22:01" ""; el AXStaticText aibo-user-bubble "나: next" "next"; } | check "date line after the end" reply "Body"

# collect.js: which element to show to move up, and whether the views and elements read leave a gap. Its pure functions
# are loaded into a JavaScript harness; Duet is never touched.
cat > "$tmp/collect-harness.js" <<'JS'
function run(argv) {
  eval($.NSString.stringWithContentsOfFileEncodingError(argv[0], $.NSUTF8StringEncoding, null).js);
  const k = (y, h, name) => ({ y, h, name });
  const pick = (kids) => pickUp(kids, 200, 700).map(x => x.name).join(',');
  return [
    // the top visible element is cut off: an element above within one view first, then the cut one
    pick([k(150, 300, 'cut'), k(470, 100, 'b'), k(-300, 200, 'far')]),
    pick([k(150, 300, 'cut'), k(470, 100, 'b'), k(-900, 1040, 'tall')]),
    // fully visible at the top: the highest element above within one view, then the nearest above
    pick([k(-600, 100, 'too-far'), k(-400, 100, 'high'), k(100, 80, 'near'), k(200, 100, 'first')]),
    // only a tall element above, more than one view away
    pick([k(-2000, 2190, 'tall'), k(200, 100, 'first')]),
    // the top of the list
    pick([k(200, 100, 'first'), k(310, 100, 'b')]),
    // downwards: the lowest element below within one view; the bottom visible element cut off; the nearest below
    pickDown([k(800, 300, 'cut'), k(1150, 100, 'b'), k(1700, 100, 'far')], 200, 700).map(x => x.name).join(','),
    pickDown([k(700, 150, 'last'), k(900, 100, 'near'), k(1400, 100, 'low'), k(1600, 100, 'too-far')], 200, 700).map(x => x.name).join(','),
    pickDown([k(700, 150, 'last'), k(1000, 3000, 'tall')], 200, 700).map(x => x.name).join(','),
    pickDown([k(700, 150, 'last')], 200, 700).map(x => x.name).join(','),
    covered([[0, 700], [600, 1300]], 100, 1300),
    covered([[0, 700], [750, 1300]], 100, 1300),
    covered([[0, 700], [750, 1300], [650, 760]], 100, 1300),
    covered([[0, 700]], -10, 700),
    // the shift of a step: most elements agree; one reused for other content does not count; no majority is a change
    agreed([555, 555, 555, -1107, 555]), agreed([10, 300]), agreed([42]), agreed([]), agreed([5, 6, 4, 5, 90]), agreed([5, 6, 4, 90, 91])
  ].join('|');
}
JS
got=$(osascript -l JavaScript "$tmp/collect-harness.js" "$repo/adapters/duet/collect.js" 2>&1)
[ "$got" = "far,cut|cut,tall|high,near|tall||b,cut|low,near|tall||true|false|true|false|555|NaN|42||5|NaN" ] || fail "collect.js step and coverage: $got"; ok

# the records the scrolling collector saved (adapters/duet/collect.js) are read from a file, without touching Duet:
# one escaped line per element, "role<TAB>identifier<TAB>description<TAB>value<TAB>text<TAB>title"
esc() { printf '%s' "$1" | sed 's/\\/\\\\/g' | awk 'NR > 1 { printf "\\n" } { gsub(/\t/, "\\t"); printf "%s", $0 }'; }
rec() { printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$(esc "$4")" "$(esc "${5:-}")" ""; }
{ rec AXStaticText "" "Claude, 1 of 3" "[result:t-1]"; rec AXStaticText "" "" $'\t•\tan item\nC:\\new\\table \\n stays'
  rec AXStaticText "" "Text" "Claude, 2 of 3"; rec AXButton "" "Copy code" ""; rec AXStaticText "" "Text" "sh"; rec AXCodeBlock "" "" "" $'printf "a\\tb\\n"\n\techo done'
  rec AXStaticText "" "Claude, 3 of 3" "[end:t-1]"; } > "$tmp/records"
got=$(osascript "$tmp/read.scpt" t-1 com.example.none chan "$tmp/records" 2>&1 | tr '\r' '\n' || true)
want=$(printf '%s\n' "[result:t-1]" $'\t•\tan item' 'C:\new\table \n stays' "" '```sh' 'printf "a\tb\n"' $'\techo done' '```' "" "[end:t-1]")
[ "${got%%$'\t'*}" = reply ] && [ "$(sed 1d <<<"$got" | sed '/^$/N;/^\n$/D')" = "$want" ] || fail "records file: got
$got"; ok

echo "duet reader: all $(wc -l < "$tmp/passed" | tr -d ' ') checks passed"

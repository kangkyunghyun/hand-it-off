-- Read one tagged Claude reply from the dedicated Duet channel window. Never clicks, types, or scrolls.
-- Usage: osascript read.applescript <tag> <app bundle id> <channel name> [records file]
-- Reads only a reply that is on screen from start to end; otherwise it answers error:start-not-visible or
-- error:off-screen, and the adapter has collect.js scroll the window and save the records it saw into a file, which
-- this script then reads (with the fourth argument, without touching Duet).
-- The reply's first line must be exactly [result:<tag>] (or [failed:<tag>]) and its last line exactly [end:<tag>].
-- Children of the message list (identifier chat-collection-view) are not in time order, so they are sorted
-- by screen position first. Reading starts at a non-user element whose first line is the start marker. User bubbles
-- (identifier aibo-user-bubble) never count as a start, because the request itself contains the marker text.
-- A Duet message starts with an element whose description (or value) begins with "Claude, " followed by the
-- time and position; the following paragraphs of the same message have no description. Duet splits one reply into
-- several messages (each code block is a message of its own, starting with an element that holds only the header),
-- so Claude messages after the start are joined in order until the end marker, but only the next message of the
-- channel each time (the header's "N개 중 M번째": same N, M one higher). If a user bubble, a message out of that
-- order or with a header that cannot be read, a marker of another tag or attempt on any line, or an unknown
-- container appears before the end marker, nothing is returned.
-- A code block is a scroll area around a text area, or, without a language label, a text area right in the list; it
-- comes back inside a code fence, with the language label Duet shows between its copy button and the code.
-- The end marker counts only as the last line of an element (or as the last row of a table, where Markdown puts a
-- line written right under a table), and only if nothing but buttons, UI labels, and a date line follows it inside
-- the same message.
-- Buttons (copy, email draft send, and so on) are never read. Table headers and UI labels are filtered.
-- Output: waiting | partial | error:<reason> | "reply" (with tab-separated fields: messages=<n> and one
-- message=<header> per message joined), a newline, then the raw reply from the start marker line to the end marker
-- line. The core checks the markers again and strips them.

on findId(el, target, depth)
	if depth > 14 then return missing value
	tell application "System Events"
		try
			if (value of attribute "AXIdentifier" of el) is target then return el
		end try
		try
			if role of el is in {"AXOutline", "AXRow", "AXTable"} then return missing value
		end try
		try
			set kids to UI elements of el
		on error
			return missing value
		end try
		repeat with k in kids
			set r to my findId(contents of k, target, depth + 1)
			if r is not missing value then return r
		end repeat
	end tell
	return missing value
end findId

on attr(el, n)
	tell application "System Events"
		try
			set v to value of attribute n of el
			if v is missing value then return ""
			return v as text
		on error
			return ""
		end try
	end tell
end attr

on ypos(el)
	tell application "System Events"
		try
			set pos to value of attribute "AXPosition" of el
			return item 2 of pos
		on error
			return 0
		end try
	end tell
end ypos

on isTail(v)
	return v is in {"Table", "Copy table", "Secondary Actions", "표", "표 복사", "보조 동작"}
end isTail

-- Turn a table container into Markdown rows. Buttons are skipped.
on tableText(el)
	set out to ""
	set isFirst to true
	tell application "System Events"
		try
			set rws to rows of (first UI element of el whose role is "AXTable")
		on error
			return my innerText(el, 0)
		end try
		repeat with r in rws
			set line_ to "|"
			repeat with c in (UI elements of r)
				set line_ to line_ & " " & my innerText(contents of c, 0) & " |"
			end repeat
			set out to out & line_ & linefeed
			if isFirst then
				set sep to "|"
				repeat (count of UI elements of r) times
					set sep to sep & " --- |"
				end repeat
				set out to out & sep & linefeed
				set isFirst to false
			end if
		end repeat
	end tell
	return out
end tableText

-- hashes: the Markdown heading prefix for a heading level ("1" to "6"); ## when the level is missing or unknown
on hashes(level)
	if level is in {"1", "2", "3", "4", "5", "6"} then
		set out to ""
		repeat (level as integer) times
			set out to out & "#"
		end repeat
		return out
	end if
	return "##"
end hashes

on innerText(el, depth)
	if depth > 6 then return ""
	set r to my attr(el, "AXRole")
	if r is "AXButton" then return ""
	if r is in {"AXStaticText", "AXHeading"} then
		set v to my attr(el, "AXValue")
		if my isTail(v) then return ""
		return v
	end if
	set out to ""
	tell application "System Events"
		try
			set ks to UI elements of el
		on error
			return ""
		end try
	end tell
	repeat with k in ks
		set t to my innerText(contents of k, depth + 1)
		if t is not "" then
			if out is "" then
				set out to t
			else
				set out to out & " " & t
			end if
		end if
	end repeat
	return out
end innerText

-- The dedicated window: a window whose title is exactly the channel name (case counts) and that is not
-- Duet's main window. The main window (identifier "main", with the sidebar outline) shows the channel's
-- title too while the user looks at that channel, so it is never taken as the dedicated window.
on hasOutline(el, depth)
	if depth > 6 then return false
	tell application "System Events"
		try
			if role of el is "AXOutline" then return true
		end try
		try
			set kids to UI elements of el
		on error
			return false
		end try
	end tell
	repeat with k in kids
		if my hasOutline(contents of k, depth + 1) then return true
	end repeat
	return false
end hasOutline

on sameName(a, b)
	considering case, white space, hyphens, punctuation and diacriticals
		return a is b
	end considering
end sameName

-- dedicatedWindows: the matching windows, or missing value when the windows could not be read
on dedicatedWindows(p, chan)
	set found to {}
	tell application "System Events"
		try
			set ws to windows of p
		on error
			return missing value
		end try
	end tell
	repeat with w in ws
		set w to contents of w
		tell application "System Events"
			try
				set nm to name of w
			on error
				return missing value
			end try
			set ident to ""
			try
				set ident to (value of attribute "AXIdentifier" of w) as text
			end try
		end tell
		if my sameName(nm, chan) and ident is not "main" then
			if not my hasOutline(w, 0) then set end of found to w
		end if
	end repeat
	return found
end dedicatedWindows

-- Is the dedicated window a window of its own? A window attached as a tab of another window has a tab bar
-- (AXTabGroup); an unselected tab is missing from the window list and only shows up as a tab button.
-- Any error while looking returns "unknown", and callers then refuse to send or read.
on tabState(p, chan)
	set ws to my dedicatedWindows(p, chan)
	if ws is missing value then return "unknown"
	if (count of ws) > 1 then return "ambiguous"
	if (count of ws) is 1 then
		tell application "System Events"
			try
				set n to count of tab groups of item 1 of ws
			on error
				return "unknown"
			end try
		end tell
		if n > 0 then return "tabbed"
		return "standalone"
	end if
	tell application "System Events"
		try
			repeat with w in windows of p
				repeat with tg in tab groups of w
					repeat with rb in radio buttons of tg
						if my sameName(title of rb, chan) or my sameName(name of rb, chan) then return "tabbed"
					end repeat
				end repeat
			end repeat
		on error
			return "unknown"
		end try
	end tell
	return "not-open"
end tabState

-- the dedicated window itself; call only after tabState returned "standalone"
on dedicatedWindow(p, chan)
	return item 1 of my dedicatedWindows(p, chan)
end dedicatedWindow

on trimmed(v)
	set ws to {space, tab, return, linefeed, character id 160}
	repeat while v is not "" and (last character of v) is in ws
		if (count of v) is 1 then return ""
		set v to text 1 thru -2 of v
	end repeat
	repeat while v is not "" and (first character of v) is in ws
		if (count of v) is 1 then return ""
		set v to text 2 thru -1 of v
	end repeat
	return v
end trimmed

on firstLine(v)
	if v is "" then return ""
	return my trimmed(paragraph 1 of v)
end firstLine

on lastLine(v)
	set ps to paragraphs of my trimmed(v)
	if (count of ps) is 0 then return ""
	return my trimmed(item -1 of ps)
end lastLine

on isMarker(v)
	set l to my firstLine(v)
	return l starts with "[result:" or l starts with "[failed:" or l starts with "[end:"
end isMarker

-- isMarkerLine: the line is a marker of any tag: [result:...], [failed:...] or [end:...] and nothing else
on isMarkerLine(v)
	set l to my trimmed(v)
	return my isMarker(l) and l ends with "]" and l does not contain " "
end isMarkerLine

-- isEndRow: a table row whose cells are the end marker and nothing else ("| [end:<tag>] |  |")
on isEndRow(row_, endMark)
	set AppleScript's text item delimiters to "|"
	set parts to text items of row_
	set AppleScript's text item delimiters to ""
	return my trimmed(parts as text) is endMark
end isEndRow

-- hasText: the element shows text other than a UI label, in its value, its own text (tables, groups), its
-- description, or its title
on hasText(rec)
	repeat with v in {val of rec, tbl of rec, desc of rec, title of rec}
		set v to my trimmed(contents of v)
		if v is not "" and not my isTail(v) then return true
	end repeat
	return false
end hasText

-- a record is one element of the message list: {role, ident, desc, val, tbl, title}. tbl is the element's own text
-- for a container: a table as Markdown rows, or the text inside any other element that is not plain text
on isMessageStart(rec)
	return (desc of rec) starts with "Claude, " or (val of rec) starts with "Claude, " or (ident of rec) is "aibo-user-bubble"
end isMessageStart

-- blankLine: the text so far, ending with one empty line (to separate a block from what comes before it)
on blankLine(b)
	repeat while b ends with linefeed
		if (count of b) is 1 then return ""
		set b to text 1 thru -2 of b
	end repeat
	if b is "" then return ""
	return b & linefeed & linefeed
end blankLine

-- header: the message header Duet puts on the first element of a message ("Claude, 22:23, 27 of 31")
on header(rec)
	if (desc of rec) starts with "Claude, " then return desc of rec
	return my firstLine(val of rec)
end header

-- place: where a message stands in the channel, from its header's last part: {total, index} from "58개 중 51번째"
-- (seen live) or "51 of 58" (English UI, not seen live). missing value if it cannot be read.
on place(h)
	set AppleScript's text item delimiters to ", "
	set ps to text items of h
	set AppleScript's text item delimiters to ""
	if (count of ps) < 3 then return missing value
	set t to my trimmed(item -1 of ps)
	try
		if t ends with "번째" and t contains "개 중 " then
			set AppleScript's text item delimiters to "개 중 "
			set ab to text items of (text 1 thru -3 of t)
			set AppleScript's text item delimiters to ""
			if (count of ab) is not 2 then return missing value
			return {my whole(item 1 of ab), my whole(item 2 of ab)}
		end if
		if t contains " of " then
			set AppleScript's text item delimiters to " of "
			set ab to text items of t
			set AppleScript's text item delimiters to ""
			if (count of ab) is not 2 then return missing value
			return {my whole(item 2 of ab), my whole(item 1 of ab)}
		end if
	on error
		set AppleScript's text item delimiters to ""
	end try
	return missing value
end place

-- whole: a positive whole number written in digits only; an error otherwise
on whole(t)
	if t is "" then error "not a number"
	repeat with c in characters of t
		if (contents of c) is not in {"0", "1", "2", "3", "4", "5", "6", "7", "8", "9"} then error "not a number"
	end repeat
	return t as integer
end whole

-- strayMarker: the text holds a marker line that is not where this reply allows one: the start marker as the first
-- line of the start element, or this tag's end marker as the last line. Another tag's or another attempt's marker
-- on any line is a boundary.
on strayMarker(v, isStart, endMark)
	set ls to paragraphs of v
	set lastAt to 0
	repeat with i from 1 to count of ls
		if my trimmed(item i of ls) is not "" then set lastAt to i
	end repeat
	repeat with i from 1 to count of ls
		set l to my trimmed(item i of ls)
		if my isMarkerLine(l) then
			if not ((isStart and i is 1) or (l is endMark and i is lastAt)) then return true
		end if
	end repeat
	return false
end strayMarker

-- isCodeLabel: element j is the language label of a code block: plain text right after a copy-code button and
-- right before the code
on isCodeLabel(recs, j)
	if j < 2 or j >= (count of recs) then return false
	set rec to item j of recs
	if (role of rec) is not "AXStaticText" or (role of item (j + 1) of recs) is not "AXCodeBlock" then return false
	set b to item (j - 1) of recs
	return (role of b) is "AXButton" and ((desc of b) is in {"코드 복사", "Copy code"} or (title of b) is in {"코드 복사", "Copy code"})
end isCodeLabel

-- replyFrom: the reply for this tag from the message-list records in screen order. Looks at the records only,
-- never at the app, so tests can call it with made-up records.
on replyFrom(recs, tag)
	set startOk to "[result:" & tag & "]"
	set startFail to "[failed:" & tag & "]"
	set endMark to "[end:" & tag & "]"
	set n to count of recs

	-- the same tag must start exactly one reply
	set nStart to 0
	set startAt to 0
	repeat with j from 1 to n
		set rec to item j of recs
		if (ident of rec) is not "aibo-user-bubble" and (role of rec) is "AXStaticText" then
			set l to my firstLine(val of rec)
			if l is startOk or l is startFail then
				set nStart to nStart + 1
				set startAt to j
			end if
		end if
	end repeat
	if nStart > 1 then return "error:duplicate-tag"
	if nStart is 0 then
		-- only the end marker is visible: the start of the reply scrolled out of the accessibility tree
		repeat with rec in recs
			if (ident of rec) is not "aibo-user-bubble" and (my lastLine(val of rec)) is endMark then return "error:start-not-visible"
		end repeat
		return "waiting"
	end if

	set body to ""
	set endAt to 0
	-- Duet splits one reply into several messages (each code block becomes a message of its own, and the end marker
	-- sometimes comes alone after a table). Claude messages that follow the start are joined in order until the end
	-- marker; a user message or any other marker between them is an error. The headers of the joined messages are
	-- passed on for the record.
	set parts to tab & "message=" & my header(item startAt of recs)
	set nMsg to 1
	set at_ to my place(my header(item startAt of recs))
	repeat with j from startAt to n
		set rec to item j of recs
		set r to role of rec
		set v to val of rec
		set skip to false
		if j > startAt then
			if my isMessageStart(rec) then
				if (ident of rec) is "aibo-user-bubble" then return "error:reply-boundary"
				-- join only the next message of the same channel list: same total, index one higher. A header that
				-- cannot be read, or a gap (a message in between that is not in the list), is a boundary.
				set nextAt to my place(my header(rec))
				if at_ is missing value or nextAt is missing value then return "error:reply-boundary"
				if item 1 of nextAt is not item 1 of at_ or item 2 of nextAt is not (item 2 of at_) + 1 then return "error:reply-boundary"
				set at_ to nextAt
				set nMsg to nMsg + 1
				set parts to parts & tab & "message=" & my header(rec)
				set body to my blankLine(body)
				-- a message that opens with a code block starts with an element holding only the header
				if v starts with "Claude, " and not ((desc of rec) starts with "Claude, ") then set skip to true
			end if
		end if
		if r is "AXStaticText" and not skip and my strayMarker(v, j is startAt, endMark) then return "error:reply-boundary"
		if skip or r is "AXButton" then
			-- buttons are never read
		else if r is "AXStaticText" and my isCodeLabel(recs, j) then
			-- the language label above a code block goes on its opening fence
		else if r is in {"AXCodeBlock", "AXTextArea"} then
			-- a code block without a language label is a text area right in the message list (described as plain
			-- text), holding the code as its value; its copy button comes after it
			set lang to ""
			if j > 1 and my isCodeLabel(recs, j - 1) then set lang to my trimmed(val of item (j - 1) of recs)
			if r is "AXCodeBlock" then
				set t to tbl of rec
			else
				set t to v
			end if
			-- the template asks for no markers inside code blocks; one there is never taken as a boundary
			repeat with l in paragraphs of t
				if my isMarkerLine(contents of l) then return "error:reply-boundary"
			end repeat
			set body to my blankLine(body) & "```" & lang & linefeed & t & linefeed & "```" & linefeed
		else if r is "AXHeading" then
			set body to my blankLine(body) & my hashes(tbl of rec) & " " & v & linefeed
		else if r is "AXStaticText" then
			if not my isTail(v) then set body to body & v & linefeed
			if (my lastLine(v)) is endMark then
				set endAt to j
				exit repeat
			end if
		else if r is "AXScrollArea" then
			set t to tbl of rec
			if t contains endMark then
				-- Markdown takes a line written right under a table into the table, so the end marker line can
				-- come back as the table's last row. Only that exact row counts as the end; anywhere else it is an error.
				set rows_ to paragraphs of my trimmed(t)
				if (count of rows_) < 2 or not my isEndRow(item -1 of rows_, endMark) then return "error:reply-boundary"
				set AppleScript's text item delimiters to linefeed
				set t to (items 1 thru -2 of rows_) as text
				set AppleScript's text item delimiters to ""
				if t contains endMark then return "error:reply-boundary"
				set body to my blankLine(body) & t & linefeed & linefeed & endMark & linefeed
				set endAt to j
				exit repeat
			end if
			if t is not "" then set body to my blankLine(body) & t & linefeed
		else
			-- an unknown container: the message boundary cannot be told, so stop
			return "error:reply-boundary"
		end if
	end repeat
	if endAt is 0 then return "partial"

	-- the end marker must close its message: only buttons and UI labels may follow it inside that message
	repeat with j from (endAt + 1) to n
		set rec to item j of recs
		if my isMessageStart(rec) then exit repeat
		-- a date line ("Today 22:01") comes before the next user message after a pause: no value, only a description
		set dateLine to (role of rec) is "AXStaticText" and my trimmed(val of rec) is "" and (tbl of rec) is ""
		if (role of rec) is not "AXButton" and not dateLine and my hasText(rec) then return "error:end-not-last"
	end repeat
	return "reply" & tab & "messages=" & nMsg & parts & linefeed & body
end replyFrom

-- unescaped: undo the escaping of collect.js (\\ for a backslash, \n, \r, \t)
on unescaped(v)
	if v does not contain "\\" then return v
	set AppleScript's text item delimiters to "\\\\"
	set pieces to text items of v
	set out to {}
	repeat with piece in pieces
		set t to contents of piece
		repeat with pair in {{"\\n", linefeed}, {"\\r", return}, {"\\t", tab}}
			set AppleScript's text item delimiters to item 1 of pair
			set ps to text items of t
			set AppleScript's text item delimiters to item 2 of pair
			set t to ps as text
		end repeat
		set end of out to t
	end repeat
	set AppleScript's text item delimiters to "\\"
	set v to out as text
	set AppleScript's text item delimiters to ""
	return v
end unescaped

-- recordsFrom: message-list records saved by collect.js, one escaped line per element:
-- role<TAB>identifier<TAB>description<TAB>value<TAB>text<TAB>title
on recordsFrom(f)
	set src to read (POSIX file f) as «class utf8»
	set recs to {}
	repeat with l in paragraphs of src
		if (contents of l) is not "" then
			set AppleScript's text item delimiters to tab
			set fs to text items of (contents of l)
			set AppleScript's text item delimiters to ""
			if (count of fs) is not 6 then return missing value
			set end of recs to {role:item 1 of fs, ident:my unescaped(item 2 of fs), desc:my unescaped(item 3 of fs), val:my unescaped(item 4 of fs), tbl:my unescaped(item 5 of fs), title:my unescaped(item 6 of fs)}
		end if
	end repeat
	return recs
end recordsFrom

on run argv
	set tag to item 1 of argv
	set appId to item 2 of argv
	set chan to item 3 of argv
	-- with a fourth argument, read the records collect.js saved after scrolling, and never touch the app
	if (count of argv) > 3 then
		set recs to my recordsFrom(item 4 of argv)
		if recs is missing value then return "error:unexpected"
		return my replyFrom(recs, tag)
	end if
	tell application "System Events"
		if not (exists (first application process whose bundle identifier is appId)) then return "error:app-not-running"
		set p to first application process whose bundle identifier is appId
	end tell
	set tstate to my tabState(p, chan)
	if tstate is "tabbed" then return "error:channel-tabbed"
	if tstate is "ambiguous" then return "error:ambiguous-window"
	if tstate is "unknown" then return "error:window-state-unknown"
	if tstate is "not-open" then return "error:channel-window-not-found"
	tell application "System Events" to set w to my dedicatedWindow(p, chan)
	set cv to my findId(w, "chat-collection-view", 0)
	if cv is missing value then return "error:messages-not-found"

	-- sort children by y (insertion sort; there are a few dozen at most)
	tell application "System Events" to set kids to UI elements of cv
	set items_ to {}
	repeat with k in kids
		set k to contents of k
		set y to my ypos(k)
		set i to (count of items_) + 1
		repeat while i > 1 and (y of item (i - 1) of items_) > y
			set i to i - 1
		end repeat
		set rec to {y:y, el:k}
		if i > (count of items_) then
			set end of items_ to rec
		else if i is 1 then
			set beginning of items_ to rec
		else
			set items_ to (items 1 thru (i - 1) of items_) & {rec} & (items i thru -1 of items_)
		end if
	end repeat

	-- A reply whose start is above the visible part of the list goes through collect.js, which scrolls and checks
	-- that nothing between the markers was skipped: Duet keeps only part of the elements outside the visible area.
	-- So does a reply whose end marker is below the visible part (Duet keeps the start of a long new reply in view).
	-- (error:start-not-visible and error:off-screen make the adapter call collect.js.)
	tell application "System Events"
		set cvTop to item 2 of (get position of cv)
		set cvBottom to cvTop + (item 2 of (get size of cv))
	end tell
	set recs to {}
	set asked to false
	repeat with it_ in items_
		set el to el of it_
		set rec to {role:my attr(el, "AXRole"), ident:my attr(el, "AXIdentifier"), desc:my attr(el, "AXDescription"), val:my attr(el, "AXValue"), tbl:"", title:my attr(el, "AXTitle")}
		-- a heading keeps its level (1 to 6) in its text, so it comes back as #, ##, ### and so on
		if (role of rec) is "AXHeading" then set tbl of rec to my attr(el, "AXHeadingLevel")
		set end of recs to rec
		if (ident of rec) is "aibo-user-bubble" then
			-- this attempt's request (its bubble's description holds the request's first line)
			if (desc of rec) contains ("[hand-it-off request " & tag & "]") then set asked to true
		else if (role of rec) is "AXStaticText" then
			set v to val of rec
			if (y of it_) < cvTop - 1 and my firstLine(v) is in {"[result:" & tag & "]", "[failed:" & tag & "]"} then return "error:start-not-visible"
			if my lastLine(v) is ("[end:" & tag & "]") then
				tell application "System Events" to set b to (y of it_) + (item 2 of (get size of el))
				if b > cvBottom + 1 then return "error:off-screen"
			end if
		end if
	end repeat

	-- the own text of containers: tables as Markdown rows, code blocks as they are, anything else as its inner text
	repeat with j from 1 to count of recs
		set rec to item j of recs
		set el to el of item j of items_
		set r to role of rec
		if r is "AXScrollArea" then
			-- a code block is a scroll area around a text area that holds the code as it is
			set code to missing value
			tell application "System Events"
				try
					set code to value of (first UI element of el whose role is "AXTextArea")
				end try
			end tell
			if code is missing value then
				set tbl of item j of recs to my tableText(el)
			else
				set role of item j of recs to "AXCodeBlock"
				set tbl of item j of recs to code as text
			end if
		else if r is not in {"AXStaticText", "AXHeading", "AXButton"} then
			set tbl of item j of recs to my innerText(el, 0)
		end if
	end repeat
	set res to my replyFrom(recs, tag)
	-- the same for a reply whose end marker (checked above as text; here as a table's last row) is below the visible
	-- part: Duet keeps the start of a long new reply in view
	if res starts with "reply" then
		set endMark to "[end:" & tag & "]"
		repeat with j from 1 to count of recs
			set rec to item j of recs
			if (role of rec) is "AXScrollArea" and (tbl of rec) contains endMark then
				set el to el of item j of items_
				tell application "System Events" to set b to (y of item j of items_) + (item 2 of (get size of el))
				if b > cvBottom + 1 then return "error:off-screen"
			end if
		end repeat
	end if
	-- neither marker nor the request in the list: newer messages pushed all of it out, so collect.js looks further up
	if res is "waiting" and not asked then return "error:start-not-visible"
	return res
end run

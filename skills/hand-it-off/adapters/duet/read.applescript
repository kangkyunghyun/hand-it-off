-- Read one tagged Claude reply from the dedicated Duet channel window. Never clicks, types, or scrolls.
-- Usage: osascript read.applescript <tag> <app bundle id> <channel name>
-- The reply's first line must be exactly [result:<tag>] (or [failed:<tag>]) and its last line exactly [end:<tag>].
-- Children of the message list (identifier chat-collection-view) are not in time order, so they are sorted
-- by screen position first. Reading starts at a non-user element whose first line is the start marker and stays
-- inside that one Duet message. User bubbles (identifier aibo-user-bubble) never count as a start, because
-- the request itself contains the marker text.
-- A Duet message starts with an element whose description (or value) begins with "Claude, " followed by the
-- time and position; the following paragraphs of the same message have no description. If another message,
-- a user bubble, another tag, or an unknown container appears before the end marker, nothing is returned.
-- The end marker counts only as the last line of an element, and only if nothing but buttons and UI labels
-- follows it inside the same message.
-- Buttons (copy, email draft send, and so on) are never read. Table headers and UI labels are filtered.
-- Output: waiting | partial | error:<reason> | "reply", a newline, then the raw reply from the start marker
-- line to the end marker line. The core checks the markers again and strips them.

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

on isMessageStart(el)
	return (my attr(el, "AXDescription")) starts with "Claude, " or (my attr(el, "AXValue")) starts with "Claude, " or (my attr(el, "AXIdentifier")) is "aibo-user-bubble"
end isMessageStart

on run argv
	set tag to item 1 of argv
	set appId to item 2 of argv
	set chan to item 3 of argv
	set startOk to "[result:" & tag & "]"
	set startFail to "[failed:" & tag & "]"
	set endMark to "[end:" & tag & "]"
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
	set n to count of items_

	-- the same tag must start exactly one reply
	set nStart to 0
	set startAt to 0
	repeat with j from 1 to n
		set el to el of item j of items_
		if (my attr(el, "AXIdentifier")) is not "aibo-user-bubble" and (my attr(el, "AXRole")) is "AXStaticText" then
			set l to my firstLine(my attr(el, "AXValue"))
			if l is startOk or l is startFail then
				set nStart to nStart + 1
				set startAt to j
			end if
		end if
	end repeat
	if nStart > 1 then return "error:duplicate-tag"
	if nStart is 0 then
		-- only the end marker is visible: the start of the reply scrolled out of the accessibility tree
		repeat with rec in items_
			set el to el of rec
			if (my attr(el, "AXIdentifier")) is not "aibo-user-bubble" and (my lastLine(my attr(el, "AXValue"))) is endMark then return "error:start-not-visible"
		end repeat
		return "waiting"
	end if

	set body to ""
	set endAt to 0
	repeat with j from startAt to n
		set el to el of item j of items_
		set r to my attr(el, "AXRole")
		set v to my attr(el, "AXValue")
		if j > startAt then
			if my isMessageStart(el) then
				if (my attr(el, "AXIdentifier")) is "aibo-user-bubble" then return "error:reply-boundary"
				return "error:reply-split"
			end if
			if r is "AXStaticText" and my isMarker(v) and (my lastLine(v)) is not endMark then return "error:reply-boundary"
		end if
		if r is "AXButton" then
			-- buttons are never read
		else if r is "AXHeading" then
			set body to body & linefeed & "## " & v & linefeed
		else if r is "AXStaticText" then
			if not my isTail(v) then set body to body & v & linefeed
			if (my lastLine(v)) is endMark then
				set endAt to j
				exit repeat
			end if
		else if r is "AXScrollArea" then
			set t to my tableText(el)
			if t contains endMark then return "error:reply-boundary"
			if t is not "" then set body to body & linefeed & t & linefeed
		else
			-- an unknown container: the message boundary cannot be told, so stop
			return "error:reply-boundary"
		end if
	end repeat
	if endAt is 0 then return "partial"

	-- the end marker must close the message: only buttons and UI labels may follow it inside the message
	repeat with j from (endAt + 1) to n
		set el to el of item j of items_
		if my isMessageStart(el) then exit repeat
		set r to my attr(el, "AXRole")
		set v to my trimmed(my attr(el, "AXValue"))
		if r is not "AXButton" and v is not "" and not my isTail(v) then return "error:end-not-last"
	end repeat
	return "reply" & linefeed & body
end run

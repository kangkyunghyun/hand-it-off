-- Read one tagged Claude reply from the dedicated Duet channel window. Never clicks, types, or scrolls.
-- Usage: osascript read.applescript <tag> <app bundle id> <channel name>
-- The reply must start with the line [result:<tag>] (or [failed:<tag>]) and end with the line [end:<tag>].
-- Children of the message list (identifier chat-collection-view) are not in time order, so they are sorted
-- by screen position first. Reading starts at a non-user element that begins with the start marker and stays
-- inside that one Duet message. User bubbles (identifier aibo-user-bubble) never count as a start, because
-- the request itself contains the marker text.
-- A Duet message starts with an element whose description (or value) begins with "Claude, " followed by the
-- time and position; the following paragraphs of the same message have no description. If another message,
-- a user bubble, another tag, or an unknown container appears before the end marker, nothing is returned.
-- Buttons (copy, email draft send, and so on) are never read. Table headers and UI labels are filtered.
-- Output: waiting | partial | error:<reason> | "done" or "failed", a newline, then the body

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

on tabState(p, chan)
	tell application "System Events"
		set ws to (windows of p whose name is chan)
		if (count of ws) > 1 then return "ambiguous"
		if (count of ws) is 1 then
			try
				if (count of tab groups of item 1 of ws) > 0 then return "tabbed"
			end try
			return "standalone"
		end if
		repeat with w in windows of p
			try
				repeat with tg in tab groups of w
					repeat with rb in radio buttons of tg
						if (title of rb) is chan or (name of rb) is chan then return "tabbed"
					end repeat
				end repeat
			end try
		end repeat
	end tell
	return "not-open"
end tabState

on cutAtEnd(v, endMark)
	set AppleScript's text item delimiters to endMark
	set head to text item 1 of v
	set AppleScript's text item delimiters to ""
	return head
end cutAtEnd

on isMarker(v)
	return v starts with "[result:" or v starts with "[failed:" or v starts with "[end:"
end isMarker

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
	if tstate is "not-open" then return "error:channel-window-not-found"
	tell application "System Events" to set w to item 1 of (windows of p whose name is chan)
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

	-- the same tag must start exactly one reply
	set nStart to 0
	repeat with rec in items_
		set el to el of rec
		set v to my attr(el, "AXValue")
		if (my attr(el, "AXIdentifier")) is not "aibo-user-bubble" and (my attr(el, "AXRole")) is "AXStaticText" and (v starts with startOk or v starts with startFail) then set nStart to nStart + 1
	end repeat
	if nStart > 1 then return "error:duplicate-tag"

	set mode to ""
	set body to ""
	set finished to false
	repeat with rec in items_
		set el to el of rec
		set r to my attr(el, "AXRole")
		set i to my attr(el, "AXIdentifier")
		set d to my attr(el, "AXDescription")
		set v to my attr(el, "AXValue")
		if mode is "" then
			if i is not "aibo-user-bubble" and r is "AXStaticText" then
				if v starts with startOk then
					set mode to "done"
					set v to text ((count of startOk) + 1) thru -1 of (v & " ")
				else if v starts with startFail then
					set mode to "failed"
					set v to text ((count of startFail) + 1) thru -1 of (v & " ")
				end if
				if mode is not "" then
					if v contains endMark then
						set body to body & my cutAtEnd(v, endMark)
						set finished to true
						exit repeat
					end if
					set body to body & v & linefeed
				end if
			end if
		else
			if i is "aibo-user-bubble" then return "error:reply-boundary"
			if d starts with "Claude, " or v starts with "Claude, " then return "error:reply-split"
			if my isMarker(v) and not (v contains endMark) then return "error:reply-boundary"
			if r is "AXButton" then
				-- buttons are never read
			else if r is "AXHeading" then
				set body to body & linefeed & "## " & v & linefeed
			else if r is "AXStaticText" then
				if v contains endMark then
					set body to body & my cutAtEnd(v, endMark)
					set finished to true
					exit repeat
				end if
				if not my isTail(v) then set body to body & v & linefeed
			else if r is "AXScrollArea" then
				set t to my tableText(el)
				if t contains endMark then return "error:reply-boundary"
				if t is not "" then set body to body & linefeed & t & linefeed
			else
				-- an unknown container: the message boundary cannot be told, so stop
				return "error:reply-boundary"
			end if
		end if
	end repeat

	if mode is "" then
		-- only the end marker is visible: the start of the reply scrolled out of the accessibility tree
		repeat with rec in items_
			set el to el of rec
			if (my attr(el, "AXIdentifier")) is not "aibo-user-bubble" and (my attr(el, "AXValue")) contains endMark then return "error:start-not-visible"
		end repeat
		return "waiting"
	end if
	if not finished then return "partial"
	return mode & linefeed & body
end run

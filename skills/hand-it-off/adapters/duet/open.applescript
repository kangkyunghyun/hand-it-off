-- Open one Duet channel in its own window, or report the state of that window.
-- Usage: osascript open.applescript <app bundle id> <channel name> [status]
--   status: look only. First line standalone | tabbed | ambiguous | not-open | unknown (or error:app-not-running).
--   For standalone, two more lines: frontmost=yes|no and input=empty|text|unknown (the channel window's input box).
-- Opening uses only the sidebar row's secondary action "Open in New Window" (Korean UI: "새 창에서 열기").
-- It never selects a sidebar row, so the main window's view does not change, and it never closes a window.
-- It does nothing while Duet is the frontmost app (someone is using it).
-- Output: already-open | opened | error:<reason>

on findChannel(el, chan, depth)
	if depth > 12 then return missing value
	tell application "System Events"
		try
			set r to role of el
			set i to ""
			try
				set i to value of attribute "AXIdentifier" of el
			end try
			-- skip the message list so chat text is never matched
			if i is "chat-collection-view" or r is "AXTable" then return missing value
			if r is "AXStaticText" then
				set v to ""
				try
					set v to (value of el) as text
				end try
				if v is chan or v starts with (chan & ",") then return el
			end if
		end try
		try
			set kids to UI elements of el
		on error
			return missing value
		end try
		repeat with k in kids
			set f to my findChannel(contents of k, chan, depth + 1)
			if f is not missing value then return f
		end repeat
	end tell
	return missing value
end findChannel

-- Is the dedicated window a window of its own? A window attached as a tab of another window has a tab bar
-- (AXTabGroup); an unselected tab is missing from the window list and only shows up as a tab button.
-- Any error while looking returns "unknown", and callers then refuse to send or read.
on tabState(p, chan)
	tell application "System Events"
		try
			set ws to (windows of p whose name is chan)
		on error
			return "unknown"
		end try
		if (count of ws) > 1 then return "ambiguous"
		if (count of ws) is 1 then
			try
				set n to count of tab groups of item 1 of ws
			on error
				return "unknown"
			end try
			if n > 0 then return "tabbed"
			return "standalone"
		end if
		try
			repeat with w in windows of p
				repeat with tg in tab groups of w
					repeat with rb in radio buttons of tg
						if (title of rb) is chan or (name of rb) is chan then return "tabbed"
					end repeat
				end repeat
			end repeat
		on error
			return "unknown"
		end try
	end tell
	return "not-open"
end tabState

on findInput(el, depth)
	if depth > 14 then return missing value
	tell application "System Events"
		try
			set i to value of attribute "AXIdentifier" of el
			if i is "chat-input" then return el
			if i is in {"chat-collection-view", "aibo-approval-card"} then return missing value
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
			set r to my findInput(contents of k, depth + 1)
			if r is not missing value then return r
		end repeat
	end tell
	return missing value
end findInput

-- status: the window state, and for a usable window whether Duet is frontmost and whether its input box is empty
on probe(p, chan)
	set wstate to my tabState(p, chan)
	if wstate is not "standalone" then return wstate
	tell application "System Events"
		if frontmost of p then
			set fm to "yes"
		else
			set fm to "no"
		end if
		set w to item 1 of (windows of p whose name is chan)
	end tell
	set inp to "unknown"
	set t to my findInput(w, 0)
	if t is not missing value then
		tell application "System Events"
			try
				set v to value of attribute "AXValue" of t
				if v is missing value or (v as text) is "" then
					set inp to "empty"
				else
					set inp to "text"
				end if
			end try
		end tell
	end if
	return wstate & linefeed & "frontmost=" & fm & linefeed & "input=" & inp
end probe

on run argv
	set appId to item 1 of argv
	set chan to item 2 of argv
	tell application "System Events"
		if not (exists (first application process whose bundle identifier is appId)) then return "error:app-not-running"
		set p to first application process whose bundle identifier is appId
	end tell
	if (count of argv) > 2 and item 3 of argv is "status" then return my probe(p, chan)
	tell application "System Events"
		if frontmost of p then return "error:duet-in-use"
	end tell
	set tstate to my tabState(p, chan)
	if tstate is "tabbed" then return "error:channel-tabbed"
	if tstate is "ambiguous" then return "error:ambiguous-window"
	if tstate is "unknown" then return "error:window-state-unknown"
	if tstate is "standalone" then return "already-open"
	tell application "System Events" to set ws to windows of p
	if (count of ws) is 0 then return "error:no-window"
	set t to missing value
	repeat with w in ws
		set t to my findChannel(contents of w, chan, 0)
		if t is not missing value then exit repeat
	end repeat
	if t is missing value then return "error:channel-not-found"
	tell application "System Events"
		set ac to missing value
		repeat with a in actions of t
			if (description of a) is in {"Open in New Window", "새 창에서 열기"} then set ac to contents of a
		end repeat
		if ac is missing value then return "error:open-action-not-found"
		perform ac
	end tell
	repeat 20 times
		delay 0.25
		set tstate to my tabState(p, chan)
		if tstate is "tabbed" then return "error:channel-tabbed"
		if tstate is "unknown" then return "error:window-state-unknown"
		if tstate is "standalone" then return "opened"
	end repeat
	return "error:window-not-opened"
end run

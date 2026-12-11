-- Open one Duet channel in its own window, or report the state of that window.
-- Usage: osascript open.applescript <app bundle id> <channel name> [status]
--   status: print standalone | tabbed | ambiguous | not-open (or error:app-not-running) and do nothing else.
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

-- A channel window attached as a tab of another window has a tab bar (AXTabGroup);
-- if it is not the selected tab it is missing from the window list and only shows up as a tab button.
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

on run argv
	set appId to item 1 of argv
	set chan to item 2 of argv
	tell application "System Events"
		if not (exists (first application process whose bundle identifier is appId)) then return "error:app-not-running"
		set p to first application process whose bundle identifier is appId
	end tell
	if (count of argv) > 2 and item 3 of argv is "status" then return my tabState(p, chan)
	tell application "System Events"
		if frontmost of p then return "error:duet-in-use"
	end tell
	set tstate to my tabState(p, chan)
	if tstate is "tabbed" then return "error:channel-tabbed"
	if tstate is "ambiguous" then return "error:ambiguous-window"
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
		if tstate is "standalone" then return "opened"
	end repeat
	return "error:window-not-opened"
end run

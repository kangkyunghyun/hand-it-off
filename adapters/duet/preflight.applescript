-- Check what hand-it-off needs before it may type into Duet. Looks only: it never opens, selects, or clicks.
-- Usage: osascript preflight.applescript <app bundle id> <channel name>
-- Prints one line per check, in order: "ok <check>" or "fail <check> <detail>". A failed check that later
-- checks depend on ends the list (for example, nothing about windows can be read without Accessibility).
-- Checks: installed, running, automation, accessibility, main-window, tabbing, channel, window.
-- (macOS itself is checked by the adapter: without osascript this script cannot run.)

on findChannel(el, chan, depth)
	if depth > 12 then return missing value
	tell application "System Events"
		try
			set r to role of el
			set i to ""
			try
				set i to value of attribute "AXIdentifier" of el
			end try
			if i is "chat-collection-view" or r is "AXTable" then return missing value
			if r is "AXStaticText" then
				set v to ""
				try
					set v to (value of el) as text
				end try
				considering case, white space, hyphens, punctuation and diacriticals
					if v is chan or v starts with (chan & ",") then return el
				end considering
			end if
		end try
		try
			set kids to UI elements of el
		on error
			return missing value
		end try
	end tell
	repeat with k in kids
		set f to my findChannel(contents of k, chan, depth + 1)
		if f is not missing value then return f
	end repeat
	return missing value
end findChannel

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

on run argv
	set appId to item 1 of argv
	set chan to item 2 of argv
	set out to {}

	-- installed: Spotlight first, then the usual Applications folders (no app is launched)
	set found to ""
	try
		set found to do shell script "mdfind " & quoted form of ("kMDItemCFBundleIdentifier == '" & appId & "'") & " 2>/dev/null | head -n 1"
	end try
	if found is "" then
		try
			set found to do shell script "for a in /Applications/*.app \"$HOME\"/Applications/*.app; do [ \"$(defaults read \"$a/Contents/Info\" CFBundleIdentifier 2>/dev/null)\" = " & quoted form of appId & " ] && { echo \"$a\"; break; }; done; true"
		end try
	end if
	if found is "" then return "fail installed"
	set end of out to "ok installed"

	-- running: asking whether it runs does not launch it
	set isRunning to false
	try
		set isRunning to running of application id appId
	end try
	if not isRunning then return my joined(out & {"fail running"})
	set end of out to "ok running"

	-- automation: may this app send Apple events to System Events? (-1743 when not allowed)
	try
		tell application "System Events" to set n to count of processes
	on error errMsg number errNum
		return my joined(out & {"fail automation " & errNum})
	end try
	set end of out to "ok automation"

	-- accessibility: UI scripting must be allowed for the app that runs this command
	set axOk to false
	try
		tell application "System Events" to set axOk to UI elements enabled
	end try
	if axOk then
		try
			tell application "System Events" to set p to first application process whose bundle identifier is appId
			tell application "System Events" to set ws to windows of p
		on error errMsg number errNum
			set axOk to false
		end try
	end if
	if not axOk then return my joined(out & {"fail accessibility"})
	set end of out to "ok accessibility"

	-- main window or dedicated window: the main window (identifier "main") only appears once signed in
	set mainW to missing value
	set dedicated to {}
	repeat with w in ws
		set w to contents of w
		tell application "System Events"
			set nm to ""
			set ident to ""
			try
				set nm to name of w
			end try
			try
				set ident to (value of attribute "AXIdentifier" of w) as text
			end try
		end tell
		if ident is "main" then
			set mainW to w
		else if my sameName(nm, chan) then
			if not my hasOutline(w, 0) then set end of dedicated to w
		end if
	end repeat
	if mainW is missing value and (count of dedicated) is 0 then return my joined(out & {"fail main-window"})
	set end of out to "ok main-window"

	-- tabbing: the dedicated window must open as a window of its own
	set tm to ""
	try
		set tm to do shell script "defaults read " & quoted form of appId & " AppleWindowTabbingMode 2>/dev/null"
	end try
	if tm is "manual" then
		set end of out to "ok tabbing"
	else
		set end of out to "fail tabbing"
	end if

	-- channel and window
	if (count of dedicated) > 1 then
		set end of out to "ok channel"
		set end of out to "fail window ambiguous"
		return my joined(out)
	end if
	if (count of dedicated) is 1 then
		set end of out to "ok channel"
		try
			tell application "System Events" to set nTabs to count of tab groups of item 1 of dedicated
		on error
			set end of out to "fail window unknown"
			return my joined(out)
		end try
		if nTabs > 0 then
			set end of out to "fail window tabbed"
		else
			set end of out to "ok window"
		end if
		return my joined(out)
	end if
	if mainW is missing value then return my joined(out & {"fail channel unknown"})
	if my findChannel(mainW, chan, 0) is missing value then return my joined(out & {"fail channel"})
	set end of out to "ok channel"
	-- not open yet: hand-it-off opens it once with "Open in New Window"
	set end of out to "ok window not-open"
	return my joined(out)
end run

on joined(l)
	set AppleScript's text item delimiters to linefeed
	set s to l as text
	set AppleScript's text item delimiters to ""
	return s
end joined

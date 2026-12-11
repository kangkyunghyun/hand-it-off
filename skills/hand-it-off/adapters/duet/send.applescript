-- Type a message into the dedicated Duet channel window and press that window's composer Send button.
-- Usage: osascript send.applescript <message file> <app bundle id> <channel name> <press marker file>
-- Only the window titled exactly <channel name> is used. If it is missing, nothing is sent anywhere else.
-- Elements are found by accessibility identifier, not by visible text: input "chat-input", button "Send",
-- message list "chat-collection-view". The message list and approval cards are never searched, so buttons
-- inside chat content (such as an email draft's send button) are out of reach.
-- A button whose value, help, description, or title carries an email recipient or draft marker is refused.
-- Right before pressing, Duet must still not be frontmost and the input must hold exactly the typed text.
-- The script writes "pressing" to <press marker file> before it presses. From then on every failure is
-- "uncertain" (the message may have gone out); before that, failures are error:<reason> and nothing was sent.
-- Output: sent | uncertain | busy:<reason> | error:<reason>. If typed text could not be sent before pressing,
-- the input is cleared again, but only while it still holds exactly our text.

on findId(el, target, depth)
	if depth > 14 then return missing value
	tell application "System Events"
		try
			set i to value of attribute "AXIdentifier" of el
			if i is target then return el
			if i is in {"chat-collection-view", "aibo-approval-card"} then return missing value
		end try
		try
			if role of el is in {"AXOutline", "AXRow", "AXTable"} then return missing value
			if (role of el is "AXScrollArea") and (description of el is in {"Messages", "메시지"}) then return missing value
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

on isMailButton(b)
	-- AppleScript "contains" ignores case by default
	set guard to (my attr(b, "AXValue")) & " " & (my attr(b, "AXHelp")) & " " & (my attr(b, "AXDescription")) & " " & (my attr(b, "AXTitle"))
	repeat with w in {"To:", "Recipient", "draft", "email", "e-mail", "mail", "받는 사람", "수신자", "초안", "이메일", "메일"}
		if guard contains (contents of w) then return true
	end repeat
	return false
end isMailButton

on clearInput(t)
	tell application "System Events"
		try
			set value of attribute "AXValue" of t to ""
		end try
	end tell
end clearInput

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

on sameText(a, b)
	considering case, white space, hyphens, punctuation and diacriticals
		return a is b
	end considering
end sameText

-- clear the input only while it still holds exactly our text
on clearOurs(t, msg)
	if my sameText(my attr(t, "AXValue"), msg) then my clearInput(t)
end clearOurs

on run argv
	set msgPath to item 1 of argv
	set appId to item 2 of argv
	set chan to item 3 of argv
	set markPath to item 4 of argv
	set msg to read (POSIX file msgPath) as «class utf8»
	tell application "System Events"
		if not (exists (first application process whose bundle identifier is appId)) then return "error:app-not-running"
		set p to first application process whose bundle identifier is appId
		-- someone is using Duet: do not type
		if frontmost of p then return "busy:duet-in-use"
	end tell
	set tstate to my tabState(p, chan)
	if tstate is "tabbed" then return "error:channel-tabbed"
	if tstate is "ambiguous" then return "error:ambiguous-window"
	if tstate is "unknown" then return "error:window-state-unknown"
	if tstate is "not-open" then return "error:channel-window-not-found"
	tell application "System Events" to set w to item 1 of (windows of p whose name is chan)

	set t to my findId(w, "chat-input", 0)
	if t is missing value then return "error:input-not-found"
	-- text already in the input may be someone's draft: never overwrite it
	if (my attr(t, "AXValue")) is not "" then return "busy:input-not-empty"
	tell application "System Events"
		set value of attribute "AXValue" of t to msg
		delay 0.5
	end tell
	if (my attr(t, "AXValue")) is "" then return "error:set-value-failed"
	-- composer: three levels above the input. findId skips the message list inside it.
	tell application "System Events" to set g to value of attribute "AXParent" of (value of attribute "AXParent" of (value of attribute "AXParent" of t))

	set b to my findId(g, "Send", 0)
	if b is missing value then
		my clearOurs(t, msg)
		return "error:send-button-not-found"
	end if
	if my isMailButton(b) then
		my clearOurs(t, msg)
		return "error:mail-button-refused"
	end if
	if (my attr(b, "AXRole")) is not "AXButton" then
		my clearOurs(t, msg)
		return "error:send-not-button"
	end if

	-- last check right before pressing: nobody came to Duet, and the input holds exactly what we typed
	tell application "System Events" to set fm to frontmost of p
	if fm then
		my clearOurs(t, msg)
		return "busy:duet-in-use"
	end if
	if not my sameText(my attr(t, "AXValue"), msg) then return "error:input-changed"

	do shell script "printf pressing > " & quoted form of markPath
	try
		tell application "System Events"
			perform action "AXPress" of b
			delay 1
			-- read the input directly: a failed read must not look like an empty box
			set leftText to value of attribute "AXValue" of t
		end tell
		if leftText is not missing value and (leftText as text) is not "" then return "uncertain"
	on error
		return "uncertain"
	end try
	return "sent"
end run

-- Type a message into the dedicated Duet channel window and press that window's composer Send button.
-- Usage: osascript send.applescript <message file> <app bundle id> <channel name> <press marker file> [time limit]
-- Only the window titled exactly <channel name> is used. If it is missing, nothing is sent anywhere else.
-- Elements are found by accessibility identifier, not by visible text: input "chat-input", button "Send",
-- message list "chat-collection-view". The message list and approval cards are never searched, so buttons
-- inside chat content (such as an email draft's send button) are out of reach.
-- The composer must hold exactly one button with identifier "Send". A button whose value, help, description,
-- or title carries an email recipient or draft marker is refused.
-- Right before pressing, Duet must still not be frontmost and the input must hold exactly the typed text.
-- The script writes "pressing" to <press marker file> before it presses. From then on every failure is
-- "uncertain" (the message may have gone out); before that, failures are error:<reason> and nothing was sent.
-- The caller stops the script after [time limit] seconds (default 30). Send is pressed only while at least 10 s
-- (half the limit, for a short limit) are left, so the limit does not cut off the check after the press; with less
-- time left the answer is busy:slow (nothing pressed; the caller tries again), but only after the input was read
-- again and still held exactly our text, which is then cleared; if it was empty or changed, the answer is uncertain.
-- After pressing, the send counts as done when, within about 6 s, the input is empty again or the request shows up as the
-- user's message in the message list. Otherwise the answer is uncertain:<reason>.
-- Output: sent (then a line by=input-cleared or by=new-message) | uncertain[:<reason>] | busy:<reason> | error:<reason>. If typed text could not be sent before pressing,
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

-- every element with this identifier under el, skipping the message list and approval cards as findId does
on findAllId(el, target, depth, acc)
	if depth > 14 then return acc
	tell application "System Events"
		try
			set i to value of attribute "AXIdentifier" of el
			if i is target then set end of acc to el
			if i is in {"chat-collection-view", "aibo-approval-card"} then return acc
		end try
		try
			if role of el is in {"AXOutline", "AXRow", "AXTable"} then return acc
			if (role of el is "AXScrollArea") and (description of el is in {"Messages", "메시지"}) then return acc
		end try
		try
			set kids to UI elements of el
		on error
			return acc
		end try
	end tell
	repeat with k in kids
		set acc to my findAllId(contents of k, target, depth + 1, acc)
	end repeat
	return acc
end findAllId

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

on sameText(a, b)
	considering case, white space, hyphens, punctuation and diacriticals
		return a is b
	end considering
end sameText

-- clear the input only while it still holds exactly our text
on clearOurs(t, msg)
	if my sameText(my attr(t, "AXValue"), msg) then my clearInput(t)
end clearOurs

-- bubbleCount: how many user messages carry our first line (which holds this attempt's tag). texts holds one
-- {description, value} pair per user message; Duet keeps the text in the description, after a speaker label
-- ("나: ..."), so a first line that ends with ours counts. Pure: tests call it with made-up texts.
on bubbleCount(texts, firstLine)
	set n to 0
	repeat with pair in texts
		set hit to false
		repeat with v in (contents of pair)
			set v to contents of v
			if v is not "" then
				if (paragraph 1 of v) ends with firstLine then set hit to true
			end if
		end repeat
		if hit then set n to n + 1
	end repeat
	return n
end bubbleCount

-- requestCount: bubbleCount over the dedicated window's user messages, or -1 when the list cannot be read
on requestCount(w, firstLine)
	try
		set cv to my findMessages(w, 0)
		if cv is missing value then return -1
		set texts to {}
		tell application "System Events" to set kids to UI elements of cv
		repeat with k in kids
			set k to contents of k
			if (my attr(k, "AXIdentifier")) is "aibo-user-bubble" then set end of texts to {my attr(k, "AXDescription"), my attr(k, "AXValue")}
		end repeat
		return my bubbleCount(texts, firstLine)
	on error
		return -1
	end try
end requestCount

-- pressedResult: after the press, what shows the message went out: "by=input-cleared" if the input is empty again (leftText "" or missing value; "?" when it
-- could not be read), or "by=new-message" if more user messages carry our first line than right before the press. An older message
-- with the same marker (the same id posted again, from another work folder for example) is in the baseline, so it
-- never counts. Without a baseline (-1) or a count (-1) the message check is not used. Otherwise "". Pure.
on pressedResult(leftText, baseline, nowCount)
	if leftText is missing value then return "by=input-cleared"
	if (leftText as text) is "" then return "by=input-cleared"
	if baseline >= 0 and nowCount > baseline then return "by=new-message"
	return ""
end pressedResult

-- findMessages: the message list (identifier chat-collection-view); only looked at, never searched for buttons
on findMessages(el, depth)
	if depth > 14 then return missing value
	tell application "System Events"
		try
			if (value of attribute "AXIdentifier" of el) is "chat-collection-view" then return el
		end try
		try
			if role of el is in {"AXOutline", "AXRow", "AXTable"} then return missing value
		end try
		try
			set kids to UI elements of el
		on error
			return missing value
		end try
	end tell
	repeat with k in kids
		set r to my findMessages(contents of k, depth + 1)
		if r is not missing value then return r
	end repeat
	return missing value
end findMessages

-- backOff: give up before pressing, with the answer the caller may retry. Only if the input still holds exactly
-- our text is it cleared and the busy answer returned (nothing pressed, safe to try again). If it is empty or holds
-- other text, someone may have sent our text in the meantime, so the answer is uncertain and nothing is retried.
on backOff(t, msg, reason)
	tell application "System Events"
		try
			set cur to value of attribute "AXValue" of t
		on error
			return "uncertain"
		end try
	end tell
	if cur is missing value then return "uncertain"
	if not my sameText(cur as text, msg) then return "uncertain"
	my clearInput(t)
	return reason
end backOff

on run argv
	set msgPath to item 1 of argv
	set appId to item 2 of argv
	set chan to item 3 of argv
	set markPath to item 4 of argv
	set t0 to current date
	set limit to 30
	if (count of argv) > 4 then
		try
			set limit to (item 5 of argv) as integer
		end try
	end if
	set spare to 10
	if limit < 20 then set spare to limit div 2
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
	tell application "System Events" to set w to my dedicatedWindow(p, chan)

	set t to my findId(w, "chat-input", 0)
	if t is missing value then return "error:input-not-found"
	-- text already in the input may be someone's draft: never overwrite it. Read it directly, so that a
	-- failed read stops here instead of looking like an empty box.
	tell application "System Events"
		try
			set cur to value of attribute "AXValue" of t
		on error
			return "error:input-unreadable"
		end try
	end tell
	if cur is not missing value and (cur as text) is not "" then return "busy:input-not-empty"
	tell application "System Events"
		set value of attribute "AXValue" of t to msg
		delay 0.5
	end tell
	if (my attr(t, "AXValue")) is "" then return "error:set-value-failed"
	-- composer: three levels above the input. findId skips the message list inside it.
	tell application "System Events" to set g to value of attribute "AXParent" of (value of attribute "AXParent" of (value of attribute "AXParent" of t))

	-- the composer must hold exactly one Send button; none or several means we cannot tell which one is ours
	set sends to my findAllId(g, "Send", 0, {})
	if (count of sends) is 0 then
		my clearOurs(t, msg)
		return "error:send-button-not-found"
	end if
	if (count of sends) > 1 then
		my clearOurs(t, msg)
		return "error:send-button-not-unique"
	end if
	set b to item 1 of sends
	if my isMailButton(b) then
		my clearOurs(t, msg)
		return "error:mail-button-refused"
	end if
	if (my attr(b, "AXRole")) is not "AXButton" then
		my clearOurs(t, msg)
		return "error:send-not-button"
	end if

	-- baseline for the check after the press: user messages already carrying our first line (-1: not readable)
	set firstLine to paragraph 1 of msg
	set baseline to my requestCount(w, firstLine)
	-- press only with time to spare: a time limit hit after the press would leave the send uncertain
	if ((current date) - t0) > (limit - spare) then return my backOff(t, msg, "busy:slow")
	-- last check right before pressing: nobody came to Duet, and the input holds exactly what we typed
	tell application "System Events" to set fm to frontmost of p
	if fm then return my backOff(t, msg, "busy:duet-in-use")
	if not my sameText(my attr(t, "AXValue"), msg) then return "error:input-changed"

	do shell script "printf pressing > " & quoted form of markPath
	try
		tell application "System Events" to perform action "AXPress" of b
	on error
		return "uncertain:press-failed"
	end try
	-- Sent when, within about 6 s, the input is empty again (found afresh each time: Duet may rebuild the composer, and a
	-- stale reference would fail to read) or a new user message carrying our first line (this attempt's tag) shows
	-- up, compared with the baseline taken before the press. Otherwise uncertain, with the reason for the log.
	set why to "input-not-cleared"
	set tp to current date
	repeat
		delay 0.5
		set leftText to "?"
		set t2 to my findId(w, "chat-input", 0)
		if t2 is missing value then
			set why to "input-not-found"
		else
			tell application "System Events"
				try
					-- read directly: a failed read must not look like an empty box
					set leftText to value of attribute "AXValue" of t2
				on error
					set why to "input-unreadable"
				end try
			end tell
		end if
		set nowCount to -1
		if baseline >= 0 then set nowCount to my requestCount(w, firstLine)
		set pr to my pressedResult(leftText, baseline, nowCount)
		if pr is not "" then return "sent" & linefeed & pr
		if ((current date) - tp) >= 6 then exit repeat
	end repeat
	return "uncertain:" & why
end run

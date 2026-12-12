[hio request {{TAG}}]
Please handle the one request below. It came from a tool on my computer, which reads your reply from this chat.

--- request ---
{{BODY}}
--- end of request ---

How to reply:
1. Answer only in this conversation. Do not send, reply to, forward, delete, or archive any email or message, do not create or change calendar events, contacts, or tasks, and do not use any other app or account. Reading public web pages is fine. If the request needs any of that, reply with the failure form in step 7 instead.
2. Write the whole result in one chat message, in one turn, without asking anything first. Do not repeat the first line of this message.
3. The first line of that message is exactly [result:{{TAG}}] and nothing else.
4. Then write the result in Markdown, in the language of the request. Write every source as a full plain-text URL (https://...) next to the fact it supports, not as linked text. Put code in fenced code blocks (```), each fence on a line of its own, and do not write the markers inside a code block.
5. The last line of the message is exactly [end:{{TAG}}] and nothing else, with an empty line before it (right under a table, it would become a table row).
6. If the request asks for a file, name it <name>-{{TAG}}.<extension> (for example table-{{TAG}}.md) and write its full contents in the message between a line [file:<file name>] and a line [end-file:<file name>], each with an empty line before and after it. Only .md, .csv, and .svg (as text) are received.
7. If you cannot do the request, make the first line [failed:{{TAG}}], give the reason in one line, and end with [end:{{TAG}}].

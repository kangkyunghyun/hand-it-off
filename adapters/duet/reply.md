[hand-it-off request {{TAG}}]
Please handle the one request below.

--- request ---
{{BODY}}
--- end of request ---

How to reply:
1. Do not use Mac folders or a connected computer. Do the work inside Duet and write the full result directly in this chat reply.
2. The first line of the reply is exactly [result:{{TAG}}] and nothing else.
3. Then write the result in Markdown, in the language of the request. Write every source as a full plain-text URL (https://...) next to the fact it supports, not as linked text: link addresses are lost when the reply is read.
4. Send the whole reply as one message. Do not use code blocks: a code block splits the reply into several messages and then it cannot be received. If file contents are needed, paste them into the body without a code block.
5. The last line of the reply is exactly [end:{{TAG}}] and nothing else, with an empty line before it (right under a table, it would become a table row).
6. If the request asks for a file: for a .md or .csv file, write its full contents in the reply between a line [file:<name>] and a line [end-file:<name>], each with an empty line before and after it. <name> ends with -{{TAG}} before the extension, for example table-{{TAG}}.md. For any other file (an image, a PDF), attach it as usual with -{{TAG}} at the end of its name, and write a line [attachment:<name>] for it; it cannot be received, so it stays in this chat.
7. If you cannot do the request, make the first line [failed:{{TAG}}], give the reason in one line, and end with [end:{{TAG}}].

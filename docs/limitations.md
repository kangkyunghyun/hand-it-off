# Known limitations

- macOS only: hand-it-off drives Mac apps through Accessibility.
- Duet was tested on one Mac with Korean UI. English UI names ("Open in New Window", the "Messages" list) are accepted but untested.
- Duet splits a reply that contains code blocks into several messages; such a reply is rejected, not saved partially, and stays in the dedicated window. An end marker that Duet's Markdown puts into a table, as the table's last row, is accepted. The end marker must be the reply's last line, and an empty reply counts as a failure.
- If a long reply's start scrolls out of the window, it cannot be read (`waiting:start-not-visible`). Split large results into several requests, or scroll the dedicated window up and run `wait <id>` again.
- Link addresses cannot be read from Duet's window, so Duet is asked to write plain-text URLs.
- Tab detection was measured only for a separate window; a window attached as a tab was not reproduced.
- Whether requests show up in Duet's memory or briefings is not verified.
- Missing Accessibility or Automation permission was tested only with a fake `osascript`. The setup check cannot tell reliably whether Duet is signed in; it checks that Duet's main window (or the dedicated window) is there.
- Files: `.md`, `.csv`, and images (`.svg`, `.png`, `.jpg`, `.jpeg`) come back as text in the reply (see [cli.md](cli.md#files)). Duet renders the reply as Markdown, and the reader turns it back into Markdown (headings, lists, tables), so a Markdown file's formatting may differ from Duet's original; links keep only their text.
- Images come as base64, because Duet's chat refuses raw SVG markup. Duet has to write out every base64 character, so only small images are practical: in the live run a 649-byte SVG and a 141-byte PNG. In that run Duet also sent each file section as a message of its own, and the reader rejects a reply split over several messages (`reply-split`), so images are received only once the reader joins Duet's consecutive messages.
- The warning for a saved SVG (script, event handler, external reference, and the like) is not complete: an SVG without a warning can still be unsafe in a browser. Open received SVGs in an image viewer.
- PDFs and other attachments are not received. Duet keeps no local copy of an attachment until someone opens or saves it, the attachment card shows no file path, and its save and open actions show windows (a save sheet, Finder, Preview), so they stay in the dedicated window.
- Not supported yet: Muse, binary attachments, Duet's connected-computer mode, recurring Duet tasks.

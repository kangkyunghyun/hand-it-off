// Pure functions that pick one hio reply out of what Pickle's main chat shows, with no access to the app.
// pickle.js (JavaScript for Automation) evaluates this file and passes it one entry per row of the chat;
// tests/pickle-read.sh runs the same file under node with made-up rows.
//
// Pickle has no conversation of its own for hio, so the rows include the user's other messages (mail summaries and
// the like). The rules here keep them out of every result:
// - Only the user message that carries this attempt's request line ("[hio request <tag>]") and the rows after it are
//   looked at. Everything before it is skipped by position and never turned into output.
// - After it, only the one Pickle message whose lines include this attempt's start marker is returned. Other rows
//   are counted, never copied.
// - Every result other than "reply" is a code and counts. No text of any row is ever part of it.
//
// A row: {speaker: 'user' | 'pickle' | 'unknown' | 'other', text: string}. 'unknown' is a row Pickle shows off
// screen as one text, without telling who wrote it; 'other' is a row without a message (a date line).

var PickleReply = (function () {
  'use strict';

  function requestLine(tag) { return '[hio request ' + tag + ']'; }
  function lines(text) { return String(text || '').split(/\r?\n/); }
  function bare(s) { return s.replace(/^[ \t|]+|[ \t|]+$/g, ''); }
  function lineIndex(ls, marker) {
    for (var i = 0; i < ls.length; i++) if (bare(ls[i]) === marker) return i;
    return -1;
  }

  // findStart(rows, tag) -> {code: 'found', index} | {code: 'waiting'} | {code: 'duplicate-tag'}
  // The request is a row that is not Pickle's and has the request line as a line of its own.
  function findStart(rows, tag) {
    var line = requestLine(tag), found = -1, n = 0;
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].speaker === 'pickle' || rows[i].speaker === 'other') continue;
      if (lineIndex(lines(rows[i].text), line) >= 0) { found = i; n++; }
    }
    if (n === 0) return { code: 'waiting' };
    if (n > 1) return { code: 'duplicate-tag' };
    return { code: 'found', index: found };
  }

  // selectReply(after, tag): the rows after the request, in order.
  // -> {code: 'reply', text, fields} | {code: 'waiting'} | {code: 'partial'} |
  //    {code: 'reply-split' | 'end-not-last' | 'duplicate-tag', fields}
  function selectReply(after, tag) {
    var ok = '[result:' + tag + ']', bad = '[failed:' + tag + ']', end = '[end:' + tag + ']';
    var skipped = 0, hit = -1, hitLines = null, seen = 0;
    for (var i = 0; i < after.length; i++) {
      var r = after[i];
      if (r.speaker === 'other') continue;   // a date line or anything without text
      if (r.speaker === 'user') { if (hit >= 0) break; continue; }
      seen++;
      var ls = lines(r.text);
      var s = lineIndex(ls, ok);
      if (s < 0) s = lineIndex(ls, bad);
      if (s < 0) {
        if (hit >= 0 && lineIndex(hitLines, end) < 0 && lineIndex(ls, end) >= 0) return { code: 'reply-split', fields: { messages: seen } };
        if (hit < 0) skipped++;
        continue;
      }
      if (hit >= 0) return { code: 'duplicate-tag', fields: { messages: seen } };
      hit = i;
      hitLines = ls.slice(s);
    }
    if (hit < 0) return { code: 'waiting' };
    var e = lineIndex(hitLines, end);
    if (e < 0) return { code: 'partial' };
    for (var j = e + 1; j < hitLines.length; j++) {
      if (hitLines[j].trim() !== '') return { code: 'end-not-last', fields: { skipped: skipped } };
    }
    return { code: 'reply', text: hitLines.slice(0, e + 1).join('\n'), fields: { skipped: skipped } };
  }

  return { requestLine: requestLine, findStart: findStart, selectReply: selectReply };
})();

if (typeof module !== 'undefined' && module.exports) module.exports = PickleReply;

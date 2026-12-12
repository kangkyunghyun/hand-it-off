// Pure functions that pick one hio reply out of a snapshot of Muse's chat, with no access to the app.
// muse.js (JavaScript for Automation) evaluates this file and passes it what it read from the accessibility tree;
// tests/muse-read.sh runs the same file under node with made-up trees.
//
// Muse has one chat, the user's own, so the snapshot holds the user's other messages too. The rules here keep them
// out of every result:
// - Only the user message that carries this attempt's request line ("[hio request <tag>]") and what comes after it
//   is looked at. Everything before it is skipped by position and never turned into text.
// - After it, only the one assistant message whose lines include this attempt's start marker is turned into text.
//   Other messages (Muse's "working on it" note, notifications) are counted, never copied.
// - Every result other than "reply" is a code and counts. No text of any message is ever part of it.
//
// A snapshot node: {r: role, s: subrole, c: [DOM classes], v: value, t: title, d: description, u: URL,
// h: heading level, x: a code block's whole text, k: [children]}. All fields are optional.

var MuseReply = (function () {
  'use strict';

  // The text Muse puts in front of a message it has not drawn (off screen), by UI language.
  var USER_PREFIXES = ['User message: ', '사용자 메시지: '];
  var ASSISTANT_PREFIXES = ['Assistant message: ', '어시스턴트 메시지: '];

  function has(node, cls) { return !!(node && node.c && node.c.indexOf(cls) >= 0); }
  function kids(node) { return (node && node.k) || []; }
  function startsWithAny(s, list) {
    for (var i = 0; i < list.length; i++) if (s.indexOf(list[i]) === 0) return list[i];
    return '';
  }

  // kind of one child of the message log: user, assistant, or other (date lines, action buttons, empty groups)
  function kind(node) {
    if (!node) return 'other';
    if (node.r === 'AXStaticText') {
      var v = node.v || '';
      if (startsWithAny(v, USER_PREFIXES)) return 'user';
      if (startsWithAny(v, ASSISTANT_PREFIXES)) return 'assistant';
      return 'other';
    }
    if (has(node, 'hatch-chat-groupable-bubble')) return 'user';
    if (has(node, 'flex-col') && has(node, 'flex') && node.r === 'AXGroup') return 'assistant';
    return 'other';
  }

  // the plain text of a user message: the surrogate's text after its prefix, or the bubble's text body
  function userText(node) {
    if (node.r === 'AXStaticText') {
      var v = node.v || '';
      return v.slice(startsWithAny(v, USER_PREFIXES).length);
    }
    var out = [];
    (function walk(n, inBody) {
      var body = inBody || has(n, 'whitespace-pre-wrap');
      if (body && n.r === 'AXStaticText' && typeof n.v === 'string') out.push(n.v);
      kids(n).forEach(function (k) { walk(k, body); });
    })(node, false);
    return out.join('');
  }

  function requestLine(tag) { return '[hio request ' + tag + ']'; }
  function lineIn(text, line) {
    var lines = String(text).split(/\r?\n/);
    for (var i = 0; i < lines.length; i++) if (lines[i].trim() === line) return true;
    return false;
  }

  // findStart(shallow, tag): shallow is one {kind, text} per log child, text only for user messages.
  // -> {code: 'found', index} | {code: 'waiting'} (not there, or not drawn yet) | {code: 'duplicate-tag'}
  function findStart(shallow, tag) {
    var line = requestLine(tag), found = -1, n = 0;
    for (var i = 0; i < shallow.length; i++) {
      if (shallow[i].kind !== 'user') continue;
      if (lineIn(shallow[i].text || '', line)) { found = i; n++; }
    }
    if (n === 0) return { code: 'waiting' };
    if (n > 1) return { code: 'duplicate-tag' };
    return { code: 'found', index: found };
  }

  // ---- Markdown from what Muse draws ----

  function cellText(node) {
    var parts = [];
    (function walk(n) {
      if (n.r === 'AXStaticText' && typeof n.v === 'string') { parts.push(n.v); return; }
      if (n.r === 'AXLink') { parts.push(linkText(n)); return; }
      kids(n).forEach(walk);
    })(node);
    return parts.join('').replace(/\s*\n\s*/g, ' ').replace(/\|/g, '\\|').trim();
  }

  function linkText(n) {
    var t = '';
    (function walk(m) { if (m.r === 'AXStaticText' && typeof m.v === 'string') t += m.v; kids(m).forEach(walk); })(n);
    var u = n.u || '';
    if (!u || u === t || u === t + '/' || t === '') return t || u;
    return t + ' (' + u + ')';
  }

  function table(node) {
    var rows = [];
    (function walk(n) {
      if (n.r === 'AXRow') {
        var cells = kids(n).filter(function (c) { return c.r === 'AXCell'; }).map(cellText);
        rows.push(cells);
        return;
      }
      if (n.r === 'AXColumn') return;   // columns repeat the cells
      kids(n).forEach(walk);
    })(node);
    if (!rows.length) return '';
    var w = 0;
    rows.forEach(function (r) { if (r.length > w) w = r.length; });
    var line = function (r) { var a = r.slice(); while (a.length < w) a.push(''); return '| ' + a.join(' | ') + ' |'; };
    var sep = [];
    for (var i = 0; i < w; i++) sep.push('---');
    var out = [line(rows[0]), '| ' + sep.join(' | ') + ' |'];
    for (var j = 1; j < rows.length; j++) out.push(line(rows[j]));
    return out.join('\n');
  }

  // a code block: Muse draws it as a preformatted group (older trees may carry hljs or language-* classes)
  function isCode(n) {
    return n.r === 'AXGroup' && (n.s === 'AXPreformattedStyleGroup' || has(n, 'hljs') ||
      (n.c || []).some(function (c) { return /^language-/.test(c); }));
  }
  function isCssList(n) { return (n.r === 'AXGroup' || n.r === 'AXList') && (has(n, 'list-disc') || has(n, 'list-decimal')); }
  function isInlineCode(n) { return n.r === 'AXGroup' && n.s === 'AXCodeStyleGroup'; }
  // a paragraph: a group whose children are all text, links, or inline code, with some text
  function isParagraph(n) {
    var k = kids(n), text = false;
    if (!k.length) return false;
    for (var i = 0; i < k.length; i++) {
      var c = k[i];
      if (c.r === 'AXStaticText') { text = true; continue; }
      if (c.r === 'AXLink' || isInlineCode(c)) { text = true; continue; }
      return false;
    }
    return text;
  }
  // a paragraph's Markdown: its pieces in order (inline code in backticks, a link with its address), with the
  // spaces and line breaks between them taken from the paragraph's text as drawn (n.x), when there is one
  function paragraph(n) {
    var segs = kids(n).map(function (c) {
      if (c.r === 'AXStaticText') return { t: c.v || '', md: c.v || '' };
      if (c.r === 'AXLink') { var t = rawText(c); return { t: t, md: linkText(c) }; }
      var code = rawText(c);
      return { t: code, md: '`' + code + '`' };
    });
    if (typeof n.x !== 'string') return segs.map(function (g) { return g.md; }).join('');
    var x = n.x, at = 0, out = '';
    segs.forEach(function (g) {
      var i = g.t === '' ? -1 : x.indexOf(g.t, at);
      if (i >= 0) { out += x.slice(at, i); at = i + g.t.length; }
      out += g.md;
    });
    return out;
  }
  function rawText(n) {
    var s = '';
    (function walk(m) { if (m.r === 'AXStaticText' && typeof m.v === 'string') s += m.v; kids(m).forEach(walk); })(n);
    return s;
  }
  function codeBlock(n, label) {
    var lang = label || '';
    (n.c || []).forEach(function (c) { var m = /^language-([A-Za-z0-9_+.#-]+)$/.exec(c); if (m && !lang) lang = m[1]; });
    var body = (typeof n.x === 'string' ? n.x : rawText(n)).replace(/\n$/, '');
    return '```' + lang + '\n' + body + '\n```';
  }

  // blocks(node) -> list of Markdown blocks (strings) for one drawn assistant message
  function blocks(node) {
    var out = [];
    var inline = [];
    function flush() {
      var s = inline.join('');
      inline = [];
      if (s.trim() !== '') out.push(s.replace(/[ \t]+$/gm, ''));
    }
    function list(n, depth, acc) {
      var top = !acc;
      acc = acc || [];
      kids(n).forEach(function (item) {
        var marker = '', body = [], sub = [];
        kids(item).forEach(function (c) {
          if (c.r === 'AXListMarker') { marker = (c.v || '').trim(); return; }
          if (c.r === 'AXList') { sub.push(c); return; }
          body.push(c);
        });
        var m = /^[0-9]+[.)]?$/.test(marker) ? marker.replace(/[.)]?$/, '.') : '-';
        var text = body.map(function (b) { return b.r === 'AXStaticText' ? (b.v || '') : blocks(b).join(' '); }).join('').trim();
        acc.push(new Array(depth + 1).join('   ') + m + ' ' + text);
        sub.forEach(function (s) { list(s, depth + 1, acc); });
      });
      if (top && acc.length) out.push(acc.join('\n'));
    }
    // Muse draws a list as a group (a nested one as a list) with the class list-disc or list-decimal, one group per
    // item; a top-level item has no marker element, a nested one may. Numbers are written from the order.
    function cssList(n, depth, acc) {
      var top = !acc, numbered = has(n, 'list-decimal'), i = 0;
      acc = acc || [];
      kids(n).forEach(function (item) {
        var sub = [], body = [];
        kids(item).forEach(function (c) { if (c.r !== 'AXListMarker') (isCssList(c) ? sub : body).push(c); });
        i++;
        var shell = { r: 'AXGroup', x: item.x, k: body };
        var text = (isParagraph(shell) ? paragraph(shell) : blocks(shell).join(' ')).replace(/\s*\n\s*/g, ' ').trim();
        acc.push(new Array(depth + 1).join('   ') + (numbered ? i + '.' : '-') + ' ' + text);
        sub.forEach(function (l) { cssList(l, depth + 1, acc); });
      });
      if (top && acc.length) out.push(acc.join('\n'));
    }
    function walk(n) {
      if (n.r === 'AXButton' || n.r === 'AXPopUpButton') return;   // copy, react, reply: not content
      if (isCssList(n)) { flush(); cssList(n, 0, null); return; }
      if (n.r === 'AXStaticText') { if (typeof n.v === 'string') inline.push(n.v); return; }
      if (n.r === 'AXLink') { inline.push(linkText(n)); return; }
      if (n.r === 'AXHeading') { flush(); var lv = n.h >= 1 && n.h <= 6 ? n.h : 2; out.push(new Array(lv + 1).join('#') + ' ' + rawText(n).trim()); return; }
      if (n.r === 'AXTable') { flush(); var t = table(n); if (t) out.push(t); return; }
      if (n.r === 'AXList') { flush(); list(n, 0, null); return; }
      if (isCode(n)) { flush(); out.push(codeBlock(n)); return; }
      if (isParagraph(n)) { flush(); var p = paragraph(n); if (p.trim() !== '') out.push(p.replace(/[ \t]+$/gm, '')); return; }
      if (n.r === 'AXGroup' && n.s !== 'AXEmptyGroup') { flush(); children(n); flush(); return; }
      children(n);
    }
    // Muse puts a code block's language as a text right before the block, with copy buttons in between
    function children(n) {
      var k = kids(n);
      for (var i = 0; i < k.length; i++) {
        var c = k[i];
        if (c.r === 'AXStaticText' && /^[A-Za-z0-9_+#.-]{1,20}$/.test(c.v || '')) {
          var j = i + 1;
          while (j < k.length && (k[j].r === 'AXButton' || k[j].r === 'AXPopUpButton')) j++;
          if (j < k.length && isCode(k[j])) { flush(); out.push(codeBlock(k[j], c.v)); i = j; continue; }
        }
        walk(c);
      }
    }
    walk(node);
    flush();
    return out;
  }

  // the text of one assistant message: the surrogate's text after its prefix (Muse's own Markdown), or Markdown
  // rebuilt from what it drew
  function assistantText(node) {
    if (node.r === 'AXStaticText') {
      var v = node.v || '';
      return { text: v.slice(startsWithAny(v, ASSISTANT_PREFIXES).length), drawn: false };
    }
    return { text: blocks(node).join('\n\n'), drawn: true };
  }

  function markerIndex(lines, marker) {
    for (var i = 0; i < lines.length; i++) if (lines[i].replace(/^[ \t|]+|[ \t|]+$/g, '') === marker) return i;
    return -1;
  }

  // selectReply(after, tag): after is the deep snapshot of every log child after the request, in order.
  // -> {code: 'reply', text, fields} | {code: 'waiting'} | {code: 'partial'} | {code: 'reply-split' | 'end-not-last' |
  //    'duplicate-tag', fields}. Only the reply message's own text ever leaves this function.
  function selectReply(after, tag) {
    var ok = '[result:' + tag + ']', bad = '[failed:' + tag + ']', end = '[end:' + tag + ']';
    var assistants = 0, skipped = 0, hit = -1, hitText = null, hitDrawn = false;
    for (var i = 0; i < after.length; i++) {
      var k = kind(after[i]);
      if (k === 'user') {
        if (hit >= 0) break;     // the user wrote again after the reply started
        continue;
      }
      if (k !== 'assistant') continue;
      assistants++;
      var a = assistantText(after[i]);
      var lines = a.text.split(/\r?\n/);
      var s = markerIndex(lines, ok);
      if (s < 0) s = markerIndex(lines, bad);
      if (s < 0) {
        if (hit >= 0 && markerIndex(lines, end) >= 0 && markerIndex(hitText, end) < 0) return { code: 'reply-split', fields: { messages: assistants } };
        if (hit < 0) skipped++;
        continue;
      }
      if (hit >= 0) return { code: 'duplicate-tag', fields: { messages: assistants } };
      hit = i; hitDrawn = a.drawn;
      hitText = lines.slice(s);
    }
    if (hit < 0) return { code: 'waiting' };
    var e = markerIndex(hitText, end);
    if (e < 0) return { code: 'partial' };
    for (var j = e + 1; j < hitText.length; j++) {
      if (hitText[j].trim() !== '') return { code: 'end-not-last', fields: { skipped: skipped } };
    }
    return {
      code: 'reply',
      text: hitText.slice(0, e + 1).join('\n'),
      fields: { skipped: skipped, source: hitDrawn ? 'drawn' : 'text' }
    };
  }

  return {
    kind: kind, userText: userText, isParagraph: isParagraph, findStart: findStart, selectReply: selectReply, blocks: blocks,
    requestLine: requestLine
  };
})();

if (typeof module !== 'undefined' && module.exports) module.exports = MuseReply;

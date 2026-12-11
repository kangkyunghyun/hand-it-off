// Collect the message-list elements of a reply that does not fit on screen in the dedicated Duet window.
// Usage: osascript collect.js <tag> <app bundle id> <channel name> <seconds>
//        osascript collect.js --trusted
// JavaScript for Automation, because scrolling needs the AXScrollToShowDescendant attribute, which AppleScript cannot
// reach. Only the dedicated window's message list (identifier chat-collection-view) is scrolled: never the main
// window, never a click, a key, or the pointer, and Duet is not brought to the front. If Duet is the frontmost app the
// user may be looking at the window, so nothing is scrolled.
//
// Duet keeps only part of the elements outside the visible area in the accessibility tree, so only elements that
// are on screen are taken. The list is scrolled step by step: each step shows an element above (or below), so the
// visible parts overlap, or the part skipped lies inside one element that was read. It goes up until the start marker
// is on screen (or this attempt's request is, with no reply under it yet), then down until the end marker is. Each
// element is placed by its position in the whole list (the shift of each step is the one most elements on screen
// agree on), and the reply counts only if the visible parts and the elements read cover everything from the start
// marker to the end marker. Afterwards the list is scrolled back to the bottom.
//
// Output: "records<TAB>steps=<n>", then one line per element in list order:
// role<TAB>identifier<TAB>description<TAB>value<TAB>text<TAB>title, with \\, \n, \r and \t escaped (read.applescript
// reads them back). Or: waiting (no reply under this attempt's request yet), partial (no end marker yet),
// waiting:frontmost, waiting:list-changed (the list changed while it was scrolled; the next poll tries again), or
// error:<code>.

ObjC.import('AppKit');
ObjC.import('ApplicationServices');

const BUBBLE = 'aibo-user-bubble';
const TAIL = ['Table', 'Copy table', 'Secondary Actions', '표', '표 복사', '보조 동작'];

function attr(e, n) {
  const r = Ref();
  return $.AXUIElementCopyAttributeValue(e, $(n), r) === 0 ? r[0] : null;
}
function str(e, n) {
  const v = attr(e, n);
  if (!v) return '';
  const o = ObjC.unwrap(ObjC.castRefToObject(v));
  return typeof o === 'string' ? o : '';
}
function arr(e, n) {
  const v = attr(e, n);
  if (!v) return [];
  const a = ObjC.castRefToObject(v);
  const out = [];
  for (let i = 0; i < a.count; i++) out.push(a.objectAtIndex(i));
  return out;
}
// AXPosition and AXSize come as AXValue; their description reads "x:<n> y:<n>" or "w:<n> h:<n>"
function num(e, n, key) {
  const v = attr(e, n);
  if (!v) return null;
  const m = new RegExp(key + ':(-?[0-9.]+)').exec(ObjC.unwrap(ObjC.castRefToObject(v).description));
  return m ? parseFloat(m[1]) : null;
}
const top = e => num(e, 'AXPosition', 'y');
const height = e => num(e, 'AXSize', 'h');

function findId(e, id, depth) {
  if (depth > 14) return null;
  if (str(e, 'AXIdentifier') === id) return e;
  if (['AXOutline', 'AXRow', 'AXTable'].indexOf(str(e, 'AXRole')) >= 0) return null;
  for (const k of arr(e, 'AXChildren')) {
    const r = findId(k, id, depth + 1);
    if (r) return r;
  }
  return null;
}
function hasOutline(e, depth) {
  if (depth > 6) return false;
  if (str(e, 'AXRole') === 'AXOutline') return true;
  return arr(e, 'AXChildren').some(k => hasOutline(k, depth + 1));
}

// the same text as read.applescript's innerText and tableText
function innerText(e, depth) {
  if (depth > 6) return '';
  const r = str(e, 'AXRole');
  if (r === 'AXButton') return '';
  if (r === 'AXStaticText' || r === 'AXHeading') {
    const v = str(e, 'AXValue');
    return TAIL.indexOf(v) >= 0 ? '' : v;
  }
  return arr(e, 'AXChildren').map(k => innerText(k, depth + 1)).filter(t => t !== '').join(' ');
}
function tableText(e) {
  const t = arr(e, 'AXChildren').filter(k => str(k, 'AXRole') === 'AXTable')[0];
  if (!t) return innerText(e, 0);
  let out = '';
  arr(t, 'AXRows').forEach((row, i) => {
    const cells = arr(row, 'AXChildren');
    out += '|' + cells.map(c => ' ' + innerText(c, 0) + ' |').join('') + '\n';
    if (i === 0) out += '|' + cells.map(() => ' --- |').join('') + '\n';
  });
  return out;
}

// one element of the message list, as read.applescript's records
function record(e) {
  let role = str(e, 'AXRole');
  let text = '';
  if (role === 'AXScrollArea') {
    // a code block is a scroll area around a text area that holds the code as it is
    const code = arr(e, 'AXChildren').filter(k => str(k, 'AXRole') === 'AXTextArea')[0];
    if (code) { role = 'AXCodeBlock'; text = str(code, 'AXValue'); } else text = tableText(e);
  } else if (['AXStaticText', 'AXHeading', 'AXButton'].indexOf(role) < 0) text = innerText(e, 0);
  return { role, ident: str(e, 'AXIdentifier'), desc: str(e, 'AXDescription'), val: str(e, 'AXValue'), text, title: str(e, 'AXTitle') };
}

function firstLine(v) { return (v.split(/\r\n|\r|\n/)[0] || '').trim(); }
function isStart(rec, tag) {
  return rec.role === 'AXStaticText' && rec.ident !== BUBBLE && ['[result:' + tag + ']', '[failed:' + tag + ']'].indexOf(firstLine(rec.val)) >= 0;
}

// isEnd: the element holds the end marker (as its last line, or in a table, where Markdown can put it)
function isEnd(rec, tag) {
  const end = '[end:' + tag + ']';
  if (rec.ident === BUBBLE) return false;
  const lines = rec.val.trim().split(/\r\n|\r|\n/);
  return (rec.role === 'AXStaticText' && lines[lines.length - 1].trim() === end) || (rec.role === 'AXScrollArea' && rec.text.indexOf(end) >= 0);
}

// pickUp: the elements to show so that the list moves up, best first, given the elements' tops and heights on screen
// and the visible band [viewTop, viewTop + viewHeight). First the highest element above the visible ones that is still
// within one view height (so the views overlap); then the topmost visible element if it is cut off at the top (a tall
// element); then the nearest one above. Empty at the top of the list.
function pickUp(kids, viewTop, viewHeight) {
  const out = [];
  const visible = kids.filter(k => k.y + k.h > viewTop && k.y < viewTop + viewHeight);
  const first = visible.reduce((a, k) => (a && a.y <= k.y ? a : k), null);
  const edge = first ? Math.min(first.y, viewTop) : viewTop;
  const above = kids.filter(k => k.y < edge - 1 && k.y + k.h <= edge + 1);
  const near = above.filter(k => k.y >= viewTop + 40 - viewHeight);
  if (near.length > 0) out.push(near.reduce((a, k) => (a.y <= k.y ? a : k)));
  if (first && first.y < viewTop - 1) out.push(first);
  if (above.length > 0) out.push(above.reduce((a, k) => (a.y >= k.y ? a : k)));
  return out.filter((k, i) => out.indexOf(k) === i);
}

// pickDown: the same downwards: the lowest element below that still ends within one view height; then the bottom
// visible element if it is cut off at the bottom; then the nearest one below. Empty at the bottom of the list.
function pickDown(kids, viewTop, viewHeight) {
  const out = [];
  const bottom = viewTop + viewHeight;
  const visible = kids.filter(k => k.y + k.h > viewTop && k.y < bottom);
  const last = visible.reduce((a, k) => (a && a.y + a.h >= k.y + k.h ? a : k), null);
  const edge = last ? Math.max(last.y + last.h, bottom) : bottom;
  const below = kids.filter(k => k.y + k.h > edge + 1 && k.y >= edge - 1);
  const near = below.filter(k => k.y + k.h <= bottom + viewHeight - 40);
  if (near.length > 0) out.push(near.reduce((a, k) => (a.y + a.h >= k.y + k.h ? a : k)));
  if (last && last.y + last.h > bottom + 1) out.push(last);
  if (below.length > 0) out.push(below.reduce((a, k) => (a.y <= k.y ? a : k)));
  return out.filter((k, i) => out.indexOf(k) === i);
}

// covered: do the spans (views seen and elements read, [from, to) in list positions) cover [from, to) with no gap?
function covered(spans, from, to) {
  const s = spans.slice().sort((a, b) => a[0] - b[0]);
  let reach = from;
  for (const [a, b] of s) {
    if (a > reach + 2) break;
    if (b > reach) reach = b;
  }
  return reach >= to - 2;
}

function escaped(v) { return v.replace(/\\/g, '\\\\').replace(/\n/g, '\\n').replace(/\r/g, '\\r').replace(/\t/g, '\\t'); }

// shift: how far the elements present both before and after moved down (buttons excepted: a copy button can stick to
// the top of its block). null if none is left to compare, NaN if they did not move alike.
function shift(before, cv) {
  const ds = [];
  for (const k of arr(cv, 'AXChildren')) {
    const b = before.filter(o => $.CFEqual(o.k, k))[0];
    if (!b || b.role === 'AXButton' || b.y === null) continue;
    const y = top(k);
    if (y !== null) ds.push(y - b.y);
  }
  return agreed(ds);
}

// agreed: the shift most elements agree on. Duet reuses an element for other content now and then, so a few may
// disagree; without a clear majority (at least two, and over 60%) the list changed and the shift is NaN.
function agreed(ds) {
  if (ds.length === 0) return null;
  ds = ds.slice().sort((x, y) => x - y);
  const d = ds[Math.floor(ds.length / 2)];
  const n = ds.filter(x => Math.abs(x - d) <= 3).length;
  return ds.length === 1 || (n >= 2 && n > ds.length * 0.6) ? d : NaN;
}

// show: scroll the list so the element is on screen; returns how far the list moved down (null: unknown, NaN: the
// elements did not move alike)
function show(cv, e) {
  const before = arr(cv, 'AXChildren').map(k => ({ k, y: top(k), role: str(k, 'AXRole') }));
  const r = Ref();
  if ($.AXUIElementCopyParameterizedAttributeValue(cv, $('AXScrollToShowDescendant'), e, r) !== 0) return null;
  let d = shift(before, cv);
  for (let i = 0; i < 12; i++) { // wait until it stops moving
    delay(0.1);
    const d2 = shift(before, cv);
    if (d2 === d && i > 0) break;
    d = d2;
  }
  return d;
}

function toBottom(cv) {
  for (let i = 0; i < 80; i++) {
    const kids = arr(cv, 'AXChildren');
    let last = null, lastBottom = -Infinity;
    for (const k of kids) { const y = top(k), h = height(k) || 0; if (y !== null && y + h > lastBottom) { last = k; lastBottom = y + h; } }
    if (!last) return;
    const moved = show(cv, last);
    if (moved === null || isNaN(moved) || Math.abs(moved) < 0.5) return;
  }
}

function run(argv) {
  // --trusted: is Accessibility allowed for the app that runs this? (the adapter tells a vanished element from a
  // missing permission with it)
  if (argv[0] === '--trusted') return $.AXIsProcessTrusted() ? 'trusted' : 'error:accessibility';
  const [tag, appId, chan, seconds] = argv;
  const deadline = Date.now() + Math.max(5, parseFloat(seconds) || 20) * 1000;
  if (!$.AXIsProcessTrusted()) return 'error:accessibility';
  const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier(appId);
  if (apps.count === 0) return 'error:app-not-running';
  const proc = apps.objectAtIndex(0);
  const app = $.AXUIElementCreateApplication(proc.processIdentifier);
  const ws = arr(app, 'AXWindows').filter(w => str(w, 'AXTitle') === chan && str(w, 'AXIdentifier') !== 'main' && !hasOutline(w, 0));
  if (ws.length === 0) return 'error:channel-window-not-found';
  if (ws.length > 1) return 'error:ambiguous-window';
  if (arr(ws[0], 'AXChildren').some(k => str(k, 'AXRole') === 'AXTabGroup')) return 'error:channel-tabbed';
  const cv = findId(ws[0], 'chat-collection-view', 0);
  if (!cv) return 'error:messages-not-found';
  if (proc.active) return 'waiting:frontmost';
  const viewTop = top(cv), viewHeight = height(cv);
  if (viewTop === null || !viewHeight) return 'error:messages-not-found';

  let offset = 0; // how far the list moved down since the first view; list position = screen position - offset
  const spans = [], recs = [];
  let startAt = null, endAt = null, asked = false, changed = false;
  const take = () => {
    spans.push([viewTop - offset, viewTop + viewHeight - offset]);
    for (const k of arr(cv, 'AXChildren')) {
      const y = top(k), h = height(k) || 0;
      if (y === null || y + h <= viewTop || y >= viewTop + viewHeight) continue; // off screen: maybe incomplete
      const pos = y - offset;
      const rec = record(k);
      rec.pos = pos;
      // seen in an earlier view: the same content at the same place in the list (not the same element object: Duet
      // reuses those for other content)
      if (recs.some(o => Math.abs(o.pos - pos) <= 3 && o.role === rec.role && o.desc === rec.desc && o.val === rec.val && o.text === rec.text)) continue;
      recs.push(rec);
      spans.push([pos, pos + h]);
      if (isStart(rec, tag) && (startAt === null || pos < startAt)) startAt = pos;
      if (isEnd(rec, tag) && (endAt === null || pos + h > endAt)) endAt = pos + h;
      if (rec.ident === BUBBLE && rec.desc.indexOf('[hand-it-off request ' + tag + ']') >= 0) asked = true;
    }
  };

  // step: show an element above (up) or below (down) and take the new view; false when it could not move
  let err = '', steps = 0;
  const step = (up) => {
    if (Date.now() > deadline) { err = 'reply-too-long'; return false; }
    const kids = arr(cv, 'AXChildren').map(k => ({ k, y: top(k), h: height(k) || 0 })).filter(k => k.y !== null);
    const ts = (up ? pickUp : pickDown)(kids, viewTop, viewHeight);
    if (ts.length === 0) return false; // the top or the bottom of the list
    let moved = 0;
    for (const t of ts) {
      const m = show(cv, t.k);
      if (m === null) { err = 'scroll-failed'; return false; } // the shift is unknown, so nothing more can be placed
      if (isNaN(m)) { changed = true; return false; }
      offset += m;
      moved = m;
      if (Math.abs(m) >= 0.5) break;
    }
    if (Math.abs(moved) < 0.5) { err = 'scroll-failed'; return false; }
    steps++;
    take();
    return true;
  };

  take();
  // up to the start marker, or to this attempt's request (no reply above it)
  while (startAt === null && !asked && !err && !changed) {
    if (!step(true)) { if (!err && !changed) err = 'start-not-visible'; }
  }
  // then down until the end marker is on screen, and everything between was seen
  while (startAt !== null && !err && !changed && !(endAt !== null && covered(spans, startAt, endAt))) {
    if (!step(false)) break;
  }
  if (steps > 0) toBottom(cv);
  if (err) return 'error:' + err;
  if (changed) return 'waiting:list-changed';
  if (startAt === null) return 'waiting';
  if (endAt === null) return 'partial';
  if (!covered(spans, startAt, endAt)) return 'error:reply-gap';
  recs.sort((a, b) => a.pos - b.pos);
  return ['records\tsteps=' + steps].concat(recs.map(r =>
    [r.role, r.ident, r.desc, r.val, r.text, r.title].map(escaped).join('\t'))).join('\n');
}

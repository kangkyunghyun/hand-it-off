// Collect the message-list elements of a reply that does not fit on screen in the dedicated Duet window.
// Usage: osascript collect.js <tag> <app bundle id> <channel name> <seconds the adapter allows this script>
//        osascript collect.js --trusted
// JavaScript for Automation, because scrolling needs the AXScrollToShowDescendant attribute, which AppleScript cannot
// reach. Only the dedicated window's message list (identifier chat-collection-view) is scrolled: never the main
// window, never a click, a key, or the pointer, and Duet is not brought to the front. Whether Duet is the frontmost app
// is asked before every scroll: if it is, the user may be looking at the window, so nothing more is moved (the list
// may stay where it is) and the answer is waiting:frontmost.
//
// Duet keeps only part of the off-screen list in the accessibility tree, and reuses element objects for other
// content, so only elements that are on screen are taken. The list is scrolled step by step: each step shows an
// element above (or below), so the visible parts overlap, or the part skipped lies inside one element that was read.
// It goes up until the start marker is on screen (or this attempt's request is, with no reply under it yet), then
// down until the end marker is. Each element is placed by its position in the whole list: the shift of each step is
// the one most elements on screen before and after agree on, and at least two must. If a shift cannot be told, the
// walk starts again with steps of half a view, and a second time it fails (reply-gap-up while looking for the start,
// reply-gap-down while going down to the end). The reply counts only if the
// visible parts and the elements read cover everything from the start marker to the end marker. Scrolling through
// stops early enough (plan) to leave time to scroll the list back to the bottom afterwards.
//
// Output: a first line with the result and tab-separated fields scroll-steps=<n> and scroll-restore=ok|incomplete|
// stopped|not-needed (whether the list went back to the bottom). For "records", one line per element follows, in list
// order: role<TAB>identifier<TAB>description<TAB>value<TAB>text<TAB>title, with \\, \n, \r and \t escaped
// (read.applescript reads them back). Other results: waiting (no reply under this attempt's request yet), partial (no
// end marker yet), waiting:frontmost, or error:<code> (start-not-visible, start-too-far, end-too-far, scroll-up-failed,
// scroll-down-failed, reply-gap-up, reply-gap-down, or a window error before anything was scrolled).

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
// a heading's level, 1 to 6, as text; empty when Duet does not give one
function headingLevel(e) {
  const v = attr(e, 'AXHeadingLevel');
  if (!v) return '';
  const o = ObjC.unwrap(ObjC.castRefToObject(v));
  return typeof o === 'number' && o >= 1 && o <= 6 ? String(o) : '';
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
function top(e) { return num(e, 'AXPosition', 'y'); }
function height(e) { return num(e, 'AXSize', 'h'); }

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
  } else if (role === 'AXHeading') text = headingLevel(e);   // read.applescript turns it into #, ##, ...
  else if (['AXStaticText', 'AXButton'].indexOf(role) < 0) text = innerText(e, 0);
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

// pickUp: the elements to show so that the list moves up, best first, given the elements' tops and heights on screen,
// the visible band [viewTop, viewTop + viewHeight), and how far one step may go (reach, less than viewHeight, so the
// views overlap). First the highest element above the visible ones within reach; then the topmost visible element if
// it is cut off at the top (a tall element); then the nearest one above. Empty at the top of the list.
function pickUp(kids, viewTop, viewHeight, reach) {
  reach = reach || viewHeight - 40;
  const out = [];
  const visible = kids.filter(k => k.y + k.h > viewTop && k.y < viewTop + viewHeight);
  const first = visible.reduce((a, k) => (a && a.y <= k.y ? a : k), null);
  const edge = first ? Math.min(first.y, viewTop) : viewTop;
  const above = kids.filter(k => k.y < edge - 1 && k.y + k.h <= edge + 1);
  const near = above.filter(k => k.y >= viewTop - reach);
  if (near.length > 0) out.push(near.reduce((a, k) => (a.y <= k.y ? a : k)));
  if (first && first.y < viewTop - 1) out.push(first);
  if (above.length > 0) out.push(above.reduce((a, k) => (a.y >= k.y ? a : k)));
  return out.filter((k, i) => out.indexOf(k) === i);
}

// pickDown: the same downwards: the lowest element below that ends within reach; then the bottom visible element if
// it is cut off at the bottom; then the nearest one below. Empty at the bottom of the list.
function pickDown(kids, viewTop, viewHeight, reach) {
  reach = reach || viewHeight - 40;
  const out = [];
  const bottom = viewTop + viewHeight;
  const visible = kids.filter(k => k.y + k.h > viewTop && k.y < bottom);
  const last = visible.reduce((a, k) => (a && a.y + a.h >= k.y + k.h ? a : k), null);
  const edge = last ? Math.max(last.y + last.h, bottom) : bottom;
  const below = kids.filter(k => k.y + k.h > edge + 1 && k.y >= edge - 1);
  const near = below.filter(k => k.y + k.h <= bottom + reach);
  if (near.length > 0) out.push(near.reduce((a, k) => (a.y + a.h >= k.y + k.h ? a : k)));
  if (last && last.y + last.h > bottom + 1) out.push(last);
  if (below.length > 0) out.push(below.reduce((a, k) => (a.y <= k.y ? a : k)));
  return out.filter((k, i) => out.indexOf(k) === i);
}

// plan: of the seconds the adapter allows (its own limit on this script), how many go to scrolling through the reply;
// the rest is kept for scrolling back to the bottom (RESTORE) and for writing the answer (MARGIN)
const RESTORE = 12, MARGIN = 3;
function plan(seconds) {
  const total = Math.max(RESTORE + MARGIN + 5, parseFloat(seconds) || 60);
  return { walk: total - RESTORE - MARGIN, restore: total - MARGIN };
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

// same: the two references are the same accessibility element
function same(a, b) { return $.CFEqual(a, b); }

// shift: how far the elements present both before and after moved down (buttons excepted: a copy button can stick to
// the top of its block). null if too few agree to tell.
function shift(before, cv) {
  const ds = [];
  for (const k of arr(cv, 'AXChildren')) {
    const b = before.filter(o => same(o.k, k))[0];
    if (!b || b.role === 'AXButton' || b.y === null) continue;
    const y = top(k);
    if (y !== null) ds.push(y - b.y);
  }
  return agreed(ds);
}

// agreed: the shift most elements agree on. Duet reuses an element for other content now and then, so a few may
// disagree. It takes at least two elements that agree, and over 60% of all; otherwise null (too few to tell).
function agreed(ds) {
  if (ds.length < 2) return null;
  ds = ds.slice().sort((x, y) => x - y);
  const d = ds[Math.floor(ds.length / 2)];
  const n = ds.filter(x => Math.abs(x - d) <= 3).length;
  return n >= 2 && n > ds.length * 0.6 ? d : null;
}

// scrollTo: ask the list to show the element; false if the request failed
function scrollTo(cv, e) {
  const r = Ref();
  return $.AXUIElementCopyParameterizedAttributeValue(cv, $('AXScrollToShowDescendant'), e, r) === 0;
}

// show: scroll the list so the element is on screen; returns how far the list moved down, null if too few elements
// agree to tell, undefined if the request failed
function show(cv, e) {
  const before = arr(cv, 'AXChildren').map(k => ({ k, y: top(k), role: str(k, 'AXRole') }));
  if (!scrollTo(cv, e)) return undefined;
  let d = shift(before, cv);
  for (let i = 0; i < 12; i++) { // wait until it stops moving
    delay(0.1);
    const d2 = shift(before, cv);
    if (d2 === d && i > 0) break;
    d = d2;
  }
  return d;
}

// toBottom: scroll the list back to the bottom by showing its lowest element until that stays put at the bottom of
// the view. Needs no shift, so it also works after one could not be told. ok, stopped (Duet came to the front:
// nothing more is moved), or incomplete (out of time or not settled).
function toBottom(cv, viewBottom, until, front) {
  for (let i = 0; i < 80 && Date.now() < until; i++) {
    if (front()) return 'stopped';
    let last = null, lastBottom = -Infinity;
    for (const k of arr(cv, 'AXChildren')) {
      const y = top(k), h = height(k) || 0;
      if (y !== null && y + h > lastBottom) { last = k; lastBottom = y + h; }
    }
    if (!last) return 'incomplete';
    if (!scrollTo(cv, last)) return 'incomplete';
    let y = top(last);
    for (let j = 0; j < 12; j++) { delay(0.1); const y2 = top(last); if (y2 === y && j > 0) break; y = y2; }
    if (y === null) continue; // the element was reused for something else: look again
    const b = y + (height(last) || 0);
    if (Math.abs(b - lastBottom) < 0.5) return b <= viewBottom + 2 ? 'ok' : 'incomplete';
  }
  return 'incomplete';
}

function run(argv) {
  // --trusted: is Accessibility allowed for the app that runs this? (the adapter tells a vanished element from a
  // missing permission with it)
  if (argv[0] === '--trusted') return $.AXIsProcessTrusted() ? 'trusted' : 'error:accessibility';
  const [tag, appId, chan, seconds] = argv;
  const t0 = Date.now(), times = plan(seconds);
  const walkUntil = t0 + times.walk * 1000, restoreUntil = t0 + times.restore * 1000;
  if (!$.AXIsProcessTrusted()) return 'error:accessibility';
  const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier(appId);
  if (apps.count === 0) return 'error:app-not-running';
  const app = $.AXUIElementCreateApplication(apps.objectAtIndex(0).processIdentifier);
  // asked afresh every time (NSRunningApplication's answer can be stale without a run loop)
  const front = () => { const v = attr(app, 'AXFrontmost'); return v ? ObjC.unwrap(ObjC.castRefToObject(v)) === true : false; };
  const ws = arr(app, 'AXWindows').filter(w => str(w, 'AXTitle') === chan && str(w, 'AXIdentifier') !== 'main' && !hasOutline(w, 0));
  if (ws.length === 0) return 'error:channel-window-not-found';
  if (ws.length > 1) return 'error:ambiguous-window';
  if (arr(ws[0], 'AXChildren').some(k => str(k, 'AXRole') === 'AXTabGroup')) return 'error:channel-tabbed';
  const cv = findId(ws[0], 'chat-collection-view', 0);
  if (!cv) return 'error:messages-not-found';
  if (front()) return 'waiting:frontmost';
  const viewTop = top(cv), viewHeight = height(cv);
  if (viewTop === null || !viewHeight) return 'error:messages-not-found';
  return walk(cv, tag, viewTop, viewHeight, front, walkUntil, restoreUntil);
}

// walk: scroll through the reply and collect it (see the top of this file). front tells whether Duet is the frontmost
// app; walkUntil and restoreUntil are the times (ms) by which scrolling through, and scrolling back, must stop.
function walk(cv, tag, viewTop, viewHeight, front, walkUntil, restoreUntil) {
  let offset, spans, recs, startAt, endAt, asked;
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

  // step: show an element above (up) or below (down) and take the new view; false when it stopped. Stops for Duet in
  // front (stop), the time (err), a failed request (err), or a shift too few elements agree on (unsure).
  let err = '', stop = '', unsure = false, steps = 0, scrolled = false, reach = viewHeight - 40;
  const step = (up) => {
    const kids = arr(cv, 'AXChildren').map(k => ({ k, y: top(k), h: height(k) || 0 })).filter(k => k.y !== null);
    const ts = (up ? pickUp : pickDown)(kids, viewTop, viewHeight, reach);
    if (ts.length === 0) return false; // the top or the bottom of the list
    let moved = 0;
    for (const t of ts) {
      if (front()) { stop = 'frontmost'; return false; }
      if (Date.now() > walkUntil) { err = up ? 'start-too-far' : 'end-too-far'; return false; }
      scrolled = true;
      const m = show(cv, t.k);
      if (m === undefined) { err = up ? 'scroll-up-failed' : 'scroll-down-failed'; return false; }
      if (m === null) { unsure = true; return false; } // the shift is unknown, so nothing more can be placed
      offset += m;
      moved = m;
      if (Math.abs(m) >= 0.5) break;
    }
    if (Math.abs(moved) < 0.5) { err = up ? 'scroll-up-failed' : 'scroll-down-failed'; return false; }
    steps++;
    take();
    return true;
  };

  // If a step's shift cannot be told, everything placed so far is dropped and the walk starts again from where the
  // list is, with steps of half a view (more elements stay on screen to compare). A second time is a gap.
  for (let round = 0; ; round++) {
    offset = 0; spans = []; recs = []; startAt = null; endAt = null; asked = false; unsure = false;
    take();
    // up to the start marker, or to this attempt's request (no reply above it)
    while (startAt === null && !asked && !err && !stop && !unsure) {
      if (!step(true) && !err && !stop && !unsure) err = 'start-not-visible';
    }
    // then down until the end marker is on screen, and everything between was seen
    while (startAt !== null && !err && !stop && !unsure && !(endAt !== null && covered(spans, startAt, endAt))) {
      if (!step(false)) break;
    }
    if (!unsure) break;
    // (the start not found yet: it was scrolling up; otherwise down, toward the end)
    if (round > 0) { err = startAt === null ? 'reply-gap-up' : 'reply-gap-down'; break; }
    reach = Math.floor(viewHeight / 2);
  }
  // Duet came to the front: nothing more is moved, and the window may stay where it is
  const fields = (restore) => '\tscroll-steps=' + steps + '\tscroll-restore=' + restore;
  if (stop) return 'waiting:frontmost' + fields('stopped');
  const restore = scrolled ? toBottom(cv, viewTop + viewHeight, restoreUntil, front) : 'not-needed';
  if (err) return 'error:' + err + fields(restore);
  if (startAt === null) return 'waiting' + fields(restore);
  if (endAt === null) return 'partial' + fields(restore);
  if (!covered(spans, startAt, endAt)) return 'error:reply-gap-down' + fields(restore); // missed on the way down
  recs.sort((a, b) => a.pos - b.pos);
  return ['records' + fields(restore)].concat(recs.map(r =>
    [r.role, r.ident, r.desc, r.val, r.text, r.title].map(escaped).join('\t'))).join('\n');
}

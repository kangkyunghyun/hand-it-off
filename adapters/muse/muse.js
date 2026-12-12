// hio's Muse adapter, the part that talks to the app. JavaScript for Automation; run by adapter.sh:
//   osascript -l JavaScript muse.js status    <bundle id>
//   osascript -l JavaScript muse.js preflight <bundle id>
//   osascript -l JavaScript muse.js send      <bundle id> <message file> <press marker file> <seconds allowed>
//   osascript -l JavaScript muse.js read      <bundle id> <tag> <folder of reply.js>
//   osascript -l JavaScript muse.js trusted
//
// Muse has no separate conversation for hio, so this works on the user's main chat (adapter.sh refuses to run it
// unless the user turned that on). What it touches:
// - Reading uses the accessibility tree only: no click, no key, no scrolling, and Muse stays where it is. Only the
//   user message carrying this attempt's request line and what comes after it are read (reply.js); everything before
//   it is skipped, and no text of other messages is ever printed.
// - Sending cannot be done through accessibility: Muse's input box and Send button sit inside an element the
//   accessibility tree shows as one button, with nothing inside. So send brings Muse to the front for about a
//   second, clicks the middle of the input box, pastes the message, presses Return, and then puts back the app
//   that was in front, the pointer position, and everything that was on the clipboard (every item and type).
//   It starts only when Muse is not in front and the keyboard and mouse have been idle for a while, and it presses
//   Return only if Muse is still in front, the focus is in the input box, the box shows it holds text, and no key
//   or mouse event came after its own last one. It never presses any other button, and never presses the input
//   box element itself (that opens the file picker).
//
// Output: one result line (see docs/adapters.md), then key=value lines for the record.

ObjC.import('AppKit');
ObjC.import('ApplicationServices');
ObjC.import('CoreGraphics');

var IDLE_BEFORE = 2.0;   // seconds without keyboard or mouse input before send takes the focus
var LABELS = {
  attach: ['파일 첨부', 'Attach file'],
  send: ['보내기', 'Send'],
  stop: ['중지', 'Stop']
};

function attr(e, n) {
  var r = Ref();
  return $.AXUIElementCopyAttributeValue(e, $(n), r) === 0 ? ObjC.castRefToObject(r[0]) : null;
}
function str(e, n) {
  try { var v = attr(e, n); if (!v) return ''; var o = ObjC.unwrap(v); return typeof o === 'string' ? o : ''; } catch (x) { return ''; }
}
function arr(e, n) {
  var a = attr(e, n), out = [];
  if (!a || !a.count) return out;
  for (var i = 0; i < a.count; i++) out.push(a.objectAtIndex(i));
  return out;
}
function classes(e) {
  var a = attr(e, 'AXDOMClassList'), c = [];
  if (!a || !a.count) return c;
  for (var i = 0; i < a.count; i++) { var s = ObjC.unwrap(a.objectAtIndex(i)); if (typeof s === 'string') c.push(s); }
  return c;
}
function num(e, n, key) {
  var v = attr(e, n);
  if (!v) return null;
  var m = new RegExp(key + ':(-?[0-9.]+)').exec(ObjC.unwrap(v.description));
  return m ? parseFloat(m[1]) : null;
}
function bool(e, n) { var v = attr(e, n); return v ? ObjC.unwrap(v) === true : false; }
function idle() { return $.CGEventSourceSecondsSinceLastEventType(1, 0xFFFFFFFF); }
function now() { return Date.now() / 1000; }

function museApp(id) {
  var apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier(id);
  if (!apps || apps.count === 0) return null;
  var p = apps.objectAtIndex(0);
  return { proc: p, ax: $.AXUIElementCreateApplication(p.processIdentifier) };
}
// the main chat window: the one with accessibility identifier hatch-full
function mainWindow(app) {
  var w = arr(app.ax, 'AXWindows').filter(function (x) { return str(x, 'AXIdentifier') === 'hatch-full'; });
  return w.length === 1 ? w[0] : null;
}
function isComposer(e) {
  var c = classes(e);
  return str(e, 'AXRole') === 'AXButton' && c.indexOf('rounded-32') >= 0 && c.indexOf('backdrop-blur-elevation-01') >= 0 && c.indexOf('cursor-text') >= 0;
}
// every input box outside the message log (the log is never searched)
function composers(win) {
  var hits = [];
  (function walk(e, d) {
    if (d > 25) return;
    if (str(e, 'AXSubrole') === 'AXApplicationLog') return;
    if (isComposer(e)) { hits.push(e); return; }
    arr(e, 'AXChildren').forEach(function (k) { walk(k, d + 1); });
  })(win, 0);
  return hits;
}
// the title ends with one of these labels, after any kind of white space (Muse does not join labels with a plain space)
function endsWithAny(s, list) {
  for (var i = 0; i < list.length; i++) {
    var l = list[i];
    if (s === l) return true;
    if (s.length > l.length && s.slice(-l.length) === l && /\s/.test(s.charAt(s.length - l.length - 1))) return true;
  }
  return false;
}
// what the input box shows, from its accessibility title (its labels, never its text): empty when the last label is
// Attach file, text when Send shows, working while Muse answers (Stop shows), unknown otherwise
function boxState(c) {
  var t = str(c, 'AXTitle').trim();
  if (endsWithAny(t, LABELS.stop)) return 'working';
  if (endsWithAny(t, LABELS.send)) return 'text';
  if (endsWithAny(t, LABELS.attach)) return 'empty';
  return 'unknown';
}
// whether the input box's labels are in a language this adapter knows (any of its known labels shows up)
function knownLanguage(c) {
  var t = str(c, 'AXTitle'), all = LABELS.attach.concat(LABELS.send, LABELS.stop);
  for (var i = 0; i < all.length; i++) if (t.indexOf(all[i]) >= 0) return true;
  return false;
}
function findLog(win) {
  var log = null;
  (function walk(e, d) {
    if (log || d > 20) return;
    if (str(e, 'AXSubrole') === 'AXApplicationLog') { log = e; return; }
    arr(e, 'AXChildren').forEach(function (k) { walk(k, d + 1); });
  })(win, 0);
  return log;
}

// ---- status, preflight ----

function status(id) {
  if (!$.AXIsProcessTrusted()) return 'error:accessibility';
  var app = museApp(id);
  if (!app) return 'error:app-not-running';
  var win = mainWindow(app);
  if (!win) return 'error:no-window';
  var c = composers(win);
  if (c.length === 0) return 'error:input-not-found';
  if (c.length > 1) return 'error:input-not-unique';
  var st = boxState(c[0]);
  // working: Muse is answering. unknown: another state of the box (for a moment, for example while it changes);
  // both make the core wait and ask again
  if (st === 'working' || st === 'unknown') return 'busy:slow';
  return ['ready', 'frontmost=' + (bool(app.ax, 'AXFrontmost') ? 'yes' : 'no'), 'input=' + (st === 'empty' ? 'empty' : st === 'text' ? 'text' : 'unknown')].join('\n');
}

function preflight(id) {
  var out = [];
  var url = $.NSWorkspace.sharedWorkspace.URLForApplicationWithBundleIdentifier(id);
  if (!url || url.isNil()) { out.push('fail installed'); return out.join('\n'); }
  out.push('ok installed');
  var app = museApp(id);
  if (!app) { out.push('fail running'); return out.join('\n'); }
  out.push('ok running');
  if (!$.AXIsProcessTrusted()) { out.push('fail accessibility'); return out.join('\n'); }
  out.push('ok accessibility');
  var win = mainWindow(app);
  if (!win) { out.push('fail window'); return out.join('\n'); }
  out.push('ok window');
  var c = composers(win);
  if (c.length !== 1) { out.push('fail input ' + (c.length ? 'not-unique' : 'not-found')); return out.join('\n'); }
  if (!knownLanguage(c[0])) { out.push('fail input unknown-language'); return out.join('\n'); }
  out.push('ok input');
  if (!findLog(win)) { out.push('fail messages'); return out.join('\n'); }
  out.push('ok messages');
  return out.join('\n');
}

// ---- send ----

function key(src, code, flags) {
  var d = $.CGEventCreateKeyboardEvent(src, code, true), u = $.CGEventCreateKeyboardEvent(src, code, false);
  if (flags) { $.CGEventSetFlags(d, flags); $.CGEventSetFlags(u, flags); }
  $.CGEventPost(0, d); $.CGEventPost(0, u);
}
function click(src, x, y) {
  var old = $.CGEventGetLocation($.CGEventCreate(null)), p = $.CGPointMake(x, y);
  $.CGEventPost(0, $.CGEventCreateMouseEvent(src, $.kCGEventMouseMoved, p, 0));
  delay(0.03);
  $.CGEventPost(0, $.CGEventCreateMouseEvent(src, $.kCGEventLeftMouseDown, p, 0));
  delay(0.03);
  $.CGEventPost(0, $.CGEventCreateMouseEvent(src, $.kCGEventLeftMouseUp, p, 0));
  delay(0.03);
  $.CGWarpMouseCursorPosition(old);
  $.CGAssociateMouseAndMouseCursorPosition(true);
}
// every item of the clipboard with every type and its bytes; missing counts the types whose data could not be read
// (the clipboard then cannot be put back as it was, so send does not use it)
// the clipboard's change count as a number (JXA hands it over as a string)
function changes(pb) { var n = Number(ObjC.unwrap(pb.changeCount)); return isFinite(n) ? n : null; }
function saveBoard(pb) {
  var before = changes(pb), items = [], missing = 0, its = pb.pasteboardItems;
  for (var i = 0; i < (its ? its.count : 0); i++) {
    var it = its.objectAtIndex(i), types = it.types, m = [];
    for (var j = 0; j < (types && !types.isNil() ? types.count : 0); j++) {
      var t = types.objectAtIndex(j), d = it.dataForType(t);
      if (d && !d.isNil()) m.push([t, d]); else missing++;
    }
    items.push(m);
  }
  return { items: items, missing: missing, before: before, after: changes(pb) };
}
function restoreBoard(pb, items) {
  pb.clearContents;
  if (!items.length) return pb.pasteboardItems.count === 0;
  var a = $.NSMutableArray.alloc.init;
  items.forEach(function (m) {
    var it = $.NSPasteboardItem.alloc.init;
    m.forEach(function (td) { it.setDataForType(td[1], td[0]); });
    a.addObject(it);
  });
  if (!pb.writeObjects(a)) return false;
  // check it back: the same number of items, each with the same types and bytes, and nothing unreadable
  var b = saveBoard(pb), back = b.items;
  if (b.missing || back.length !== items.length) return false;
  for (var i = 0; i < items.length; i++) {
    if (back[i].length !== items[i].length) return false;
    for (var j = 0; j < items[i].length; j++) {
      if (!back[i][j][0].isEqualToString(items[i][j][0]) || !back[i][j][1].isEqualToData(items[i][j][1])) return false;
    }
  }
  return true;
}
function bringFront(bundleId) { $.NSTask.launchedTaskWithLaunchPathArguments('/usr/bin/open', $(['-b', bundleId])); }
function waitFor(fn, seconds) {
  var end = now() + seconds;
  while (now() < end) { if (fn()) return true; delay(0.05); }
  return fn();
}
function readFile(path) {
  var s = $.NSString.stringWithContentsOfFileEncodingError(path, $.NSUTF8StringEncoding, null);
  return s && !s.isNil() ? ObjC.unwrap(s) : null;
}
function writeFile(path, text) {
  $(text).writeToFileAtomicallyEncodingError(path, true, $.NSUTF8StringEncoding, null);
}

function send(id, file, mark, limit, dry, dir) {
  var started = now();
  var rulesSrc = readFile(dir + '/send-rules.js');
  if (rulesSrc === null) return 'error:reader-missing';
  var S = eval(rulesSrc + '\n;MuseSendRules');
  var msg = readFile(file);
  if (msg === null || msg === '') return 'error:message-unreadable';
  if (!$.AXIsProcessTrusted()) return 'error:accessibility';
  var app = museApp(id);
  if (!app) return 'error:app-not-running';
  var win = mainWindow(app);
  if (!win) return 'error:no-window';
  var c = composers(win);
  if (c.length !== 1) return c.length ? 'error:input-not-unique' : 'error:input-not-found';
  if (bool(app.ax, 'AXFrontmost')) return 'busy:frontmost';
  var st = boxState(c[0]);
  if (st === 'working' || st === 'unknown') return 'busy:slow';
  if (st === 'text') return 'error:input-not-empty';
  if (idle() < IDLE_BEFORE) return 'busy:user-active';
  // press only with time to spare, so the caller's time limit does not stop this right after the press
  var spare = Math.min(10, limit / 2);

  var ws = $.NSWorkspace.sharedWorkspace, prev = ws.frontmostApplication;
  var prevId = prev && !prev.isNil() ? ObjC.unwrap(prev.bundleIdentifier) : '';
  var prevAx = prev && !prev.isNil() ? $.AXUIElementCreateApplication(prev.processIdentifier) : null;
  var pb = $.NSPasteboard.generalPasteboard, snapshot = saveBoard(pb), saved = snapshot.items, touched = false, ours = null;
  // a clipboard that cannot be saved whole cannot be put back: fail before touching anything
  if (snapshot.before !== snapshot.after) return 'error:clipboard-changed';   // copied to while being saved
  if (!S.usableBoard(snapshot)) return 'error:clipboard-unsaveable';
  var src = $.CGEventSourceCreate(1), lastEvent = 0, tookFocus = 0, pressed = false;
  var result = 'error:unexpected', fields = [];
  var userMoved = function () { return idle() + 0.05 < now() - lastEvent; };
  var focusedComposer = function () { var f = attr(app.ax, 'AXFocusedUIElement'); return !!f && isComposer(f); };
  var clear = function () {   // only while the focus is in the input box: select all of it, delete
    if (!bool(app.ax, 'AXFrontmost') || !focusedComposer()) return false;
    key(src, 0, $.kCGEventFlagMaskCommand); delay(0.05); key(src, 51); delay(0.3);
    var cc = composers(win);
    return cc.length === 1 && boxState(cc[0]) === 'empty';
  };
  var steps = function () {
      tookFocus = now();
      bringFront(id);
      if (!waitFor(function () { return bool(app.ax, 'AXFrontmost'); }, 2)) { return 'error:activate-failed'; }
      delay(0.15);
      c = composers(win);
      if (c.length !== 1) return 'error:input-not-found';
      var st2 = boxState(c[0]);
      if (st2 === 'text') return 'error:input-not-empty';
      if (st2 !== 'empty') return 'error:input-unreadable';   // no retry: a retry would take the focus again
      var x = num(c[0], 'AXPosition', 'x'), y = num(c[0], 'AXPosition', 'y'), w = num(c[0], 'AXSize', 'w'), h = num(c[0], 'AXSize', 'h');
      if ([x, y, w, h].some(function (v) { return v === null; }) || w < 120 || h < 20) return 'error:input-not-found';
      click(src, x + w / 2, y + h / 2); lastEvent = now();
      delay(0.3);   // the click moves the focus from the box's frame into its text field
      if (!waitFor(focusedComposer, 1)) return 'error:focus-not-input';
      if (userMoved()) return 'busy:user-active';   // nothing typed yet
      touched = true;   // from here on, any way out puts the clipboard back
      pb.clearContents;
      if (!pb.setStringForType($(msg), $.NSPasteboardTypeString)) return 'error:clipboard-write-failed';
      ours = changes(pb);
      if (!S.pasteAllowed(ours, changes(pb))) return 'error:clipboard-changed';
      key(src, 9, $.kCGEventFlagMaskCommand); lastEvent = now();
      var filled = waitFor(function () { var cc = composers(win); return cc.length === 1 && boxState(cc[0]) === 'text'; }, 2);
      delay(0.2);
      var cc = composers(win);
      fields.push('box-height=' + Math.round(num(cc.length === 1 ? cc[0] : c[0], 'AXSize', 'h') || 0) + '-from-' + Math.round(h));
      if (!filled || cc.length !== 1) return clear() ? 'error:paste-failed' : 'error:paste-failed-not-cleared';
      // The press marker goes first, so that nothing but the last check stands between that check and Return. If
      // the check fails, the marker is emptied again: nothing was pressed.
      writeFile(mark, 'pressing');
      var f = attr(app.ax, 'AXFocusedUIElement'), inBox = !!f && isComposer(f);
      var g = S.gate({
        frontmost: bool(app.ax, 'AXFrontmost'), focusInBox: inBox, box: inBox ? boxState(f) : 'unknown',
        elapsed: now() - started, limit: limit, spare: spare, sincePaste: now() - lastEvent, idle: idle()
      });
      if (g === 'press' && !dry) {
        key(src, 36);   // Return sends from Muse's input box
        pressed = true;
        lastEvent = now();
      } else {
        writeFile(mark, '');
        if (dry && g === 'press') return clear() ? 'error:dry-run' : 'error:dry-run-not-cleared';   // HIO_MUSE_DRY_RUN
        if (g === 'user-active') return clear() ? 'busy:user-active' : 'error:user-active-not-cleared';
        if (g === 'slow') return clear() ? 'busy:slow' : 'error:slow-not-cleared';
        return clear() ? 'error:input-changed' : 'error:input-changed-not-cleared';
      }
      var gone = waitFor(function () { var d = composers(win); return d.length === 1 && boxState(d[0]) !== 'text'; }, 6);
      if (gone) fields.push('by=input-cleared');
      return gone ? 'sent' : 'uncertain:input-not-cleared';
  };
  var clipboard = 'not-used', front = 'not-needed';
  try {
    result = steps();
  } catch (e) {
    result = pressed ? 'uncertain:script-error' : 'error:script-error';
  }
  // Put everything back. Each part is tried on its own, so a failure of one does not skip the other.
  try {
    var act = S.restoreAction(touched, ours, changes(pb));
    if (act === 'restore') clipboard = restoreBoard(pb, saved) ? 'restored' : 'not-restored';
    else if (act === 'keep-newer') clipboard = 'newer-kept';
  } catch (e) { if (touched) clipboard = 'not-restored'; }
  if (tookFocus && prevId && prevId !== id) {
    try {
      bringFront(prevId);
      front = waitFor(function () { return prevAx ? bool(prevAx, 'AXFrontmost') : false; }, 2) ? 'restored' : 'not-restored';
    } catch (e) { front = 'not-restored'; }
  }
  return S.finish({ result: result, pressed: pressed, clipboard: clipboard, front: front, extra: fields,
    focusMs: tookFocus ? (now() - tookFocus) * 1000 : null });
}

// ---- read ----

var MR = null;    // reply.js, once read() loaded it
var WEB = null;   // the web area, for reading a code block's text as one string (with its spaces and line breaks)
function param(e, n, p) {
  var r = Ref();
  return $.AXUIElementCopyParameterizedAttributeValue(e, $(n), p, r) === 0 ? ObjC.castRefToObject(r[0]) : null;
}
function wholeText(e) {
  if (!WEB) return null;
  try {
    var range = param(WEB, 'AXTextMarkerRangeForUIElement', e);
    if (!range) return null;
    var s = param(WEB, 'AXStringForTextMarkerRange', range);
    var o = s ? ObjC.unwrap(s) : null;
    return typeof o === 'string' ? o : null;
  } catch (x) { return null; }
}
function snap(e, depth, budget) {
  if (budget.n-- <= 0 || depth > 40) { budget.over = true; return { r: 'AXUnknown' }; }
  var n = { r: str(e, 'AXRole') };
  var s = str(e, 'AXSubrole'); if (s) n.s = s;
  var c = classes(e); if (c.length) n.c = c;
  if (n.r === 'AXStaticText' || n.r === 'AXListMarker') n.v = str(e, 'AXValue');
  if (n.r === 'AXLink') { var u = attr(e, 'AXURL'); if (u) { try { n.u = ObjC.unwrap(u.absoluteString); } catch (x) {} } }
  if (n.r === 'AXHeading') { var lv = attr(e, 'AXValue'); try { var l = ObjC.unwrap(lv); if (typeof l === 'number') n.h = l; } catch (x) {} }
  var k = arr(e, 'AXChildren');
  if (k.length) n.k = k.map(function (x) { return snap(x, depth + 1, budget); });
  // a code block, or a paragraph: also its text as drawn, as one string, which keeps the line breaks and spaces
  // that the separate pieces lose
  if (n.s === 'AXPreformattedStyleGroup' || (n.r === 'AXGroup' && !n.s && MR && MR.isParagraph(n))) {
    var w = wholeText(e); if (w !== null) n.x = w;
  }
  return n;
}
// the shallow view of one log child: its kind and, for a user message only, its text (to find the request line)
function shallow(e, R) {
  var node = { r: str(e, 'AXRole') };
  var s = str(e, 'AXSubrole'); if (s) node.s = s;
  var c = classes(e); if (c.length) node.c = c;
  if (node.r === 'AXStaticText') node.v = str(e, 'AXValue');
  var kind = R.kind(node);
  if (kind === 'user') {
    if (node.r !== 'AXStaticText') node = snap(e, 0, { n: 400 });
    return { kind: 'user', text: R.userText(node) };
  }
  return { kind: kind };
}

function read(id, tag, dir) {
  var src = readFile(dir + '/reply.js');
  if (src === null) return 'error:reader-missing';
  var R = eval(src + '\n;MuseReply');
  MR = R;
  if (!$.AXIsProcessTrusted()) return 'error:accessibility';
  var app = museApp(id);
  if (!app) return 'error:app-not-running';
  var win = mainWindow(app);
  if (!win) return 'error:no-window';
  var log = findLog(win);
  if (!log) return 'error:messages-not-found';
  (function walk(e, d) { if (WEB || d > 12) return; if (str(e, 'AXRole') === 'AXWebArea') { WEB = e; return; } arr(e, 'AXChildren').forEach(function (k) { walk(k, d + 1); }); })(win, 0);
  var items = arr(log, 'AXChildren');
  var sh = items.map(function (e) { return shallow(e, R); });
  var start = R.findStart(sh, tag);
  sh = null;
  if (start.code !== 'found') return start.code === 'waiting' ? 'waiting' : 'error:' + start.code;
  var budget = { n: 20000 };
  var after = items.slice(start.index + 1).map(function (e) { return snap(e, 0, budget); });
  if (budget.over) return 'error:reply-too-large';
  var r = R.selectReply(after, tag);
  after = null;
  var f = r.fields || {};
  var fieldText = Object.keys(f).map(function (k) { return '\t' + k + '=' + f[k]; }).join('');
  if (r.code === 'reply') return 'reply' + fieldText + '\n' + r.text;
  if (r.code === 'waiting' || r.code === 'partial') return r.code;
  return 'error:' + r.code + fieldText;
}

function run(argv) {
  try {
    switch (argv[0]) {
      case 'trusted': return $.AXIsProcessTrusted() ? 'trusted' : 'not-trusted';
      case 'status': return status(argv[1]);
      case 'preflight': return preflight(argv[1]);
      case 'send': return send(argv[1], argv[2], argv[3], parseFloat(argv[4]) || 30, argv[5] === 'dry', argv[6]);
      case 'read': return read(argv[1], argv[2], argv[3]);
      default: return 'error:unknown-command';
    }
  } catch (e) {
    // no message text: an exception here could carry what was being read. (For send, adapter.sh turns this into
    // uncertain if the press marker was written.)
    return 'error:script-error';
  }
}

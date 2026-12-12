// hio's Pickle adapter, the part that talks to the app. JavaScript for Automation; run by adapter.sh:
//   osascript -l JavaScript pickle.js status    <bundle id>
//   osascript -l JavaScript pickle.js preflight <bundle id>
//   osascript -l JavaScript pickle.js send      <bundle id> <message file> <press marker file> <seconds allowed>
//   osascript -l JavaScript pickle.js read      <bundle id> <tag> <folder of reply.js>
//   osascript -l JavaScript pickle.js trusted
//
// Pickle has no conversation hio could have to itself, so this works on the user's main chat ("기본 채팅"), and
// adapter.sh refuses to run it unless the user turned that on. Everything goes through the accessibility tree:
// Pickle is never brought to the front, and the clipboard, the pointer, and the keyboard are not used.
// - Sending sets the main chat's input box to the message and presses the one Send button next to that box, and
//   only while Pickle is not frontmost, the main chat is the one shown, and the box was empty. It checks right before
//   pressing that the box holds exactly the message. Nothing inside the message list is ever pressed.
// - Reading looks at the rows of the message list. Only the user row carrying this attempt's request line and the
//   rows after it are looked at (reply.js); no text of another row is ever printed.
//
// Output: one result line (see docs/adapters.md), then key=value lines for the record.

ObjC.import('AppKit');
ObjC.import('ApplicationServices');

var LABELS = {
  main: ['기본 채팅', 'Main chat'],
  input: ['메시지 보내기', 'Send a message', 'Message'],
  send: ['보내기', 'Send']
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
function num(e, n, key) {
  var v = attr(e, n);
  if (!v) return null;
  var m = new RegExp(key + ':(-?[0-9.]+)').exec(ObjC.unwrap(v.description));
  return m ? parseFloat(m[1]) : null;
}
function bool(e, n) { var v = attr(e, n); try { return v ? ObjC.unwrap(v) === true : false; } catch (x) { return false; } }
function settable(e, n) { try { var r = Ref(); return $.AXUIElementIsAttributeSettable(e, $(n), r) === 0 && r[0] === true; } catch (x) { return false; } }
function same(a, b) { return !!a && !!b && $.CFEqual(a, b); }
function label(e) { return str(e, 'AXDescription') || str(e, 'AXTitle'); }
function now() { return Date.now() / 1000; }
function waitFor(fn, seconds) {
  var end = now() + seconds;
  while (now() < end) { if (fn()) return true; delay(0.1); }
  return fn();
}
function readFile(path) {
  var s = $.NSString.stringWithContentsOfFileEncodingError(path, $.NSUTF8StringEncoding, null);
  return s && !s.isNil() ? ObjC.unwrap(s) : null;
}
function writeFile(path, text) { $(text).writeToFileAtomicallyEncodingError(path, true, $.NSUTF8StringEncoding, null); }

function pickleApp(id) {
  var apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier(id);
  if (!apps || apps.count === 0) return null;
  return { ax: $.AXUIElementCreateApplication(apps.objectAtIndex(0).processIdentifier) };
}

// The parts of the window hio uses, found outside the message list (the list is never searched for controls):
// the main chat button in the sidebar, the input box, the Send button, and the message list.
function parts(win) {
  var p = { mains: [], inputs: [], sends: [], table: null };
  (function walk(e, d) {
    if (d > 12) return;
    var r = str(e, 'AXRole'), s = str(e, 'AXSubrole');
    if (r === 'AXTable') { if (!p.table) p.table = e; return; }
    if (r === 'AXScrollBar' || s === 'AXOpaqueProviderList') return;
    if (r === 'AXButton') {
      var l = label(e);
      if (LABELS.main.indexOf(l) >= 0) p.mains.push(e);
      if (LABELS.send.indexOf(l) >= 0) p.sends.push(e);
      return;
    }
    if (r === 'AXTextArea' && settable(e, 'AXValue')) { p.inputs.push(e); return; }
    arr(e, 'AXChildren').forEach(function (k) { walk(k, d + 1); });
  })(win, 0);
  return p;
}
function findWindow(app) {
  var ws = arr(app.ax, 'AXWindows').filter(function (w) { return str(w, 'AXSubrole') === 'AXStandardWindow'; });
  for (var i = 0; i < ws.length; i++) { var p = parts(ws[i]); if (p.inputs.length && p.table) return { win: ws[i], parts: p }; }
  return null;
}
// the one input box: the only settable text area outside the list, with a known label when there are several
function inputBox(p) {
  if (p.inputs.length === 1) return p.inputs[0];
  var known = p.inputs.filter(function (e) { return LABELS.input.indexOf(str(e, 'AXDescription')) >= 0; });
  return known.length === 1 ? known[0] : null;
}
function mainShown(p) { return p.mains.length === 1 && bool(p.mains[0], 'AXSelected'); }
// the one Send button that sits next to the input box (same parent as the box's scroll area)
function sendButton(p, box) {
  var holder = attr(attr(box, 'AXParent'), 'AXParent');
  var near = p.sends.filter(function (b) { return same(attr(b, 'AXParent'), holder); });
  return near.length === 1 ? near[0] : null;
}

// ---- status, preflight ----

function check(id) {   // -> {err} or {app, win, p, box}
  if (!$.AXIsProcessTrusted()) return { err: 'error:accessibility' };
  var app = pickleApp(id);
  if (!app) return { err: 'error:app-not-running' };
  var w = findWindow(app);
  if (!w) return { err: 'error:no-window' };
  var box = inputBox(w.parts);
  if (!box) return { err: w.parts.inputs.length ? 'error:input-not-unique' : 'error:input-not-found' };
  if (w.parts.mains.length !== 1) return { err: 'error:main-chat-not-found' };
  if (!mainShown(w.parts)) return { err: 'error:main-chat-not-shown' };
  return { app: app, win: w.win, p: w.parts, box: box };
}

function status(id) {
  var c = check(id);
  if (c.err) return c.err;
  return ['ready', 'frontmost=' + (bool(c.app.ax, 'AXFrontmost') ? 'yes' : 'no'), 'input=' + (str(c.box, 'AXValue') === '' ? 'empty' : 'text')].join('\n');
}

function preflight(id) {
  var out = [];
  var url = $.NSWorkspace.sharedWorkspace.URLForApplicationWithBundleIdentifier(id);
  if (!url || url.isNil()) return 'fail installed';
  out.push('ok installed');
  var app = pickleApp(id);
  if (!app) { out.push('fail running'); return out.join('\n'); }
  out.push('ok running');
  if (!$.AXIsProcessTrusted()) { out.push('fail accessibility'); return out.join('\n'); }
  out.push('ok accessibility');
  var w = findWindow(app);
  if (!w) { out.push('fail window'); return out.join('\n'); }
  out.push('ok window');
  if (w.parts.mains.length !== 1) { out.push('fail main-chat not-found'); return out.join('\n'); }
  if (!mainShown(w.parts)) { out.push('fail main-chat not-shown'); return out.join('\n'); }
  out.push('ok main-chat');
  if (!inputBox(w.parts)) { out.push('fail input'); return out.join('\n'); }
  out.push('ok input');
  out.push('ok messages');
  return out.join('\n');
}

// ---- send ----

function send(id, file, mark, limit, dir) {
  var started = now();
  var rulesSrc = readFile(dir + '/send-rules.js');
  if (rulesSrc === null) return 'error:reader-missing';
  var S = eval(rulesSrc + '\n;PickleSendRules');
  var msg = readFile(file);
  if (msg === null || msg === '') return 'error:message-unreadable';
  var c = check(id);
  if (c.err) return c.err;
  if (bool(c.app.ax, 'AXFrontmost')) return 'busy:frontmost';
  if (str(c.box, 'AXValue') !== '') return 'error:input-not-empty';
  var spare = Math.min(10, limit / 2);
  var clear = function () {   // only while the box still holds exactly the message
    if (str(c.box, 'AXValue') !== msg) return false;
    return $.AXUIElementSetAttributeValue(c.box, $('AXValue'), $('')) === 0 && waitFor(function () { return str(c.box, 'AXValue') === ''; }, 2);
  };
  if ($.AXUIElementSetAttributeValue(c.box, $('AXValue'), $(msg)) !== 0) return 'error:set-value-failed';
  if (!waitFor(function () { return str(c.box, 'AXValue') === msg; }, 2)) return clear() ? 'error:set-value-failed' : 'error:set-value-failed-not-cleared';
  var btn = null;
  waitFor(function () { btn = sendButton(parts(c.win), c.box); return !!btn; }, 2);
  var p2 = parts(c.win);
  // The press marker goes first, so that nothing but the last check stands between that check and the press. If the
  // check fails, the marker is emptied again: nothing was pressed.
  writeFile(mark, 'pressing');
  var g = S.gate({
    frontmost: bool(c.app.ax, 'AXFrontmost'), mainShown: mainShown(p2), value: str(c.box, 'AXValue'), message: msg,
    button: !!btn, elapsed: now() - started, limit: limit, spare: spare
  });
  if (g !== 'press') { writeFile(mark, ''); return S.answer(g, g === 'input-changed' ? false : clear()); }
  if ($.AXUIElementPerformAction(btn, $('AXPress')) !== 0) return 'uncertain:press-failed';
  var gone = waitFor(function () { return str(c.box, 'AXValue') === ''; }, 6);
  return gone ? 'sent\nby=input-cleared' : 'uncertain:input-not-cleared';
}

// ---- read ----

// one row of the message list -> {speaker, text}. A row Pickle draws (on screen) holds a bubble with a text area;
// the bubble's side tells who wrote it. A row off screen is one text (identifier ChatRowView) without a side.
function row(r) {
  var cell = arr(r, 'AXChildren')[0];
  var top = cell ? arr(cell, 'AXChildren')[0] : null;
  if (!top) return { speaker: 'other', text: '' };
  if (str(top, 'AXRole') === 'AXStaticText' && str(top, 'AXIdentifier') === 'ChatRowView') return { speaker: 'unknown', text: str(top, 'AXValue') };
  var area = null;
  (function walk(e, d) {
    if (area || d > 8) return;
    if (str(e, 'AXRole') === 'AXTextArea') { area = e; return; }
    arr(e, 'AXChildren').forEach(function (k) { walk(k, d + 1); });
  })(top, 0);
  if (!area) return { speaker: 'other', text: '' };
  var bubble = attr(area, 'AXParent');
  var hx = num(top, 'AXPosition', 'x'), hw = num(top, 'AXSize', 'w'), bx = num(bubble, 'AXPosition', 'x'), bw = num(bubble, 'AXSize', 'w');
  var speaker = 'unknown';
  if ([hx, hw, bx, bw].every(function (v) { return v !== null; })) {
    var left = bx - hx, right = (hx + hw) - (bx + bw);
    if (right + 40 < left) speaker = 'user';
    else if (left + 40 < right) speaker = 'pickle';
  }
  return { speaker: speaker, text: str(area, 'AXValue') };
}

function read(id, tag, dir) {
  var src = readFile(dir + '/reply.js');
  if (src === null) return 'error:reader-missing';
  var R = eval(src + '\n;PickleReply');
  var c = check(id);
  if (c.err === 'error:main-chat-not-shown') return 'waiting:main-chat-not-shown';
  if (c.err) return c.err;
  var rows = arr(c.p.table, 'AXRows').map(row);
  var st = R.findStart(rows, tag);
  if (st.code !== 'found') { rows = null; return st.code === 'waiting' ? 'waiting' : 'error:' + st.code; }
  var r = R.selectReply(rows.slice(st.index + 1), tag);
  rows = null;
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
      case 'send': return send(argv[1], argv[2], argv[3], parseFloat(argv[4]) || 30, argv[5]);
      case 'read': return read(argv[1], argv[2], argv[3]);
      default: return 'error:unknown-command';
    }
  } catch (e) {
    // no message text: an exception here could carry what was being read. (For send, adapter.sh turns this into
    // uncertain if the press marker was written.)
    return 'error:script-error';
  }
}

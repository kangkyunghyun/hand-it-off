// Pure rules of the Muse send, with no access to the app. muse.js evaluates this file; tests/muse-send.js runs it
// under node.

var MuseSendRules = (function () {
  'use strict';

  // gate(s): the last check, made right before Return and with nothing else in between.
  //   s.frontmost   Muse is the frontmost app
  //   s.focusInBox  the focused element is Muse's input box
  //   s.box         the box's state from its labels: 'empty' | 'text' | 'working' | 'unknown'
  //   s.idle        seconds since the last keyboard or mouse event (hio's own events count too)
  //   s.sincePaste  seconds since hio's last own event, the paste
  //   s.elapsed     seconds since send started; s.limit the caller's time limit; s.spare the time kept after Return
  // -> 'press', or why not: 'user-active' (a key or mouse event came after the paste), 'input-changed', 'slow'
  function gate(s) {
    if (!isFinite(s.idle) || !isFinite(s.sincePaste) || typeof s.idle !== 'number' || typeof s.sincePaste !== 'number') return 'user-active';
    if (s.idle + 0.05 < s.sincePaste) return 'user-active';
    if (s.frontmost !== true || s.focusInBox !== true || s.box !== 'text') return 'input-changed';
    if (!(s.elapsed <= s.limit - s.spare)) return 'slow';
    return 'press';
  }

  // usableBoard(snapshot): the clipboard can be put back only if it was saved whole and did not change while it was
  // being saved. snapshot: {items: [[type, ...]], missing: <types whose data could not be read>,
  // before: <changeCount before>, after: <changeCount after>}. An item without any type cannot be written back (an
  // item whose owner changed answers no types), so it counts as unsaveable.
  function usableBoard(snapshot) {
    if (!snapshot || snapshot.missing !== 0 || !Array.isArray(snapshot.items)) return false;
    for (var i = 0; i < snapshot.items.length; i++) if (!snapshot.items[i] || snapshot.items[i].length === 0) return false;
    return typeof snapshot.before === 'number' && snapshot.before === snapshot.after;
  }

  // pasteAllowed(ours, now): paste only while the clipboard still holds what hio wrote (its changeCount is the one
  // hio's write produced); otherwise someone copied something in between, and pasting would type that.
  function pasteAllowed(ours, now) { return typeof ours === 'number' && ours === now; }

  // restoreAction(touched, ours, now): what to do with the clipboard at the end.
  //   'none'       hio never changed it
  //   'restore'    put back what was saved (also when hio's own write did not finish: ours unknown)
  //   'keep-newer' someone copied something after hio's write: keep that, do not overwrite it with the old content
  function restoreAction(touched, ours, now) {
    if (!touched) return 'none';
    if (typeof ours === 'number' && typeof now === 'number' && now !== ours) return 'keep-newer';
    return 'restore';
  }

  // finish(o): the answer of send once everything was put back.
  //   o.result     what the steps answered; o.pressed whether Return was pressed
  //   o.clipboard  'restored' | 'not-restored' | 'not-used' | 'newer-kept' (someone copied something meanwhile);
  //   o.front      'restored' | 'not-restored' | 'not-needed'
  //   o.focusMs    how long Muse was in front (null if it was not brought there)
  // A clipboard that could not be put back is the answer when nothing was sent, because it is what the user has to
  // act on; after Return the result stays (the message may have gone out) and the field records it.
  function finish(o) {
    var result = o.result, fields = [];
    if (o.extra) fields = fields.concat(o.extra);
    if (o.clipboard !== 'not-used') fields.push('clipboard=' + o.clipboard);
    if (o.front !== 'not-needed') fields.push('front=' + o.front);
    if (typeof o.focusMs === 'number') fields.push('focus-ms=' + Math.round(o.focusMs));
    if (o.clipboard === 'not-restored' && !o.pressed) result = 'error:clipboard-not-restored';
    return [result].concat(fields).join('\n');
  }

  return { gate: gate, usableBoard: usableBoard, pasteAllowed: pasteAllowed, restoreAction: restoreAction, finish: finish };
})();

if (typeof module !== 'undefined' && module.exports) module.exports = MuseSendRules;

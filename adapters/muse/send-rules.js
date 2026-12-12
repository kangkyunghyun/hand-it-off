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

  // usableBoard(snapshot): the clipboard can be put back only if every type of every item was saved.
  // snapshot: {items: [[type, ...]], missing: <types whose data could not be read>}
  function usableBoard(snapshot) { return !!snapshot && snapshot.missing === 0; }

  // finish(o): the answer of send once everything was put back.
  //   o.result     what the steps answered; o.pressed whether Return was pressed
  //   o.clipboard  'restored' | 'not-restored' | 'not-used'; o.front 'restored' | 'not-restored' | 'not-needed'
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

  return { gate: gate, usableBoard: usableBoard, finish: finish };
})();

if (typeof module !== 'undefined' && module.exports) module.exports = MuseSendRules;

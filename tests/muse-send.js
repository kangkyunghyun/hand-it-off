// Tests for adapters/muse/send-rules.js: the last check before Return, whether the clipboard can be used, and how
// send answers once it put things back. Pure functions under node; never touches Muse.
'use strict';
const S = require('../adapters/muse/send-rules.js');
let pass = 0;
function fail(m) { console.error('FAIL: ' + m); process.exit(1); }
function eq(got, want, what) { if (got !== want) fail(what + ': got ' + JSON.stringify(got) + ', want ' + JSON.stringify(want)); pass++; }

const good = { frontmost: true, focusInBox: true, box: 'text', idle: 0.8, sincePaste: 0.75, elapsed: 3, limit: 30, spare: 10 };
const g = (over) => S.gate(Object.assign({}, good, over));
eq(g({}), 'press', 'all fine');
// any key or mouse event after the paste: idle shorter than the time since the paste
eq(g({ idle: 0.2, sincePaste: 0.75 }), 'user-active', 'input after paste');
eq(g({ idle: 0.0, sincePaste: 0.3 }), 'user-active', 'input right now');
eq(g({ idle: 0.72, sincePaste: 0.75 }), 'press', 'within 50 ms of the paste counts as the paste itself');
eq(g({ idle: undefined }), 'user-active', 'unknown idle time');
eq(g({ sincePaste: NaN }), 'user-active', 'unknown time since paste');
// user input wins over everything else: the box may hold the user's keys, so it is cleared, not sent
eq(g({ idle: 0.1, frontmost: false }), 'user-active', 'input and another app in front');
eq(g({ frontmost: false }), 'input-changed', 'another app in front');
eq(g({ focusInBox: false }), 'input-changed', 'focus left the box');
eq(g({ box: 'empty' }), 'input-changed', 'box emptied');
eq(g({ box: 'working' }), 'input-changed', 'Muse started answering');
eq(g({ box: 'unknown' }), 'input-changed', 'box unreadable');
eq(g({ frontmost: 'yes' }), 'input-changed', 'only true counts');
eq(g({ elapsed: 21 }), 'slow', 'not enough time left');
eq(g({ elapsed: 20 }), 'press', 'exactly enough time left');
eq(g({ elapsed: NaN }), 'slow', 'unknown elapsed time');

const snap = (o) => Object.assign({ items: [['public.utf8-plain-text']], missing: 0, before: 7, after: 7 }, o);
eq(S.usableBoard(snap({ items: [] })), true, 'empty clipboard');
eq(S.usableBoard(snap({})), true, 'every type saved');
eq(S.usableBoard(snap({ items: [['a', 'b'], ['c']] })), true, 'several items');
eq(S.usableBoard(snap({ missing: 1 })), false, 'a type could not be read');
eq(S.usableBoard(snap({ items: [[]] })), false, 'an item without types (its owner changed)');
eq(S.usableBoard(snap({ items: [['a'], []] })), false, 'one of several items without types');
eq(S.usableBoard(snap({ items: [null] })), false, 'an item that is nothing');
eq(S.usableBoard(snap({ after: 8 })), false, 'copied to while being saved');
eq(S.usableBoard(snap({ before: undefined, after: undefined })), false, 'unknown change count');
eq(S.usableBoard(null), false, 'no snapshot');
eq(S.pasteAllowed(12, 12), true, 'clipboard still holds what hio wrote');
eq(S.pasteAllowed(12, 13), false, 'someone copied in between');
eq(S.pasteAllowed(null, 12), false, 'hio write not known');
eq(S.restoreAction(false, null, 5), 'none', 'never touched');
eq(S.restoreAction(true, null, 5), 'restore', 'cleared, own write did not finish: restore');
eq(S.restoreAction(true, 12, 12), 'restore', 'still hio content: restore');
eq(S.restoreAction(true, 12, 14), 'keep-newer', 'someone copied after hio: keep theirs');
const f = (o) => S.finish(Object.assign({ result: 'sent', pressed: true, clipboard: 'restored', front: 'restored', focusMs: 1606.4, extra: ['by=input-cleared'] }, o));
eq(f({}), 'sent\nby=input-cleared\nclipboard=restored\nfront=restored\nfocus-ms=1606', 'sent, all put back');
eq(f({ clipboard: 'not-restored' }).split('\n')[0], 'sent', 'after Return the result stays');
eq(f({ clipboard: 'not-restored' }).indexOf('clipboard=not-restored') > 0, true, 'and the field records it');
eq(f({ result: 'error:paste-failed', pressed: false, clipboard: 'not-restored' }).split('\n')[0], 'error:clipboard-not-restored', 'nothing sent: the clipboard is the answer');
eq(f({ result: 'busy:user-active', pressed: false, clipboard: 'not-restored' }).split('\n')[0], 'error:clipboard-not-restored', 'busy with a lost clipboard is not retried');
eq(f({ result: 'error:paste-failed', pressed: false, front: 'not-restored' }), 'error:paste-failed\nby=input-cleared\nclipboard=restored\nfront=not-restored\nfocus-ms=1606', 'front app not back: recorded');
eq(f({ result: 'busy:user-active', pressed: false, clipboard: 'not-used', front: 'not-needed', focusMs: null, extra: [] }), 'busy:user-active', 'nothing touched');
eq(f({ result: 'error:clipboard-changed', pressed: false, clipboard: 'newer-kept', extra: [] }).split('\n')[0], 'error:clipboard-changed', 'newer clipboard kept is not a restore failure');
console.log('muse send rules: ' + pass + ' checks passed');

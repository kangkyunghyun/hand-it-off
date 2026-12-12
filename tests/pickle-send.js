// Tests for adapters/pickle/send-rules.js: the last check before pressing Send, and the answer when it says no.
// Pure functions under node; never touches Pickle.
'use strict';
const S = require('../adapters/pickle/send-rules.js');
let pass = 0;
function fail(m) { console.error('FAIL: ' + m); process.exit(1); }
function eq(got, want, what) { if (got !== want) fail(what + ': got ' + JSON.stringify(got) + ', want ' + JSON.stringify(want)); pass++; }
const good = { frontmost: false, mainShown: true, value: 'msg', message: 'msg', button: true, elapsed: 2, limit: 30, spare: 10 };
const g = (o) => S.gate(Object.assign({}, good, o));
eq(g({}), 'press', 'all fine');
eq(g({ frontmost: true }), 'frontmost', 'Pickle came to the front');
eq(g({ frontmost: undefined }), 'frontmost', 'unknown front state');
eq(g({ mainShown: false }), 'main-chat-not-shown', 'another conversation shown');
eq(g({ value: 'msg typed more' }), 'input-changed', 'someone typed');
eq(g({ value: '' }), 'input-changed', 'box emptied');
eq(g({ value: null }), 'input-changed', 'box unreadable');
eq(g({ message: '', value: '' }), 'input-changed', 'empty message never pressed');
eq(g({ button: false }), 'send-button-not-found', 'no Send button');
eq(g({ elapsed: 21 }), 'slow', 'not enough time left');
eq(g({ elapsed: 20 }), 'press', 'exactly enough time left');
eq(g({ frontmost: true, value: 'other' }), 'frontmost', 'front wins');
eq(S.answer('frontmost', true), 'busy:frontmost', 'front, cleared');
eq(S.answer('frontmost', false), 'error:frontmost-not-cleared', 'front, not cleared');
eq(S.answer('main-chat-not-shown', true), 'error:main-chat-not-shown', 'main chat, cleared');
eq(S.answer('main-chat-not-shown', false), 'error:main-chat-not-shown-not-cleared', 'main chat, not cleared');
eq(S.answer('send-button-not-found', false), 'error:send-button-not-found-not-cleared', 'no button, not cleared');
eq(S.answer('slow', true), 'busy:slow', 'slow, cleared');
eq(S.answer('slow', false), 'error:slow-not-cleared', 'slow, not cleared');
eq(S.answer('input-changed', true), 'error:input-changed', 'changed box is left alone');
eq(S.answer('nonsense', true), 'error:unexpected', 'unknown reason');
console.log('pickle send rules: ' + pass + ' checks passed');

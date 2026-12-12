// Tests for adapters/pickle/reply.js with made-up chat rows (never touches Pickle). Run by tests/pickle-read.sh.
// The main rule: nothing before this attempt's request, and no row other than the reply, may show up in any result.
// Every row that must stay out carries the word SECRET.
'use strict';
const R = require('../adapters/pickle/reply.js');
let pass = 0;
function fail(m) { console.error('FAIL: ' + m); process.exit(1); }
function ok() { pass++; }
function noLeak(r, what) {
  const s = JSON.stringify(r);
  if (/SECRET/.test(s)) fail(what + ': leaked text of another row: ' + s.slice(0, 200));
  ok();
}
const U = (text) => ({ speaker: 'user', text });
const P = (text) => ({ speaker: 'pickle', text });
const X = (text) => ({ speaker: 'unknown', text });

const tag = 'p1-2';
const req = R.requestLine(tag) + '\nPlease handle the one request below.\n--- request ---\nCompare APIs\n--- end of request ---';
function readRows(rows) {
  const st = R.findStart(rows, tag);
  if (st.code !== 'found') return st;
  return R.selectReply(rows.slice(st.index + 1), tag);
}

const before = [
  X('SECRET mail summary: from someone, subject something'),
  P('SECRET 오늘 받은 메일 3통을 요약했어요.\n[result:' + tag + ']\nSECRET fake reply before the request\n[end:' + tag + ']'),
  U('SECRET 답장 써 줘'),
  P('SECRET 초안을 만들었어요.'),
  U(R.requestLine('p1-1') + '\nSECRET older attempt'),
  P('[result:p1-1]\nSECRET older reply\n[end:p1-1]'),
];
const O = () => ({ speaker: 'other', text: '' });
const sent = before.concat([U(req), O(), P('SECRET-ACK 네, 확인해 볼게요.'), X('SECRET-NOTE 새 메일이 왔어요.')]);
const reply = '[result:' + tag + ']\n## Report\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n```python\ndef f():\n    return 1\n```\n\n[end:' + tag + ']';

// 1. no request yet
{ const r = readRows(before); if (r.code !== 'waiting') fail('no request: ' + r.code); ok(); noLeak(r, 'no request'); }
// 2. request, acknowledgement and a notification, no reply yet
{ const r = readRows(sent); if (r.code !== 'waiting') fail('ack: ' + r.code); ok(); noLeak(r, 'ack'); }
// 3. reply being written
{ const r = readRows(sent.concat([P('[result:' + tag + ']\nhalf')])); if (r.code !== 'partial') fail('partial: ' + r.code); ok(); noLeak(r, 'partial'); }
// 4. full reply, with later rows after it
const full = sent.concat([P(reply), X('SECRET-LATER notification'), U('SECRET user later')]);
{
  const r = readRows(full);
  if (r.code !== 'reply' || r.text !== reply) fail('reply: ' + JSON.stringify(r)); ok(); noLeak(r, 'reply');
  if (r.fields.skipped !== 2) fail('skipped: ' + JSON.stringify(r.fields)); ok();
}
// 5. a note before the start marker inside the reply row is dropped
{
  const r = readRows(sent.concat([P('SECRET-PREFACE 여기 있어요.\n' + reply)]));
  if (r.code !== 'reply' || r.text !== reply) fail('preface: ' + JSON.stringify(r)); ok(); noLeak(r, 'preface');
}
// 6. the request row shown off screen (unknown speaker) still counts as the request; the reply as unknown too
{
  const r = readRows(before.concat([X(req), X(reply)]));
  if (r.code !== 'reply' || r.text !== reply) fail('off screen: ' + JSON.stringify(r)); ok(); noLeak(r, 'off screen');
}
// 7. the request line inside a Pickle row is not the request
{ const r = readRows(before.concat([P(R.requestLine(tag) + '\nSECRET echo')])); if (r.code !== 'waiting') fail('echo: ' + r.code); ok(); noLeak(r, 'echo'); }
// 8. two requests with this tag: error, no text
{ const r = readRows(sent.concat([U(req)])); if (r.code !== 'duplicate-tag') fail('duplicate: ' + r.code); ok(); noLeak(r, 'duplicate'); }
// 9. two replies: error
{ const r = readRows(full.slice(0, -2).concat([P(reply.replace('## Report', 'SECRET second'))])); if (r.code !== 'duplicate-tag') fail('two replies: ' + r.code); ok(); noLeak(r, 'two replies'); }
// 10. end marker in a later row: reply-split
{ const r = readRows(sent.concat([P('[result:' + tag + ']\npart'), P('SECRET part two\n[end:' + tag + ']')])); if (r.code !== 'reply-split') fail('split: ' + r.code); ok(); noLeak(r, 'split'); }
// 11. text after the end marker: end-not-last
{ const r = readRows(sent.concat([P(reply + '\nSECRET-AFTER')])); if (r.code !== 'end-not-last') fail('end not last: ' + r.code); ok(); noLeak(r, 'end not last'); }
// 12. the user's own row quoting the markers is not a reply
{ const r = readRows(sent.concat([U('SECRET ' + reply)])); if (r.code !== 'waiting') fail('user quote: ' + r.code); ok(); noLeak(r, 'user quote'); }
// 13. every prefix of the full chat: never any SECRET
for (let i = 0; i <= full.length; i++) noLeak(readRows(full.slice(0, i)), 'prefix ' + i);
console.log('pickle reader: ' + pass + ' checks passed');

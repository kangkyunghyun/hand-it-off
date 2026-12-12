// Tests for adapters/muse/reply.js with made-up accessibility trees (never touches Muse). Run by tests/muse-read.sh.
// The main rule: nothing before this attempt's request, and no message other than the reply, may show up in any
// result, whatever the result is. Every message that must stay out carries the word SECRET.
'use strict';
const R = require('../adapters/muse/reply.js');
let pass = 0;
function fail(m) { console.error('FAIL: ' + m); process.exit(1); }
function ok() { pass++; }
function noLeak(r, what) {
  const s = JSON.stringify(r);
  if (/SECRET/.test(s)) fail(what + ': leaked text of another message: ' + s.slice(0, 200));
  ok();
}

// ---- builders for the nodes Muse shows ----
const T = (v) => ({ r: 'AXStaticText', v });
const G = (cls, k) => ({ r: 'AXGroup', c: cls ? cls.split(' ') : undefined, k });
const userBubble = (text) => G('hatch-chat-groupable-bubble min-h-[44px] relative', [T('나:'), G('text-start whitespace-pre-wrap', [T(text)])]);
const actions = () => G('contents', [{ r: 'AXButton', t: '복사' }, { r: 'AXPopUpButton', t: '공감하기' }]);
const dateLine = () => G('py-4 text-center', [T('오후 7:47 SECRET-DATE')]);
const para = (...parts) => G('', parts.map((p) => typeof p === 'string' ? T(p) : p));
const assistant = (...blocks) => G('flex flex-col', [G('contents', [G('contents', blocks), actions()])]);
const surrogateUser = (text) => T('사용자 메시지: ' + text);
const surrogateAssistant = (text) => T('Assistant message: ' + text);

const tag = 'r1-2';
const req = R.requestLine(tag) + '\nPlease handle the one request below.\n--- request ---\nCompare APIs\n--- end of request ---';

// the shallow pass muse.js makes: kind, and text for user messages only
function shallow(items) { return items.map((n) => { const k = R.kind(n); return k === 'user' ? { kind: k, text: R.userText(n) } : { kind: k }; }); }
// what muse.js read() does with a whole log
function readLog(items) {
  const st = R.findStart(shallow(items), tag);
  if (st.code !== 'found') return st;
  return R.selectReply(items.slice(st.index + 1), tag);
}

const before = [
  dateLine(),
  surrogateUser('SECRET old question'),
  surrogateAssistant('SECRET old answer with **markdown**\n[result:' + tag + ']\nSECRET fake reply before the request\n[end:' + tag + ']'),
  userBubble('SECRET recent question'),
  assistant(para('SECRET recent answer')),
  // an older attempt of the same request and its reply: a different tag
  userBubble(R.requestLine('r1-1') + '\nSECRET older attempt'),
  assistant(para('[result:r1-1]'), para('SECRET older reply'), para('[end:r1-1]')),
];

// 1. request not there yet: waiting, no text
{
  const r = readLog(before);
  if (r.code !== 'waiting') fail('no request: ' + r.code); ok(); noLeak(r, 'no request');
}
// 2. request sent, Muse's "working on it" note and a notification, no reply yet: waiting
const sent = before.concat([userBubble(req), actions(), assistant(para('SECRET-ACK 네, 비교해서 가져올게요.')), assistant(para('SECRET-NOTE 댓글이 달렸어요.'))]);
{
  const r = readLog(sent);
  if (r.code !== 'waiting') fail('ack only: ' + r.code); ok(); noLeak(r, 'ack only');
}
// 3. the reply is being written: partial
{
  const r = readLog(sent.concat([assistant(para('[result:' + tag + ']'), para('Half of it'))]));
  if (r.code !== 'partial') fail('partial: ' + r.code); ok(); noLeak(r, 'partial');
}
// 4. a full reply drawn on screen: heading, list, table, code block, link; notifications around it stay out
const drawn = assistant(
  para('[result:' + tag + ']'),
  { r: 'AXHeading', h: 2, k: [T('Free tiers')] },
  para('Three APIs, ', T('compared'), '.'),
  { r: 'AXList', k: [
    G('', [{ r: 'AXListMarker', v: '•' }, T('Open-Meteo: no key')]),
    G('', [{ r: 'AXListMarker', v: '•' }, T('wttr.in: text and JSON')]),
  ] },
  { r: 'AXTable', k: [
    { r: 'AXRow', k: [{ r: 'AXCell', k: [T('API')] }, { r: 'AXCell', k: [T('Limit')] }] },
    { r: 'AXRow', k: [{ r: 'AXCell', k: [T('Open-Meteo')] }, { r: 'AXCell', k: [T('10000/day')] }] },
    { r: 'AXColumn', k: [T('SECRET-COLUMN-DUP')] },
  ] },
  G('hljs language-bash', [T('curl -s "https://api.open-meteo.com/v1/forecast"\n  | jq .\n')]),
  para({ r: 'AXLink', u: 'https://open-meteo.com/', k: [T('https://open-meteo.com/')] }),
  para('[end:' + tag + ']')
);
const full = sent.concat([drawn, actions(), assistant(para('SECRET-LATER notification'))]);
{
  const r = readLog(full);
  if (r.code !== 'reply') fail('drawn reply: ' + r.code); ok(); noLeak(r, 'drawn reply');
  const want = [
    '[result:' + tag + ']', '', '## Free tiers', '', 'Three APIs, compared.', '', '- Open-Meteo: no key', '- wttr.in: text and JSON', '',
    '| API | Limit |', '| --- | --- |', '| Open-Meteo | 10000/day |', '',
    '```bash', 'curl -s "https://api.open-meteo.com/v1/forecast"', '  | jq .', '```', '', 'https://open-meteo.com/', '', '[end:' + tag + ']'
  ].join('\n');
  if (r.text !== want) fail('drawn reply text:\n' + r.text + '\n--- want ---\n' + want); ok();
  if (r.fields.skipped !== 2 || r.fields.source !== 'drawn') fail('fields: ' + JSON.stringify(r.fields)); ok();
}
// 5. the reply as Muse's own text (off screen): taken as it is, with a note before the start marker dropped
{
  const text = 'Here it is.\n[result:' + tag + ']\n| a | b |\n|---|---|\n| 1 | 2 |\n\n```js\n  x = 1\n```\n\n[end:' + tag + ']';
  const r = readLog(sent.concat([surrogateAssistant(text)]));
  if (r.code !== 'reply' || r.text !== text.slice(text.indexOf('[result:'))) fail('surrogate reply: ' + JSON.stringify(r)); ok(); noLeak(r, 'surrogate');
  if (r.fields.source !== 'text') fail('surrogate source'); ok();
}
// 6. the request itself as Muse's off-screen text (Korean prefix) is found too
{
  const items = before.concat([surrogateUser(req), assistant(para('[failed:' + tag + ']'), para('Needs a login.'), para('[end:' + tag + ']'))]);
  const r = readLog(items);
  if (r.code !== 'reply' || r.text !== '[failed:' + tag + ']\n\nNeeds a login.\n\n[end:' + tag + ']') fail('surrogate request: ' + JSON.stringify(r)); ok(); noLeak(r, 'surrogate request');
}
// 7. the request shows up twice: error, no text
{
  const r = readLog(sent.concat([userBubble(req)]));
  if (r.code !== 'duplicate-tag') fail('duplicate request: ' + r.code); ok(); noLeak(r, 'duplicate request');
}
// 8. two replies with the start marker: error
{
  const r = readLog(full.concat([assistant(para('[result:' + tag + ']'), para('SECRET second'), para('[end:' + tag + ']'))]));
  if (r.code !== 'duplicate-tag') fail('two replies: ' + r.code); ok(); noLeak(r, 'two replies');
}
// 9. the end marker comes in a later message: reply-split, no text
{
  const r = readLog(sent.concat([assistant(para('[result:' + tag + ']'), para('part one')), assistant(para('part two'), para('[end:' + tag + ']'))]));
  if (r.code !== 'reply-split') fail('split: ' + r.code); ok(); noLeak(r, 'split');
}
// 10. text after the end marker: end-not-last, no text
{
  const r = readLog(sent.concat([assistant(para('[result:' + tag + ']'), para('body'), para('[end:' + tag + ']'), para('SECRET-AFTER more'))]));
  if (r.code !== 'end-not-last') fail('end not last: ' + r.code); ok(); noLeak(r, 'end not last');
}
// 11. the user writes again before any reply: the reply after that still counts, the user's message stays out
{
  const r = readLog(sent.concat([userBubble('SECRET user wrote meanwhile'), drawn]));
  if (r.code !== 'reply') fail('user in between: ' + r.code); ok(); noLeak(r, 'user in between');
}
// 12. a marker of this tag quoted inside the user's own later message is not a reply
{
  const r = readLog(sent.concat([userBubble('SECRET [result:' + tag + '] quoted\n[end:' + tag + ']')]));
  if (r.code !== 'waiting') fail('quoted marker: ' + r.code); ok(); noLeak(r, 'quoted marker');
}
// 13. a request line inside an assistant message does not count as the request
{
  const r = readLog(before.concat([assistant(para(R.requestLine(tag)), para('SECRET echo'))]));
  if (r.code !== 'waiting') fail('assistant echo of request: ' + r.code); ok(); noLeak(r, 'assistant echo');
}
// 14. every result over a sweep of cut points of the full log: no SECRET anywhere
for (let i = 0; i <= full.length; i++) { noLeak(readLog(full.slice(0, i)), 'prefix ' + i); }
// 15. numbered list markers and nested lists
{
  const r = R.blocks(assistant({ r: 'AXList', k: [
    G('', [{ r: 'AXListMarker', v: '1.' }, T('first'), { r: 'AXList', k: [G('', [{ r: 'AXListMarker', v: '•' }, T('inner')])] }]),
    G('', [{ r: 'AXListMarker', v: '2.' }, T('second')]),
  ] }));
  if (r.join('\n') !== '1. first\n   - inner\n2. second') fail('lists: ' + JSON.stringify(r)); ok();
}
// 16. what Muse 16.0 really draws (live run): a table as a paragraph of lines, a code block as a preformatted group
// after its language label and copy buttons, inline code in a paragraph. The drawn text (x) gives the line breaks
// and spaces that the pieces lose.
{
  const tableX = '| API | Key |\n| --- | --- |\n| wttr.in | ?format=j1 |';
  const codeX = 'def f(a, b):\n    return a\n';
  const reply = assistant(
    para('[result:' + tag + ']'),
    { r: 'AXGroup', x: tableX, k: [T('| API | Key |'), T('| --- | --- |'), T('| wttr.in | '), { r: 'AXGroup', s: 'AXCodeStyleGroup', k: [T('?format=j1')] }, T(' |')] },
    T('python'), { r: 'AXButton' }, { r: 'AXButton' },
    { r: 'AXGroup', s: 'AXPreformattedStyleGroup', c: ['chl'], x: codeX, k: [{ r: 'AXGroup', s: 'AXCodeStyleGroup', k: [T('def'), T('f'), T('('), T('a'), T(','), T('b'), T(')'), T(':'), T('    '), T('return'), T('a')] }] },
    { r: 'AXGroup', x: 'Has bold, x.', k: [T('Has '), T('bold'), T(', '), { r: 'AXGroup', s: 'AXCodeStyleGroup', k: [T('x')] }, T('.')] },
    para('[end:' + tag + ']')
  );
  const r = readLog(sent.concat([reply]));
  const want = ['[result:' + tag + ']', '', '| API | Key |', '| --- | --- |', '| wttr.in | `?format=j1` |', '', '```python', 'def f(a, b):', '    return a', '```', '', 'Has bold, `x`.', '', '[end:' + tag + ']'].join('\n');
  if (r.code !== 'reply' || r.text !== want) fail('live shape:\n' + r.text + '\n--- want ---\n' + want); ok(); noLeak(r, 'live shape');
}
// 17. Muse's lists (live run): a group with list-disc or list-decimal, items without markers, a nested list
{
  const item = (text, url, ...more) => ({ r: 'AXGroup', c: ['py-1'], x: url ? text + ' ' + url : text, k: [T(text)].concat(url ? [{ r: 'AXLink', u: url, k: [T(url)] }] : [], more) });
  const r = R.blocks(assistant(
    { r: 'AXGroup', s: 'AXApplicationGroup', c: ['list-inside', 'list-disc'], k: [item('Mars is red.', 'https://science.nasa.gov/mars/facts/'), item('Two moons.', '',
      { r: 'AXList', s: 'AXContentList', c: ['list-decimal'], k: [
        { r: 'AXGroup', c: ['py-1'], k: [{ r: 'AXListMarker', v: '1' }, T('Phobos')] },
        { r: 'AXGroup', c: ['py-1'], k: [{ r: 'AXListMarker', v: '2' }, T('Deimos')] }] })] }
  ));
  const want = '- Mars is red. https://science.nasa.gov/mars/facts/\n- Two moons.\n   1. Phobos\n   2. Deimos';
  if (r.join('\n') !== want) fail('css lists: ' + JSON.stringify(r)); ok();
}
console.log('muse reader: ' + pass + ' checks passed');

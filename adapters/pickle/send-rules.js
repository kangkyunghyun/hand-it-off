// Pure rules of the Pickle send, with no access to the app. pickle.js evaluates this file; tests/pickle-send.js runs
// it under node.

var PickleSendRules = (function () {
  'use strict';

  // gate(s): the last check, made right before pressing Send and with nothing else in between.
  //   s.frontmost  Pickle is the frontmost app (someone may be typing in it)
  //   s.mainShown  the main chat is the conversation shown
  //   s.value      the input box's text now; s.message the text hio set
  //   s.button     the one Send button next to the box was found
  //   s.elapsed    seconds since send started; s.limit the caller's time limit; s.spare the time kept after pressing
  // -> 'press', or why not: 'frontmost', 'main-chat-not-shown', 'input-changed', 'send-button-not-found', 'slow'
  function gate(s) {
    if (s.frontmost !== false) return 'frontmost';
    if (s.mainShown !== true) return 'main-chat-not-shown';
    if (typeof s.value !== 'string' || typeof s.message !== 'string' || s.message === '' || s.value !== s.message) return 'input-changed';
    if (s.button !== true) return 'send-button-not-found';
    if (!(s.elapsed <= s.limit - s.spare)) return 'slow';
    return 'press';
  }

  // answer(why, cleared): what send answers when the gate said no. Nothing was pressed. If hio could not take its
  // text out of the box again, the answer says so, because the user has to clear it.
  function answer(why, cleared) {
    if (why === 'input-changed') return 'error:input-changed';   // the box is not hio's text any more: left alone
    var known = { frontmost: 'busy:frontmost', 'main-chat-not-shown': 'error:main-chat-not-shown',
      'send-button-not-found': 'error:send-button-not-found', slow: 'busy:slow' };
    if (!known[why]) return 'error:unexpected';
    return cleared ? known[why] : 'error:' + why + '-not-cleared';
  }

  return { gate: gate, answer: answer };
})();

if (typeof module !== 'undefined' && module.exports) module.exports = PickleSendRules;

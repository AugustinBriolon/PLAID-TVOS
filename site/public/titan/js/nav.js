/* Remote control: arrows move the focus to the nearest focusable element in that direction, OK presses it. */
var Nav = (function () {
  // Titan OS key codes (docs.titanos.tv/navigation): Back is 8 on Philips and 461 on JVC; 27 (Escape) is for a desktop browser.
  var KEYS = { 37: 'left', 38: 'up', 39: 'right', 40: 'down', 13: 'enter', 8: 'back', 461: 'back', 27: 'back',
    415: 'play', 19: 'pause', 179: 'playpause', 413: 'stop', 417: 'forward', 412: 'rewind' };
  var handlers = [];
  var current = null;

  function focusables() {
    var root = document.getElementById('app');
    return Array.prototype.slice.call(root.querySelectorAll('.focusable')).filter(function (el) { return el.offsetParent !== null; });
  }

  function focus(el) {
    if (!el) return;
    if (current) current.classList.remove('focused');
    current = el;
    el.classList.add('focused');
    if (el.tagName === 'INPUT') el.focus(); else if (document.activeElement && document.activeElement.tagName === 'INPUT') document.activeElement.blur();
    el.scrollIntoView({ block: 'nearest', inline: 'nearest' });
  }

  function move(direction) {
    var items = focusables();
    if (!current || items.indexOf(current) < 0) return focus(items[0]);
    var from = current.getBoundingClientRect();
    var cx = from.left + from.width / 2, cy = from.top + from.height / 2;
    var best = null, bestScore = Infinity;
    items.forEach(function (el) {
      if (el === current) return;
      var r = el.getBoundingClientRect();
      var x = r.left + r.width / 2, y = r.top + r.height / 2, dx = x - cx, dy = y - cy;
      var ok = direction === 'left' ? dx < -5 : direction === 'right' ? dx > 5 : direction === 'up' ? dy < -5 : dy > 5;
      if (!ok) return;
      // Stay on the same row or column when possible: the cross axis weighs three times more.
      var main = direction === 'left' || direction === 'right' ? Math.abs(dx) : Math.abs(dy);
      var cross = direction === 'left' || direction === 'right' ? Math.abs(dy) : Math.abs(dx);
      var score = main + cross * 3;
      if (score < bestScore) { bestScore = score; best = el; }
    });
    if (best) focus(best);
  }

  document.addEventListener('keydown', function (event) {
    var key = KEYS[event.keyCode];
    if (!key) return;
    // Typing in the search field: letters and the field's own left/right stay with it. Back is 8 (Backspace) on a
    // Philips remote too, so it erases while there is text and leaves the field once it is empty.
    var input = document.activeElement && document.activeElement.tagName === 'INPUT' ? document.activeElement : null;
    if (input && (key === 'left' || key === 'right' || key === 'back' && event.keyCode === 8 && input.value)) return;
    for (var i = handlers.length - 1; i >= 0; i--) { if (handlers[i](key, event) === true) { event.preventDefault(); return; } }
    event.preventDefault();
    if (key === 'enter' && current) current.click();
    else if (key === 'left' || key === 'right' || key === 'up' || key === 'down') move(key);
  });

  return {
    focus: focus,
    focusFirst: function () { focus(focusables()[0]); },
    current: function () { return current; },
    reset: function () { current = null; },
    /** A handler returning true consumes the key (the player, a screen's Back). */
    push: function (handler) { handlers.push(handler); },
    pop: function (handler) { handlers = handlers.filter(function (h) { return h !== handler; }); },
  };
})();

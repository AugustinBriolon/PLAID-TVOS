/* The TV's <video> element: Titan OS has no native player API for web apps (docs.titanos.tv/media-specifications). */
var Player = (function () {
  var box = document.getElementById('player');
  var video = document.getElementById('video');
  var ui = document.getElementById('player-ui');
  var stateLabel = document.getElementById('player-state');
  var ticker = null, hideTimer = null, onClose = null, paused = false;

  function pad(n) { return (n < 10 ? '0' : '') + n; }
  function clock(seconds) {
    seconds = Math.max(0, Math.floor(seconds || 0));
    var h = Math.floor(seconds / 3600), m = Math.floor(seconds % 3600 / 60), s = seconds % 60;
    return (h ? h + ':' + pad(m) : m) + ':' + pad(s);
  }
  function refresh() {
    var now = video.currentTime || 0, total = isFinite(video.duration) ? video.duration : 0;
    document.getElementById('player-now').textContent = clock(now);
    document.getElementById('player-total').textContent = clock(total);
    document.getElementById('player-fill').style.width = total ? (now / total * 100) + '%' : '0';
  }
  function showUI() {
    ui.classList.remove('hidden');
    clearTimeout(hideTimer);
    hideTimer = setTimeout(function () { if (!paused) ui.classList.add('hidden'); }, 4000);
  }
  function say(text) { stateLabel.textContent = text || ''; }

  function seek(deltaSeconds) {
    video.currentTime = Math.max(0, video.currentTime + deltaSeconds);
    showUI();
  }
  function setPaused(value) {
    paused = value;
    if (paused) video.pause(); else video.play().catch(function () {});
    say(paused ? 'Pause' : '');
    showUI();
  }

  function keys(key) {
    if (box.hidden) return false;
    // Back leaves the film for the sources it came from (Titan OS: Back goes to the previous screen).
    if (key === 'back' || key === 'stop') { close(); return true; }
    if (key === 'enter' || key === 'playpause') { setPaused(!paused); return true; }
    if (key === 'play') { setPaused(false); return true; }
    if (key === 'pause') { setPaused(true); return true; }
    if (key === 'left' || key === 'rewind') { seek(-10); return true; }
    if (key === 'right' || key === 'forward') { seek(30); return true; }
    showUI();
    return true;
  }

  function close() {
    clearInterval(ticker);
    video.pause(); video.removeAttribute('src'); video.load();
    box.hidden = true;
    Nav.pop(keys);
    if (onClose) onClose();
  }

  function fail(message) {
    say((message || 'Lecture impossible.') + ' Appuyez sur Retour et essayez une autre source.');
  }

  return {
    play: function (url, title, closed) {
      onClose = closed; paused = false;
      document.getElementById('player-title').textContent = title;
      box.hidden = false;
      say('Chargement…');
      Nav.push(keys);
      showUI();
      video.src = url;
      video.onplaying = function () { say(''); };
      video.onwaiting = function () { say('Chargement…'); };
      // Titan OS lists MP4, MPEG-TS and WebM for direct files; MKV and DTS are not in its table.
      video.onerror = function () { fail('Cette TV ne lit pas ce format (MKV ou DTS, souvent).'); };
      video.onended = close;
      video.play().catch(function () {});
      ticker = setInterval(refresh, 1000);
    },
  };
})();

/* Samsung's AVPlay in the installed app (MKV, AC-3, E-AC-3…), the browser's <video> elsewhere. */
var Player = (function () {
  var box = document.getElementById('player');
  var video = document.getElementById('video');
  var ui = document.getElementById('player-ui');
  var stateLabel = document.getElementById('player-state');
  var avplay = window.webapis && window.webapis.avplay;
  var ticker = null, hideTimer = null, onClose = null, paused = false;

  function clock(seconds) {
    seconds = Math.max(0, Math.floor(seconds || 0));
    var h = Math.floor(seconds / 3600), m = Math.floor(seconds % 3600 / 60), s = seconds % 60;
    return (h ? h + ':' + String(m).padStart(2, '0') : m) + ':' + String(s).padStart(2, '0');
  }
  function times() {
    if (avplay) { try { return { now: avplay.getCurrentTime() / 1000, total: avplay.getDuration() / 1000 }; } catch (e) { return { now: 0, total: 0 }; } }
    return { now: video.currentTime || 0, total: isFinite(video.duration) ? video.duration : 0 };
  }
  function refresh() {
    var t = times();
    document.getElementById('player-now').textContent = clock(t.now);
    document.getElementById('player-total').textContent = clock(t.total);
    document.getElementById('player-fill').style.width = t.total ? (t.now / t.total * 100) + '%' : '0';
  }
  function showUI() {
    ui.classList.remove('hidden');
    clearTimeout(hideTimer);
    hideTimer = setTimeout(function () { if (!paused) ui.classList.add('hidden'); }, 4000);
  }
  function say(text) { stateLabel.textContent = text || ''; }

  function seek(deltaSeconds) {
    if (avplay) {
      try { deltaSeconds > 0 ? avplay.jumpForward(deltaSeconds * 1000) : avplay.jumpBackward(-deltaSeconds * 1000); } catch (e) {}
    } else { video.currentTime = Math.max(0, video.currentTime + deltaSeconds); }
    showUI();
  }
  function toggle() {
    paused = !paused;
    if (avplay) { try { paused ? avplay.pause() : avplay.play(); } catch (e) {} } else { paused ? video.pause() : video.play(); }
    say(paused ? 'Pause' : '');
    showUI();
  }

  function keys(key) {
    if (box.hidden) return false;
    if (key === 'back' || key === 'stop') { close(); return true; }
    if (key === 'enter' || key === 'playpause' || key === 'play' || key === 'pause') { toggle(); return true; }
    if (key === 'left' || key === 'rewind') { seek(-10); return true; }
    if (key === 'right' || key === 'forward') { seek(30); return true; }
    showUI();
    return true;
  }

  function close() {
    clearInterval(ticker);
    if (avplay) { try { avplay.stop(); avplay.close(); } catch (e) {} } else { video.pause(); video.removeAttribute('src'); video.load(); }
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
      if (avplay) {
        video.hidden = true;
        try {
          avplay.open(url);
          avplay.setDisplayRect(0, 0, 1920, 1080);
          avplay.setListener({
            onbufferingstart: function () { say('Chargement…'); },
            onbufferingcomplete: function () { say(''); },
            onstreamcompleted: function () { close(); },
            onerror: function (e) { fail('Erreur du lecteur (' + e + ').'); },
          });
          avplay.prepareAsync(function () { avplay.play(); say(''); }, function () { fail('Ce fichier n’a pas pu être ouvert.'); });
        } catch (e) { fail(); }
      } else {
        video.hidden = false;
        video.src = url;
        video.onplaying = function () { say(''); };
        video.onwaiting = function () { say('Chargement…'); };
        video.onerror = function () { fail('Ce navigateur ne lit pas ce format.'); };
        video.onended = close;
        video.play().catch(function () {});
      }
      ticker = setInterval(refresh, 1000);
    },
  };
})();

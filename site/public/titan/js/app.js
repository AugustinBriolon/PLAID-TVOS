/* Screens: pairing, home, search, title page, sources. A stack: Back returns to the previous screen. */
(function () {
  var app = document.getElementById('app');
  var stack = [];
  var pairingTimer = null;

  function esc(text) { return String(text == null ? '' : text).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); }
  function toast(text) {
    var el = document.getElementById('toast');
    el.textContent = text; el.hidden = false;
    clearTimeout(toast.timer); toast.timer = setTimeout(function () { el.hidden = true; }, 4000);
  }
  function loading(text) { app.innerHTML = '<div class="center"><div class="spinner"></div><p class="muted">' + esc(text || 'Chargement…') + '</p></div>'; }

  /* Each screen: { render(), focus? } — rendered again when it comes back to the top. */
  function show(screen) { stack.push(screen); draw(); }
  function replace(screen) { stack = [screen]; draw(); }
  function back() {
    // Leaving the pairing screen stops asking whether the code was validated.
    clearInterval(pairingTimer);
    if (stack.length > 1) { stack.pop(); draw(); return; }
    askExit();
  }

  /* Back on the first screen asks before leaving (Titan OS rule, docs.titanos.tv/navigation). « Quitter » has the
     focus, so pressing Back then OK leaves; Back again closes the question. */
  function askExit() {
    var box = document.getElementById('exit');
    var buttons = [document.getElementById('exit-yes'), document.getElementById('exit-no')];
    var index = 0;
    function mark() { buttons.forEach(function (b, i) { b.classList.toggle('focused', i === index); }); }
    function close() { box.hidden = true; Nav.pop(keys); }
    function keys(key) {
      if (key === 'left' || key === 'right') { index = 1 - index; mark(); }
      else if (key === 'enter') { close(); if (index === 0) exitApp(); }
      else if (key === 'back') close();
      return true;
    }
    // Closed first: if the TV ignores the exit, the app stays usable.
    buttons[0].onclick = function () { close(); exitApp(); };
    buttons[1].onclick = close;
    box.hidden = false;
    mark();
    Nav.push(keys);
  }
  function exitApp() {
    // Philips TVs expose SmartTvA_API.exit(); the others close the window (Titan OS back-key example).
    if (window.SmartTvA_API && typeof SmartTvA_API.exit === 'function') SmartTvA_API.exit(); else window.close();
  }
  function draw() {
    Nav.reset();
    var screen = stack[stack.length - 1];
    Promise.resolve(screen.render()).then(function () { (screen.focus || Nav.focusFirst)(); }).catch(function (error) {
      app.innerHTML = '<div class="center"><h1>Chargement impossible</h1><p class="muted">' + esc(error.message) + '</p>' +
        '<button class="btn primary focusable" id="retry">Réessayer</button></div>';
      document.getElementById('retry').onclick = draw;
      Nav.focusFirst();
    });
  }
  Nav.push(function (key) { if (key === 'back') { back(); return true; } return false; });

  function posterHTML(item, index) {
    return '<div class="poster focusable" data-index="' + index + '" style="background-image:url(\'' + (item.poster || '') + '\')">' +
      (item.poster ? '' : '<span>' + esc(item.title) + '</span>') + '</div>';
  }
  function bindPosters(container, items) {
    Array.prototype.forEach.call(container.querySelectorAll('.poster'), function (el) {
      el.onclick = function () { show(titleScreen(items[Number(el.dataset.index)])); };
    });
  }

  /* ---------- Pairing ---------- */
  function pairingScreen() {
    return {
      render: function () {
        clearInterval(pairingTimer);
        return Api.startPairing().then(function (pairing) {
          app.innerHTML = '<div class="center">' +
            '<div class="brand"><img src="icon.png" alt="">Plaid</div>' +
            '<h1 style="font-size:2.6rem">Connectez cette TV à votre compte</h1>' +
            '<p class="muted">Sur votre téléphone, ouvrez <strong>app.plaidtv.com/pair</strong>, connectez-vous, puis saisissez ce code :</p>' +
            '<div class="code">' + esc(pairing.code) + '</div>' +
            '<p class="muted" id="pair-state">En attente de validation… Le code expire dans 10 minutes. Retour pour annuler.</p></div>';
          pairingTimer = setInterval(function () {
            Api.pollPairing(pairing).then(function (result) {
              if (result.status === 'authorized') { clearInterval(pairingTimer); toast('TV connectée à ' + (result.email || 'votre compte')); back(); }
              if (result.status === 'expired') { clearInterval(pairingTimer); draw(); }
            }).catch(function () {});
          }, 3000);
        });
      },
      focus: function () {},
    };
  }

  /* ---------- Home ---------- */
  function tabsHTML(active) {
    return '<div class="topbar"><div class="brand"><img src="icon.png" alt="">Plaid</div><div class="tabs">' +
      '<button class="tab focusable" id="tab-home"' + (active === 'home' ? ' style="color:#fff"' : '') + '>Accueil</button>' +
      '<button class="tab focusable" id="tab-search"' + (active === 'search' ? ' style="color:#fff"' : '') + '>Recherche</button>' +
      '<button class="tab focusable" id="tab-account">' + (Api.isSignedIn() ? 'Se déconnecter' : 'Se connecter') + '</button></div></div>';
  }
  function bindTabs() {
    document.getElementById('tab-home').onclick = function () { replace(homeScreen()); };
    document.getElementById('tab-search').onclick = function () { show(searchScreen()); };
    document.getElementById('tab-account').onclick = function () {
      if (Api.isSignedIn()) { Api.signOut(); toast('TV déconnectée'); draw(); } else { show(pairingScreen()); }
    };
  }

  function homeScreen() {
    var rows = null;
    return {
      render: function () {
        if (!rows) loading();
        return (rows ? Promise.resolve(rows) : Api.home()).then(function (loaded) {
          rows = loaded;
          var hero = rows[0].items.filter(function (i) { return i.backdrop; })[0] || rows[0].items[0];
          app.innerHTML = '<div class="screen" id="home">' +
            '<div class="hero" style="background-image:url(\'' + (hero.backdrop || '') + '\')"><div class="hero-body"><h1>' + esc(hero.title) + '</h1><p>' + esc(hero.overview) + '</p></div></div>' +
            tabsHTML('home') +
            rows.map(function (row, r) {
              return '<section class="row"><h2>' + esc(row.title) + '</h2><div class="row-items" data-row="' + r + '">' + row.items.map(posterHTML).join('') + '</div></section>';
            }).join('') + '</div>';
          bindTabs();
          Array.prototype.forEach.call(app.querySelectorAll('.row-items'), function (el) { bindPosters(el, rows[Number(el.dataset.row)].items); });
        });
      },
      focus: function () { Nav.focus(app.querySelector('.poster') || app.querySelector('.focusable')); },
    };
  }

  /* ---------- Search ---------- */
  function searchScreen() {
    var query = '', results = [], timer = null;
    function drawResults() {
      var grid = document.getElementById('results');
      grid.innerHTML = results.length ? results.map(posterHTML).join('') : (query ? '<p class="muted">Aucun résultat.</p>' : '');
      bindPosters(grid, results);
    }
    return {
      render: function () {
        app.innerHTML = '<div class="screen">' + tabsHTML('search') +
          '<input class="search-input focusable" id="query" placeholder="Un film, une série…" value="' + esc(query) + '">' +
          '<div class="grid" id="results"></div></div>';
        bindTabs();
        var input = document.getElementById('query');
        input.oninput = function () {
          query = input.value.trim();
          clearTimeout(timer);
          timer = setTimeout(function () {
            if (!query) { results = []; drawResults(); return; }
            Api.search(query).then(function (found) { results = found; drawResults(); }).catch(function (e) { toast(e.message); });
          }, 500);
        };
        drawResults();
      },
      focus: function () { Nav.focus(document.getElementById('query')); },
    };
  }

  /* ---------- Title page ---------- */
  function titleScreen(item) {
    var detail = null, season = null, episodes = [];
    function meta() {
      return [detail.year, detail.runtime ? detail.runtime + ' min' : null, detail.genres.join(' · ')].filter(Boolean).join('   ');
    }
    return {
      render: function () {
        if (!detail) loading();
        var ready = detail ? Promise.resolve() : Api.detail(item).then(function (d) { detail = d; season = d.seasons[0] || null; });
        return ready.then(function () {
          return season && !episodes.length ? Api.season(detail, season).then(function (e) { episodes = e; }) : null;
        }).then(function () {
          var isSeries = detail.type === 'tv';
          app.innerHTML = '<div class="screen">' +
            '<div class="hero" style="height:34rem;background-image:url(\'' + (detail.backdrop || '') + '\')"><div class="hero-body"><h1>' + esc(detail.title) + '</h1>' +
            '<div class="detail-meta">' + esc(meta()) + '</div><p>' + esc(detail.overview) + '</p></div></div>' +
            (isSeries ? '' : '<div class="actions"><button class="btn primary focusable" id="play">Lecture</button></div>') +
            (isSeries ? '<div class="seasons">' + detail.seasons.map(function (n) {
              return '<button class="btn season focusable' + (n === season ? ' active' : '') + '" data-season="' + n + '">Saison ' + n + '</button>';
            }).join('') + '</div><div class="list">' + episodes.map(function (e, i) {
              return '<div class="list-item focusable" data-episode="' + i + '"><span>' + e.episode + '. ' + esc(e.title) + '</span><small>Lecture</small></div>';
            }).join('') + '</div>' : '') + '</div>';
          var play = document.getElementById('play');
          if (play) play.onclick = function () { openSources(detail, null); };
          Array.prototype.forEach.call(app.querySelectorAll('[data-season]'), function (el) {
            el.onclick = function () { season = Number(el.dataset.season); episodes = []; draw(); };
          });
          Array.prototype.forEach.call(app.querySelectorAll('[data-episode]'), function (el) {
            el.onclick = function () { openSources(detail, episodes[Number(el.dataset.episode)]); };
          });
        });
      },
      focus: function () { Nav.focus(app.querySelector('#play, .season.active, .focusable')); },
    };
  }

  /* ---------- Sources ---------- */
  /** The extensions belong to the account: a TV that is not connected pairs first. */
  function openSources(detail, episode) {
    if (Api.isSignedIn()) { show(sourcesScreen(detail, episode)); return; }
    toast('Connectez cette TV pour lire vos sources.');
    show(pairingScreen());
  }

  function sourcesScreen(detail, episode) {
    var streams = null;
    var label = detail.title + (episode ? ' · S' + episode.season + ' É' + episode.episode : '');
    return {
      render: function () {
        if (!streams) loading('Recherche de sources…');
        return (streams ? Promise.resolve(streams) : Api.streams(detail, episode)).then(function (found) {
          streams = found;
          app.innerHTML = '<div class="screen"><h1 style="font-size:2.4rem;margin-bottom:.5rem">' + esc(label) + '</h1>' +
            '<p class="muted" style="margin-bottom:1.5rem">' + (streams.length ? 'Choisissez une source.' :
              'Aucune source. Ajoutez une extension depuis votre espace compte sur app.plaidtv.com.') + '</p>' +
            '<div class="list">' + streams.map(function (s, i) {
              var name = (s.name || '').replace(/\n/g, ' '), title = (s.title || s.description || '').split('\n')[0];
              return '<div class="list-item focusable" data-stream="' + i + '"><span>' + esc(name) + ' <small>' + esc(title) + '</small></span>' +
                (s.noSound ? '<small class="warn">Son probablement absent (DTS)</small>' : '<small>Lire</small>') + '</div>';
            }).join('') + '</div></div>';
          Array.prototype.forEach.call(app.querySelectorAll('[data-stream]'), function (el) {
            el.onclick = function () {
              var current = Nav.current();
              Player.play(streams[Number(el.dataset.stream)].url, label, function () { Nav.focus(current); });
            };
          });
        });
      },
    };
  }

  replace(homeScreen());
})();

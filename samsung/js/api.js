/* Plaid account, TMDB (through the Worker's relay, ADR 0059) and extension streams. */
var Api = (function () {
  // Hosted at plaid-tv.pages.dev/tv the page shares the API's origin; the installed app has a file: origin.
  var BASE = /^https?:/.test(location.protocol) ? '' : 'https://plaid-tv.pages.dev';
  var IMG = 'https://image.tmdb.org/t/p/';
  var LANG = 'fr-FR';
  var TOKEN_KEY = 'plaid.samsung.token';

  function request(path, options) {
    options = options || {};
    var headers = { 'Content-Type': 'application/json' };
    var token = localStorage.getItem(TOKEN_KEY);
    if (token && options.auth !== false) headers.Authorization = 'Bearer ' + token;
    return fetch(BASE + path, { method: options.method || 'GET', headers: headers, body: options.body ? JSON.stringify(options.body) : undefined })
      .then(function (res) {
        return res.json().catch(function () { return {}; }).then(function (data) {
          if (res.status === 401 && options.auth !== false) { localStorage.removeItem(TOKEN_KEY); }
          if (!res.ok) { var error = new Error(data.error || ('Erreur ' + res.status)); error.status = res.status; throw error; }
          return data;
        });
      });
  }

  function tmdb(path, params) {
    var query = 'language=' + LANG;
    Object.keys(params || {}).forEach(function (key) { query += '&' + key + '=' + encodeURIComponent(params[key]); });
    return request('/api/tmdb/' + path + '?' + query, { auth: false });
  }

  function toItem(raw, fallbackType) {
    var type = raw.media_type === 'tv' || fallbackType === 'tv' ? 'tv' : 'movie';
    var date = raw.release_date || raw.first_air_date || '';
    return {
      id: raw.id, type: type, title: raw.title || raw.name || '',
      year: date.slice(0, 4), overview: raw.overview || '',
      poster: raw.poster_path ? IMG + 'w342' + raw.poster_path : null,
      backdrop: raw.backdrop_path ? IMG + 'w1280' + raw.backdrop_path : null,
    };
  }

  function list(path, params, type) {
    return tmdb(path, params).then(function (data) {
      return (data.results || []).filter(function (r) { return r.media_type !== 'person'; }).map(function (r) { return toItem(r, type); });
    });
  }

  return {
    isSignedIn: function () { return !!localStorage.getItem(TOKEN_KEY); },
    signOut: function () { localStorage.removeItem(TOKEN_KEY); },
    deviceName: 'TV Samsung',

    startPairing: function () {
      return request('/api/device/code', { method: 'POST', auth: false, body: { deviceName: 'TV Samsung' } });
    },
    pollPairing: function (code) {
      return request('/api/device/poll', { method: 'POST', auth: false, body: { code: code, deviceName: 'TV Samsung', deviceModel: 'Samsung Tizen' } })
        .then(function (data) { if (data.status === 'authorized') localStorage.setItem(TOKEN_KEY, data.token); return data; });
    },
    account: function () { return request('/api/account'); },

    home: function () {
      return Promise.all([
        list('trending/movie/day', {}, 'movie'),
        list('discover/movie', { sort_by: 'popularity.desc', 'vote_count.gte': 150 }, 'movie'),
        list('discover/tv', { sort_by: 'popularity.desc', 'vote_count.gte': 150 }, 'tv'),
        list('trending/tv/week', {}, 'tv'),
      ]).then(function (rows) {
        return [
          { title: 'Top 10 des films aujourd’hui', items: rows[0].slice(0, 10) },
          { title: 'Films populaires', items: rows[1] },
          { title: 'Séries populaires', items: rows[2] },
          { title: 'Séries tendance de la semaine', items: rows[3] },
        ].filter(function (row) { return row.items.length; });
      });
    },
    search: function (query) { return list('search/multi', { query: query, include_adult: 'false' }); },
    detail: function (item) {
      var path = (item.type === 'tv' ? 'tv/' : 'movie/') + item.id;
      return Promise.all([tmdb(path), tmdb(path + '/external_ids')]).then(function (both) {
        var raw = both[0];
        var detail = toItem(raw, item.type);
        detail.imdb = both[1].imdb_id || raw.imdb_id || null;
        detail.runtime = raw.runtime || (raw.episode_run_time || [])[0] || null;
        detail.genres = (raw.genres || []).map(function (g) { return g.name; }).slice(0, 3);
        detail.seasons = (raw.seasons || []).filter(function (s) { return s.season_number > 0 && s.episode_count > 0; })
          .map(function (s) { return s.season_number; });
        return detail;
      });
    },
    season: function (item, number) {
      return tmdb('tv/' + item.id + '/season/' + number).then(function (data) {
        return (data.episodes || []).map(function (e) { return { season: number, episode: e.episode_number, title: e.name || ('Épisode ' + e.episode_number) }; });
      });
    },

    /** Direct links from the account's extensions; DTS / TrueHD files last, a Samsung TV has no sound for them. */
    streams: function (detail, episode) {
      if (!detail.imdb) return Promise.resolve([]);
      var kind = detail.type === 'tv' ? 'series' : 'movie';
      var id = episode ? detail.imdb + ':' + episode.season + ':' + episode.episode : detail.imdb;
      return this.account().then(function (account) {
        var addons = account.addons || [];
        return Promise.all(addons.map(function (base) {
          return fetch(base + '/stream/' + kind + '/' + id + '.json').then(function (r) { return r.ok ? r.json() : { streams: [] }; })
            .catch(function () { return { streams: [] }; });
        }));
      }).then(function (answers) {
        var all = [];
        answers.forEach(function (a) { (a.streams || []).forEach(function (s) { if (s.url && /^https?:/.test(s.url)) all.push(s); }); });
        all.forEach(function (s) {
          var text = ((s.name || '') + ' ' + (s.title || '') + ' ' + (s.description || '')).toUpperCase();
          s.noSound = /\bDTS\b|DTS-HD|TRUEHD|\bFLAC\b/.test(text) && !/\b(AC3|AC-3|EAC3|E-AC-3|DD\+?|DDP|AAC)\b/.test(text);
        });
        return all.filter(function (s) { return !s.noSound; }).concat(all.filter(function (s) { return s.noSound; }));
      });
    },
  };
})();

/**
 * "Plaid Démo": a stream extension that serves Creative Commons open movies (Blender Foundation),
 * so App Review and new users can try playback with legal content (ADR 0028).
 */

const FILMS: Record<string, { title: string; quality: string; url: string }> = {
  tt1254207: {
    title: 'Big Buck Bunny',
    quality: '720p',
    url: 'https://archive.org/download/BigBuckBunny_124/Content/big_buck_bunny_720p_surround.mp4',
  },
  tt1727587: {
    title: 'Sintel',
    quality: '1080p',
    url: 'https://download.blender.org/durian/movies/Sintel.2010.1080p.mkv',
  },
  tt2285752: {
    title: 'Tears of Steel',
    quality: '720p',
    url: 'https://download.blender.org/demo/movies/ToS/tears_of_steel_720p.mov',
  },
  tt0807840: {
    title: 'Elephants Dream',
    quality: 'SD',
    url: 'https://download.blender.org/ED/ED_1024.avi',
  },
};

const MANIFEST = {
  id: 'app.plaid.demo',
  version: '1.0.0',
  name: 'Plaid Démo',
  description: 'Films libres de droits (Creative Commons, Blender Foundation) pour essayer la lecture.',
  resources: ['stream'],
  types: ['movie'],
  idPrefixes: ['tt'],
  catalogs: [],
};

function demoJSON(body: unknown): Response {
  return new Response(JSON.stringify(body), {
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Access-Control-Allow-Origin': '*',
      'Cache-Control': 'public, max-age=3600',
    },
  });
}

/** Returns a response for `/demo/...` paths, or null when the path is not part of the demo extension. */
export function handleDemoExtension(pathname: string): Response | null {
  if (pathname === '/demo' || pathname === '/demo/' || pathname === '/demo/manifest.json') {
    return demoJSON(MANIFEST);
  }
  const match = pathname.match(/^\/demo\/stream\/movie\/(tt\d+)\.json$/);
  if (!match) return null;
  const film = FILMS[match[1]];
  return demoJSON({
    streams: film
      ? [{ name: 'Plaid Démo', title: `${film.title} · ${film.quality} · Creative Commons`, url: film.url }]
      : [],
  });
}

/**
 * Tells the portal, right after an extension is added, whether its sources can play on the TV:
 * the app only opens `http(s)` links, sources that carry an `infoHash` are listed but unplayable.
 */

/** A film every catalogue knows; one title is a sample, not a proof, so "no source" answers `unknown`. */
const SAMPLE_PATH = '/stream/movie/tt0111161.json';
const PROBE_TIMEOUT_MS = 6000;

export type ExtensionPlayback = 'direct' | 'none' | 'unknown';

export function classifyStreams(streams: unknown): ExtensionPlayback {
  if (!Array.isArray(streams) || streams.length === 0) return 'unknown';
  return streams.some((s) => typeof s?.url === 'string' && /^https?:\/\//i.test(s.url)) ? 'direct' : 'none';
}

export async function probeExtensionPlayback(baseUrl: string): Promise<ExtensionPlayback> {
  try {
    const answer = await fetch(baseUrl + SAMPLE_PATH, { signal: AbortSignal.timeout(PROBE_TIMEOUT_MS) });
    return answer.ok ? classifyStreams(((await answer.json()) as any).streams) : 'unknown';
  } catch {
    return 'unknown';
  }
}

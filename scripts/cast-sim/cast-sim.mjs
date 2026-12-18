// A Chromecast simulated on this Mac, to check a cast end to end before a build reaches a tester (ADR 0060).
//
//   node scripts/cast-sim/cast-sim.mjs --profile chromecast-3 --name Salon --log /tmp/sim.jsonl [--seconds 180]
//
// It announces itself on the network as a Chromecast does (`_googlecast._tcp`, with the profile's model), speaks the
// Cast protocol on TLS port 8009, and plays whatever the sender LOADs in headless Chrome with Shaka, the player of
// Google's Default Media Receiver, refusing what the simulated model cannot decode (receiver.html). A single-file
// load (libVLC's own cast) is also probed with ffprobe, which tells whether it carries a picture at all.
// It writes one JSON line per event to --log and, when the sender leaves or time is up, a verdict: picture, sound,
// timeline, pause, resume and seek, each passed, failed or not tried, and exits 1 if any check failed.
//
// Chrome: Chrome for Testing ($CHROME_PATH); an IT policy makes Google Chrome itself ask to be the default browser.
// Not a real device: firmware quirks, Wi-Fi and the real receiver app's own timeouts are not simulated. The codec
// limits come from Google's "Supported Media for Google Cast" table; Android TV models are an assumption.
import { spawn, execFileSync } from 'node:child_process';
import { createServer } from 'node:http';
import { readFileSync, writeFileSync, mkdtempSync, appendFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import tls from 'node:tls';
import { createHash } from 'node:crypto';

const COMMON_AUDIO = ['mp4a', 'mp3', 'opus', 'vorbis', 'flac'];
// Headless Chrome on a Mac has no HEVC decoder: a profile that takes HEVC loads it (the type check passes) and then
// shows no picture, as ffmpeg's own HEVC HLS does. Check HEVC with AVPlayer instead (ADR 0060); the verdict says so.
const HEVC_UNCHECKED = 'HEVC cannot be decoded by headless Chrome: picture and sound not judged, check the stream with AVPlayer';
const PROFILES = {
  // Chromecast 1st to 3rd generation: no HEVC, nothing above 1080p.
  // Its AAC decoder takes stereo only: a 5.1 stream plays half a second, then the player stops on an error (a tester's
  // « Sarah », 2026-12-07). Headless Chrome decodes 5.1, so the simulator stops it the same way.
  'chromecast-3': { model: 'Chromecast', video: { h264: 1080, vp8: 1080 }, audio: COMMON_AUDIO, maxAudioChannels: 2 },
  // A 2nd generation (CrKey 1.56, a tester's « Sarah », 2026-12-18): it answers a LOAD with autoplay on by PAUSED.
  'chromecast-2': { model: 'Chromecast', video: { h264: 1080, vp8: 1080 }, audio: COMMON_AUDIO, maxAudioChannels: 2, loadsPaused: true },
  // A TV whose model says nothing of its sound, with a stereo-only decoder: the app's retry in stereo is what plays.
  'stereo-tv': { model: 'Stereo TV', video: { h264: 1080 }, audio: COMMON_AUDIO, maxAudioChannels: 2 },
  'chromecast-ultra': { model: 'Chromecast Ultra', video: { h264: 1080, vp8: 2160, hevc: 2160, vp9: 2160 }, audio: [...COMMON_AUDIO, 'ac-3', 'ec-3'] },
  // Chromecast with Google TV announces itself as « Chromecast » too: the model alone does not tell it from a 3rd gen.
  'google-tv': { model: 'Chromecast', video: { h264: 2160, hevc: 2160, vp9: 2160 }, audio: [...COMMON_AUDIO, 'ac-3', 'ec-3'] },
  // Measured on the real one (Philips 49PUS8503/12, 2026-12-17): 4K HEVC plays, but only with stereo AAC; 5.1 AAC, AC-3
  // and E-AC-3 end on an error. This profile used to take them all, so the simulator passed what the TV refused.
  'android-tv': { model: 'TPM171E', video: { h264: 2160, hevc: 2160, vp9: 2160 }, audio: COMMON_AUDIO, maxAudioChannels: 2 },
};

const args = {};
for (let i = 2; i < process.argv.length; i += 2) args[process.argv[i].replace(/^--/, '')] = process.argv[i + 1];
const profileName = args.profile || 'chromecast-3';
const profile = PROFILES[profileName];
if (!profile) { console.error(`unknown profile ${profileName}: ${Object.keys(PROFILES).join(', ')}`); process.exit(2); }
const name = args.name || 'Plaid Sim';
const logFile = args.log || join(tmpdir(), 'cast-sim.jsonl');
const seconds = Number(args.seconds || 180);
const chromePath = process.env.CHROME_PATH;
if (!chromePath) { console.error('set CHROME_PATH to Chrome for Testing'); process.exit(2); }
const here = dirname(fileURLToPath(import.meta.url));
const work = mkdtempSync(join(tmpdir(), 'cast-sim-'));
writeFileSync(logFile, '');
const t0 = Date.now();
const elapsed = () => +((Date.now() - t0) / 1000).toFixed(1);
const log = (event, data = {}) => {
  const line = JSON.stringify({ t: elapsed(), event, ...data });
  appendFileSync(logFile, line + '\n');
  console.log(line);
};
const children = [];
const quit = code => { for (const c of children) c.kill(); process.exit(code); };

// --- The simulated TV's screen: headless Chrome with the receiver page.
const page = createServer((req, res) => {
  res.writeHead(200, { 'content-type': 'text/html' });
  res.end(readFileSync(join(here, 'receiver.html')));
}).listen(0, '127.0.0.1');
await new Promise(r => page.once('listening', r));
const debugPort = 9300 + Math.floor(Math.random() * 600);
const chrome = spawn(chromePath, [
  '--headless=new', `--remote-debugging-port=${debugPort}`, `--user-data-dir=${join(work, 'chrome')}`,
  '--autoplay-policy=no-user-gesture-required', '--mute-audio', '--no-first-run', '--no-default-browser-check',
  // CAST_SIM_PROXY_PAC: the network's proxy script, when Shaka's CDN is only reachable through it.
  ...(process.env.CAST_SIM_PROXY_PAC ? [`--proxy-pac-url=${process.env.CAST_SIM_PROXY_PAC}`] : []),
  `http://127.0.0.1:${page.address().port}/?profile=${encodeURIComponent(JSON.stringify(profile))}`,
], { stdio: 'ignore' });
children.push(chrome);

let ws, nextId = 0;
const pending = new Map();
for (let i = 0; i < 75 && !ws; i++) {
  await new Promise(r => setTimeout(r, 200));
  try {
    const targets = await (await fetch(`http://127.0.0.1:${debugPort}/json/list`)).json();
    const target = targets.find(t => t.type === 'page' && t.url.includes('profile='));
    if (target) ws = new WebSocket(target.webSocketDebuggerUrl);
  } catch {}
}
if (!ws) { log('error', { message: 'Chrome did not start' }); quit(2); }
await new Promise(r => ws.addEventListener('open', r));
ws.addEventListener('message', m => { const d = JSON.parse(m.data); pending.get(d.id)?.(d); pending.delete(d.id); });
const evaluate = expression => new Promise((resolve, reject) => {
  const id = ++nextId;
  pending.set(id, d => d.result?.exceptionDetails ? reject(new Error(d.result.exceptionDetails.text)) : resolve(d.result?.result?.value));
  ws.send(JSON.stringify({ id, method: 'Runtime.evaluate', params: { expression, awaitPromise: true, returnByValue: true } }));
});
for (let i = 0; !(await evaluate('window.simReady === true')); i++) {
  if (i > 100) { log('error', { message: 'receiver page did not load (Shaka from the CDN?)' }); quit(2); }
  await new Promise(r => setTimeout(r, 200));
}

// --- The network side: announcement and Cast protocol.
const cert = join(work, 'cert.pem'), key = join(work, 'key.pem');
execFileSync('openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-keyout', key, '-out', cert, '-days', '2', '-subj', '/CN=cast-sim'], { stdio: 'ignore' });
// Stable for a name and model, as a real device's id is: the app remembers what each device played by it.
const id = createHash('sha256').update(`${name}|${profileName}`).digest('hex').slice(0, 12);
// On 127.0.0.1: a Mac may cut connections to its own Wi-Fi address, and the iOS simulator shares this Mac's network.
const announce = spawn('dns-sd', ['-P', `Chromecast-${id}`, '_googlecast._tcp', 'local', '8009', `cast-sim-${id}.local`, '127.0.0.1',
  `id=${id}`, `fn=${name}`, `md=${profile.model}`, 'ca=4101', 've=05', 'st=0', 'rs='], { stdio: 'ignore' });
children.push(announce);

const NS = { connection: 'urn:x-cast:com.google.cast.tp.connection', heartbeat: 'urn:x-cast:com.google.cast.tp.heartbeat',
  receiver: 'urn:x-cast:com.google.cast.receiver', media: 'urn:x-cast:com.google.cast.media' };
const varint = n => { const out = []; do { let b = n & 0x7f; n = Math.floor(n / 128); if (n) b |= 0x80; out.push(b); } while (n); return Buffer.from(out); };
const field = (tag, text) => { const b = Buffer.from(text); return Buffer.concat([Buffer.from([tag]), varint(b.length), b]); };
const encode = (source, destination, namespace, payload) => {
  const body = Buffer.concat([Buffer.from([0x08, 0x00]), field(0x12, source), field(0x1a, destination), field(0x22, namespace),
    Buffer.from([0x28, 0x00]), field(0x32, JSON.stringify(payload))]);
  const head = Buffer.alloc(4); head.writeUInt32BE(body.length); return Buffer.concat([head, body]);
};
const decode = body => {
  const f = {}; let i = 0;
  const read = () => { let v = 0, s = 0, b; do { b = body[i++]; v += (b & 0x7f) * 2 ** s; s += 7; } while (b & 0x80); return v; };
  while (i < body.length) {
    const k = read();
    if ((k & 7) === 0) f[k >> 3] = read();
    else { const n = read(); f[k >> 3] = body.subarray(i, i + n).toString(); i += n; }
  }
  return f;
};
// The sender's own address for its stream is its Wi-Fi one: from here, the simulator is reached on this Mac.
const reachable = url => { const u = new URL(url); u.hostname = '127.0.0.1'; return u.toString(); };

const media = { session: 0, loaded: null, last: null, commands: [] };
// null: not tried in this run. The verdict fails on false only.
const checks = { load: null, picture: null, sound: null, timeline: null, pause: null, resume: null, seek: null, subtitles: null };
// Google's receiver lists an HLS stream's subtitle tracks under ids of its own: an offset shows a sender that guesses.
const TEXT_ID = 1000;
const notes = [];
let sender = null, maxFrames = 0, maxAudio = 0;

function playerState(s) {
  if (!media.loaded) return { playerState: 'IDLE' };
  // A load under way: a receiver says BUFFERING, never PAUSED (a sender would take that for a film that played).
  if (media.loading) return { playerState: 'BUFFERING' };
  if (s.error) return { playerState: 'IDLE', idleReason: 'ERROR' };
  if (s.ended) return { playerState: 'IDLE', idleReason: 'FINISHED' };
  if (s.paused) return { playerState: 'PAUSED' };
  if (s.readyState < 3 || s.seeking) return { playerState: 'BUFFERING' };
  return { playerState: 'PLAYING' };
}
function mediaStatus(requestId, s) {
  if (!media.loaded) return { type: 'MEDIA_STATUS', requestId, status: [] };
  const seekable = !s.live && s.duration != null;
  return { type: 'MEDIA_STATUS', requestId, status: [{
    mediaSessionId: media.session, playbackRate: 1, ...playerState(s), currentTime: s.currentTime,
    supportedMediaCommands: seekable ? 274447 : 274445, volume: { level: 1, muted: false },
    media: { ...media.loaded, streamType: s.live ? 'LIVE' : media.loaded.streamType, duration: s.duration,
      tracks: (s.textTracks || []).map(t => ({ trackId: TEXT_ID + t.id, type: 'TEXT', subtype: 'SUBTITLES', language: t.language, name: t.label })) },
    activeTrackIds: (s.textTracks || []).filter(t => t.active && s.textVisible).map(t => TEXT_ID + t.id),
  }] };
}
const toSender = payload => sender?.write(encode('web-1', '*', NS.media, payload));
const status = () => evaluate('sim.status()');

async function onLoad(p) {
  const m = p.media;
  const hls = /mpegurl/i.test(m.contentType || '') || /\.m3u8/.test(m.contentId);
  const url = reachable(m.contentId);
  media.session += 1;
  media.audioChannels = null;
  media.loaded = { contentId: m.contentId, contentType: m.contentType, streamType: m.streamType, metadata: m.metadata };
  media.commands = [];
  log('load', { kind: hls ? 'whole-film playlist' : 'single file (libVLC)', contentType: m.contentType, streamType: m.streamType, at: p.currentTime || 0, title: m.metadata?.title });
  probe(url, hls);
  media.loading = true;
  const result = await evaluate(`sim.load(${JSON.stringify(url)}, ${Number(p.currentTime || 0)}, ${p.autoplay !== false && !profile.loadsPaused}, ${hls})`);
  media.loading = false;
  checks.load = result.ok;
  if (!result.ok) {
    log('load-failed', { error: result.error });
    toSender({ type: 'LOAD_FAILED', requestId: p.requestId, detailedErrorCode: 104, reason: result.error });
    media.loaded = null;
    return;
  }
  toSender(mediaStatus(p.requestId, await status()));
}

// What libVLC really sends: ffprobe reads the stream as the TV gets it. No video stream is « sound only ».
function probe(url, hls) {
  const ff = spawn('ffprobe', ['-v', 'error', '-rw_timeout', '15000000', '-analyzeduration', '8000000', '-show_entries',
    'stream=codec_type,codec_name,height,channels', '-of', 'json', url]);
  let out = '';
  ff.stdout.on('data', d => { out += d; });
  ff.on('close', () => {
    let streams = [];
    try { streams = JSON.parse(out).streams || []; } catch {}
    media.audioChannels = Math.max(0, ...streams.filter(s => s.codec_type === 'audio').map(s => s.channels || 0));
    log('probe', { streams: streams.map(s => `${s.codec_type} ${s.codec_name}${s.height ? ' ' + s.height + 'p' : ''}${s.channels ? ' ' + s.channels + 'ch' : ''}`) });
    if (!hls && streams.length && !streams.some(s => s.codec_type === 'video')) {
      checks.picture = false;
      notes.push('libVLC stream has no video track: the TV plays sound only');
    }
  });
  setTimeout(() => ff.kill(), 25000);
}

async function onMediaCommand(p) {
  const before = await status();
  if (['PLAY', 'PAUSE', 'SEEK'].includes(p.type)) media.commands.push({ type: p.type, at: Date.now(), before, target: p.currentTime });
  log('command', { type: p.type, currentTime: p.currentTime, filmTime: +before.currentTime.toFixed(1) });
  if (p.type === 'PLAY') await evaluate('sim.play()');
  if (p.type === 'PAUSE') await evaluate('sim.pause()');
  if (p.type === 'SEEK') await evaluate(`sim.seek(${Number(p.currentTime)})`);
  if (p.type === 'STOP') { media.loaded = null; await evaluate('sim.pause()'); }
  if (p.type === 'EDIT_TRACKS_INFO') {
    const ids = (p.activeTrackIds || []).map(id => id - TEXT_ID);
    log('subtitles asked', { activeTrackIds: p.activeTrackIds, shown: await evaluate(`sim.setText(${JSON.stringify(ids)})`) });
    toSender(mediaStatus(p.requestId, await status()));
  }
  toSender(mediaStatus(p.requestId, await status()));
}

const receiverStatus = (requestId, running) => ({ type: 'RECEIVER_STATUS', requestId, status: {
  applications: running ? [{ appId: 'CC1AD845', displayName: 'Default Media Receiver', sessionId: `s-${id}`, transportId: 'web-1', namespaces: [{ name: NS.media }] }] : [],
  volume: { level: 1, muted: false } } });
let receiverRunning = false;

const server = tls.createServer({ cert: readFileSync(cert), key: readFileSync(key) }, socket => {
  log('sender connected', { from: socket.remoteAddress });
  sender = socket;
  let buffer = Buffer.alloc(0);
  let queue = Promise.resolve();
  socket.on('data', data => {
    buffer = Buffer.concat([buffer, data]);
    while (buffer.length >= 4 && buffer.length >= 4 + buffer.readUInt32BE(0)) {
      const n = buffer.readUInt32BE(0);
      const f = decode(buffer.subarray(4, 4 + n));
      buffer = buffer.subarray(4 + n);
      queue = queue.then(() => handle(socket, f)).catch(e => log('error', { message: e.message }));
    }
  });
  socket.on('error', () => {});
  socket.on('close', () => { log('sender left'); if (sender === socket) sender = null; setTimeout(finish, 4000); });
});

async function handle(socket, f) {
  const [source, namespace] = [f[2], f[4]];
  let p; try { p = JSON.parse(f[6]); } catch { return; }
  if (p.type !== 'PING' && p.type !== 'GET_STATUS') log('in', { namespace: namespace.split('.').pop(), type: p.type });
  if (namespace === NS.heartbeat && p.type === 'PING') return socket.write(encode(f[3], source, NS.heartbeat, { type: 'PONG' }));
  if (namespace === NS.receiver) {
    if (p.type === 'LAUNCH') receiverRunning = true;
    if (p.type === 'STOP') { receiverRunning = false; media.loaded = null; await evaluate('sim.pause()'); }
    return socket.write(encode('receiver-0', source, NS.receiver, receiverStatus(p.requestId, receiverRunning)));
  }
  if (namespace !== NS.media) return;
  if (p.type === 'LOAD') return onLoad(p);
  if (p.type === 'GET_STATUS') return socket.write(encode('web-1', source, NS.media, mediaStatus(p.requestId, await status())));
  return onMediaCommand(p);
}

server.listen(8009, '::', () => log('ready', { profile: profileName, model: profile.model, name, log: logFile }));
server.on('error', e => { log('error', { message: `port 8009: ${e.message}` }); quit(2); });

// --- Watching the screen: status changes go to the sender, and the checks are judged.
setInterval(async () => {
  if (!media.loaded) return;
  const s = await status().catch(() => null);
  // A STOP can come while the status is read: the film is gone (this crashed the simulator, ending the cast).
  if (!s || !media.loaded) return;
  maxFrames = Math.max(maxFrames, s.frames);
  if (s.hevc) media.hevc = true;
  maxAudio = Math.max(maxAudio, s.audioBytes);
  if (s.frames > 0 && s.width > 0) checks.picture = checks.picture ?? true;
  // Playing with a picture that stopped while the clock runs: the TV shows a still frame.
  if (!s.paused && s.readyState >= 3 && s.frameTime != null && s.currentTime - s.frameTime > 2) {
    if (!media.frozen) { media.frozen = true; checks.picture = false; log('picture frozen', { filmTime: +s.currentTime.toFixed(1), frameTime: +s.frameTime.toFixed(1) }); }
  }
  // The device's decoder refuses the sound: as the real one, it stops right after it started playing.
  if (profile.maxAudioChannels && media.audioChannels > profile.maxAudioChannels && !s.paused && s.readyState >= 3 && !s.error) {
    log('sound refused', { channels: media.audioChannels, max: profile.maxAudioChannels });
    notes.push(`sound refused at ${media.audioChannels} channels (device decodes ${profile.maxAudioChannels})`);
    checks.sound = false;
    await evaluate(`sim.fail(${JSON.stringify(`audio decoder: ${media.audioChannels} channels, this device decodes ${profile.maxAudioChannels}`)})`);
    return;
  }
  // The last load decides: a 5.1 stream refused, then the same film in stereo playing, is a pass (with a note).
  if (s.audioBytes > 0 && media.audioChannels !== null && !s.error) checks.sound = true;
  checks.timeline = media.loaded.streamType === 'BUFFERED' && !s.live && s.duration != null;
  // What the screen shows, with the film time: a test film's lines say when they belong.
  if (s.textShown !== media.textShown) {
    media.textShown = s.textShown;
    if (s.textShown) { checks.subtitles = true; log('subtitle shown', { text: s.textShown, filmTime: +s.currentTime.toFixed(1) }); }
  }
  const st = playerState(s);
  const key = `${st.playerState}|${st.idleReason || ''}|${s.error || ''}|${(s.textTracks || []).length}|${s.textVisible}`;
  if (key !== media.last) {
    media.last = key;
    log('state', { ...st, filmTime: +s.currentTime.toFixed(1), duration: s.duration, error: s.error, frames: s.frames, size: `${s.width}x${s.height}` });
    toSender(mediaStatus(0, s));
  }
  appendFileSync(logFile, JSON.stringify({ t: elapsed(), event: 'status', ...s }) + '\n');
  for (const c of media.commands.filter(c => !c.judged && Date.now() - c.at > 4000)) {
    c.judged = true;
    const check = { PAUSE: 'pause', PLAY: 'resume', SEEK: 'seek' }[c.type];
    if (c.type === 'PAUSE') checks.pause = s.paused && Math.abs(s.currentTime - c.before.currentTime) < 1.5;
    if (c.type === 'PLAY') checks.resume = !s.paused && s.currentTime > c.before.currentTime + 0.5;
    // The picture shown, not only the clock: a frozen picture with the sound going on is a failed jump.
    if (c.type === 'SEEK') checks.seek = s.currentTime >= c.target - 1 && s.currentTime <= c.target + 8 && s.frames > c.before.frames
      && s.frameTime != null && Math.abs(s.frameTime - s.currentTime) < 1;
    log('judged', { type: c.type, ok: checks[check], filmTime: +s.currentTime.toFixed(1), frameTime: s.frameTime && +s.frameTime.toFixed(1), frames: s.frames });
  }
}, 500);

let finished = false;
function finish() {
  if (finished || sender) return;
  finished = true;
  if (checks.load === null) notes.push('nothing was loaded: the sender never reached LOAD');
  if (media.hevc && !maxFrames) notes.push(HEVC_UNCHECKED);
  log('verdict', { profile: profileName, checks, notes, maxFrames, maxAudioBytes: maxAudio });
  quit(Object.values(checks).some(v => v === false) || checks.load === null ? 1 : 0);
}
setTimeout(() => { sender?.destroy(); sender = null; finish(); }, seconds * 1000);
process.on('SIGINT', () => { sender = null; finish(); });
process.on('SIGTERM', () => { sender = null; finish(); });

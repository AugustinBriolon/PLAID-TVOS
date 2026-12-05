"""A stand-in Cast receiver for the iOS simulator (ADR 0060): speaks CASTV2 on TLS port 8009 and logs every message
`ChromecastPlayback` sends, with its own decoder. It fetches the playlist it is asked to load; it plays nothing.

    openssl req -x509 -newkey rsa:2048 -nodes -keyout key.pem -out cert.pem -days 2 -subj "/CN=fake-cast"
    python3 -I fake_receiver.py receiver.log        # in the folder holding cert.pem and key.pem
    dns-sd -P Chromecast-fake _googlecast._tcp local 8009 fakecast.local 127.0.0.1 fn=Fake md=Chromecast &
    SIMCTL_CHILD_PLAID_DEBUG_AIRPLAY_VIDEO=documents:film.mkv SIMCTL_CHILD_PLAID_DEBUG_CAST_NAME=Fake \
        xcrun simctl launch --console-pty booted com.h6245.plaid

`dns-sd -P` announces it as a Chromecast announces itself, so the app finds it the way it finds a TV (libVLC's list,
then the address from the announcement). Announce it on 127.0.0.1: a Mac may cut connections to its own Wi-Fi address.

It is not a Chromecast: whether a real TV accepts the stream is read from a cast report (`Cast HLS: MEDIA_STATUS`).
`shaka.html` beside it plays the same playlist in the Shaka player, which checks the stream itself (CORS, codecs)."""
import json, socket, ssl, struct, sys, threading, time, urllib.parse, urllib.request

LOG = open(sys.argv[1], "w", buffering=1)
def log(*a): LOG.write(" ".join(str(x) for x in a) + "\n")

def varint(n):
    out = b""
    while True:
        b = n & 0x7F; n >>= 7
        out += bytes([b | (0x80 if n else 0)])
        if not n: return out

def read_varint(buf, i):
    v = shift = 0
    while True:
        b = buf[i]; i += 1
        v |= (b & 0x7F) << shift; shift += 7
        if not b & 0x80: return v, i

def decode(body):
    f, i = {}, 0
    while i < len(body):
        key, i = read_varint(body, i)
        if key & 7 == 0: f[key >> 3], i = read_varint(body, i)
        elif key & 7 == 2:
            n, i = read_varint(body, i); f[key >> 3] = body[i:i + n].decode(); i += n
        else: raise ValueError("wire type %d" % (key & 7))
    return f

def encode(src, dst, ns, payload):
    def s(tag, t): t = t.encode(); return bytes([tag]) + varint(len(t)) + t
    body = b"\x08\x00" + s(0x12, src) + s(0x1A, dst) + s(0x22, ns) + b"\x28\x00" + s(0x32, json.dumps(payload))
    return struct.pack(">I", len(body)) + body

def local(url):
    """The simulator's server answers on this Mac's loopback, whatever Wi-Fi address the playlist names."""
    u = urllib.parse.urlsplit(url)
    return u._replace(netloc="127.0.0.1:%d" % u.port).geturl()

MEDIA, RECV, HB = "urn:x-cast:com.google.cast.media", "urn:x-cast:com.google.cast.receiver", "urn:x-cast:com.google.cast.tp.heartbeat"

def serve(conn):
    st = {"state": "IDLE", "t": 0.0, "at": time.time(), "media": None}
    def now(): return st["t"] + (time.time() - st["at"] if st["state"] == "PLAYING" else 0)
    def status(req=0):
        if not st["media"]: return {"type": "MEDIA_STATUS", "status": [], "requestId": req}
        return {"type": "MEDIA_STATUS", "requestId": req, "status": [{"mediaSessionId": 1, "playerState": st["state"],
                "currentTime": round(now(), 2), "supportedMediaCommands": 274447, "media": st["media"]}]}
    buf = b""
    while True:
        data = conn.recv(65536)
        if not data: log("CLOSED by sender"); return
        buf += data
        while len(buf) >= 4 and len(buf) >= 4 + struct.unpack(">I", buf[:4])[0]:
            n = struct.unpack(">I", buf[:4])[0]; f = decode(buf[4:4 + n]); buf = buf[4 + n:]
            src, dst, ns, p = f[2], f[3], f[4], json.loads(f[6])
            log("IN ", dst, ns.rsplit(".", 1)[-1], json.dumps(p, sort_keys=True))
            t = p.get("type")
            if ns == HB and t == "PING": conn.sendall(encode(dst, src, HB, {"type": "PONG"}))
            elif ns == RECV and t == "LAUNCH":
                conn.sendall(encode("receiver-0", "*", RECV, {"type": "RECEIVER_STATUS", "requestId": p["requestId"], "status": {
                    "applications": [{"appId": p["appId"], "transportId": "web-1", "sessionId": "s1"}]}}))
            elif ns == RECV and t == "STOP":
                conn.sendall(encode("receiver-0", "*", RECV, {"type": "RECEIVER_STATUS", "requestId": p["requestId"], "status": {}}))
            elif ns == MEDIA and t == "LOAD":
                m = p["media"]
                try:
                    text = urllib.request.urlopen(local(m["contentId"]), timeout=5).read().decode()
                    dur = sum(float(l[8:].rstrip(",")) for l in text.splitlines() if l.startswith("#EXTINF:"))
                    # As a TV's player does next: the header and the first segments, under its own name.
                    base = local(m["contentId"]).rsplit("/", 1)[0]
                    for name in ["init.mp4"] + [l for l in text.splitlines() if l.endswith(".m4s")][:2]:
                        req = urllib.request.Request(base + "/" + name, headers={"User-Agent": "fake-cast-receiver/1"})
                        log("FETCH", name, len(urllib.request.urlopen(req, timeout=30).read()), "bytes")
                    log("PLAYLIST fetched: VOD", "#EXT-X-PLAYLIST-TYPE:VOD" in text, "ENDLIST", "#EXT-X-ENDLIST" in text, "duration", round(dur, 2))
                except Exception as e:
                    log("PLAYLIST fetch failed", e); dur = None
                st.update(state="PLAYING" if p.get("autoplay") else "PAUSED", t=float(p.get("currentTime", 0)), at=time.time(),
                          media={"contentId": m["contentId"], "streamType": m["streamType"], "duration": dur})
                conn.sendall(encode("web-1", "*", MEDIA, status(p["requestId"])))
            elif ns == MEDIA and t in ("PLAY", "PAUSE", "SEEK", "GET_STATUS"):
                if t == "SEEK": st.update(t=float(p["currentTime"]), at=time.time())
                if t in ("PLAY", "PAUSE"): st.update(t=now(), at=time.time(), state="PLAYING" if t == "PLAY" else "PAUSED")
                conn.sendall(encode("web-1", "*", MEDIA, status(p["requestId"])))

ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.load_cert_chain("cert.pem", "key.pem")
# Both IPv4 and IPv6: a sender that finds this receiver by its Bonjour announcement tries either.
srv = socket.socket(socket.AF_INET6); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0); srv.bind(("::", 8009)); srv.listen(8)
log("listening on 8009")
while True:
    raw, peer = srv.accept(); log("TCP from", peer)
    try:
        conn = ctx.wrap_socket(raw, server_side=True); log("TLS connection")
        threading.Thread(target=serve, args=(conn,), daemon=True).start()
    except Exception as e: log("TLS failed", e)

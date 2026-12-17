#!/usr/bin/env python3
"""Local account, extension and episodes for ResumeReturnTests and PlayerButtonsTests. Never talks to production.

    python3 scripts/resume-test-server.py <silent 300 s .mkv> [norange]     # port 8765

Any token signs in to a household with one film and one series in progress, and one extension that answers the same
file for everything, with `norange` through `/norange.mkv`. `/slow.mkv` waits 8 s the first time it is asked; `/norange.mkv` ignores byte ranges.
"""
import json
import os
import re
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

BASE = "http://localhost:8765"
PROFILE = "11111111-1111-4111-8111-111111111111"
APPLE_EPOCH = 978_307_200  # JSONEncoder writes dates as seconds since 2001.
MEDIA = sys.argv[1]
STREAM = f"{sys.argv[2] if len(sys.argv) > 2 else 'ep'}.mkv"
pushed = []
slow_asked = []


def progress(item, position, age, video=None):
    updated = time.time() - age
    entry = {"item": item, "position": position, "duration": 300, "updatedAt": updated - APPLE_EPOCH}
    if video:
        entry["video"] = video
    return {"profile_id": PROFILE, "video_id": (video or item)["id"], "item_json": json.dumps(entry),
            "position": position, "duration": 300, "updated_at_ms": int(updated * 1000)}


def account():
    film = {"id": "tmdb:157336", "name": "Interstellar", "type": "movie"}
    series = {"id": "tmdb:1396", "name": "Breaking Bad", "type": "series"}
    episode = {"id": "tt0903747:1:2", "name": "Le Choix", "season": 1, "number": 2, "episode": 2}
    return {"plan": "ultra", "myList": [], "progress": [progress(series, 120, 60, episode), progress(film, 90, 120)],
            "profiles": [{"id": PROFILE, "name": "Test", "avatar_json": json.dumps({"color": "red", "symbol": "star.fill"})}]}


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def reply(self, body, status=200):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        if self.path.startswith("/api/sync/push"):
            pushed.append(json.loads(body or b"{}"))
        self.reply({"ok": True, "success": True})

    def do_GET(self):
        path = self.path.split("?")[0]
        if path.endswith(".mkv"):
            return self.media(path)
        if path == "/manifest.json" or path == "/ext/manifest.json":
            return self.reply({"id": "test", "name": "Test", "version": "1.0.0", "types": ["movie", "series"],
                               "resources": ["stream"], "idPrefixes": ["tt", "tmdb:"]})
        if path.startswith("/ext/stream/"):
            return self.reply({"streams": [{"name": "Test", "title": "1080p", "url": f"{BASE}/{STREAM}"}]})
        if path == "/api/sync/pull":
            return self.reply(account())
        if path == "/api/account":
            return self.reply({"plan": "ultra", "addons": [f"{BASE}/ext"], "profileAddons": {}})
        if path == "/api/devices":
            return self.reply({"plan": "ultra", "devices": []})
        if path == "/api/pulse":
            return self.reply({"stamp": "1"})
        if path == "/pushed":
            return self.reply(pushed)
        self.reply({"error": "not found"}, 404)

    def media(self, path):
        if "slow" in path and not slow_asked:
            slow_asked.append(True)
            time.sleep(8)
        size = os.path.getsize(MEDIA)
        asked = None if "norange" in path else re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
        start = int(asked[1]) if asked else 0
        end = int(asked[2]) if asked and asked[2] else size - 1
        self.send_response(206 if asked else 200)
        self.send_header("Content-Type", "video/x-matroska")
        if "norange" not in path:
            self.send_header("Accept-Ranges", "bytes")
        if asked:
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.send_header("Content-Length", str(end - start + 1))
        self.end_headers()
        with open(MEDIA, "rb") as file:
            file.seek(start)
            remaining = end - start + 1
            try:
                while remaining > 0 and (chunk := file.read(min(65_536, remaining))):
                    self.wfile.write(chunk)
                    remaining -= len(chunk)
            except (BrokenPipeError, ConnectionResetError):
                self.close_connection = True

    def log_message(self, fmt, *args):
        print(time.strftime("%H:%M:%S"), fmt % args, flush=True)


ThreadingHTTPServer(("127.0.0.1", 8765), Handler).serve_forever()

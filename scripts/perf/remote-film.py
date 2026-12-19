#!/usr/bin/env python3
"""Serves one film file with byte ranges, each answer held back by a fixed delay, as a stream extension's CDN far
away would: what the app spends waiting on the network shows in the measures.

  python3 scripts/perf/remote-film.py <film> [port=8772] [delay in ms=150]
"""
import os, re, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

FILM = sys.argv[1]
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 8772
DELAY = (int(sys.argv[3]) if len(sys.argv) > 3 else 150) / 1000
SIZE = os.path.getsize(FILM)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def send_part(self, head_only):
        time.sleep(DELAY)
        match = re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
        start = int(match.group(1)) if match else 0
        end = int(match.group(2)) if match and match.group(2) else SIZE - 1
        end = min(end, SIZE - 1)
        self.send_response(206 if match else 200)
        self.send_header("Content-Type", "video/x-matroska")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(end - start + 1))
        if match:
            self.send_header("Content-Range", f"bytes {start}-{end}/{SIZE}")
        self.end_headers()
        if head_only:
            return
        with open(FILM, "rb") as f:
            f.seek(start)
            left = end - start + 1
            try:
                while left > 0:
                    chunk = f.read(min(1 << 20, left))
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    left -= len(chunk)
            except (BrokenPipeError, ConnectionResetError):
                pass

    def do_GET(self):
        self.send_part(False)

    def do_HEAD(self):
        self.send_part(True)

    def log_message(self, *_):
        pass


ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()

#!/usr/bin/env python3
"""A stream extension on this Mac that answers after a fixed delay, so a source lookup can be timed without an
account: what is left once the delay is taken off is the app's own cost.

  python3 scripts/perf/extension.py [port] [delay in ms]
"""
import json, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8771
DELAY = (int(sys.argv[2]) if len(sys.argv) > 2 else 300) / 1000
MANIFEST = {"id": "perf.local", "version": "1.0.0", "name": "Perf", "resources": ["stream"],
            "types": ["movie", "series"], "idPrefixes": ["tt"], "catalogs": []}
STREAMS = {"streams": [{"name": "Perf 1080p", "title": "Film.2020.1080p.WEB.x264", "url": "http://127.0.0.1:%d/film.mkv" % PORT}]}


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.endswith("manifest.json"):
            body = MANIFEST
        elif "/stream/" in self.path:
            time.sleep(DELAY)
            body = STREAMS
        else:
            self.send_error(404)
            return
        data = json.dumps(body).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *_):
        pass


ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()

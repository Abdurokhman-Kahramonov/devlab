#!/usr/bin/env python3
# hello 1.2.0: this build runs a data migration at start; the migration fails, but the process
# keeps running and says so only on /health (503). So systemd sees an active service, and only a
# health check shows that the release is broken. Python 3 from the Ubuntu image, nothing else.
import http.server
import os
import sys

PORT = int(os.environ.get("PORT", "8080"))
HOST = os.environ.get("HOST", "")


def log(msg):
    print(msg, file=sys.stderr, flush=True)


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/health":
            body = b'{"status":"DOWN","reason":"migration 0042_add_settings failed"}'
            ctype = "application/json"
        else:
            body = b"hello 1.2.0: not ready (migration failed)\n"
            ctype = "text/plain; charset=utf-8"
        self.send_response(503)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        pass


log("hello 1.2.0 starting")
log("running migration 0042_add_settings ...")
log("ERROR migration 0042_add_settings failed: column \"settings\" of relation \"accounts\" already exists")
log("WARN serving anyway; /health reports DOWN until the migration succeeds")
http.server.ThreadingHTTPServer((HOST, PORT), Handler).serve_forever()

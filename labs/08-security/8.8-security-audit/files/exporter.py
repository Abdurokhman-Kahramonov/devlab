"""A very small Prometheus exporter: is PostgreSQL's port open? Listens on 127.0.0.1:9187 only."""

import socket
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def database_up():
    try:
        socket.create_connection(("127.0.0.1", 5432), 2).close()
        return 1
    except OSError:
        return 0


class Metrics(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/metrics":
            self.send_error(404)
            return
        body = f"# TYPE pg_up gauge\npg_up {database_up()}\n".encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; version=0.0.4")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


ThreadingHTTPServer(("127.0.0.1", 9187), Metrics).serve_forever()

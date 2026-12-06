"""py-hello: a tiny Flask app devlab learners deploy (project.md 11).

GET / answers with the hostname, GET /health with {"status": "UP"}.
Run with gunicorn: gunicorn -b 0.0.0.0:${PORT:-8000} app:app
"""

import socket

from flask import Flask, jsonify

app = Flask(__name__)


@app.get("/")
def root():
    return f"Hello from py-hello on {socket.gethostname()}\n", 200, {
        "Content-Type": "text/plain; charset=utf-8"
    }


@app.get("/health")
def health():
    return jsonify(status="UP")

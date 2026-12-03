#!/usr/bin/env python3
"""uu-cloud: small companion service for rustdesk-UU clients.

Keeps the user's quick commands (custom key combinations) so every rustdesk-UU
client signed in with the same connection string shares them.

- HTTPS only. The certificate is self-signed; clients pin its SHA-256
  fingerprint, so no CA or domain name is needed.
- Every request needs `Authorization: Bearer <token>`.
- Python standard library only.

API (JSON):
  GET /v1/ping       -> {"ok": true, "version": 1}
  GET /v1/shortcuts  -> {"rev": int, "items": [...] | null}
  PUT /v1/shortcuts  <- {"base_rev": int, "items": [...]}
                     -> 200 {"rev": int, "items": [...]} on success
                     -> 409 {"rev": int, "items": [...]} if base_rev is stale
"""

import hmac
import json
import logging
import os
import socket
import ssl
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

STATE_DIR = os.environ.get("UU_CLOUD_DIR", "/var/lib/uu-cloud")
CONFIG_PATH = os.path.join(STATE_DIR, "config.json")
DATA_PATH = os.path.join(STATE_DIR, "shortcuts.json")

API_VERSION = 1
MAX_BODY = 256 * 1024
MAX_ITEMS = 500
MAX_NAME_LEN = 64
MAX_KEY_LEN = 32

_data_lock = threading.Lock()


def load_json(path, default):
    try:
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        return default


def save_json_atomic(path, obj):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)


def clean_items(items):
    """Returns a validated copy of the shortcut list, or None if it is invalid."""
    if not isinstance(items, list) or len(items) > MAX_ITEMS:
        return None
    cleaned = []
    for it in items:
        if not isinstance(it, dict):
            return None
        name = it.get("name", "")
        key = it.get("key", "")
        if not isinstance(name, str) or not isinstance(key, str):
            return None
        if len(name) > MAX_NAME_LEN or len(key) > MAX_KEY_LEN:
            return None
        flags = {}
        for flag in ("ctrl", "alt", "shift", "win"):
            v = it.get(flag, False)
            if not isinstance(v, bool):
                return None
            flags[flag] = v
        cleaned.append({"name": name, "key": key, **flags})
    return cleaned


def current_data():
    data = load_json(DATA_PATH, None)
    if not isinstance(data, dict) or not isinstance(data.get("rev"), int):
        return {"rev": 0, "items": None}
    return {"rev": data["rev"], "items": data.get("items")}


class Handler(BaseHTTPRequestHandler):
    server_version = "uu-cloud/1"
    sys_version = ""
    protocol_version = "HTTP/1.1"
    timeout = 20

    def setup(self):
        # The listening socket does not handshake on accept, so a slow client
        # only ties up its own thread. Do the TLS handshake here.
        self.request.settimeout(self.timeout)
        self.request.do_handshake()
        super().setup()

    def log_message(self, fmt, *args):
        logging.info("%s %s", self.address_string(), fmt % args)

    def _send(self, code, obj):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _authorized(self):
        auth = self.headers.get("Authorization", "")
        expected = "Bearer " + self.server.token
        if hmac.compare_digest(auth.encode("utf-8"), expected.encode("utf-8")):
            return True
        time.sleep(1)  # slow down guessing
        return False

    def do_GET(self):
        if not self._authorized():
            return self._send(401, {"error": "unauthorized"})
        if self.path == "/v1/ping":
            return self._send(200, {"ok": True, "version": API_VERSION})
        if self.path == "/v1/shortcuts":
            with _data_lock:
                return self._send(200, current_data())
        return self._send(404, {"error": "not found"})

    def do_PUT(self):
        if not self._authorized():
            return self._send(401, {"error": "unauthorized"})
        if self.path != "/v1/shortcuts":
            return self._send(404, {"error": "not found"})
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            length = 0
        if length <= 0 or length > MAX_BODY:
            self.close_connection = True
            return self._send(413, {"error": "bad body size"})
        try:
            body = json.loads(self.rfile.read(length).decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            return self._send(400, {"error": "bad json"})
        if not isinstance(body, dict):
            return self._send(400, {"error": "bad request"})
        base_rev = body.get("base_rev")
        items = clean_items(body.get("items"))
        if not isinstance(base_rev, int) or isinstance(base_rev, bool) or items is None:
            return self._send(400, {"error": "bad request"})
        with _data_lock:
            cur = current_data()
            if base_rev != cur["rev"]:
                return self._send(409, cur)
            new = {"rev": cur["rev"] + 1, "items": items, "updated_at": int(time.time())}
            save_json_atomic(DATA_PATH, new)
        return self._send(200, {"rev": new["rev"], "items": items})


class Server(ThreadingHTTPServer):
    daemon_threads = True
    token = ""

    def handle_error(self, request, client_address):
        # Port scanners and failed handshakes are routine on the internet: one line, no traceback.
        logging.warning("connection from %s failed", client_address[0])


def main():
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    cfg = load_json(CONFIG_PATH, None)
    if not isinstance(cfg, dict) or not cfg.get("token"):
        raise SystemExit(f"missing or invalid {CONFIG_PATH}; run install.sh first")
    port = int(cfg.get("port", 21120))
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    ctx.load_cert_chain(cfg["cert"], cfg["key"])

    httpd = Server((cfg.get("host", "0.0.0.0"), port), Handler)
    httpd.token = cfg["token"]
    httpd.socket = ctx.wrap_socket(
        httpd.socket, server_side=True, do_handshake_on_connect=False)
    httpd.socket.setsockopt(socket.SOL_SOCKET, socket.SO_KEEPALIVE, 1)
    logging.info("uu-cloud listening on port %d", port)
    httpd.serve_forever()


if __name__ == "__main__":
    main()

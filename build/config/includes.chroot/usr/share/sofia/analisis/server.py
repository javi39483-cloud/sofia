#!/usr/bin/env python3
"""Análisis SofIA — tiny stdlib-only proxy server.

Serves index.html on 127.0.0.1:8787 and forwards chat requests to any
OpenAI-compatible /chat/completions endpoint. Stateless: configuration
(base URL, model, API key) lives client-side in localStorage.
"""

import json
import os
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HOST = "127.0.0.1"
PORT = 8787
MAX_BODY = 2 * 1024 * 1024  # 2 MB
TIMEOUT = 120  # seconds
HERE = os.path.dirname(os.path.abspath(__file__))


def build_provider_url(base_url):
    base = (base_url or "").strip()
    if not base:
        return ""
    if base.endswith("/chat/completions"):
        return base
    return base.rstrip("/") + "/chat/completions"


class Handler(BaseHTTPRequestHandler):
    server_version = "SofiaAnalisis/1.0"

    def log_message(self, fmt, *args):
        # Minimal logging to stderr; the launcher redirects it to a log file.
        try:
            super().log_message(fmt, *args)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def _send(self, status, body, content_type="application/json; charset=utf-8"):
        if isinstance(body, str):
            body = body.encode("utf-8")
        try:
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def _send_json(self, status, obj):
        self._send(status, json.dumps(obj, ensure_ascii=False))

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path == "/api/health":
            self._send_json(200, {"ok": True})
            return
        if path in ("/", "/index.html"):
            index_path = os.path.join(HERE, "index.html")
            try:
                with open(index_path, "rb") as fh:
                    data = fh.read()
            except OSError:
                self._send_json(404, {"error": "index.html no encontrado"})
                return
            self._send(200, data, "text/html; charset=utf-8")
            return
        self._send_json(404, {"error": "no encontrado"})

    def do_POST(self):
        path = self.path.split("?", 1)[0]
        if path != "/api/chat":
            self._send_json(404, {"error": "no encontrado"})
            return

        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            length = 0
        if length <= 0:
            self._send_json(400, {"error": "cuerpo vacío"})
            return
        if length > MAX_BODY:
            self._send_json(413, {"error": "cuerpo demasiado grande (máx. 2 MB)"})
            return

        try:
            raw = self.rfile.read(length)
        except (BrokenPipeError, ConnectionResetError):
            return
        try:
            payload = json.loads(raw.decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            self._send_json(400, {"error": "JSON inválido"})
            return

        if not isinstance(payload, dict):
            self._send_json(400, {"error": "se esperaba un objeto JSON"})
            return

        messages = payload.get("messages")
        if not isinstance(messages, list) or not messages:
            self._send_json(400, {"error": "messages debe ser una lista no vacía"})
            return

        url = build_provider_url(payload.get("baseUrl") or "")
        if not url:
            self._send_json(400, {"error": "baseUrl vacía"})
            return

        model = (payload.get("model") or "").strip()
        if not model:
            self._send_json(400, {"error": "model vacío"})
            return

        api_key = payload.get("apiKey") or ""

        provider_payload = {"model": model, "messages": messages}
        data = json.dumps(provider_payload, ensure_ascii=False).encode("utf-8")
        headers = {"Content-Type": "application/json"}
        if api_key:
            headers["Authorization"] = "Bearer " + api_key
        request = urllib.request.Request(url, data=data, headers=headers, method="POST")

        try:
            with urllib.request.urlopen(request, timeout=TIMEOUT) as resp:
                body = resp.read()
                self._send(resp.status, body)
        except urllib.error.HTTPError as exc:
            # Relay the provider's status and message (never our key).
            try:
                body = exc.read()
            except Exception:
                body = b""
            if body:
                self._send(exc.code, body)
            else:
                self._send_json(502, {"error": "error del proveedor (%s)" % exc.code})
        except urllib.error.URLError as exc:
            self._send_json(502, {"error": str(exc.reason)})
        except (BrokenPipeError, ConnectionResetError):
            pass
        except Exception as exc:  # noqa: BLE001 - proxy must answer JSON, not crash
            self._send_json(502, {"error": str(exc)})


def main():
    server = ThreadingHTTPServer((HOST, PORT), Handler)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()

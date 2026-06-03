#!/usr/bin/env python3
"""
LyricSync relay — turns your iPhone into a wireless 'next line' pedal.

No pip installs, no MIDI. Uses only the Python standard library.

  - Serves the files in this folder (lyricsync.html, remote.html).
  - The phone opens remote.html and taps NEXT/PREV.
  - Those taps are pushed to the teleprompter (lyricsync.html) over SSE.

Run it from the folder that contains lyricsync.html:

    python3 serve.py            # port 8000, HTTPS (needed for phone mic)
    python3 serve.py 8080       # custom port
    python3 serve.py --http     # plain HTTP (buttons only, no mic)

By default it serves HTTPS with an auto-generated self-signed certificate so
the iPhone microphone (Listen & follow) works — iOS Safari blocks the mic on
plain HTTP. You'll click through a one-time certificate warning on each device.
The NEXT/PREV/START buttons work on either HTTP or HTTPS.

Then:
    Teleprompter (this Mac):  the URL printed as 'localhost'
    Phone (same Wi-Fi):       the URL printed as 'phone remote'
"""
import http.server, socketserver, threading, queue, json, os, sys, socket, time, urllib.error, urllib.request

_port_args = [a for a in sys.argv[1:] if not a.startswith("--")]
PORT = int(_port_args[0]) if _port_args else 8000
DIRECTORY = os.path.dirname(os.path.abspath(__file__))

_clients = []                 # one queue.Queue per connected teleprompter
_lock = threading.Lock()
_state = {
    "lyricsText": "",
    "tabsText": "",
    "sync": "manual",
    "songLen": "",
    "pitchTargets": "",
    "lineTimings": [],
    "updated": 0,
    "playback": {"active": 0, "running": False, "seconds": 0, "sync": "manual"},
}
_state_lock = threading.Lock()

def broadcast(event: dict):
    data = json.dumps(event)
    with _lock:
        for q in list(_clients):
            q.put(data)

def json_response(handler, payload: dict):
    body = json.dumps(payload).encode("utf-8")
    handler.send_response(200)
    handler._cors()
    handler.send_header("Content-Type", "application/json")
    handler.send_header("Content-Length", str(len(body)))
    handler.end_headers()
    handler.wfile.write(body)

def read_json(handler) -> dict:
    length = int(handler.headers.get("Content-Length", 0) or 0)
    raw = handler.rfile.read(min(length, 2_000_000)) if length else b"{}"
    try:
        payload = json.loads(raw or b"{}")
        return payload if isinstance(payload, dict) else {}
    except Exception:
        return {}

def state_snapshot() -> dict:
    with _state_lock:
        return json.loads(json.dumps(_state))

def update_state(payload: dict) -> dict:
    allowed = {"lyricsText", "tabsText", "sync", "songLen", "pitchTargets", "lineTimings"}
    with _state_lock:
        for key in allowed:
            if key in payload:
                _state[key] = payload[key]
        import time
        _state["updated"] = time.time()
        return json.loads(json.dumps(_state))

def update_playback(payload: dict) -> dict:
    playback = {
        "active": int(payload.get("active") or 0),
        "running": bool(payload.get("running")),
        "seconds": float(payload.get("seconds") or 0),
        "sync": str(payload.get("sync") or "manual"),
    }
    with _state_lock:
        _state["playback"] = playback
        return json.loads(json.dumps(playback))

def _post_json(url: str, payload: dict, headers=None, timeout: int = 90) -> dict:
    body = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=body,
        headers={"Content-Type": "application/json", **(headers or {})},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read(4_000_000)
    except urllib.error.HTTPError as e:
        detail = e.read(1200).decode("utf-8", "replace")
        raise RuntimeError(f"{e.code} {detail}")
    return json.loads(raw or b"{}")

def _provider_url(base_url: str, suffix: str) -> str:
    base = (base_url or "").strip().rstrip("/")
    if not base:
        return suffix
    return base + suffix

def call_ai_align(payload: dict) -> dict:
    provider = str(payload.get("provider") or "ollama").strip()
    prompt = str(payload.get("prompt") or "").strip()
    model = str(payload.get("model") or "").strip()
    api_key = str(payload.get("apiKey") or "").strip()
    base_url = str(payload.get("baseUrl") or "").strip()
    if not prompt:
        raise RuntimeError("missing prompt")

    system = (
        "You align vocal melody notes to lyric rows for LyricSync. "
        "Return exactly one line per lyric row. Each line must contain note names only, "
        "separated by spaces, or be blank. No numbering or explanations."
    )

    if provider == "ollama":
        if not model:
            raise RuntimeError("missing Ollama model")
        url = _provider_url(base_url or "http://127.0.0.1:11434", "/api/chat")
        data = _post_json(url, {
            "model": model,
            "stream": False,
            "messages": [
                {"role": "system", "content": system},
                {"role": "user", "content": prompt},
            ],
        })
        text = ((data.get("message") or {}).get("content") or "").strip()
        return {"ok": True, "provider": provider, "text": text}

    if provider in {"openai", "openai-compatible"}:
        if not model:
            raise RuntimeError("missing model")
        headers = {}
        if api_key:
            headers["Authorization"] = f"Bearer {api_key}"
        elif provider == "openai":
            raise RuntimeError("missing OpenAI API key")
        base = base_url or ("https://api.openai.com" if provider == "openai" else "http://127.0.0.1:1234")
        url = _provider_url(base, "/v1/chat/completions")
        data = _post_json(url, {
            "model": model,
            "temperature": 0,
            "messages": [
                {"role": "system", "content": system},
                {"role": "user", "content": prompt},
            ],
        }, headers=headers)
        text = (((data.get("choices") or [{}])[0].get("message") or {}).get("content") or "").strip()
        return {"ok": True, "provider": provider, "text": text}

    if provider == "claude":
        if not model:
            raise RuntimeError("missing Claude model")
        if not api_key:
            raise RuntimeError("missing Claude API key")
        url = _provider_url(base_url or "https://api.anthropic.com", "/v1/messages")
        data = _post_json(url, {
            "model": model,
            "max_tokens": 4096,
            "temperature": 0,
            "system": system,
            "messages": [{"role": "user", "content": prompt}],
        }, headers={
            "x-api-key": api_key,
            "anthropic-version": "2023-06-01",
        })
        text = "".join(block.get("text", "") for block in data.get("content", []) if block.get("type") == "text").strip()
        return {"ok": True, "provider": provider, "text": text}

    raise RuntimeError("unknown AI provider")

class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **k):
        super().__init__(*a, directory=DIRECTORY, **k)

    def log_message(self, *a):    # keep the terminal quiet
        pass

    def _cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")

    def do_OPTIONS(self):
        self.send_response(204)
        self._cors()
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.end_headers()

    def do_GET(self):
        if self.path.split("?")[0] == "/events":
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-cache")
            self.send_header("Connection", "keep-alive")
            self._cors()
            self.end_headers()
            q = queue.Queue()
            with _lock:
                _clients.append(q)
            try:
                self.wfile.write(b": connected\n\n"); self.wfile.flush()
                while True:
                    try:
                        data = q.get(timeout=15)
                        self.wfile.write(f"data: {data}\n\n".encode()); self.wfile.flush()
                    except queue.Empty:
                        self.wfile.write(b": ping\n\n"); self.wfile.flush()   # keep-alive
            except (BrokenPipeError, ConnectionResetError, OSError):
                pass
            finally:
                with _lock:
                    if q in _clients:
                        _clients.remove(q)
            return
        if self.path.split("?")[0] == "/state":
            json_response(self, {"ok": True, "state": state_snapshot()})
            return
        if self.path.split("?")[0] == "/health":
            with _lock:
                client_count = len(_clients)
            json_response(self, {
                "ok": True,
                "app": "LyricSync",
                "lanIp": lan_ip(),
                "port": PORT,
                "clientIp": self.client_address[0],
                "eventClients": client_count,
                "stateUpdated": state_snapshot().get("updated", 0),
            })
            return
        # default: serve a static file (lyricsync.html, remote.html, etc.)
        return super().do_GET()

    def do_POST(self):
        if self.path.split("?")[0] == "/state":
            state = update_state(read_json(self))
            broadcast({"dir": "state", "state": state})
            json_response(self, {"ok": True, "state": state})
            return
        if self.path.split("?")[0] == "/sync":
            playback = update_playback(read_json(self))
            broadcast({"dir": "sync", "playback": playback})
            json_response(self, {"ok": True, "playback": playback})
            return
        if self.path.split("?")[0] == "/tap":
            payload = read_json(self)
            direction = payload.get("dir", "next")
            broadcast({"dir": direction})
            json_response(self, {"ok": True})
            return
        if self.path.split("?")[0] == "/ai/align":
            try:
                result = call_ai_align(read_json(self))
                json_response(self, result)
            except Exception as e:
                json_response(self, {"ok": False, "error": str(e)[:800]})
            return
        self.send_error(404)

class ThreadingHTTPServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def handle_error(self, request, client_address):
        err = sys.exc_info()[1]
        if isinstance(err, (BrokenPipeError, ConnectionResetError, OSError)):
            return
        super().handle_error(request, client_address)

def lan_ip() -> str:
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except Exception:
        return "127.0.0.1"

def ensure_cert(ip: str):
    """Return (certfile, keyfile) for HTTPS, generating a self-signed cert
    via openssl (preinstalled on macOS) if needed. Returns None on failure."""
    import ssl, subprocess, tempfile
    cert = os.path.join(DIRECTORY, "lyricsync-cert.pem")
    key = os.path.join(DIRECTORY, "lyricsync-key.pem")

    def cert_matches_current_ip():
        if not (os.path.exists(cert) and os.path.exists(key)):
            return False
        try:
            info = ssl._ssl._test_decode_cert(cert)
            expires = ssl.cert_time_to_seconds(info.get("notAfter", ""))
            if expires < time.time() + 86400:
                return False
            sans = info.get("subjectAltName", ())
            dns = {value for kind, value in sans if kind == "DNS"}
            ips = {value for kind, value in sans if kind == "IP Address"}
            return "localhost" in dns and "127.0.0.1" in ips and ip in ips
        except Exception:
            return False

    if cert_matches_current_ip():
        return cert, key

    cfg_path = None
    try:
        with tempfile.NamedTemporaryFile("w", delete=False) as cfg:
            cfg_path = cfg.name
            cfg.write(f"""[req]
distinguished_name=req_distinguished_name
x509_extensions=v3_req
prompt=no
[req_distinguished_name]
CN=LyricSync
[v3_req]
subjectAltName=@alt_names
[alt_names]
DNS.1=localhost
IP.1=127.0.0.1
IP.2={ip}
""")
        subprocess.run(
            ["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes",
             "-keyout", key, "-out", cert, "-days", "825", "-sha256",
             "-config", cfg_path],
            check=True, capture_output=True)
        return cert, key
    except Exception:
        # Older OpenSSL/LibreSSL fallback.
        san = f"subjectAltName=DNS:localhost,IP:127.0.0.1,IP:{ip}"
        try:
            subprocess.run(
                ["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes",
                 "-keyout", key, "-out", cert, "-days", "825",
                 "-subj", "/CN=LyricSync", "-addext", san],
                check=True, capture_output=True)
            return cert, key
        except Exception:
            return None
    finally:
        if cfg_path:
            try:
                os.unlink(cfg_path)
            except OSError:
                pass

if __name__ == "__main__":
    ip = lan_ip()
    use_http = "--http" in sys.argv
    scheme = "http"
    srv = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)

    if not use_http:
        pair = ensure_cert(ip)
        if pair:
            import ssl
            ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            ctx.load_cert_chain(certfile=pair[0], keyfile=pair[1])
            srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
            scheme = "https"
        else:
            print("\n  (Could not create a certificate — falling back to HTTP.")
            print("   The phone mic / Listen & follow needs HTTPS; buttons still work.)")

    print("\n  LyricSync relay is running.  (Ctrl-C to stop)\n")
    print(f"  Teleprompter — open in Chrome on this Mac:")
    print(f"      {scheme}://localhost:{PORT}/lyricsync.html\n")
    print(f"  Phone remote — open in Safari on your iPhone (same Wi-Fi):")
    print(f"      {scheme}://{ip}:{PORT}/remote.html\n")
    print(f"  Singer pitch view — open on the phone if you want note feedback:")
    print(f"      {scheme}://{ip}:{PORT}/singer.html\n")
    print(f"  Connection test — open this on the phone if pages do not load:")
    print(f"      {scheme}://{ip}:{PORT}/health\n")
    if scheme == "https":
        print("  First time on each device you'll see a security warning for the")
        print("  self-signed certificate — tap Show Details → visit / proceed. This is")
        print("  expected on a home network and is required for the microphone to work.\n")
    print("  If the iPhone still cannot open the IP URL: check that it is on the same")
    print("  Wi-Fi, that you used the printed 192.168.x.x URL, and that macOS Firewall")
    print("  allows incoming connections for Python.\n")
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        print("\n  Stopped.\n")

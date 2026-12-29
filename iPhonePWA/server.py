#!/usr/bin/env python3
"""
Local companion server for Script Reader Studio (iPhonePWA).
Binds to 127.0.0.1 by default. Pass --lan to listen on local Wi-Fi with a
required CSPRNG pairing token (X-SR-Token header). Zero outbound internet traffic.
"""
from __future__ import annotations
import argparse
import hmac
import http.server
import io
import json
import os
import re
import secrets
import socket
import subprocess
import tempfile
import threading
import time
import urllib.parse
import wave
from collections import defaultdict, deque

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PWA_DIR = os.path.dirname(os.path.abspath(__file__))
NEURAL_DIR = os.path.join(ROOT_DIR, "Resources", "NeuralTTS")
BIN_PATH = os.path.join(NEURAL_DIR, "runtime", "bin", "sherpa-onnx-offline-tts")
LIB_DIR = os.path.join(NEURAL_DIR, "runtime", "lib")
MODEL_DIR = os.path.join(NEURAL_DIR, "models", "kokoro-multi-lang-v1_0")

MAX_BODY_BYTES = 65_536       # 64 KiB JSON payload cap
MAX_TEXT_CHARS = 10_000       # 10,000-character script cap per request
SUBPROCESS_TIMEOUT_SEC = 45
RATE_LIMIT_MAX_REQ = 30       # 30 synthesis requests per IP per 60 seconds
RATE_LIMIT_WINDOW_SEC = 60.0

SYNTH_SEMAPHORE = threading.BoundedSemaphore(2)
RATE_LOCK = threading.Lock()
RATE_BUCKETS: dict[str, deque[float]] = defaultdict(deque)

# Explicit static asset allowlist (prevents path traversal and symlink escape)
STATIC_ALLOWLIST = {
    "/": ("index.html", "text/html; charset=utf-8"),
    "/index.html": ("index.html", "text/html; charset=utf-8"),
    "/manifest.json": ("manifest.json", "application/manifest+json; charset=utf-8"),
    "/icon.svg": ("icon.svg", "image/svg+xml"),
}

VOICES = [
    {"sid": 19, "name": "Orus-Style — Firm Narrative US Male (Blend)", "lang": "en-US"},
    {"sid": 14, "name": "Fenrir — Firm US Male", "lang": "en-US"},
    {"sid": 16, "name": "Michael — Broadcast US Male", "lang": "en-US"},
    {"sid": 17, "name": "Onyx — Deep Resonant US Male", "lang": "en-US"},
    {"sid": 13, "name": "Eric — Steady US Male", "lang": "en-US"},
    {"sid": 15, "name": "Liam — Calm US Male", "lang": "en-US"},
    {"sid": 26, "name": "George — Authoritative UK Male", "lang": "en-GB"},
    {"sid": 25, "name": "Fable — Narrative UK Male", "lang": "en-GB"},
    {"sid": 12, "name": "Echo — Smooth US Male", "lang": "en-US"},
    {"sid": 18, "name": "Puck — Upbeat US Male", "lang": "en-US"},
    {"sid": 11, "name": "Adam — Classic US Male", "lang": "en-US"},
    {"sid": 24, "name": "Daniel — Clear UK Male", "lang": "en-GB"},
    {"sid": 27, "name": "Lewis — Crisp UK Male", "lang": "en-GB"},
    {"sid": 3,  "name": "Heart — Expressive US Female", "lang": "en-US"},
    {"sid": 2,  "name": "Bella — Warm US Female", "lang": "en-US"},
    {"sid": 9,  "name": "Sarah — Clear US Female", "lang": "en-US"},
    {"sid": 6,  "name": "Nicole — Soft US Female", "lang": "en-US"},
    {"sid": 5,  "name": "Kore — Firm US Female", "lang": "en-US"},
    {"sid": 1,  "name": "Aoede — Breezy US Female", "lang": "en-US"},
    {"sid": 7,  "name": "Nova — Modern US Female", "lang": "en-US"},
    {"sid": 0,  "name": "Alloy — Neutral US Female", "lang": "en-US"},
    {"sid": 8,  "name": "River — Calm US Female", "lang": "en-US"},
    {"sid": 4,  "name": "Jessica — Natural US Female", "lang": "en-US"},
    {"sid": 10, "name": "Sky — Bright US Female", "lang": "en-US"},
    {"sid": 21, "name": "Emma — Polished UK Female", "lang": "en-GB"},
    {"sid": 22, "name": "Isabella — Warm UK Female", "lang": "en-GB"},
    {"sid": 20, "name": "Alice — Crisp UK Female", "lang": "en-GB"},
    {"sid": 23, "name": "Lily — Soft UK Female", "lang": "en-GB"},
]

ASH_RULES = [
    (r"\bmyAvatar NX\b", "my Avatar N X"),
    (r"\bmyAvatar\b", "my Avatar"),
    (r"\bIAMOnline\b", "I A M Online"),
    (r"\bmyDay\b", "my Day"),
    (r"\beMAR\b", "E Mar"),
    (r"\bPRN\b", "P R N"),
    (r"\bASH\b", "Austin State Hospital"),
    (r"\bCPOE\b", "C P O E"),
    (r"\bEHR\b", "E H R"),
]

CSP_POLICY = (
    "default-src 'self'; "
    "script-src 'self' 'unsafe-inline'; "
    "style-src 'self' 'unsafe-inline'; "
    "media-src 'self' blob:; "
    "img-src 'self' data:; "
    "connect-src 'self'; "
    "object-src 'none'; "
    "base-uri 'none'; "
    "frame-ancestors 'none'"
)


def apply_ash_rules(text: str) -> str:
    out = text
    for pattern, repl in ASH_RULES:
        out = re.sub(pattern, repl, out)
    return out


def check_rate_limit(client_ip: str) -> bool:
    now = time.monotonic()
    with RATE_LOCK:
        bucket = RATE_BUCKETS[client_ip]
        while bucket and now - bucket[0] > RATE_LIMIT_WINDOW_SEC:
            bucket.popleft()
        if len(bucket) >= RATE_LIMIT_MAX_REQ:
            return False
        bucket.append(now)
        return True


def synthesize_kokoro(text: str, sid: int, speed: float, use_ash: bool) -> bytes:
    cleaned = text.strip()
    if use_ash:
        cleaned = apply_ash_rules(cleaned)
    cleaned = re.sub(r"\[(rate|tone|voice):[^\]]+\]", "", cleaned, flags=re.IGNORECASE)
    cleaned = cleaned.replace("*", "")
    parts = re.split(r"\[pause\s+([0-9.]+)s?\]", cleaned, flags=re.IGNORECASE)

    sid = max(0, min(53, int(sid)))
    speed = max(0.70, min(1.35, float(speed)))
    lexicon = os.path.join(MODEL_DIR, "lexicon-gb-en.txt" if 20 <= sid <= 27 else "lexicon-us-en.txt")

    env = os.environ.copy()
    env["DYLD_LIBRARY_PATH"] = LIB_DIR

    pcm_chunks = []
    params = None

    with tempfile.TemporaryDirectory(prefix="sr_pwa_") as tmpdir:
        os.chmod(tmpdir, 0o700)
        i = 0
        seg_idx = 0
        while i < len(parts):
            seg_text = parts[i].strip()
            if seg_text:
                out_wav = os.path.join(tmpdir, f"seg_{seg_idx}.wav")
                seg_idx += 1
                cmd = [
                    BIN_PATH,
                    f"--kokoro-model={os.path.join(MODEL_DIR, 'model.onnx')}",
                    f"--kokoro-voices={os.path.join(MODEL_DIR, 'voices.bin')}",
                    f"--kokoro-tokens={os.path.join(MODEL_DIR, 'tokens.txt')}",
                    *([f"--kokoro-data-dir={os.path.join(MODEL_DIR, 'espeak-ng-data')}"] if os.path.isdir(os.path.join(MODEL_DIR, "espeak-ng-data")) else []),
                    f"--kokoro-lexicon={lexicon}",
                    f"--sid={sid}",
                    f"--speed={speed:.2f}",
                    "--num-threads=4",
                    f"--output-filename={out_wav}",
                    "--",
                    seg_text,
                ]
                res = subprocess.run(
                    cmd,
                    env=env,
                    capture_output=True,
                    text=True,
                    timeout=SUBPROCESS_TIMEOUT_SEC,
                )
                if res.returncode != 0:
                    raise RuntimeError("Neural synthesis process returned an error.")
                if os.path.exists(out_wav):
                    with wave.open(out_wav, "rb") as wf:
                        if params is None:
                            params = wf.getparams()
                        pcm_chunks.append(wf.readframes(wf.getnframes()))
            if i + 1 < len(parts):
                try:
                    pause_s = max(0.0, min(5.0, float(parts[i + 1])))
                    if params is not None and pause_s > 0:
                        n_frames = int(params.framerate * pause_s)
                        pcm_chunks.append(b"\x00" * (n_frames * params.nchannels * params.sampwidth))
                except ValueError:
                    pass
                i += 2
            else:
                i += 1

    if not pcm_chunks or params is None:
        raise RuntimeError("No speech audio generated.")

    buf = io.BytesIO()
    with wave.open(buf, "wb") as out_wf:
        out_wf.setparams(params)
        for chunk in pcm_chunks:
            out_wf.writeframes(chunk)
    return buf.getvalue()


class StudioPWAHandler(http.server.BaseHTTPRequestHandler):
    server_version = "ScriptReaderStudio"
    sys_version = ""

    def setup(self):
        super().setup()
        self.request.settimeout(15.0)

    def log_message(self, format: str, *args) -> None:
        # Sanitized structured access log: never logs script text, headers, or tokens
        path_only = urllib.parse.urlparse(getattr(self, "path", "")).path
        method = getattr(self, "command", "-")
        status = args[1] if len(args) > 1 else "-"
        print(json.dumps({
            "ts": int(time.time()),
            "client": self.client_address[0],
            "method": method,
            "path": path_only,
            "status": str(status),
        }), flush=True)

    def _send_security_headers(self, content_type: str, content_length: int) -> None:
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(content_length))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Permissions-Policy", "camera=(), geolocation=(), microphone=(self)")
        self.send_header("Content-Security-Policy", CSP_POLICY)

    def _send_json(self, code: int, obj: dict) -> None:
        payload = json.dumps(obj).encode("utf-8")
        self.send_response(code)
        self._send_security_headers("application/json; charset=utf-8", len(payload))
        self.end_headers()
        self.wfile.write(payload)

    def _check_token(self) -> bool:
        expected = getattr(self.server, "pairing_token", None)
        if not expected:
            return True
        provided = self.headers.get("X-SR-Token", "")
        return hmac.compare_digest(provided, expected)

    def do_GET(self) -> None:
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path

        if path in STATIC_ALLOWLIST:
            filename, mime = STATIC_ALLOWLIST[path]
            full_path = os.path.realpath(os.path.join(PWA_DIR, filename))
            pwa_root = os.path.realpath(PWA_DIR)
            if not full_path.startswith(pwa_root + os.sep) or not os.path.isfile(full_path):
                self._send_json(404, {"error": "Not found"})
                return
            with open(full_path, "rb") as f:
                data = f.read()
            self.send_response(200)
            self._send_security_headers(mime, len(data))
            self.end_headers()
            self.wfile.write(data)
            return

        if path == "/api/health":
            ok = os.path.exists(BIN_PATH) and os.path.exists(os.path.join(MODEL_DIR, "model.onnx"))
            self._send_json(200, {"ok": ok, "version": "3.4.2", "authRequired": bool(getattr(self.server, "pairing_token", None))})
            return

        if path == "/api/voices":
            if not self._check_token():
                self._send_json(401, {"error": "Unauthorized: valid X-SR-Token required"})
                return
            self._send_json(200, {"voices": VOICES, "engine": "Kokoro-82M v1.0 (Local)"})
            return

        self._send_json(404, {"error": "Not found"})

    def do_POST(self) -> None:
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path != "/api/synthesize":
            self._send_json(404, {"error": "Not found"})
            return

        if not self._check_token():
            self._send_json(401, {"error": "Unauthorized: valid X-SR-Token required"})
            return

        if not check_rate_limit(self.client_address[0]):
            self._send_json(429, {"error": "Too many requests. Please wait a moment."})
            return

        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            self._send_json(400, {"error": "Invalid Content-Length header"})
            return

        if length <= 0:
            self._send_json(400, {"error": "Request body is empty"})
            return
        if length > MAX_BODY_BYTES:
            self._send_json(413, {"error": f"Payload too large (max {MAX_BODY_BYTES} bytes)"})
            return

        body = self.rfile.read(length)
        try:
            req = json.loads(body.decode("utf-8"))
            if not isinstance(req, dict):
                raise ValueError("JSON body must be an object.")
            text = str(req.get("text", "")).strip()
            if not text:
                raise ValueError("Script text is empty.")
            if len(text) > MAX_TEXT_CHARS:
                raise ValueError(f"Script text exceeds maximum of {MAX_TEXT_CHARS} characters.")
            sid = int(req.get("sid", 19))
            speed = float(req.get("speed", 0.98))
            use_ash = bool(req.get("applyAshRules", True))
        except (ValueError, UnicodeDecodeError, json.JSONDecodeError) as exc:
            self._send_json(400, {"error": str(exc)})
            return

        if not SYNTH_SEMAPHORE.acquire(blocking=False):
            self._send_json(503, {"error": "Synthesis engine busy. Try again shortly."})
            return

        try:
            wav_bytes = synthesize_kokoro(text, sid, speed, use_ash)
            self.send_response(200)
            self._send_security_headers("audio/wav", len(wav_bytes))
            self.end_headers()
            self.wfile.write(wav_bytes)
        except subprocess.TimeoutExpired:
            self._send_json(504, {"error": "Synthesis timed out."})
        except Exception:
            self._send_json(500, {"error": "Synthesis failed. Verify local Kokoro model files."})
        finally:
            SYNTH_SEMAPHORE.release()

    def do_PUT(self) -> None:
        self._send_json(405, {"error": "Method not allowed"})

    def do_DELETE(self) -> None:
        self._send_json(405, {"error": "Method not allowed"})


def get_lan_ip() -> str:
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("10.255.255.255", 1))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except Exception:
        return "127.0.0.1"


def create_server(host: str = "127.0.0.1", port: int = 8787, pairing_token: str | None = None):
    server = http.server.ThreadingHTTPServer((host, port), StudioPWAHandler)
    server.pairing_token = pairing_token
    return server


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Script Reader Studio Local Companion Server")
    parser.add_argument("--port", type=int, default=int(os.environ.get("PORT", "8787")))
    parser.add_argument("--lan", action="store_true", help="Bind to 0.0.0.0 with a generated LAN pairing token")
    args = parser.parse_args()

    host = "0.0.0.0" if args.lan else "127.0.0.1"
    token = secrets.token_urlsafe(18) if args.lan else None
    srv = create_server(host=host, port=args.port, pairing_token=token)
    if args.lan:
        print(f"Script Reader Studio LAN Companion listening on {get_lan_ip()}:{args.port}")
        print(f"LAN Pairing Token (enter in iPhone PWA): {token}")
    else:
        print(f"Script Reader Studio Local Companion listening on 127.0.0.1:{args.port} (localhost only)")
    srv.serve_forever()

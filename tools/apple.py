"""The App Store Connect API for the tools here. Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8."""
from __future__ import annotations

import base64
import json
import os
import subprocess
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

BUNDLE = "com.nphil.marquee"


def b64(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def token() -> str:
    head = {"alg": "ES256", "kid": os.environ["ASC_KEY_ID"], "typ": "JWT"}
    now = int(time.time())
    body = {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}
    text = ".".join(b64(json.dumps(part).encode()) for part in (head, body))
    with tempfile.NamedTemporaryFile("w") as key:  # readable by this user only
        key.write(os.environ["ASC_KEY_P8"])
        key.flush()
        der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key.name], input=text.encode(),
                             capture_output=True, check=True).stdout
    # openssl gives SEQUENCE(INTEGER r, INTEGER s); the token wants both as 32 plain bytes.
    size = der[3]
    r, s = der[4:4 + size], der[6 + size:]
    raw = b"".join(int.from_bytes(n, "big").to_bytes(32, "big") for n in (r, s))
    return f"{text}.{b64(raw)}"


TOKEN = token()


def call(path: str, body: dict | None = None, method: str | None = None, **query: str) -> dict:
    url = f"https://api.appstoreconnect.apple.com/v1/{path}?{urllib.parse.urlencode(query)}"
    request = urllib.request.Request(url, json.dumps(body).encode() if body else None, method=method, headers={
        "Authorization": f"Bearer {TOKEN}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=60) as answer:
            return json.loads(answer.read() or b"{}")
    except urllib.error.HTTPError as error:
        raise SystemExit(f"{path}: {error.code} {error.read().decode()[:600]}")

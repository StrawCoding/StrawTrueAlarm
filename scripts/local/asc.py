"""Minimal App Store Connect client. Credentials come from the environment, never from the repo.

ASC_KEY_ID      API key ID
ASC_ISSUER_ID   issuer ID (or $STA_SIGNING_DIR/asc_issuer_id.txt)
STA_SIGNING_DIR directory holding AuthKey_<id>.p8 (default ~/apple-signing)
"""
import base64, json, os, time, urllib.error, urllib.request
from pathlib import Path
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature

APP_ID = "6852035143"


def signing_dir() -> Path:
    return Path(os.environ.get("STA_SIGNING_DIR", Path.home() / "apple-signing"))


def _b64(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def _token() -> str:
    key_id = os.environ["ASC_KEY_ID"]
    issuer = os.environ.get("ASC_ISSUER_ID") or (signing_dir() / "asc_issuer_id.txt").read_text().strip()
    key = serialization.load_pem_private_key((signing_dir() / f"AuthKey_{key_id}.p8").read_bytes(), None)
    now = int(time.time())
    head = _b64(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}).encode())
    body = _b64(json.dumps({"iss": issuer, "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}).encode())
    r, s = decode_dss_signature(key.sign(f"{head}.{body}".encode(), ec.ECDSA(hashes.SHA256())))
    return f"{head}.{body}." + _b64(r.to_bytes(32, "big") + s.to_bytes(32, "big"))


def call(method: str, path: str, body: dict | None = None) -> dict:
    request = urllib.request.Request(
        "https://api.appstoreconnect.apple.com" + path,
        data=json.dumps(body).encode() if body is not None else None, method=method,
        headers={"Authorization": "Bearer " + _token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            return json.loads(response.read() or b"null")
    except urllib.error.HTTPError as error:
        raise SystemExit(f"{method} {path}: {error.code} {error.read()[:1500].decode()}")

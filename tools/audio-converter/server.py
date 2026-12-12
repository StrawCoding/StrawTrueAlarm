"""Private, authenticated clip service for authorized downloads only."""
import hmac
import os
import re
import signal
import subprocess
import tempfile
import threading
from pathlib import Path

from fastapi import FastAPI, Header, HTTPException, Response
from pydantic import BaseModel, Field

TOKEN = os.environ.get("STA_CONVERTER_TOKEN", "")
if len(TOKEN) < 24:
    raise RuntimeError("Set STA_CONVERTER_TOKEN to a random secret of at least 24 characters.")
app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
slot = threading.BoundedSemaphore(1)


class Clip(BaseModel):
    video_id: str = Field(pattern=r"^[A-Za-z0-9_-]{11}$")
    start: int = Field(ge=0, le=3600)
    authorized: bool


def run(args, directory, timeout):
    with subprocess.Popen(
        args, cwd=directory, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL, start_new_session=True
    ) as proc:
        try:
            if proc.wait(timeout=timeout) != 0:
                raise RuntimeError("Conversion failed")
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, signal.SIGKILL)
            proc.wait()
            raise RuntimeError("Conversion timed out")


@app.post("/v1/clip")
def clip(body: Clip, authorization: str = Header(default="")):
    if not hmac.compare_digest(authorization.encode(), ("Bearer " + TOKEN).encode()):
        raise HTTPException(401, "Unauthorized")
    if not body.authorized or not re.fullmatch(r"[A-Za-z0-9_-]{11}", body.video_id):
        raise HTTPException(400, "Only authorized single-video requests are accepted")
    if not slot.acquire(blocking=False):
        raise HTTPException(429, "Converter busy")
    try:
        with tempfile.TemporaryDirectory(prefix="sta-clip-") as directory:
            # Canonical host and ID only, no arbitrary URLs, playlists, cookies or login.
            url = "https://www.youtube.com/watch?v=" + body.video_id
            run([
                "yt-dlp", "--ignore-config", "--no-playlist", "--no-cache-dir",
                "--no-warnings", "--socket-timeout", "15", "--retries", "1",
                "--match-filter", "!is_live & duration <= 3600",
                "--max-filesize", "30M", "-f", "bestaudio/best",
                "--download-sections", f"*{body.start}-{body.start + 27}",
                "-o", "clip.%(ext)s", "--", url
            ], directory, 110)
            files = [p for p in Path(directory).glob("clip.*") if p.is_file() and p.suffix not in {".part", ".ytdl"}]
            if len(files) != 1 or files[0].stat().st_size > 30 * 1024 * 1024:
                raise RuntimeError("Unexpected source file")
            run([
                "ffmpeg", "-nostdin", "-v", "error", "-i", str(files[0]), "-vn",
                "-t", "27", "-ac", "2", "-ar", "44100", "-codec:a", "libmp3lame",
                "-b:a", "128k", "ringtone.mp3"
            ], directory, 25)
            data = (Path(directory) / "ringtone.mp3").read_bytes()
            if not data or len(data) > 1024 * 1024:
                raise RuntimeError("Unexpected MP3")
            return Response(data, media_type="audio/mpeg", headers={"Cache-Control": "no-store"})
    except (RuntimeError, OSError):
        raise HTTPException(422, "Unable to convert this authorized video") from None
    finally:
        slot.release()

# Private audio converter

Optional self-hosted Linux service. Only use videos for which both the platform and relevant rights holders permit downloading. Do not use to bypass access controls, paywalls or DRM. No public converter endpoint is bundled.

Install Python 3.11+, ffmpeg/ffprobe, and a supported JavaScript runtime (Deno recommended by yt-dlp), then:

    python3 -m venv .venv
    . .venv/bin/activate
    pip install -r requirements.txt
    export STA_CONVERTER_TOKEN="$(openssl rand -hex 32)"
    uvicorn server:app --host 127.0.0.1 --port 8787 --workers 1

Keep the token secret. Put a trusted HTTPS reverse proxy in front of port 8787, limit request body to 2 KB, enforce authentication/rate limits and a request timeout of at least 150 seconds, and restrict access to your own network/users. Run as an unprivileged account/container with CPU, memory, disk, and egress limits. Do not expose the raw HTTP port. Configure the full HTTPS URL ending in /v1/clip in the app, and enter the token on each import.

POST body: {"video_id":"11-character ID","start":0,"authorized":true}. Returns an audio/mpeg clip of at most 27 seconds. No files persist after the request. The service does not use cookies, accounts or DRM bypass. Some videos will be unavailable due to restrictions, regional availability or extractor changes. This service is not deployed or live-tested by the repository CI.

#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/App/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
command -v magick >/dev/null || { echo "Install ImageMagick: brew install imagemagick" >&2; exit 1; }
# Render the editable vector master to a full-bleed, opaque RGB iOS icon.
magick -background '#101116' -density 96 "$ROOT/design/AppIcon.svg" \
  -resize 1024x1024! -alpha remove -alpha off -strip -colorspace sRGB \
  -define png:color-type=2 "PNG24:$OUT"
test -s "$OUT"
test "$(magick identify -format '%wx%h' "$OUT")" = "1024x1024"
sips -g hasAlpha "$OUT" | grep -Eq 'hasAlpha: no'
echo "Generated opaque 1024x1024 AppIcon.png"


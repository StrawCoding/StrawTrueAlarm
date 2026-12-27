#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/App/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
# design/AppIcon-1024.png is the checked-in render of design/AppIcon.svg.
# After editing the SVG, re-render it with librsvg (ImageMagick's own SVG renderer
# misplaces the bells and stripes the gradients):
#   rsvg-convert -w 1024 -h 1024 design/AppIcon.svg | magick - -alpha off PNG24:design/AppIcon-1024.png
cp "$ROOT/design/AppIcon-1024.png" "$OUT"
echo "Copied 1024x1024 AppIcon.png"

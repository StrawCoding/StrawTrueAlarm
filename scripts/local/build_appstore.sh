#!/usr/bin/env bash
# Build and sign the App Store .ipa on Linux with xtool 2. See README.md.
# usage: STA_CAR_DIR=<dir> build_appstore.sh <build-number> <version>
# STA_CAR_DIR is the "car" artifact of the actool-car workflow (Apple's actool, run on macOS):
#   gh run download <run-id> -n car -D <dir>
# The emulated actool on Linux produces a catalog that shows a placeholder icon; do not use it.
set -euo pipefail
BUILD=${1:?build number required}; VERSION=${2:?version required}
CAR_DIR=${STA_CAR_DIR:?set STA_CAR_DIR to the downloaded actool-car artifact}
for f in Assets.car partial.plist "AppIcon60x60@2x.png"; do
    [ -s "$CAR_DIR/$f" ] || { echo "STA_CAR_DIR is missing $f" >&2; exit 1; }
done
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/../.." && pwd)
export STA_WORK=${STA_WORK:-/tmp/sta-appstore}
XTOOL=${XTOOL:-xtool}
mkdir -p "$STA_WORK/tmp"; export TMPDIR="$STA_WORK/tmp"
rm -rf "$STA_WORK/checkout" "$STA_WORK/proj" "$STA_WORK/car"; mkdir -p "$STA_WORK/checkout" "$STA_WORK/proj" "$STA_WORK/car"

# work on a copy: prepare-appstore.py edits files in place
(cd "$ROOT" && git ls-files -co --exclude-standard -z | while IFS= read -r -d '' f; do
    if [ -e "$f" ]; then cp --parents "$f" "$STA_WORK/checkout/"; fi
done)
(cd "$STA_WORK/checkout" && python3 scripts/prepare-appstore.py && python3 scripts/generate-tones.py >/dev/null)
python3 "$HERE/make_xtool_project.py" "$STA_WORK/checkout" "$STA_WORK/proj"
(cd "$STA_WORK/proj" && "$XTOOL" dev build -c release --ipa </dev/null >"$STA_WORK/build.log" 2>&1) ||
    { tr '\r' '\n' <"$STA_WORK/build.log" | grep 'error:' | sort -u | head; exit 1; }
cp "$CAR_DIR/Assets.car" "$CAR_DIR/partial.plist" "$CAR_DIR"/*.png "$STA_WORK/car/"
python3 "$HERE/package_appstore.py" "$BUILD" "$VERSION"

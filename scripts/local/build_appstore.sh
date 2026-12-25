#!/usr/bin/env bash
# Build and sign the App Store .ipa on Linux with xtool 2. See README.md.
# usage: build_appstore.sh <build-number> [version]
set -euo pipefail
BUILD=${1:?build number required}; VERSION=${2:-1.0}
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
"$XTOOL" _emulate actool "$STA_WORK/checkout/App/Assets.xcassets" --compile "$STA_WORK/car" --platform iphoneos \
    --minimum-deployment-target 17.0 --target-device iphone --app-icon AppIcon \
    --output-partial-info-plist "$STA_WORK/car/partial.plist" >/dev/null
python3 "$HERE/package_appstore.py" "$BUILD" "$VERSION"

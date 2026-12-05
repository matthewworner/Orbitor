#!/bin/zsh
# Build the screensaver (ad-hoc signed, Release) and capture preview frames of it running.
#
#   scripts/preview/preview.sh [outDir] [seconds=60] [every=5] [width=1920] [height=1080]
#
# NVN_DIRECTOR_OFFSET=<seconds> starts the camera loop that far in (shots are 50 s apart).
# Frames land in outDir (default: /tmp/naturevsnoise-preview). Nothing is installed; System
# Settings is never touched. Set SKIP_BUILD=1 to reuse the last build.
set -euo pipefail
here=${0:A:h}
repo=${here:h:h}
out=${1:-/tmp/naturevsnoise-preview}
build=${PREVIEW_BUILD_DIR:-/tmp/naturevsnoise-preview-build}

if [[ -z ${SKIP_BUILD:-} ]]; then
  xcodebuild -project "$repo/NatureVsNoise/NatureVsNoise.xcodeproj" -target NatureVsNoise \
    -configuration Release build SYMROOT="$build" \
    CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
    | grep -E "error:|BUILD (SUCCEEDED|FAILED)" || true
fi

host="$build/SaverPreview"
if [[ ! -x $host || "$here/SaverPreview.swift" -nt $host ]]; then
  swiftc -O "$here/SaverPreview.swift" -o "$host"
fi

rm -rf "$out"; mkdir -p "$out"
"$host" "$build/Release/NatureVsNoise.saver" "$out" "${2:-60}" "${3:-5}" "${4:-1920}" "${5:-1080}"
echo "frames: $out"

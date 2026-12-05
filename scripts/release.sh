#!/bin/zsh
# Build a Developer ID signed, notarised, stapled NatureVsNoise.saver.zip ready for a GitHub release.
#
#   scripts/release.sh [outDir=dist/release]
#
# No local Developer ID certificate needed: Xcode's Developer ID export uses the team's cloud-managed
# certificate (Xcode must be signed in to team PMJJD98L5C). Notarisation uses the App Store Connect
# API key that `asc` already has. Then: gh release create vX.Y.Z <outDir>/NatureVsNoise.saver.zip
set -euo pipefail
repo=${0:A:h:h}
out=${1:-$repo/dist/release}
work=$(mktemp -d)
archive=$work/NVN.xcarchive

xcodebuild archive -project "$repo/NatureVsNoise/NatureVsNoise.xcodeproj" -scheme NatureVsNoise \
  -configuration Release -archivePath "$archive" -allowProvisioningUpdates \
  CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM=PMJJD98L5C ENABLE_HARDENED_RUNTIME=YES \
  SKIP_INSTALL=NO INSTALL_PATH="/Library/Screen Savers" | grep -E "error:|ARCHIVE (SUCCEEDED|FAILED)"

# A .saver archives as a "generic" archive, which the Developer ID export refuses. Describing the
# bundle as the archive's product is enough for it to sign it like an app.
saver="Library/Screen Savers/NatureVsNoise.saver"
info="$archive/Products/$saver/Contents/Info.plist"
pb=/usr/libexec/PlistBuddy
$pb -c "Add :ApplicationProperties dict" \
    -c "Add :ApplicationProperties:ApplicationPath string '$saver'" \
    -c "Add :ApplicationProperties:CFBundleIdentifier string $($pb -c 'Print :CFBundleIdentifier' "$info")" \
    -c "Add :ApplicationProperties:CFBundleShortVersionString string $($pb -c 'Print :CFBundleShortVersionString' "$info")" \
    -c "Add :ApplicationProperties:CFBundleVersion string $($pb -c 'Print :CFBundleVersion' "$info")" \
    -c "Add :ApplicationProperties:Team string PMJJD98L5C" \
    -c "Add :ApplicationProperties:SigningIdentity string 'Apple Development'" \
    "$archive/Info.plist"

cat > "$work/export.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>developer-id</string>
<key>signingStyle</key><string>automatic</string>
<key>teamID</key><string>PMJJD98L5C</string>
<key>destination</key><string>export</string>
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$work/export.plist" \
  -exportPath "$work/out" -allowProvisioningUpdates | grep -E "error:|EXPORT (SUCCEEDED|FAILED)"

rm -rf "$out"; mkdir -p "$out"
mv "$work/out/NatureVsNoise.saver" "$out/"
cd "$out"
ditto -c -k --keepParent NatureVsNoise.saver NatureVsNoise.saver.zip
asc notarization submit --file NatureVsNoise.saver.zip --wait
xcrun stapler staple NatureVsNoise.saver
rm NatureVsNoise.saver.zip   # re-zip so the download carries the stapled ticket
ditto -c -k --keepParent NatureVsNoise.saver NatureVsNoise.saver.zip
spctl -a -vv -t install NatureVsNoise.saver   # expect: source=Notarized Developer ID
rm -rf "$work"
echo "ready: $out/NatureVsNoise.saver.zip"

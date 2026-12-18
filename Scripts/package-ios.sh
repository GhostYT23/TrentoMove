#!/bin/bash
# Unsigned device build for local signing and a separate Simulator build.
set -euo pipefail
cd "$(dirname "$0")/.."
dest="$PWD/build/distribution"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/Payload" "$dest"
for sdk in iphoneos iphonesimulator; do
  platform=iOS
  if [[ "$sdk" == iphonesimulator ]]; then platform='iOS Simulator'; fi
  xcodebuild -quiet -project TrentoMove.xcodeproj -scheme TrentoMove \
    -configuration Release -sdk "$sdk" -destination "generic/platform=$platform" \
    -derivedDataPath build CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
  app="$PWD/build/Build/Products/Release-$sdk/TrentoMove.app"
  version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Info.plist")
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
  if [[ -n "${RELEASE_TAG:-}" && "$RELEASE_TAG" != "v$version" ]]; then
    echo "La versione $version non corrisponde al tag $RELEASE_TAG" >&2
    exit 1
  fi
  test -x "$app/TrentoMove"
  test -s "$app/PrivacyInfo.xcprivacy"
  test -s "$app/Assets.car"
  cmp App/Resources/urban-seed.zip "$app/urban-seed.zip"
  if [[ "$sdk" == iphoneos ]]; then
    ditto "$app" "$stage/Payload/TrentoMove.app"
    ditto -c -k --norsrc --keepParent "$stage/Payload" "$dest/TrentoMove-$version-unsigned.ipa"
  else
    ditto -c -k --norsrc --keepParent "$app" "$dest/TrentoMove-$version-simulator.zip"
  fi
done
cd "$dest"
shasum -a 256 "TrentoMove-$version-unsigned.ipa" "TrentoMove-$version-simulator.zip" > SHA256SUMS.txt
shasum -a 256 -c SHA256SUMS.txt
cd ../..
python3 Scripts/check_packages.py "$dest"

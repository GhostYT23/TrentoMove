#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
project_root="$PWD"
fixture_dir="$(mktemp -d)"
trap 'rm -rf "$fixture_dir"' EXIT
/usr/bin/unzip -q App/Resources/urban-seed.zip -d "$fixture_dir"
cd TransitCore
TRENTO_GTFS_DIR="$fixture_dir" swift test -j 2
cd "$project_root"
xcodebuild -project TrentoMove.xcodeproj -scheme TrentoMove -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build

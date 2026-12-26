#!/bin/zsh
# Builds the app. Arguments are passed to xcodebuild, for example: ./build.sh -configuration Release
set -euo pipefail
cd "$(dirname "$0")"

xcodebuild build -quiet \
  -project DiskManagement.xcodeproj -scheme DiskManagement \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/app "$@"

echo "Done, the app is in build/app/Build/Products/"

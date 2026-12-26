#!/bin/zsh
# Runs the tests. Has its own build folder, so it can run at the same time as build.sh.
set -euo pipefail
cd "$(dirname "$0")"

xcodebuild test \
  -project DiskManagement.xcodeproj -scheme DiskManagement \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/tests "$@"

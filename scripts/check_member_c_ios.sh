#!/bin/bash
# Local simulator build only. Does not launch the app or write Firestore.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
project=LibraryManagement/LibraryManagement.xcodeproj
test -f "$project/project.pbxproj"
xcodebuild -version
xcodebuild -project "$project" -scheme LibraryManagement -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -onlyUsePackageVersionsFromResolvedFile \
  CODE_SIGNING_ALLOWED=NO build

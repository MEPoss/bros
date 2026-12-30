#!/bin/bash
# The intro's test copy: plays the first launch every time it is opened, beside
# the Pathfinder you use and without touching it. Its settings, pages and
# sign-ins are a test world of its own ("Bros (intro)", see Store.world), it
# never offers to open links, and never becomes the default browser.
#
#   ./build.sh && ./intro-copy.sh <folder>
set -euo pipefail
cd "$(dirname "$0")"
COPY="${1:?which folder?}/Pathfinder Intro.app"
[ -e "$COPY" ] && { echo "already there: $COPY" >&2; exit 1; }
cp -R build/Pathfinder.app "$COPY"
P="$COPY/Contents/Info.plist"
b() { /usr/libexec/PlistBuddy -c "$1" "$P"; }
b "Set :CFBundleIdentifier app.bros.browser.intro"
b "Set :CFBundleName Pathfinder Intro"
b "Set :CFBundleDisplayName Pathfinder Intro"
b "Add :PathfinderAlwaysPlaysIntro bool true"
b "Add :LSEnvironment dict"
b "Add :LSEnvironment:SEARCH_PROBE string intro"
b "Delete :CFBundleURLTypes"
b "Delete :CFBundleDocumentTypes"
b "Delete :NSUserActivityTypes"
codesign --force --deep --sign - "$COPY"
echo "made: $COPY"

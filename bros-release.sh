#!/bin/bash
# Makes what a Pathfinder release holds, from build/Pathfinder.app, and says how to publish it.
#
#   ./build.sh && ./bros-release.sh "What is new, in a line."
#
# Writes build/Pathfinder.zip (what the app fetches itself), build/Pathfinder.dmg (what a
# person downloads) and build/appcast.json (the feed, signed with the key in
# ~/.config/bros/update.key: keep that file safe and backed up — a copy that
# is already installed only trusts feeds signed by it).
set -euo pipefail
cd "$(dirname "$0")"

APP=build/Pathfinder.app
KEY="${BROS_UPDATE_KEY:-$HOME/.config/bros/update.key}"
NOTES="${1:-}"
[ -d "$APP" ] || { echo "$APP is missing — ./build.sh first" >&2; exit 1; }
[ -f "$KEY" ] || { echo "no signing key at $KEY (swift tools/bros-feed.swift keygen $KEY)" >&2; exit 1; }
codesign --verify --strict "$APP"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$APP/Contents/Info.plist")"
TAG="v$VERSION"
# The repository was called bros, and copies up to 1.0.8 only take addresses with
# that name. GitHub sends them on to pathfinder: never make a new repo called bros.
BASE="https://github.com/MEPoss/bros/releases/download/$TAG"

# The key in the app is the key that signs.
[ "$(swift tools/bros-feed.swift public "$KEY")" = "$(sed -n 's/.*publicKey = "\(.*\)".*/\1/p' Sources/Search/BrosFeed.swift)" ] \
  || { echo "the key in $KEY is not the one in BrosFeed.swift" >&2; exit 1; }

rm -f build/Pathfinder.zip build/Pathfinder.dmg build/appcast.json
ditto -c -k --keepParent "$APP" build/Pathfinder.zip

# The disk image: the app on the left, Applications on the right, and the
# picture behind them (dmg/sfondo.swift). dmgbuild writes the Finder's layout
# itself (dmg/finestra.py); it is installed into .build the first time.
DMGBUILD=.build/dmgbuild/bin/dmgbuild
[ -x "$DMGBUILD" ] || { python3 -m venv .build/dmgbuild && .build/dmgbuild/bin/pip install --quiet "dmgbuild==1.6.7"; }
mkdir -p build/dmg-art
swift dmg/sfondo.swift Pathfinder build/dmg-art
"$DMGBUILD" -s dmg/finestra.py -D app="$APP" -D sfondo=build/dmg-art/sfondo.png Pathfinder build/Pathfinder.dmg >/dev/null
hdiutil verify -quiet build/Pathfinder.dmg
# The app on the image has to keep its seal: Finder attributes would break it.
MOUNT="$(mktemp -d)"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$MOUNT" build/Pathfinder.dmg
SEALED=0; codesign --verify --strict "$MOUNT/Pathfinder.app" || SEALED=1
hdiutil detach -quiet "$MOUNT"
[ "$SEALED" = 0 ] || { echo "the app on the disk image does not verify" >&2; exit 1; }

ZIPSHA="$(shasum -a 256 build/Pathfinder.zip | cut -d' ' -f1)"
DMGSHA="$(shasum -a 256 build/Pathfinder.dmg | cut -d' ' -f1)"
swift tools/bros-feed.swift sign "$KEY" "$VERSION" "$BUILD" "$BASE/Pathfinder.zip" "$ZIPSHA" "$BASE/Pathfinder.dmg" "$DMGSHA" "$NOTES" \
  > build/appcast.json

echo "Pathfinder $VERSION (build $BUILD): build/Pathfinder.zip, build/Pathfinder.dmg, build/appcast.json"
echo "publish: gh release create $TAG build/Pathfinder.dmg build/Pathfinder.zip build/appcast.json --repo MEPoss/pathfinder"

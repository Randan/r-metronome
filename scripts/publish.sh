#!/usr/bin/env bash
# Releases the current version: builds the DMG, signs it, writes appcast.json
# and uploads both to the release folder on the Pi (which mirrors it to Google
# Drive within the hour). Needs Tailscale on this Mac; the apps that update do not.
#
#   ./scripts/publish.sh "What is new in this version"
#   RMETRONOME_VERSION=0.2.0 ./scripts/publish.sh "..."
set -euo pipefail

NOTES="${1:?usage: publish.sh \"release notes\"}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
HOST="${RMETRONOME_RELEASE_HOST:-randan@100.82.242.5}"
DIR="${RMETRONOME_RELEASE_DIR:-/mnt/data/storage/important/releases/metronome}"
FEED="${RMETRONOME_FEED_URL:-https://r5orr.taildb852b.ts.net/metronome/appcast.json}"
SERVICE="RMetronome update signing key"
ACCOUNT="r-metronome"

"$ROOT_DIR/scripts/package-dmg.sh"

PLIST="$DIST_DIR/RMetronome.app/Contents/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
NUMBER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
DMG="$DIST_DIR/RMetronome-$VERSION.dmg"
cp "$DIST_DIR/RMetronome.dmg" "$DMG"

cd "$ROOT_DIR"
swift build -c release --product r-metronome-sign >/dev/null
SIGN="$(swift build -c release --show-bin-path)/r-metronome-sign"
security find-generic-password -a "$ACCOUNT" -s "$SERVICE" -w | "$SIGN" appcast "$DMG" "$VERSION" "$NUMBER" "$NOTES" > "$DIST_DIR/appcast.json"

if [ "${RMETRONOME_PUBLISH_DRY_RUN:-0}" = "1" ]; then
    echo "Dry run: $DMG and $DIST_DIR/appcast.json are ready, nothing uploaded."
    exit 0
fi

# The image first, the appcast last and in one move: a reader never sees an
# appcast that points at a file that is not there yet.
ssh "$HOST" "mkdir -p '$DIR'"
scp -q "$DMG" "$HOST:$DIR/"
scp -q "$DIST_DIR/appcast.json" "$HOST:$DIR/appcast.json.new"
ssh "$HOST" "mv '$DIR/appcast.json.new' '$DIR/appcast.json' && ls -l '$DIR'"

echo "Published RMetronome $VERSION ($NUMBER)."
if curl -fsS --max-time 15 "$FEED" | grep -q "\"version\" : \"$VERSION\""; then
    echo "The public feed answers with $VERSION: $FEED"
else
    echo "WARNING: the public feed does not show $VERSION yet: $FEED"
fi

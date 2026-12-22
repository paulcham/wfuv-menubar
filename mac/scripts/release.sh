#!/bin/bash
# Builds a Mac release, checks it, waits for you to test it, then publishes it on GitHub.
# Usage: mac/scripts/release.sh 1.3.2 "What changed, in a sentence or two."
set -euo pipefail
cd "$(dirname "$0")/.."

REPO="paulcham/wfuv-menubar"
DMG="build/WFUV-Menu-Bar.dmg"
VERSION="${1:-}"
NOTES="${2:-}"
stop() { echo "Stopped: $1" >&2; exit 1; }

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && -n "$NOTES" ]] ||
  stop 'give a version and what changed, like: mac/scripts/release.sh 1.3.2 "Fixes the volume slider."'
TAG="v$VERSION"

# Only release code that's on GitHub.
git fetch --quiet origin main
COMMIT="$(git rev-parse origin/main)"
git diff --quiet "$COMMIT" -- . && [[ -z "$(git status --porcelain -- .)" ]] ||
  stop "the mac folder here doesn't match main on GitHub. Merge or pull first."

TAGS="$(gh api "repos/$REPO/releases?per_page=100" --jq '.[].tag_name')"
NEWEST="$(grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' <<<"$TAGS" | sort -V | tail -1)"
[[ "$TAG" != "$NEWEST" && "$(printf '%s\n' "$NEWEST" "$TAG" | sort -V | tail -1)" == "$TAG" ]] ||
  stop "$TAG isn't newer than $NEWEST, the last Mac release."
[[ -z "$(git ls-remote --tags origin "refs/tags/$TAG")" ]] || stop "the tag $TAG is already on GitHub."

echo "Building $VERSION. The two 'missing arch' warnings are expected."
scripts/make-dmg.sh "$VERSION"

# Look inside the finished DMG, since a stale build went out once.
MOUNT="$(mktemp -d)"
trap 'hdiutil detach -quiet "$MOUNT" 2>/dev/null || true' EXIT
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$MOUNT" "$DMG"
APP="$MOUNT/WFUV Menu Bar.app"
BUILT="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"
[[ "$BUILT" == "$VERSION" ]] || stop "the DMG holds version $BUILT."
ARCHS="$(lipo -archs "$APP/Contents/MacOS/WFUV Menu Bar")"
[[ "$ARCHS" == *arm64* && "$ARCHS" == *x86_64* ]] || stop "the app only has these processor types: $ARCHS."
codesign --verify --strict "$APP" || stop "the app's signature is broken."
hdiutil detach -quiet "$MOUNT"
HASH="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"

open "$DMG"
cat <<TEXT

The DMG passed its checks and is open. Nothing is published yet.
Quit WFUV, drag the new copy into Applications, then try it: play, pause, and Spotify if you use it.

TEXT
read -r -p "Type $VERSION to publish it, or press Return to stop: " ANSWER || true
[[ "${ANSWER:-}" == "$VERSION" ]] || stop "nothing was published."
[[ "$(shasum -a 256 "$DMG" | cut -d' ' -f1)" == "$HASH" ]] || stop "the DMG changed while you were testing."

# Mac app 1.3.1 and earlier update from the release marked latest.
gh release create "$TAG" "$DMG" --repo "$REPO" --target "$COMMIT" --latest \
  --title "WFUV Menu Bar $VERSION" --notes "$NOTES"

POSTED="$(gh api "repos/$REPO/releases/latest" --jq '.tag_name + " " + (.assets[] | select(.name == "WFUV-Menu-Bar.dmg") | .digest)')"
[[ "$POSTED" == "$TAG sha256:$HASH" ]] ||
  stop "$TAG was published, but GitHub's latest release doesn't match this DMG. Check https://github.com/$REPO/releases"
echo "Published $VERSION. The website and the app's updater will find it by themselves."

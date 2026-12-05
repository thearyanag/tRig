#!/usr/bin/env bash
set -euo pipefail

# Sign the final, stapled archive for Sparkle and publish its feed beside the DMG.
# --prepare-only verifies and generates the feed without publishing to GitHub.
if [[ $# -lt 2 || $# -gt 3 || ( $# == 3 && "$3" != --prepare-only ) ]]; then
  echo 'usage: publish_release.sh <notarized.dmg> <release-notes.md> [--prepare-only]' >&2
  exit 2
fi
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DMG="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
NOTES="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
TOOLS="$ROOT/.build/artifacts/sparkle/Sparkle/bin"
ACCOUNT=com.aryan.TradingWorkspace.updates
REPO=thearyanag/tRig
WORK="$(mktemp -d "${TMPDIR:-/tmp}/trig-update.XXXXXX")"
MOUNT="$WORK/mounted"
cleanup() {
  if [[ "${MOUNTED:-0}" == 1 ]]; then hdiutil detach -quiet "$MOUNT" || return; fi
  rm -rf -- "$WORK"
}
trap cleanup EXIT
[[ -f "$DMG" && -f "$NOTES" && -x "$TOOLS/generate_appcast" ]] || {
  echo 'Provide a DMG and release notes, and resolve the Sparkle package first.' >&2
  exit 1
}
xcrun stapler validate "$DMG"
codesign --verify "$DMG"
mkdir -p "$MOUNT" "$WORK/updates"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$MOUNT" "$DMG"
MOUNTED=1
APP="$MOUNT/tRig.app"
codesign --verify --deep --strict "$APP"
VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"
[[ "$(plutil -extract CFBundleIdentifier raw "$APP/Contents/Info.plist")" == com.aryan.TradingWorkspace ]]
PUBLIC_KEY="$("$TOOLS/generate_keys" --account "$ACCOUNT" -p)"
[[ "$(plutil -extract SUPublicEDKey raw "$APP/Contents/Info.plist")" == "$PUBLIC_KEY" ]] || {
  echo 'The bundle and local Sparkle signing key do not match.' >&2
  exit 1
}
hdiutil detach -quiet "$MOUNT"
MOUNTED=0
cp "$DMG" "$WORK/updates/"
ARCHIVE="${DMG##*/}"
cp "$NOTES" "$WORK/updates/${ARCHIVE%.dmg}.md"
OUTPUT="$ROOT/dist/updates/v$VERSION"
mkdir -p "$OUTPUT"
"$TOOLS/generate_appcast" --account "$ACCOUNT" \
  --download-url-prefix "https://github.com/$REPO/releases/download/v$VERSION/" \
  --embed-release-notes -o "$WORK/updates/appcast.xml" "$WORK/updates"
install -m 644 "$WORK/updates/appcast.xml" "$OUTPUT/appcast.xml"
python3 - "$OUTPUT/appcast.xml" "$DMG" <<'PYVERIFY'
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
feed, archive = map(Path, sys.argv[1:])
enclosure = ET.parse(feed).find('./channel/item/enclosure')
assert enclosure is not None, 'The generated appcast has no update'
assert int(enclosure.attrib['length']) == archive.stat().st_size
assert enclosure.attrib['url'].endswith('/' + archive.name)
assert enclosure.attrib.get('{http://www.andymatuschak.org/xml-namespaces/sparkle}edSignature')
PYVERIFY
if [[ "${3:-}" == --prepare-only ]]; then
  echo "Prepared signed update feed: $OUTPUT/appcast.xml"
  exit 0
fi
gh release create "v$VERSION" "$DMG" "$OUTPUT/appcast.xml" --draft \
  --repo "$REPO" --target "$(git -C "$ROOT" rev-parse HEAD)" \
  --title "tRig $VERSION" --notes-file "$NOTES"
gh release edit "v$VERSION" --repo "$REPO" --draft=false --latest

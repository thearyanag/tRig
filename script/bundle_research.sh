#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$1"
WORK="$2"
VERSION=22.22.2
case "$(uname -m)" in
  arm64) ARCH=arm64; SHA256=f8655beb4b86ff6588ed7e02c37f8574b58557bd3e880012814b1a4956fd9d88 ;;
  x86_64) ARCH=x64; SHA256=b6a384bba1a7ec585e5a91a452b63f676b940584ff57b5c9cf0541c8db60023e ;;
  *) echo 'Unsupported architecture for the research runtime.' >&2; exit 1 ;;
esac

DISTRIBUTION="node-v$VERSION-darwin-$ARCH"
CACHE="$ROOT/.build/research-runtime"
ARCHIVE="$CACHE/$DISTRIBUTION.tar.xz"
verify_archive() { printf '%s  %s\n' "$SHA256" "$1" | shasum -a 256 -c - >/dev/null; }

mkdir -p "$CACHE"
if [[ ! -f "$ARCHIVE" ]] || ! verify_archive "$ARCHIVE"; then
  DOWNLOAD="$WORK/$DISTRIBUTION.tar.xz"
  curl --fail --silent --show-error --location --retry 2 \
    "https://nodejs.org/dist/v$VERSION/$DISTRIBUTION.tar.xz" --output "$DOWNLOAD"
  verify_archive "$DOWNLOAD"
  mv -f "$DOWNLOAD" "$ARCHIVE"
fi
tar -xf "$ARCHIVE" -C "$WORK" "$DISTRIBUTION/bin/node" "$DISTRIBUTION/LICENSE"

HOST="$APP/Contents/Resources/ResearchHost"
mkdir -p "$HOST" "$APP/Contents/Helpers"
install -m 755 "$WORK/$DISTRIBUTION/bin/node" "$APP/Contents/Helpers/node"
install -m 644 "$WORK/$DISTRIBUTION/LICENSE" "$HOST/Node-LICENSE.txt"
for NAME in package.json package-lock.json host.mjs mcp-stdio.mjs research-messages.mjs research-tools.mjs; do
  install -m 644 "$ROOT/research-host/$NAME" "$HOST/$NAME"
done
npm ci --prefix "$HOST" --omit=dev --ignore-scripts --no-audit --no-fund --prefer-offline
# The ACP adapter uses CODEX_PATH, which points to the user's installed CLI.
# Keep the adapter's JavaScript dependencies and omit its unused CLI binary.
rm -rf -- "$HOST/node_modules/@openai/codex-darwin-$ARCH"

# Some npm packages ship prebuilds for every platform in one tarball.
while IFS= read -r -d '' PREBUILDS; do
  find "$PREBUILDS" -mindepth 1 -maxdepth 1 -type d \
    ! -name "darwin-$ARCH" ! -name 'darwin-universal' -exec rm -rf -- {} +
done < <(find "$HOST/node_modules" -type d -name prebuilds -prune -print0)

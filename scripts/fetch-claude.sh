#!/bin/sh
# Downloads the pinned Claude Code CLI into vendor/claude/darwin-arm64/claude and checks it against the release
# manifest. The Xcode "Embed Claude CLI" phase copies it into Zephyr.app/Contents/Helpers.
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
VERSION=$(tr -d '[:space:]' < "$ROOT/scripts/claude-version")
BASE="https://downloads.claude.ai/claude-code-releases/$VERSION"
PLATFORM=darwin-arm64
DEST="$ROOT/vendor/claude/$PLATFORM"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
curl -fsSL "$BASE/manifest.json" -o "$WORK/manifest.json"
expected=$(plutil -extract "platforms.$PLATFORM.checksum" raw -o - "$WORK/manifest.json")

if [ -x "$DEST/claude" ] && [ "$(shasum -a 256 "$DEST/claude" | cut -d' ' -f1)" = "$expected" ]; then
  echo "claude $VERSION ($PLATFORM) is already in vendor/"
  exit 0
fi
echo "Downloading claude $VERSION ($PLATFORM)"
curl -fL --progress-bar "$BASE/$PLATFORM/claude" -o "$WORK/claude"
actual=$(shasum -a 256 "$WORK/claude" | cut -d' ' -f1)
if [ "$actual" != "$expected" ]; then
  echo "error: checksum mismatch: expected $expected, got $actual" >&2
  exit 1
fi
mkdir -p "$DEST"
chmod 755 "$WORK/claude"
# ditto keeps Anthropic's code signature intact.
ditto "$WORK/claude" "$DEST/claude"
echo "claude $VERSION ($PLATFORM) verified: $actual"

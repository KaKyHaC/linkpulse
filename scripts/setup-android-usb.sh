#!/usr/bin/env bash
set -euo pipefail

echo "=================================================="
echo " Android USB Tethering Setup on macOS (BetterTether)"
echo " Supports: Intel (x64) and Apple Silicon (M1-M4)"
echo " No Xcode, no Homebrew, no SIP disable required"
echo "=================================================="
echo ""

ARCH="$(uname -m)"
echo "Mac architecture: $ARCH"

if [[ "$ARCH" == "arm64" ]]; then
  ASSET="bettertether-darwin-arm64.tar.gz"
  EXPECTED_SHA256="1ef77c121e59b9c3d0f3277cc7d1c6af45df0c1242b5a6317f6d75ec716180a5"
elif [[ "$ARCH" == "x86_64" ]]; then
  ASSET="bettertether-darwin-x64.tar.gz"
  EXPECTED_SHA256="199023a11b265087caa4c2d868309c46f252d7d4eda50dc33dbfdf59cbb7df1b"
else
  echo "Unsupported architecture: $ARCH"
  exit 1
fi

URL="https://github.com/s4wbvnny/BetterTether/releases/download/v0.9.3/$ASSET"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> Downloading $ASSET..."
curl -fL "$URL" -o "$TMP_DIR/$ASSET"

ACTUAL_SHA256="$(shasum -a 256 "$TMP_DIR/$ASSET" | awk '{print $1}')"
if [[ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]]; then
  echo "Error: SHA-256 mismatch for $ASSET!"
  echo "  Expected: $EXPECTED_SHA256"
  echo "  Actual:   $ACTUAL_SHA256"
  exit 1
fi
echo "==> SHA-256 verified ($ACTUAL_SHA256)."

tar -xzf "$TMP_DIR/$ASSET" -C "$TMP_DIR"

BIN_PATH="$(find "$TMP_DIR" -type f -perm +111 ! -name '*.tar.gz' | head -n 1)"
if [[ -z "$BIN_PATH" ]]; then
  echo "Error: binary not found in archive."
  exit 1
fi

if [[ -d "/opt/homebrew/bin" && -w "/opt/homebrew/bin" ]]; then
  TARGET="/opt/homebrew/bin/bettertether"
  cp "$BIN_PATH" "$TARGET"
  chmod +x "$TARGET"
  xattr -cr "$TARGET" 2>/dev/null || true
else
  TARGET="/usr/local/bin/bettertether"
  sudo mkdir -p /usr/local/bin
  sudo cp "$BIN_PATH" "$TARGET"
  sudo chmod +x "$TARGET"
  sudo xattr -cr "$TARGET" 2>/dev/null || true
fi

echo ""
echo "==> Installed to: $TARGET"
"$TARGET" -version || true
echo ""
echo "==> Next steps:"
echo "1. Connect your Android phone via USB cable."
echo "2. On Android, enable: Settings -> Hotspot & tethering -> USB tethering."
echo "3. Run in Terminal:"
echo "   sudo bettertether"
echo ""
echo "LinkPulse will automatically detect the new interface and monitor it with zero drops!"

#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/LinkPulse.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
SDK_PATH="$(xcrun --show-sdk-path)"

SOURCES=(
  "$ROOT_DIR/Sources/Models.swift"
  "$ROOT_DIR/Sources/Telemetry.swift"
  "$ROOT_DIR/Sources/Diagnostics.swift"
  "$ROOT_DIR/Sources/Localization.swift"
  "$ROOT_DIR/Sources/HealthColor.swift"
  "$ROOT_DIR/Sources/ShellRunner.swift"
  "$ROOT_DIR/Sources/NetworkDiscovery.swift"
  "$ROOT_DIR/Sources/InterfaceProber.swift"
  "$ROOT_DIR/Sources/RouteTracer.swift"
  "$ROOT_DIR/Sources/RouteSwitcher.swift"
  "$ROOT_DIR/Sources/NotificationManager.swift"
  "$ROOT_DIR/Sources/FailoverEngine.swift"
  "$ROOT_DIR/Sources/SparklineView.swift"
  "$ROOT_DIR/Sources/ChannelPlot.swift"
  "$ROOT_DIR/Sources/DiagnosticViews.swift"
  "$ROOT_DIR/Sources/RouteTraceView.swift"
  "$ROOT_DIR/Sources/SetupGuideView.swift"
  "$ROOT_DIR/Sources/SettingsView.swift"
  "$ROOT_DIR/Sources/PopoverView.swift"
  "$ROOT_DIR/Sources/main.swift"
)

FRAMEWORKS=(
  -framework AppKit
  -framework SwiftUI
  -framework CoreWLAN
  -framework CoreLocation
  -framework SystemConfiguration
  -framework UserNotifications
  -framework Combine
)

echo "==> Cleaning build directory..."
rm -rf "$BUILD_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

echo "==> Compiling arm64 (Apple Silicon M1+)..."
swiftc -module-cache-path "${TMPDIR:-/tmp}/linkpulse-modules-$UID" \
  -O \
  -target arm64-apple-macosx12.0 \
  -sdk "$SDK_PATH" \
  "${FRAMEWORKS[@]}" \
  "${SOURCES[@]}" \
  -o "$BUILD_DIR/LinkPulse-arm64"

echo "==> Compiling x86_64 (Intel i7)..."
swiftc -module-cache-path "${TMPDIR:-/tmp}/linkpulse-modules-$UID" \
  -O \
  -target x86_64-apple-macosx12.0 \
  -sdk "$SDK_PATH" \
  "${FRAMEWORKS[@]}" \
  "${SOURCES[@]}" \
  -o "$BUILD_DIR/LinkPulse-x86_64"

echo "==> Creating Universal Binary with lipo..."
lipo -create \
  "$BUILD_DIR/LinkPulse-arm64" \
  "$BUILD_DIR/LinkPulse-x86_64" \
  -output "$MACOS_DIR/LinkPulse"
chmod +x "$MACOS_DIR/LinkPulse"

echo "==> Generating AppIcon.icns..."
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
swift -module-cache-path "${TMPDIR:-/tmp}/linkpulse-modules-$UID" "$ROOT_DIR/scripts/make_icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"

cp "$ROOT_DIR/scripts/setup-android-usb.sh" "$RESOURCES_DIR/"
echo "==> Copying Info.plist..."
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

echo "==> Signing LinkPulse.app (ad-hoc)..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Creating LinkPulse-Universal.zip (for AirDrop / Intel MacBook)..."
(cd "$BUILD_DIR" && ditto -c -k --sequesterRsrc --keepParent "LinkPulse.app" "LinkPulse-Universal.zip")

if [[ "${1:-}" == "--install" ]]; then
  echo "==> Installing to /Applications/LinkPulse.app..."
  rm -rf "/Applications/LinkPulse.app"
  cp -R "$APP_BUNDLE" "/Applications/LinkPulse.app"
  echo "Installed: /Applications/LinkPulse.app"
fi

echo "==> Build complete:"
lipo -info "$MACOS_DIR/LinkPulse"
ls -lh "$BUILD_DIR/LinkPulse-Universal.zip"

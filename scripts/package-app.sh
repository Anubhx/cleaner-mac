#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/CleanerMac.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

ENTITLEMENTS_FILE="$ROOT_DIR/Resources/CleanerMac.entitlements"
WIDGET_APPEX="$CONTENTS_DIR/PlugIns/CleanerWidget.appex"
WIDGET_INFO_PLIST="$ROOT_DIR/Resources/CleanerWidget-Info.plist"
WIDGET_ENTITLEMENTS_FILE="$ROOT_DIR/Resources/CleanerWidget.entitlements"
SIGN_IDENTITY="-"

if ! command -v codesign >/dev/null 2>&1; then
  echo "Error: codesign tool not found." >&2
  exit 1
fi

cd "$ROOT_DIR"

echo "Building CleanerApp (arm64) in release configuration..."
swift build -c release --arch arm64 --product CleanerApp
swift build -c release --arch arm64 --product CleanerWidget

BIN_PATH="$(swift build -c release --arch arm64 --show-bin-path)"
EXECUTABLE="$BIN_PATH/CleanerApp"
WIDGET_EXECUTABLE="$BIN_PATH/CleanerWidget"

ICON_FILE="$ROOT_DIR/Resources/CleanerMac.icns"

if [[ ! -f "$EXECUTABLE" ]]; then
  echo "Error: CleanerApp binary not found at $EXECUTABLE" >&2
  exit 1
fi

if [[ ! -f "$ICON_FILE" ]]; then
  echo "Error: App icon not found at $ICON_FILE" >&2
  exit 1
fi

if [[ ! -f "$ENTITLEMENTS_FILE" ]]; then
  echo "Error: Entitlements file not found at $ENTITLEMENTS_FILE" >&2
  exit 1
fi

for widget_input in "$WIDGET_EXECUTABLE" "$WIDGET_INFO_PLIST" "$WIDGET_ENTITLEMENTS_FILE"; do
  if [[ ! -f "$widget_input" ]]; then
    echo "Error: Widget input not found at $widget_input" >&2
    exit 1
  fi
done

plutil -lint "$ENTITLEMENTS_FILE" >/dev/null
plutil -lint "$WIDGET_INFO_PLIST" >/dev/null
plutil -lint "$WIDGET_ENTITLEMENTS_FILE" >/dev/null

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR/Fonts"

cp "$EXECUTABLE" "$MACOS_DIR/CleanerApp"
chmod +x "$MACOS_DIR/CleanerApp"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
cp "$ICON_FILE" "$RESOURCES_DIR/CleanerMac.icns"

# WidgetKit extension: CleanerMac.app/Contents/PlugIns/CleanerWidget.appex
mkdir -p "$WIDGET_APPEX/Contents/MacOS"
cp "$WIDGET_EXECUTABLE" "$WIDGET_APPEX/Contents/MacOS/CleanerWidget"
chmod +x "$WIDGET_APPEX/Contents/MacOS/CleanerWidget"
cp "$WIDGET_INFO_PLIST" "$WIDGET_APPEX/Contents/Info.plist"

plutil -lint "$CONTENTS_DIR/Info.plist" >/dev/null

cp "$ROOT_DIR"/Sources/CleanerUI/Resources/Fonts/*.ttf "$RESOURCES_DIR/Fonts/"
cp "$ROOT_DIR"/Sources/CleanerUI/Resources/Fonts/OFL.txt "$RESOURCES_DIR/Fonts/"

# Permanent distribution signing method: ad-hoc Hardened Runtime (`codesign --sign -`).
SIGN_COMMON_ARGS=(--force --sign "$SIGN_IDENTITY")

# Inside-out signing: sign any nested Mach-O binaries or embedded bundles deepest-first,
# never using --deep, then sign the outer .app bundle last with Hardened Runtime + entitlements.
MAIN_EXECUTABLE="$MACOS_DIR/CleanerApp"

while IFS= read -r -d '' candidate; do
  if [[ "$candidate" == "$MAIN_EXECUTABLE" || "$candidate" == "$WIDGET_APPEX/"* ]]; then
    continue
  fi
  if file -b "$candidate" | grep -q "Mach-O"; then
    if file -b "$candidate" | grep -q "Mach-O.*executable"; then
      codesign "${SIGN_COMMON_ARGS[@]}" --options runtime "$candidate"
    else
      codesign "${SIGN_COMMON_ARGS[@]}" "$candidate"
    fi
  fi
done < <(find "$CONTENTS_DIR" -type f ! -path "$CONTENTS_DIR/_CodeSignature/*" -print0 | LC_ALL=C sort -z)

# The widget extension must be sandboxed, so it is signed with its own entitlements (never the app's).
codesign "${SIGN_COMMON_ARGS[@]}" \
  --options runtime \
  --entitlements "$WIDGET_ENTITLEMENTS_FILE" \
  "$WIDGET_APPEX"

while IFS= read -r -d '' bundle_item; do
  [[ -n "$bundle_item" ]] || continue
  [[ "$bundle_item" == "$WIDGET_APPEX" ]] && continue
  codesign "${SIGN_COMMON_ARGS[@]}" --options runtime "$bundle_item"
done < <(
  find "$CONTENTS_DIR" -depth \
    \( -name "*.framework" -o -name "*.bundle" -o -name "*.xpc" -o -name "*.appex" -o -name "*.app" -o -name "*.plugin" \) \
    -print0
)

codesign "${SIGN_COMMON_ARGS[@]}" \
  --options runtime \
  --entitlements "$ENTITLEMENTS_FILE" \
  "$APP_BUNDLE"

codesign --verify --deep --strict --verbose=4 "$APP_BUNDLE" >/dev/null

if ! codesign -d --entitlements - "$WIDGET_APPEX" 2>/dev/null | grep -q "com.apple.security.app-sandbox"; then
  echo "Error: Widget extension is missing the App Sandbox entitlement." >&2
  exit 1
fi

SIGN_DETAILS="$(codesign -dvvv "$APP_BUNDLE" 2>&1)"
if ! grep -Eq "flags=.*\(.*runtime.*\)" <<<"$SIGN_DETAILS"; then
  echo "Error: Hardened Runtime flag missing on signed bundle." >&2
  exit 1
fi

echo "Created app bundle at: $APP_BUNDLE"

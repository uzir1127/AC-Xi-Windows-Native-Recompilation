#!/bin/bash
# Package the staged build as /Applications/AceCombatXi.app (private, never redistribute).
# User data (settings, saves, log): ~/Library/Application Support/AceCombatXi
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
P="$ROOT/local/player"
APP="${APP:-/Applications/AceCombatXi.app}"
DATA="$HOME/Library/Application Support/AceCombatXi"
[ -x "$P/ACXiNative" ] || { echo "Run stage-mac.sh first"; exit 1; }

TMP="$ROOT/local/app-build/AceCombatXi.app"
rm -rf "$ROOT/local/app-build"; mkdir -p "$TMP/Contents/MacOS" "$TMP/Contents/Resources"
cp "$P/ACXiNative" "$P/libEGL.dylib" "$P/libGLESv2.dylib" "$TMP/Contents/MacOS/"
rsync -a "$P/game/" "$TMP/Contents/MacOS/game/"
rsync -a "$P/touchHLE_fonts" "$P/touchHLE_dylibs" "$TMP/Contents/Resources/"
cp "$P/touchHLE_default_options.txt" "$TMP/Contents/Resources/"
mkdir -p "$TMP/Contents/Resources/licenses"; cp "$P"/LICENSE* "$TMP/Contents/Resources/licenses/"

# Icon: custom tools/macos/AppIcon.icns if present, else the game's own iPhone icon upscaled.
if [ -f "$ROOT/tools/macos/AppIcon.icns" ]; then
  cp "$ROOT/tools/macos/AppIcon.icns" "$TMP/Contents/Resources/AppIcon.icns"
else
  SET="$ROOT/local/app-build/AppIcon.iconset"; mkdir -p "$SET"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$P/game/ACE-Xi.app/Icon@2x.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$P/game/ACE-Xi.app/Icon@2x.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$SET" -o "$TMP/Contents/Resources/AppIcon.icns"
fi

cat > "$TMP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Ace Combat Xi</string>
  <key>CFBundleDisplayName</key><string>Ace Combat Xi</string>
  <key>CFBundleIdentifier</key><string>local.acxi.native</string>
  <key>CFBundleExecutable</key><string>ACXiNative</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.1.3</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.games</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>GCSupportsControllerUserInteraction</key><true/>
</dict></plist>
PLIST
codesign --force -s - "$TMP" >/dev/null 2>&1 || echo "warning: ad-hoc signing failed"

# One-time migration of the dev player's settings and save; never overwrites existing data.
mkdir -p "$DATA"
[ -f "$DATA/acxi-settings.ini" ] || cp "$P/acxi-settings.ini" "$DATA/"
[ -d "$DATA/touchHLE_sandbox" ] || { [ -d "$P/touchHLE_sandbox" ] && cp -Rp "$P/touchHLE_sandbox" "$DATA/"; }
cp "$P/gamecontrollerdb.txt" "$DATA/"

rm -rf "$APP"; mv "$TMP" "$APP"
echo "Installed $APP (data: $DATA)"

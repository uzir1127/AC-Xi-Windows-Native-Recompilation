#!/bin/bash
# macOS counterpart of tools/stage_local.py: private playable folder in local/player.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
EXE="$ROOT/local/target/aarch64-apple-darwin/release/touchHLE"
GAME="$ROOT/local/game/ACE-Xi.app"
ANGLE="$ROOT/local/angle-mac-dl/angle/out/Release"
OUT="$ROOT/local/player"
[ -f "$EXE" ] && [ -d "$GAME" ] || { echo "Run build-mac.sh with your IPA first"; exit 1; }
mkdir -p "$OUT/game"
cp "$EXE" "$OUT/ACXiNative"
cp "$ANGLE/libEGL.dylib" "$ANGLE/libGLESv2.dylib" "$OUT/"
for d in touchHLE_fonts touchHLE_dylibs; do rsync -a "$ROOT/runtime/$d/" "$OUT/$d/"; done
for f in touchHLE_default_options.txt gamecontrollerdb.txt LICENSE LICENSE.GameControllerDB.txt; do cp "$ROOT/runtime/$f" "$OUT/"; done
cp "$ROOT"/licenses/* "$OUT/" 2>/dev/null || true
cp "$ROOT/local/angle-mac-dl/angle/LICENSE" "$OUT/LICENSE.ANGLE.txt"
rsync -a --delete "$GAME/" "$OUT/game/ACE-Xi.app/"
[ -f "$OUT/acxi-settings.ini" ] || printf 'hd_assets=false\ntouch_buttons=false\nauto_save=false\n' > "$OUT/acxi-settings.ini"
echo "Staged under $OUT"

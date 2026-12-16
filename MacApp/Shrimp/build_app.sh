#!/bin/bash
# Install beside the original remote client. No agent, Tailscale or third party packages.
set -euo pipefail
cd "$(dirname "$0")"
DEST="${1:-$PWD/dist}"
mkdir -p "$DEST"
STAGE="$(mktemp -d "$DEST/.shrimp-build.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/Shrimp.app"
OUT="$DEST/Shrimp.app"
if [[ -e "$OUT" ]]; then
    echo "Mevcut uygulama korunuyor. Yeni bir hedef klasör seç: $OUT" >&2
    exit 1
fi
if [[ -n "${SHRIMP_BIN:-}" ]]; then
    BIN="$SHRIMP_BIN"
else
    swift build -c release
    BIN="$(swift build -c release --show-bin-path)/Shrimp"
fi
mkdir -p "$APP/Contents/"{MacOS,Resources}
cp "$BIN" "$APP/Contents/MacOS/Shrimp"
if [[ -f ../ClaudeRemote/assets/shrimp-logo.png ]]; then
    ICON="$STAGE/AppIcon.iconset"
    mkdir "$ICON"
    sips -c 920 920 ../ClaudeRemote/assets/shrimp-logo.png --out "$STAGE/icon.png" >/dev/null
    for size in 16 32 128 256 512; do
        sips -z "$size" "$size" "$STAGE/icon.png" --out "$ICON/icon_${size}x${size}.png" >/dev/null
        sips -z "$((size*2))" "$((size*2))" "$STAGE/icon.png" --out "$ICON/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICON" -o "$APP/Contents/Resources/AppIcon.icns"
elif [[ -f "$HOME/Applications/Shrimp.app/Contents/Resources/AppIcon.icns" ]]; then
    cp "$HOME/Applications/Shrimp.app/Contents/Resources/AppIcon.icns" "$APP/Contents/Resources/"
fi
cat >"$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.tumer.shrimp</string>
<key>CFBundleName</key><string>Shrimp</string>
<key>CFBundleDisplayName</key><string>Shrimp</string>
<key>CFBundleExecutable</key><string>Shrimp</string>
<key>CFBundleDocumentTypes</key>
<array><dict>
<key>CFBundleTypeName</key><string>Önizleme</string>
<key>CFBundleTypeRole</key><string>Viewer</string>
<key>LSHandlerRank</key><string>Alternate</string>
<key>LSItemContentTypes</key>
<array>
<string>public.text</string><string>public.image</string><string>com.adobe.pdf</string>
<string>public.audiovisual-content</string><string>public.presentation</string>
<string>public.spreadsheet</string><string>org.openxmlformats.wordprocessingml.document</string>
</array></dict></array>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>2.0.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleDevelopmentRegion</key><string>tr</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
mv "$APP" "$OUT"
echo "$OUT"

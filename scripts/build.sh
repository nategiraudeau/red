#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if [ "$(uname -s)" != Darwin ]; then
    echo "Red requires macOS and Xcode Command Line Tools." >&2
    exit 1
fi
bun install --cwd frontend --frozen-lockfile
bun run --cwd frontend build
bun frontend/build-icons.tsx
bun install --cwd overlay --frozen-lockfile
bun run --cwd overlay build
app="$PWD/dist/Red.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
mkdir -p "$app/Contents/Resources/Icons"
cp frontend/dist/icons/*.svg "$app/Contents/Resources/Icons/"
mkdir -p "$app/Contents/Resources/Editor"
cp frontend/dist/index.html frontend/dist/editor.js frontend/dist/editor.css "$app/Contents/Resources/Editor/"
mkdir -p "$app/Contents/Resources/Overlay"
cp overlay/dist/index.html overlay/dist/overlay.js overlay/dist/overlay.css "$app/Contents/Resources/Overlay/"
clang -O2 -ffp-contract=off -fobjc-arc -mmacosx-version-min=12.0 -Wno-deprecated-declarations \
    -framework Cocoa -framework Carbon -framework CoreGraphics -framework CoreImage -framework WebKit -framework QuartzCore \
    cmd/red/*.m -o "$app/Contents/MacOS/Red"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Red</string>
<key>CFBundleDisplayName</key><string>Red</string>
<key>CFBundleIdentifier</key><string>dev.local.red</string>
<key>CFBundleExecutable</key><string>Red</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>12.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSRequiresAquaSystemAppearance</key><false/>
</dict></plist>
PLIST
codesign --force --sign - "$app"
echo "Built $app"
echo "Launch: open \"$app\""

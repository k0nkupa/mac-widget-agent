#!/bin/zsh
set -eu
cd "${0:A:h}"
work=$(mktemp -d)
app="$work/Mac Widget Agent.app"
mkdir -p "$app/Contents/MacOS"
swiftc -swift-version 6 -O -target arm64-apple-macos26.0 Sources/*.swift -o "$app/Contents/MacOS/Widgets"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.macwidgetagent.desktop</string>
<key>CFBundleExecutable</key><string>Widgets</string>
<key>CFBundleName</key><string>Mac Widget Agent</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleShortVersionString</key><string>1.3.0</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict "$app"
mkdir -p dist
ditto -c -k --keepParent --norsrc "$app" "dist/Mac Widget Agent.zip"
find "$work" -depth -delete

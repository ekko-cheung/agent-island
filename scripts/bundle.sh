#!/bin/bash
# Build release and wrap into AgentIsland.app (menu-bar only, no Dock icon).
set -e
cd "$(dirname "$0")/.."
swift build -c release
BIN=$(fd -t x '^AgentIsland$' .build/out/Products/Release 2>/dev/null | head -1)
[ -n "$BIN" ] || BIN=$(find .build -path '*Release*' -type f -name AgentIsland | head -1)
APP=build/AgentIsland.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/AgentIsland"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>AgentIsland</string>
<key>CFBundleIdentifier</key><string>dev.agentisland.app</string>
<key>CFBundleExecutable</key><string>AgentIsland</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
</dict></plist>
PL
codesign --force --sign - "$APP"
echo "Built $APP"

#!/bin/bash
# Builds MacGestures and sets it to run in the background:
#  - starts now, and again every time you log in
#  - restarts by itself if it ever crashes (but stays off if you choose Quit)
# Run it again after changing the code to install the new version.
set -e
cd "$(dirname "$0")"

LABEL="com.dodo.macgestures"
APP_DIR="$HOME/Library/Application Support/MacGestures"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/MacGestures.log"

echo "Building..."
swiftc -swift-version 5 -O -import-objc-header PrivateFrameworks.h *.swift -o MacGestures

echo "Stopping any copy that's already running..."
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
pkill -x MacGestures 2>/dev/null || true
pkill -x EdgeVolume 2>/dev/null || true
sleep 1

echo "Installing to $APP_DIR"
mkdir -p "$APP_DIR" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
cp MacGestures "$APP_DIR/MacGestures"

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$APP_DIR/MacGestures</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <dict>
        <key>SuccessfulExit</key>
        <false/>
    </dict>
    <key>ProcessType</key>
    <string>Interactive</string>
    <key>StandardOutPath</key>
    <string>$LOG</string>
    <key>StandardErrorPath</key>
    <string>$LOG</string>
</dict>
</plist>
EOF

launchctl bootstrap "gui/$(id -u)" "$PLIST" || launchctl load -w "$PLIST"

echo
echo "Done. MacGestures is running and will start by itself when you log in."
echo "Messages and errors go to: $LOG"
echo "To remove it: ./uninstall.sh"

#!/bin/bash
# Builds MacGestures.app and sets it to run in the background:
#  - starts now, and again every time you log in
#  - restarts by itself if it ever crashes (but stays off if you choose Quit)
# Run it again after changing the code to install the new version.
#
# Permissions (Accessibility, Screen Recording) only stick across rebuilds if every build is
# signed with the same trusted identity. The first time, this script creates one
# ("MacGestures Dev", via make-cert.sh) and from then on signs every build with it.
set -e
cd "$(dirname "$0")"

LABEL="com.dodo.macgestures"
APP_DIR="$HOME/Library/Application Support/MacGestures"
APP="$APP_DIR/MacGestures.app"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/MacGestures.log"
SIGN_ID="MacGestures Dev"

echo "Building..."
swiftc -swift-version 5 -O -import-objc-header PrivateFrameworks.h *.swift -o MacGestures

echo "Stopping any copy that's already running..."
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
pkill -x MacGestures 2>/dev/null || true
pkill -x EdgeVolume 2>/dev/null || true
sleep 1

# Package it as a real app, so macOS manages its permissions by its ID (com.dodo.macgestures)
echo "Installing to $APP"
mkdir -p "$APP/Contents/MacOS" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
rm -f "$APP_DIR/MacGestures"                 # the older, non-app install
cp MacGestures "$APP/Contents/MacOS/MacGestures"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>$LABEL</string>
    <key>CFBundleName</key>
    <string>MacGestures</string>
    <key>CFBundleExecutable</key>
    <string>MacGestures</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

# Sign the app with the fixed, trusted identity so macOS keeps recognising it (and its
# permissions) after every rebuild. Create it the first time; if that fails, sign temporarily.
./make-cert.sh || echo "Couldn't set up the signing certificate (see above)."
if security find-identity -v -p codesigning 2>/dev/null | grep -q "\"$SIGN_ID\""; then
    echo "Signing as \"$SIGN_ID\" (permissions will stick across rebuilds)..."
    codesign --force --sign "$SIGN_ID" "$APP"
    SIGNED=yes
else
    echo "No trusted \"$SIGN_ID\" certificate: using a temporary signature."
    echo "  macOS may forget Accessibility and Screen Recording after each reinstall."
    codesign --force --sign - "$APP"
    SIGNED=no
fi

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$APP/Contents/MacOS/MacGestures</string>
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
echo "Restart it:     launchctl kickstart -k gui/$(id -u)/$LABEL"
echo "To remove it:   ./uninstall.sh"
if [ "$SIGNED" = no ]; then
    echo
    echo "Permissions: if the panel shows orange dots, run"
    echo "  tccutil reset Accessibility $LABEL; tccutil reset ScreenCapture $LABEL"
    echo "restart it with the command above, and allow it again when asked."
fi

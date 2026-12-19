#!/bin/bash
# Stops MacGestures and removes it from login. Your code in this folder is not touched.
# (The "MacGestures Dev" signing certificate stays in your keychain; delete it in
# Keychain Access if you no longer want it.)

LABEL="com.dodo.macgestures"
APP_DIR="$HOME/Library/Application Support/MacGestures"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
pkill -x MacGestures 2>/dev/null || true
rm -f "$PLIST"
rm -rf "$APP_DIR"

echo "MacGestures is stopped and won't start at login anymore."

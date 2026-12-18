#!/usr/bin/env bash
# Verify Android BL / root / Magisk state for Redmi 9 (lancelot).
#
# Usage:
#   ./scripts/verify-root.sh [serial]
#
# If no serial is given, adb picks the only connected device.

set -euo pipefail

if [ "$#" -ge 1 ]; then
    ADB=(adb -s "$1")
else
    ADB=(adb)
fi

echo "== boot state =="
"${ADB[@]}" shell "getprop sys.boot_completed; getprop ro.boot.verifiedbootstate; getprop ro.boot.flash.locked" || true

echo
echo "== Magisk app version =="
"${ADB[@]}" shell "dumpsys package com.topjohnwu.magisk | grep -E 'versionName=|versionCode=' | head -2" || true

echo
echo "== Magisk daemon / su =="
"${ADB[@]}" shell "ps -A | grep -i magiskd || true; ls -l /sbin/su 2>/dev/null || true"

echo
echo "== root check =="
"${ADB[@]}" shell "su -c 'id; getenforce'"

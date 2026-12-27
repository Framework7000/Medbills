#!/usr/bin/env bash
# Opens the app made from speed/seams.dart on the running Android emulator and
# writes down what it found (see there).
set -euo pipefail
APK="$1"
PKG=com.medbills.nuskha_pms
timeout 180 adb install -r -g "$APK" >/dev/null
adb logcat -c
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
for _ in $(seq 1 100); do
  sleep 6
  timeout 20 adb logcat -d -s flutter:V Impeller:V > seams.log 2>/dev/null || true
  grep -q "seams: done" seams.log && break
done
grep -aE "seams:|rendering backend|Exception" seams.log | sed 's/^.*\(flutter\|Impeller\) *: //' || true
grep -q "seams: done: all right" seams.log

#!/usr/bin/env bash
# Opens the app made from speed/tour.dart on the running Android emulator and
# takes a photo wherever it stops.
set -euo pipefail
APK="$1"
PKG=com.medbills.nuskha_pms
mkdir -p tour
timeout 180 adb install -r -g "$APK" >/dev/null
adb logcat -c
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
seen=0
for _ in $(seq 1 300); do
  timeout 20 adb logcat -d -s flutter:V > tour/log.txt 2>/dev/null || true
  names=$(grep -ao 'tour: .*' tour/log.txt | sed 's/tour: //' | tr -d '\r' || true)
  n=$(printf '%s' "$names" | grep -c . || true)
  if [ "$n" -gt "$seen" ]; then
    name=$(printf '%s\n' "$names" | tail -1)
    seen=$n
    echo "$name"
    case "$name" in done*) break ;; stopped*) continue ;; esac
    adb exec-out screencap -p > "tour/$name.png"
  fi
  sleep 0.7
done
adb exec-out screencap -p > tour/99-end.png || true
grep -aE "Exception|Error|overflow" tour/log.txt | head -20 || true
# Should it have closed by itself: why.
echo "still running: $(timeout 20 adb shell pidof "$PKG" | tr -d '\r' || true)"
timeout 20 adb logcat -b crash -d > tour/crash.txt 2>/dev/null || true
timeout 20 adb logcat -d > tour/all.txt 2>/dev/null || true
head -60 tour/crash.txt
adb uninstall "$PKG" >/dev/null || true

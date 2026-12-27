#!/usr/bin/env bash
# Installs MedBills on the running Android emulator, opens it, checks it is
# still running after 25 s (with a screenshot), uninstalls it — 5 times.
# Before that, installs it over the version that is published now, as the
# brother does with every update.
set -euo pipefail
APK="$1"
PKG=com.medbills.nuskha_pms
PUBLISHED="${2:-}"
mkdir -p android-screenshots
if [ -s "$PUBLISHED" ]; then
  echo "=== An update over the published version ==="
  timeout 180 adb install -r -g "$PUBLISHED" >/dev/null
  if out=$(timeout 180 adb install -r -g "$APK" 2>&1); then
    echo "Installed over it: OK"
  elif grep -q "UPDATE_INCOMPATIBLE" <<<"$out"; then
    echo "::warning::The published version has another signature: on the phone it has to be uninstalled once."
  else
    echo "$out"
    exit 1
  fi
  adb uninstall "$PKG" >/dev/null
fi
for i in 1 2 3 4 5; do
  echo "=== Round $i of 5 ==="
  timeout 180 adb install -r -g "$APK" >/dev/null
  adb shell pm list packages | grep -q "$PKG" || { echo "Round $i: not installed"; exit 1; }
  adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  sleep 25
  # The emulator itself gone is not the app closing: say so and stop,
  # instead of adb waiting for a device for hours.
  if ! timeout 20 adb get-state >/dev/null 2>&1; then
    echo "Round $i: the emulator stopped responding (an emulator problem, not MedBills)"
    exit 1
  fi
  PID=$(timeout 20 adb shell pidof "$PKG" | tr -d '\r' || true)
  if [ -z "$PID" ]; then
    echo "Round $i: MedBills closed by itself"
    timeout 30 adb logcat -d -t 200 | grep -iE "AndroidRuntime|FATAL|flutter" || true
    exit 1
  fi
  adb exec-out screencap -p > "android-screenshots/round-$i.png"
  MEM=$(adb shell dumpsys meminfo "$PKG" | grep -m1 "TOTAL" | awk '{print $2}' | tr -d '\r' || true)
  echo "Round $i: running after 25 s (pid $PID, memory ${MEM:-?} KB)"
  adb shell am force-stop "$PKG"
  adb uninstall "$PKG" >/dev/null
  if adb shell pm list packages | grep -q "$PKG"; then echo "Round $i: uninstall failed"; exit 1; fi
  echo "Round $i: OK"
done
echo "All 5 rounds passed."

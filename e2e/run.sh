#!/usr/bin/env bash
# The real app, the real rules and the real Firestore client, all on this
# machine: nothing here can reach the live store.
#   e2e/run.sh                 with the rules in the repo
#   e2e/run.sh old.rules       with other rules (what is published now)
#   DIRECT=1 e2e/run.sh        saving the way the Windows counter does
#   WEB=dir e2e/run.sh         with an app built there before
# Needs flutter, node, java and Playwright with Chromium.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d); rules=${1:-firestore.rules}
cp "$rules" "$work/firestore.rules"
cat > "$work/firebase.json" <<'JSON'
{"firestore":{"rules":"firestore.rules"},"emulators":{"auth":{"host":"127.0.0.1","port":9099},"firestore":{"host":"127.0.0.1","port":8080},"ui":{"enabled":false}}}
JSON
direct=false; [ -n "${DIRECT:-}" ] && direct=true
web=${WEB:-$work/web}
[ -f "$web/index.html" ] || flutter build web --no-web-resources-cdn --dart-define=DIRECT=$direct -t e2e/main_emulator.dart -o "$web"
# Each in a group of its own, so that all it starts ends with it.
set -m
(cd "$work" && exec npx --yes firebase-tools@13 emulators:start --only auth,firestore --project demo-medbills > emulators.log 2>&1) &
emulators=$!
(cd "$web" && exec python3 -m http.server 5055 --bind 127.0.0.1 > /dev/null 2>&1) &
server=$!
set +m
trap 'kill -- -$emulators -$server 2>/dev/null; wait 2>/dev/null || true' EXIT
until grep -q "All emulators ready" "$work/emulators.log"; do
  kill -0 $emulators 2>/dev/null || { cat "$work/emulators.log"; exit 1; }
  sleep 1
done
export OUT=$work
failed=0
echo "== every kind of save, the way the Windows counter does it"
flutter test --no-pub e2e/direct_saves_test.dart || failed=1
for test in two_counters bills stock; do echo "== $test"; node "e2e/$test.mjs" || failed=1; done
echo "pictures of what failed: $work"
exit $failed

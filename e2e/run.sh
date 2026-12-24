#!/usr/bin/env bash
# The real app, the real rules and the real Firestore client, all on this
# machine: nothing here can reach the live store.
#   e2e/run.sh                 with the rules in the repo
#   e2e/run.sh old.rules       with other rules (what is published now)
# Needs flutter, node, java and Playwright with Chromium.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d); rules=${1:-firestore.rules}
cp "$rules" "$work/firestore.rules"
cat > "$work/firebase.json" <<'JSON'
{"firestore":{"rules":"firestore.rules"},"emulators":{"auth":{"host":"127.0.0.1","port":9099},"firestore":{"host":"127.0.0.1","port":8080},"ui":{"enabled":false}}}
JSON
flutter build web --no-web-resources-cdn -t e2e/main_emulator.dart -o "$work/web"
(cd "$work" && exec npx --yes firebase-tools@13 emulators:start --only auth,firestore --project demo-medbills > emulators.log 2>&1) &
emulators=$!
(cd "$work/web" && exec python3 -m http.server 5055 --bind 127.0.0.1 > /dev/null 2>&1) &
server=$!
trap 'kill $emulators $server 2>/dev/null || true' EXIT
until grep -q "All emulators ready" "$work/emulators.log"; do sleep 1; done
export OUT=$work
failed=0
for test in two_counters bills stock; do echo "== $test"; node "e2e/$test.mjs" || failed=1; done
echo "pictures of what failed: $work"
exit $failed

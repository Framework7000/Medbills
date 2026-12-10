#!/usr/bin/env bash
# Makes ONE file the owner downloads and runs on his Mac to push this
# session's unpushed commits (cloud sessions cannot push: see CLAUDE.md,
# "Push is blocked"). The commits travel inside the file.
#
#   scripts/make_push_script.sh /path/to/medbills-push-N.sh "what is in it"
#
# Then: send the file (SendUserFile) and tell him to run
#   bash ~/Downloads/medbills-push-N.sh
# Test it first on a throwaway bare remote (see CLAUDE.md).
set -euo pipefail
OUT="${1:?usage: make_push_script.sh OUT_FILE [title]}"
TITLE="${2:-update}"
BRANCH=claude/medbills-repo-t8ueeh
git fetch -q origin "$BRANCH"
PATCH="$(mktemp)"
git format-patch --binary --stdout "origin/$BRANCH..HEAD" > "$PATCH"
[ -s "$PATCH" ] || { echo "Nothing to push: HEAD is already on origin/$BRANCH." >&2; exit 1; }
{
  printf '#!/bin/bash\n# MedBills: %s\n# Chalao:  bash ~/Downloads/%s\n' "$TITLE" "$(basename "$OUT")"
  cat <<'BODY'
set -e
cd ~/MedbillsApp
echo "1/4 GitHub se taaza code..."
git am --abort 2>/dev/null || true
git pull
echo "2/4 update laga raha hoon..."
TMP=$(mktemp -d)
sed '1,/^__PATCH__$/d' "$0" > "$TMP/p.b64"
openssl base64 -d -A -in "$TMP/p.b64" -out "$TMP/update.patch"
git am "$TMP/update.patch"
echo "3/4 GitHub par bhej raha hoon..."
git push
echo "4/4 Ho gaya. Ab claude ko bol do: push ho gaya."
exit 0
__PATCH__
BODY
  openssl base64 -A -in "$PATCH"
  echo
} > "$OUT"
bash -n "$OUT"
echo "Wrote $OUT ($(wc -c < "$OUT") bytes, $(git rev-list --count "origin/$BRANCH..HEAD") commit(s))."

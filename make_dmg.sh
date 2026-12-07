#!/bin/zsh
# Build the app, then pack it into "Browser Choice.dmg" with an Applications link and the read-me.
set -e
cd "$(dirname "$0")"
./build.sh

STAGE="${TMPDIR:-/tmp}/BrowserChoiceDMG"
OUT="Browser Choice.dmg"
rm -rf "$STAGE"
mkdir -p "$STAGE"
ditto --norsrc ~/Applications/"Browser Choice.app" "$STAGE/Browser Choice.app"
ln -s /Applications "$STAGE/Applications"
cp "Packaging/Lisez-moi.txt" "$STAGE/Lisez-moi - Read me.txt"

rm -f "$OUT"
hdiutil create -volname "Browser Choice" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$OUT" >/dev/null
echo "OK: $(pwd)/$OUT"

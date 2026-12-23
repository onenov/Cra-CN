#!/bin/bash
# Check the single update feed with a local server and the vendored Sparkle.
# Nothing is downloaded and the real Cra's settings are never touched (the stand-ins have their own bundle id).
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
DIR="$(mktemp -d /tmp/cra-channels.XXXXXX)"
DOMAIN=dk.kildahl.cra.feedcheck
PORT=$((20000 + RANDOM % 20000))
SERVER=""
cleanup() {
  if [ -n "$SERVER" ]; then kill "$SERVER" 2>/dev/null; wait "$SERVER" 2>/dev/null || true; fi
  defaults delete "$DOMAIN" >/dev/null 2>&1 || true
  rm -rf "$DIR"
}
trap cleanup EXIT

# CI checks out no vendor/: the pinned Sparkle comes down here (a few MB, checked against its hash).
scripts/fetch-sparkle.sh >/dev/null
xcrun swiftc -swift-version 5 Tests/UpdateFeedCheck.swift -F vendor/sparkle -framework Sparkle \
  -Xlinker -rpath -Xlinker "$ROOT/vendor/sparkle" -o "$DIR/feedcheck" 2>&1 | grep -v warning || true
mkdir -p "$DIR/feed"
cp Tests/Fixtures/Appcast/newest.xml "$DIR/feed/appcast.xml"
(cd "$DIR/feed" && exec python3 -I -m http.server "$PORT" --bind 127.0.0.1 >/dev/null 2>&1) &
SERVER=$!
for _ in $(seq 50); do curl -fs "http://127.0.0.1:$PORT/appcast.xml" >/dev/null 2>&1 && break; sleep 0.1; done

FAILED=0
# expect <version> <build> <feed> <expected> <why>
expect() {
  local app="$DIR/stub-$1-$3.app"
  mkdir -p "$app/Contents"
  cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$DOMAIN</string>
<key>CFBundleName</key><string>Cra</string>
<key>CFBundleShortVersionString</key><string>$1</string>
<key>CFBundleVersion</key><string>$2</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>SUFeedURL</key><string>http://127.0.0.1:$PORT/$3</string>
<key>SUPublicEDKey</key><string>$(/usr/libexec/PlistBuddy -c 'Print SUPublicEDKey' resources/Info.plist)</string>
<key>SUEnableAutomaticChecks</key><false/>
</dict></plist>
PLIST
  defaults delete "$DOMAIN" >/dev/null 2>&1 || true
  local got
  got="$("$DIR/feedcheck" "$app")"
  if [ "$got" = "$4" ]; then
    echo "ok: $5"
  else
    echo "FAILED: $5: expected '$4', got '$got'"
    FAILED=1
  fi
}

expect 0.1.43 202611131845 appcast.xml "FOUND 0.1.46 202611180000" "an older build receives the same release"
expect 0.1.45 202611161908 appcast.xml "FOUND 0.1.46 202611180000" "the previous release can upgrade"
expect 0.1.46 202611180000 appcast.xml "NONE" "the newest release is up to date"
expect 0.1.47 202611190000 appcast.xml "NONE" "a newer build never downgrades"
exit $FAILED

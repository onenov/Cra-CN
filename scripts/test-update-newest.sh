#!/bin/bash
# An update that waits for a restart gives way to a newer release (Discord, 30 Dec 2026: 1.0.5 updated to 1.0.6, then
# again to 1.0.8). The production SoftwareUpdater and the vendored Sparkle in a stand-in app (Tests/UpdateNewestTests.swift)
# that updates itself for real from a local feed, signed with a key made here. No window, no keychain, no real Cra.
#   scripts/test-update-newest.sh            all of them, side by side
#   scripts/test-update-newest.sh click      one
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
DIR="$(mktemp -d "${TMPDIR:-/tmp}/cra-update-newest.XXXXXX")"
PORT=$((20000 + RANDOM % 20000))
MODES=("${@:-}")
[ -n "${MODES[0]}" ] || MODES=(quiet click same offline lost found wake)
SERVER=""
cleanup() {
  if [ -n "$SERVER" ]; then kill "$SERVER" 2>/dev/null; wait "$SERVER" 2>/dev/null || true; fi
  for mode in "${MODES[@]}"; do
    pkill -f "$DIR/$mode/Swap.app/Contents/MacOS/Swap" 2>/dev/null || true
    defaults delete "dk.kildahl.cra.updatenewest.$mode" >/dev/null 2>&1 || true
    rm -rf "$HOME/Library/Caches/dk.kildahl.cra.updatenewest.$mode" "$HOME/Library/HTTPStorages/dk.kildahl.cra.updatenewest.$mode"
  done
  if [ -n "${CRA_TEST_LEAVE:-}" ]; then echo "Left in $DIR"; else rm -rf "$DIR"; fi
}
trap cleanup EXIT

scripts/fetch-sparkle.sh >/dev/null
source scripts/harness-cracore.sh
LIVE="$(printf '%s\n' "${CRACORE[@]}" | grep -m1 'live-')"
UPDATER="${CRA_UPDATER_SOURCE:-Sources/Cra/Services/SoftwareUpdater.swift}"  # another version, to see the tests fail on it
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} "${CRACORE[@]}" \
  -F vendor/sparkle -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  -Xlinker -rpath -Xlinker "$ROOT/vendor/sparkle" \
  Sources/Cra/Services/CraLog.swift Sources/Cra/Services/Scheduler.swift "$UPDATER" \
  Sources/Cra/Services/UpdatePrewarmer.swift Sources/Cra/Services/StagedUpdateFiles.swift \
  Tests/UpdateNewestTests.swift -o "$DIR/Swap"
PUBLIC="$("$DIR/Swap" sign "$DIR/key")"

# app <mode> <build> <folder>
app() {
  local app="$3/Swap.app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks"
  cp "$DIR/Swap" "$app/Contents/MacOS/Swap"
  # Nothing of the app is under ~/Documents: started by Sparkle it would wait there for macOS's privacy question.
  cp "$LIVE/libCraCore.dylib" "$app/Contents/Frameworks/"
  install_name_tool -delete_rpath "$LIVE" -delete_rpath "$ROOT/vendor/sparkle" "$app/Contents/MacOS/Swap" 2>/dev/null
  ditto "$ROOT/vendor/sparkle/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
  cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dk.kildahl.cra.updatenewest.$1</string>
<key>CFBundleName</key><string>Swap</string>
<key>CFBundleExecutable</key><string>Swap</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$2</string>
<key>CFBundleVersion</key><string>$2</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSBackgroundOnly</key><true/>
<key>SUFeedURL</key><string>http://127.0.0.1:$PORT/$1/feed/appcast.xml</string>
<key>SUPublicEDKey</key><string>$PUBLIC</string>
<key>SUEnableAutomaticChecks</key><true/>
<key>SUAutomaticallyUpdate</key><$([ "$1" = found ] && echo false || echo true)/>
</dict></plist>
PLIST
  codesign --force --deep --sign - "$app" 2>/dev/null
}

item() {  # item <mode> <build>
  cat <<XML
<item><title>$2</title><sparkle:version>$2</sparkle:version><sparkle:shortVersionString>$2</sparkle:shortVersionString>
<sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
<enclosure url="http://127.0.0.1:$PORT/$1/feed/$2.zip" type="application/octet-stream" length="$(stat -f %z "$DIR/$1/feed/$2.zip")" sparkle:edSignature="$("$DIR/Swap" sign "$DIR/key" "$DIR/$1/feed/$2.zip")"/></item>
XML
}

feed() {
  echo '<?xml version="1.0" encoding="utf-8"?><rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><title>Swap</title>'
  cat
  echo '</channel></rss>'
}

prepare() {
  local mode="$1" d="$DIR/$1" build
  mkdir -p "$d/feed"
  app "$mode" 1000 "$d"
  for build in 1001 1002; do
    app "$mode" "$build" "$d/$build"
    ditto -c -k --keepParent "$d/$build/Swap.app" "$d/feed/$build.zip"
    rm -rf "${d:?}/$build"
  done
  item "$mode" 1001 | feed > "$d/feed/appcast.xml"
  { item "$mode" 1002; item "$mode" 1001; } | feed > "$d/feed/next.xml"
  printf %s "$mode" > "$d/mode"
  defaults delete "dk.kildahl.cra.updatenewest.$mode" >/dev/null 2>&1 || true
}

# What each must report, in order, among its other lines; the last is the build in the app's place afterwards.
expected() {
  case "$1" in
    wake)    echo "waits 1001|restarts|dark wake|resumes automatic update|runs 1001|installed 1001" ;;
    quiet)   echo "waits 1001|warms 1001|waits 1002|1001 stopped|warmed 1002|installed 1002" ;;
    click)   echo "waits 1001|restarts|runs 1002|installed 1002" ;;
    same)    echo "waits 1001|restarts|runs 1001|installed 1001" ;;
    offline) echo "waits 1001|restarts|runs 1001|installed 1001" ;;
    lost)    echo "waits 1001|nothing waits|waits 1002|installed 1002" ;;
    found)   echo "found 1001|offers 1002|installed 1000" ;;
  esac
}

run() {
  local mode="$1" d="$DIR/$1" want build
  want="$(expected "$mode")"
  want="${want##*installed }"
  # From its own folder: under coverage the warm-up's programs, which get no environment, write default.profraw there.
  (cd "$d" && CRA_DATA_DIR="$d/data" "$d/Swap.app/Contents/MacOS/Swap" >"$d/out.txt" 2>&1) || true
  # Sparkle puts the update in place once the app has quit, and starts it again after a click.
  for _ in $(seq 150); do
    build="$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$d/Swap.app/Contents/Info.plist" 2>/dev/null || true)"
    if [ "$build" = "$want" ]; then
      case "$mode" in click|same|offline|wake) grep -q "^runs $want" "$d/report.txt" && break ;; *) break ;; esac
    fi
    sleep 0.1
  done
  echo "installed $build" >> "$d/report.txt"
}

check() {
  local mode="$1" d="$DIR/$1" step rest line
  local IFS='|'
  local steps=()
  read -r -a steps <<< "$(expected "$mode")"
  local i=0
  while IFS= read -r line; do
    if [ "$i" -lt "${#steps[@]}" ] && [ "$line" = "${steps[$i]}" ]; then i=$((i + 1)); fi
  done < "$d/report.txt"
  if [ "$i" = "${#steps[@]}" ] && ! { [ "$mode" = quiet ] || [ "$mode" = lost ]; } || { [ "$i" = "${#steps[@]}" ] && ! grep -q "^window" "$d/report.txt"; }; then
    echo "ok: $mode"
  else
    echo "FAILED: $mode: missing '${steps[$i]:-no window for an update nobody asked for}'. It reported:"
    sed 's/^/    /' "$d/report.txt"
    # Without the line that comes every second, which hid all the others.
    grep -v "automatic update waits: a test runs" "$d/out.txt" | tail -30 | sed 's/^/    | /'
    return 1
  fi
}

for mode in "${MODES[@]}"; do prepare "$mode" & done; wait
(cd "$DIR" && exec python3 -I -m http.server "$PORT" --bind 127.0.0.1 >"$DIR/server.log" 2>&1) &
SERVER=$!
for _ in $(seq 50); do curl -fs "http://127.0.0.1:$PORT/${MODES[0]}/feed/appcast.xml" >/dev/null 2>&1 && break; sleep 0.1; done
PIDS=()
for mode in "${MODES[@]}"; do run "$mode" & PIDS+=($!); done
wait "${PIDS[@]}"
FAILED=0
for mode in "${MODES[@]}"; do check "$mode" || FAILED=1; done
[ -z "${CRA_TEST_KEEP:-}" ] || cp "$DIR/Swap" "$CRA_TEST_KEEP/update-newest-tests"
exit $FAILED

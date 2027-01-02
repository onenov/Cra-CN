#!/bin/bash
# Measures one session of a Cra build on a local bench page (docs/speed.md), in a background copy
# with its own data folder, from outside the app. Two launches:
#   idle:    memory (phys_footprint over the process tree) at 1, 10 and 20 tabs, 3 minutes after the
#            20th ("settled"), and 30 s after closing back to 1; idle CPU and wakeups at 1 and 20 tabs.
#            No HitchMonitor here: its 4 ms ping alone is ~250 wakeups/s.
#   latency: new tab -> first contentful paint, tab switch -> shown (visibilitychange, then 2
#            requestAnimationFrame), each timed from the command's HitchMonitor mark.
#   procs:   20 tabs, then each process's footprint and --type (procs.txt), and again a minute later
#            (procs-later.txt: the GPU process lets go of hidden tabs' frames in between).
#   launch:  start -> "launch: opened" in cra.log, and three new windows, each -> its first page's first
#            contentful paint (timed from the newWindow command's HitchMonitor mark).
#
#   actions: a sidebar of 500 tabs in five spaces (big-sidebar.py): start -> window open, memory, and for every kind of thing
#            a user does ten times over (switch space, hide the sidebar, open the command bar, type in it, scroll the sidebar,
#            open a tab, close one) how long it holds the main thread (HitchMonitor) and the CPU time it takes.
#   feel:    the same sidebar, filmed from another process (scripts/outside/outside.swift) as each of those moves: from the
#            command to the first change on screen, and the share of the movement that waited for a late frame.
#   pages:   work.html: a page's own work, and a minute of 720p video at 60 frames a second (CPU, energy, dropped frames).
#   soak:    soak.sh, 12 rounds of ordinary use: how much memory each leaves behind.
#
#   scripts/perf/bench.sh build/Cra.app build/perf/<label>
#   MODES="idle latency" (default; also procs, launch, actions, feel, pages, soak)  IDLE=<seconds> (default 60)  BENCH_ENV="K=V ..." (passed to Cra)
#   BENCH_ARGS="--disable-features=X,Y" (Chromium switches on Cra's command line; Cra appends its own)
#
# Compare builds with scripts/perf/rounds.sh (interleaved), read with scripts/perf/report.py.
# Traps: test copies open on CRA_TEST_SCREEN; a display asleep or showing another Space gives their
# windows no frames, so `caffeinate -d` and a screen that is on. A switch never shown counts as
# missing in report.py's "switch n": rerun then.
set -uo pipefail
APP="$1"; ROOT_OUT="$2"; IDLE="${IDLE:-60}"
B="$(cd "$(dirname "$0")" && pwd)"
TOOLS="$B/../../build/perf"
mkdir -p "$TOOLS"
[ "$TOOLS/fp" -nt "$B/fp.swift" ] || xcrun swiftc -O "$B/fp.swift" -o "$TOOLS/fp" || exit 1
FP="$TOOLS/fp"
case " ${MODES:-} " in *" feel "*)
  O="$B/../outside/outside.swift"; [ "$TOOLS/outside" -nt "$O" ] || xcrun swiftc -O "$O" -o "$TOOLS/outside" || exit 1 ;;
esac

run() {
  local MODE="$1" OUT="$ROOT_OUT/$1"
  rm -rf "$OUT"; mkdir -p "$OUT"; : > "$OUT/marks.jsonl"; : > "$OUT/result.jsonl"
  local DATA; DATA="$(cd "$(mktemp -d /tmp/cra-bench.XXXXXX)" && pwd -P)"
  echo '{"hasSeenImportPrompt": true, "toolbarDefaultMigrated": true, "showToolbar": false, "disabledDefaultDeveloperHosts": ["127.0.0.1"]}' > "$DATA/settings.json"
  python3 -I -u "$B/server.py" "$B/pages" 0 "$OUT/marks.jsonl" > "$OUT/port" 2>"$OUT/server.err" &
  local SRV=$! PORT=""
  for _ in $(seq 50); do PORT=$(head -1 "$OUT/port"); [ -n "$PORT" ] && break; sleep 0.1; done
  local PAGE="http://127.0.0.1:$PORT/bench.html" CMD="$OUT/commands" HITCH=""
  : > "$CMD"
  case "$MODE" in latency | launch | actions) HITCH="$OUT/hitch.log" ;; esac
  case "$MODE" in actions | feel)
    python3 -I "$B/big-sidebar.py" "$PAGE" "$DATA/sidebar.json"
    # The sidebar shows, and nothing in it is archived for its age.
    echo '{"hasSeenImportPrompt": true, "toolbarDefaultMigrated": true, "showToolbar": false, "autoArchiveEnabled": false, "disabledDefaultDeveloperHosts": ["127.0.0.1"]}' > "$DATA/settings.json" ;;
  esac
  python3 -I -c 'import time; print(time.time() * 1000)' > "$OUT/t0"
  env CRA_DATA_DIR="$DATA" CRA_COMMAND_FILE="$CMD" CRA_HITCH_LOG="$HITCH" CRA_TEST_BACKGROUND=1 ${BENCH_ENV:-} \
    "$APP/Contents/MacOS/Cra" -ApplePersistenceIgnoreState YES --disable-backgrounding-occluded-windows --mute-audio ${BENCH_ARGS:-} \
    > "$OUT/stdout.log" 2>&1 &
  local PID=$!
  for _ in $(seq 150); do grep -q "pid $PID reads commands" "$DATA"/cra*.log 2>/dev/null && break; sleep 0.2; done
  python3 -I -c 'import time; print(time.time() - time.clock_gettime(time.CLOCK_UPTIME_RAW))' > "$OUT/clock-offset"
  send() { printf '%s\n' "$1" >> "$CMD"; }
  snap() { echo "{\"at\":\"$1\",\"t\":$(python3 -I -c 'import time;print(time.time())'),\"m\":$("$FP" $PID)}" >> "$OUT/result.jsonl"; }
  # watch <name> <seconds>: a reading every five seconds, which report.py compares one with the next.
  watch() { local i; for i in $(seq 0 $(($2 / 5))); do [ "$i" = 0 ] || sleep 5; snap "$1-$i"; done; }
  if [ "$MODE" = idle ]; then
    send "cra://open?url=$PAGE?n=1"; sleep 30; snap mem1
    watch idle1 "$IDLE"
    for i in $(seq 2 10); do send "cra://open?url=$PAGE?n=$i"; sleep 1.5; done; sleep 10; snap mem10
    for i in $(seq 11 20); do send "cra://open?url=$PAGE?n=$i"; sleep 1.5; done; sleep 15; snap mem20
    watch idle20 "$IDLE"
    sleep 150; snap mem20settled; "$B/procs.sh" "$FP" $PID > "$OUT/procs20.txt"
    for i in $(seq 1 19); do send "cra://action/closeTab"; sleep 0.4; done; sleep 30; snap memback1
  elif [ "$MODE" = procs ]; then
    for i in $(seq 1 20); do send "cra://open?url=$PAGE?n=$i"; sleep 1.5; done; sleep 20
    "$B/procs.sh" "$FP" $PID > "$OUT/procs.txt"
    R=$(awk '/--type=renderer/ {print $4; exit}' "$OUT/procs.txt"); [ -n "$R" ] && vmmap --summary "$R" > "$OUT/renderer-vmmap.txt" 2>/dev/null
    send "cra://debug?freezingState=1"; sleep 60
    "$B/procs.sh" "$FP" $PID > "$OUT/procs-later.txt"
  elif [ "$MODE" = launch ]; then
    send "cra://open?url=$PAGE?n=1"; sleep 5
    for w in 1 2 3; do send "cra://action/newWindow"; send "cra://open?url=$PAGE?n=w$w"; sleep 4; done
  elif [ "$MODE" = actions ]; then
    send "cra://open?url=$PAGE?n=1"; sleep 20; snap mem500
    # part <name> <seconds between> <times> <command>...: the commands in turn, that many times, between two readings.
    part() {
      local name="$1" pause="$2" times="$3"; shift 3
      snap "$name-start"
      for i in $(seq "$times"); do for c in "$@"; do send "${c//%n/$name$i}"; sleep "$pause"; done; done
      snap "$name-end"; sleep 2
    }
    # Every space and the command bar once, unmeasured: the first time makes what the later ones reuse.
    for i in 1 2 3 4 5; do send cra://action/nextSpace; sleep 1; done
    send cra://action/newTab; sleep 1; send cra://dismiss; sleep 2
    part space 1 10 cra://action/nextSpace
    part sidebar 1 10 cra://action/toggleSidebar
    part bar 0.8 10 cra://action/newTab cra://dismiss
    send cra://action/newTab; sleep 1
    part key 0.25 5 "cra://commandbar?query=s" "cra://commandbar?query=sa" "cra://commandbar?query=sav" "cra://commandbar?query=save" "cra://commandbar?query=saved"
    send cra://dismiss; sleep 1
    part scroll 1 5 "cra://debug?scroll=-30,30,120,500" "cra://debug?scroll=30,30,120,500"
    part open 1.5 10 "cra://open?url=$PAGE?n=%n"
    part close 1 10 cra://action/closeTab
  elif [ "$MODE" = feel ]; then
    send "cra://open?url=$PAGE?n=1"; sleep 15
    for i in 1 2 3 4 5; do send cra://action/nextSpace; sleep 1; done
    send cra://action/newTab; sleep 1; send cra://dismiss; sleep 2
    # film <name> <seconds> <command> [<command that puts it back>]
    film() {
      for i in 1 2 3 4 5 6; do
        "$TOOLS/outside" film $PID "$2" "$OUT/$1-$i.json" "$CMD" "$3" >> "$OUT/films.log" 2>&1
        [ -z "${4:-}" ] || { send "$4"; sleep 1; }
      done
    }
    film space 1.2 cra://action/nextSpace
    film swipe 1.2 "cra://debug?swipe=-14,22"
    film sidebar 1 cra://action/toggleSidebar
    film bar 0.8 cra://action/newTab cra://dismiss
    send cra://action/newTab; sleep 1; film key 0.6 "cra://commandbar?query=saved" "cra://commandbar?query="; send cra://dismiss; sleep 1
    film library 1 cra://action/openLibrary cra://action/openLibrary
    film scroll 1 "cra://debug?scroll=-30,30,120,500" "cra://debug?scroll=30,30,120,500"
  elif [ "$MODE" = pages ]; then
    send "cra://open?url=http://127.0.0.1:$PORT/work.html?do=work"; sleep 12
    send "cra://open?url=http://127.0.0.1:$PORT/work.html?do=video"; sleep 8
    watch video "${VIDEO:-60}"
  else
    send "cra://open?url=$PAGE?n=1"; sleep 5
    for i in $(seq 2 20); do send "cra://open?url=$PAGE?n=$i"; sleep 1.5; done; sleep 5
    for i in $(seq 1 16); do send "cra://action/nextTab"; sleep 1.2; done
    sleep 2
  fi
  send "cra://debug?quit=1"; for _ in $(seq 100); do kill -0 $PID 2>/dev/null || break; sleep 0.2; done
  kill -KILL $PID 2>/dev/null; kill $SRV 2>/dev/null; wait $SRV 2>/dev/null
  cp "$DATA"/cra*.log "$OUT/" 2>/dev/null; rm -rf "$DATA"
}
for m in ${MODES:-idle latency}; do
  if [ "$m" = soak ]; then ROUNDS="${ROUNDS:-12}" EVERY="${EVERY:-4}" IDLE=5 "$B/soak.sh" "$APP" "$ROOT_OUT/soak"; else run "$m"; fi
done
echo "done $ROOT_OUT"

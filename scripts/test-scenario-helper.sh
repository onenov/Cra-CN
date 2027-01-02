#!/bin/bash
# scripts/scenario-helper.sh: a scenario's helper (click, cover, compare-png...) compiles once per source and command
# into build/scenario-helpers and is cloned into the scenario's folder, which scenario.sh empties on every run.
set -euo pipefail
cd "$(dirname "$0")/.."
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fail() { echo "scenario helper: $*" >&2; exit 1; }
ROOT="$T/root"
mkdir -p "$ROOT/src" "$T/bin"
# A compiler that counts its runs and writes a program printing its source's first line.
cat > "$T/bin/cc" <<'CC'
#!/bin/bash
echo run >> "$CC_COUNT"
src="" out=""
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift 2 ;; *) src="$1"; shift ;; esac; done
printf '#!/bin/bash\necho "%s"\n' "$(head -1 "$src")" > "$out"
chmod +x "$out"
CC
chmod +x "$T/bin/cc"
export CC_COUNT="$T/count"
echo one > "$ROOT/src/h.c"
source scripts/scenario-helper.sh
runs() { wc -l < "$CC_COUNT" | tr -d ' '; }
OUT="$T/out1"; mkdir -p "$OUT"
helper h h-build.log "$ROOT/src/h.c" "$T/bin/cc" -O || fail "the first build failed: $(cat "$OUT/h-build.log")"
[ "$("$OUT/h")" = one ] && [ "$(runs)" = 1 ] || fail "the first build didn't give a working helper"
OUT="$T/out2"; mkdir -p "$OUT"
helper h h-build.log "$ROOT/src/h.c" "$T/bin/cc" -O
[ "$("$OUT/h")" = one ] && [ "$(runs)" = 1 ] || fail "another scenario's folder compiled the same helper again ($(runs) runs)"
echo two > "$ROOT/src/h.c"
OUT="$T/out3"; mkdir -p "$OUT"
helper h h-build.log "$ROOT/src/h.c" "$T/bin/cc" -O
[ "$("$OUT/h")" = two ] && [ "$(runs)" = 2 ] || fail "a changed source didn't compile again"
OUT="$T/out4"; mkdir -p "$OUT"
helper h h-build.log "$ROOT/src/h.c" "$T/bin/cc" -O -g
[ "$(runs)" = 3 ] || fail "another compile command used the same helper"
printf '#!/bin/bash\necho broken >&2; exit 1\n' > "$T/bin/bad"; chmod +x "$T/bin/bad"
OUT="$T/out5"; mkdir -p "$OUT"
! helper h h-build.log "$ROOT/src/h.c" "$T/bin/bad" || fail "a failed compile gave a helper"
[ ! -e "$OUT/h" ] && grep -q broken "$OUT/h-build.log" || fail "a failed compile left no log or left a helper"
[ -z "$(ls -A "$ROOT/build/scenario-helpers" | grep '^\.')" ] || fail "a failed compile left a temporary file"
hole="film a: this film leaps from 0.1 (0 beside it) to 0.9 (0) of the way in 92 ms: the Mac was too busy to film, or the app hung"
films_with_holes "$hole" "$hole" || fail "films with a hole aren't taken again"
films_with_holes "$hole" "film c: nothing read (no film: macOS's screen recording gave no answer in 61 s)" || fail "a film macOS never gave isn't taken again"
films_with_holes "film d: it takes 1.50 times as long: 300 ms, was 200 [a damaged film: 13 pictures, the recorded one has 20 in that time]" || fail "a damaged film isn't taken again"
! films_with_holes "film c: nothing read (no window)" || fail "a window that isn't there runs again"
! films_with_holes || fail "a run with nothing wrong runs again"
! films_with_holes "$hole" "film b: it takes 2.00 times as long: 300 ms, was 150" || fail "a slower movement beside a hole runs again"
! films_with_holes "film a: the reference leaps from 0.1 to 0.9" || fail "a reference with a hole runs again"
! films_with_holes "motions: not started: X" || fail "a missing animation runs again"
mkdir -p "$T/away" "$T/front" "$T/none"
printf '%s\n' '2027-01-01 14:19:36.766 launch shimmer: main0 not on screen, none' > "$T/away/cra.log"
printf '%s\n' '2027-01-01 14:19:36.766 launch shimmer: main0 plays over 1200x800, 0.40 s, top=1' > "$T/front/cra.log"
still="motions: not started: NSView position.y 400 ms keyframes 25 linear" card="no log line matching: tab hover card one: 168x91"
another_space "$T/away" "$still" "$card" || fail "a run behind another Space isn't taken again"
! another_space "$T/front" "$still" || fail "a run on the Space in front is taken for one behind another"
! another_space "$T/none" "$still" || fail "a run without a log is taken for one behind another Space"
! another_space "$T/away" || fail "a run with nothing wrong is taken again"
for own in "crash report Cra-2027-01-01-141936.ips" "Cra ended on signal 11 (a crash; while quitting unless reported above)" \
  "Cra did not quit within 20 s" "1 fault line(s) in cra.log (faults.txt)" "Cra uses 1700 MB, budget 1500 MB"; do
  ! another_space "$T/away" "$still" "$own" || fail "\"$own\" behind another Space is taken again, and could be lost"
done
echo "scenario helper: compiles once per source and command, clones into each scenario's folder, fails cleanly"

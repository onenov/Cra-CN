# Sourced by scripts/scenario.sh. helper <name> <log> <source> <compiler and flags...> puts a working $OUT/<name>, built
# from <source>, and returns non-zero (the compiler's output in $OUT/<log>) when it doesn't build.
#
# scenario.sh empties each scenario's $OUT on every run, so every scenario that clicks, covers its window or compares a
# snapshot compiled those helpers again (compare-png's swiftc -O for each of the 21 snapshot scenarios, in both of the
# nightly's backdrops). One build per source and command is kept in $ROOT/build/scenario-helpers and cloned in. Lanes
# run scenarios side by side, so a build goes to a temporary name and is renamed into place.
helper() {
  local name="$1" log="$2" source="$3"
  shift 3
  [ -x "$OUT/$name" ] && return 0
  local dir="$ROOT/build/scenario-helpers" key tmp
  key="$( { cat "$source"; printf '%s\n' "$@"; } | shasum | cut -c1-16)"
  if [ ! -x "$dir/$name-$key" ]; then
    mkdir -p "$dir"
    tmp="$dir/.$name-$key.$$"
    if "$@" "$source" -o "$tmp" 2>"$OUT/$log" && [ -x "$tmp" ]; then
      mv -f "$tmp" "$dir/$name-$key"
    else
      rm -f "$tmp"
      return 1
    fi
  fi
  cp -c "$dir/$name-$key" "$OUT/$name" 2>/dev/null || cp "$dir/$name-$key" "$OUT/$name"
}

# films_with_holes <problem>...: whether a run failed only because films have a hole: 60 ms and more without a picture while
# the window moved (outside.swift's "this film leaps"). Such a film can't say how it moved, so scenario.sh runs again.
films_with_holes() {
  [ $# -gt 0 ] || return 1
  local p
  for p in "$@"; do
    [[ "$p" == "film "*": this film leaps from "* || "$p" == "film "*" [a damaged film: "*"]" || "$p" == "film "*": nothing read (no film: macOS's "* ]] || return 1
  done
}

# another_space <folder with cra.log> <problem>...: whether a run failed only as one does that started while another macOS
# Space was in front (an app in full screen). Cra's launch shimmer then says it had no window on screen to play over, an
# animation isn't started and a readout of something on screen doesn't come. Any other problem is Cra's own, a crash most of all.
another_space() {
  local folder="$1" p
  shift
  [ $# -gt 0 ] || return 1
  for p in "$@"; do
    [[ "$p" == "motions: not started: "* || "$p" == "no log line matching: "* ]] || return 1
  done
  grep -qsE 'launch shimmer: main[0-9]+ not on screen, none$' "$folder"/cra*.log
}

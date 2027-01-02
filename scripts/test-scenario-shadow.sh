#!/bin/bash
# scripts/scenario-shadow.sh: on which macOS a scenario's copy follows macOS 26's window shadow.
set -u
cd "$(dirname "$0")/.."
source scripts/scenario-shadow.sh
fails=0 checks=0
follows() {
  checks=$((checks + 1))
  local got
  got="$(shadow_macos "$1")"
  [ "$got" = "$2" ] || { echo "✗ macOS $1 → [$got], expected [$2]"; fails=$((fails + 1)); }
}
# GitHub's Macs (27.0.1), and the rest of the versions that keep the system's shadow (WindowShadowTests has the rule).
for v in 27 27.0 27.0.1 27.1 27.1.2 27.2 27.2.1; do follows "$v" 26; done
# These draw it themselves, or are another version that only starts alike.
for v in 15.8.5 26.0 26.7.5 27.3 27.3.1 27.10 27.20 28.0 28.1; do follows "$v" ""; done
[ "$fails" -eq 0 ] && echo "Scenario shadow: $checks checks passed" || { echo "Scenario shadow: $fails of $checks failed"; exit 1; }

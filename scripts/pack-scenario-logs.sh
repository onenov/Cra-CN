#!/bin/bash
# Packs build/scenarios (each scenario's logs, pictures and crash reports) into build/scenario-logs.tar.gz for CI to keep.
# GitHub's artifact upload refuses the whole folder over one file name with a ? in it, and scenarios keep what a page
# posted under its address (posts/passkey?got=…): the Nightly's jobs that failed lost their logs (30 Dec 2026).
set -euo pipefail
cd "${1:-$(dirname "$0")/..}"
[ -d build/scenarios ] || { echo "no scenario logs to keep"; exit 0; }
# A scenario's own copy of the app (app/Cra.app) is the build the jobs share, 250 MB of it packed.
tar -czf build/scenario-logs.tar.gz --exclude 'app/Cra.app' -C build scenarios
echo "scenario logs: $(du -h build/scenario-logs.tar.gz | cut -f1)"

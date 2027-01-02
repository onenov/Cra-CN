#!/bin/bash
# CraCore's recorded behaviour (Packages/CraCore/Tests/Cases/README.md): asks today's CraCore every case and fails when
# an answer differs. CRA_CASES_RECORD=1 writes today's answers into the cases instead.
#   scripts/test-core-cases.sh [name ...]    only functions or files whose name starts so
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/harness-cracore.sh
# The folder harness-cracore.sh built CraCore into, from its own swiftc line.
LIBRARY=""
for ((i = 0; i < ${#CRACORE[@]}; i++)); do
  if [ "${CRACORE[$i]}" = "-I" ]; then LIBRARY="${CRACORE[$((i + 1))]}"; fi
done
exec python3 -I scripts/core-cases.py check --library "$LIBRARY" "$@"

#!/bin/bash
# The log of animations a scenario starts (Sources/Cra/Perf/MotionLog.swift) and what goes into it: Core Animation's, SwiftUI's
# through withMotion and .motion, and Reduce Motion as a scenario sets it.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cra-motion-log.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} \
  Sources/Cra/Perf/MotionLog.swift Sources/Cra/UI/Design/Motion.swift Sources/Cra/UI/ReduceMotion.swift \
  Tests/MotionLogTests.swift -o "$TEST_DIR/motion-log-tests"
CRA_MOTION_LOG="$TEST_DIR/motions.log" "$TEST_DIR/motion-log-tests"
[ -z "${CRA_TEST_KEEP:-}" ] || cp "$TEST_DIR/motion-log-tests" "$CRA_TEST_KEEP/"

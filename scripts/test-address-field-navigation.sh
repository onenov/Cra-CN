#!/bin/bash
# Home/End and macOS line/document navigation shortcuts in AddressInputField / AddressFieldEditor / CommandFieldEditor:
# real AppKit field editors, off-screen NSWindow, conflicting NSMenu items, real NSEvent.keyEvent, no Chromium.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cra-address-field-navigation.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} \
  "${CRACORE[@]}" \
  Sources/Cra/UI/AddressFieldEditor.swift \
  Sources/Cra/UI/AddressInputField.swift \
  Sources/Cra/UI/CommandBar/CommandFieldEditor.swift \
  Tests/AddressFieldNavigationTests.swift \
  -o "$TEST_DIR/address-field-navigation-tests"
"$TEST_DIR/address-field-navigation-tests"
[ -z "${CRA_TEST_KEEP:-}" ] || cp "$TEST_DIR/address-field-navigation-tests" "$CRA_TEST_KEEP/"

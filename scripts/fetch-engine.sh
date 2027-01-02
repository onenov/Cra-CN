#!/bin/bash
# Downloads the pinned engine (Chrome's framework with Cra's layer and patches, built by
# scripts/build-chromium.sh and published by scripts/publish-engine.sh) into vendor/engine
# (ENGINE_DIR overrides; scripts/build.sh puts the other CPU's in vendor/engine-<arch>). Safe to re-run;
# skips what is already there. docs/chromium-engine.md says what the engine is.
set -euo pipefail
cd "$(dirname "$0")/.."

RELEASE_BY_HAND="${ENGINE_VERSION:-}${ENGINE_RELEASE:-}"
ENGINE_VERSION="${ENGINE_VERSION:-159.0.8154.113}"
# Bump the suffix when the build changes but the Chrome version does not.
ENGINE_RELEASE="${ENGINE_RELEASE:-engine-${ENGINE_VERSION}-47}"
# The SHA-256 of each file of that release, which scripts/publish-engine.sh writes here: a file changed on GitHub
# afterwards isn't used. Another release or address (ENGINE_RELEASE, ENGINE_URL) has none here: ENGINE_SHA256 gives it.
PINNED_RELEASE="engine-159.0.8154.113-47"
SHA256_arm64="62da9563e5d5dd0a02e7a65dd0e90ddec980f9c56d2b195c66e6af90b3f9199e"
SHA256_x64="4167772624fd405a7964da1043275e3c50ed8e5f3045fb1e5be4693173ecbdc1"
CPU="${ENGINE_CPU:-$([ "$(uname -m)" = arm64 ] && echo arm64 || echo x64)}"
DIR="${ENGINE_DIR:-vendor/engine}"
URL="${ENGINE_URL:-https://github.com/crabrowser/cra/releases/download/${ENGINE_RELEASE}/cra_framework_${CPU}.tar.xz}"

SHA256="${ENGINE_SHA256:-}"
if [ -z "$SHA256" ] && [ -z "${ENGINE_URL:-}" ]; then
  if [ "$ENGINE_RELEASE" = "$PINNED_RELEASE" ]; then
    pinned="SHA256_$CPU"
    SHA256="${!pinned}"
  fi
  # A new release goes in with its fingerprints, or not at all; only a name given by hand does without.
  if [ -z "$SHA256" ] && [ -z "$RELEASE_BY_HAND" ]; then
    echo "scripts/fetch-engine.sh has no SHA-256 for $ENGINE_RELEASE ($CPU); scripts/publish-engine.sh writes it" >&2
    exit 1
  fi
fi

# An engine checked by hand is known by its hash too: another archive at the same address is another engine.
SOURCE="$URL${ENGINE_SHA256:+ sha256:$ENGINE_SHA256}"
if [ -d "$DIR/Cra Framework.framework" ] && [ "$(cat "$DIR/.cra-source" 2>/dev/null)" = "$SOURCE" ]; then
  exit 0
fi
echo "Downloading the engine ${ENGINE_RELEASE} (${CPU})..."
rm -rf "$DIR-download"
mkdir -p "$DIR-download"
python3 scripts/download-release.py "$URL" "$DIR-download/engine.tar.xz" $SHA256 || {
  echo "The $CPU engine was not installed." >&2
  exit 1
}
tar -xJf "$DIR-download/engine.tar.xz" -C "$DIR-download"
[ -d "$DIR-download/Cra Framework.framework" ] || { echo "No Cra Framework.framework in $URL" >&2; exit 1; }
rm -rf "$DIR"
mkdir -p "$DIR"
mv "$DIR-download/Cra Framework.framework" "$DIR/"
rm -rf "$DIR-download"
echo "$SOURCE" > "$DIR/.cra-source"

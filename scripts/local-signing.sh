#!/bin/bash
# Sourced from the repository root. Only this checkout's local Git config can
# opt in to the maintainer's signing setup. Never guess a keychain identity.
[ -e .git ] || return 0
signing_root="$(git config --local --path --get cra.signingRoot)" || {
  [ "$?" -eq 1 ] && return 0  # No local signing setup in this clone.
  echo 'Could not read the local signing configuration' >&2
  exit 1
}
[[ "$signing_root" = /* ]] || { echo 'cra.signingRoot must be an absolute path' >&2; exit 1; }
export BROWSER_ROOT="$signing_root"
unset signing_root
source "$BROWSER_ROOT/发布/cra-signing.sh" || exit 1
: "${CRA_SIGN_IDENTITY:?Missing local signing identity}"
: "${CRA_PROVISIONING_PROFILE:?Missing local provisioning profile}"

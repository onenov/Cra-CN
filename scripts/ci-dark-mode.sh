#!/bin/bash
# Puts GitHub's Mac in dark mode, for the Nightly's scenarios: they were written on Macs in dark mode, and the colours they
# expect are other ones in light. Writing AppleInterfaceStyle alone changes nothing: the window server holds the setting
# (31 Dec 2026). System Settings asks it the same way. With --check it only says what the Mac is in; it changes no one's Mac
# but GitHub's.
set -euo pipefail
WORK="$(mktemp -d "${TMPDIR:-/tmp}/cra-dark.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
cat > "$WORK/dark.c" <<'C'
#include <dlfcn.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
int main(int argc, char **argv) {
    void *skylight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW);
    bool (*get)(void) = skylight ? dlsym(skylight, "SLSGetAppearanceThemeLegacy") : NULL;
    void (*set)(bool) = skylight ? dlsym(skylight, "SLSSetAppearanceThemeLegacy") : NULL;
    if (!get || !set) { fprintf(stderr, "this macOS has no such call\n"); return 1; }
    if (argc > 1 && !strcmp(argv[1], "set")) set(true);
    puts(get() ? "dark" : "light");
    return 0;
}
C
xcrun clang -o "$WORK/dark" "$WORK/dark.c"
if [ "${1:-}" = --check ]; then "$WORK/dark"; exit; fi
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "only on GitHub's Macs; --check says what this one is in" >&2; exit 2; }
"$WORK/dark" set
[ "$("$WORK/dark")" = dark ] || { echo "the Mac is still in light mode" >&2; exit 1; }

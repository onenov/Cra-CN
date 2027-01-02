#!/usr/bin/env python3
"""The animations a scenario starts, held to the ones it is known to start (Tests/Motions/<scenario>.txt, docs/testing.md).

  scripts/motions.py check <reference> <log>     each line of the reference is in what the app logged (CRA_MOTION_LOG); one
                                                 that isn't is an animation that went, or has another time or curve: exits 1
  scripts/motions.py record <reference> <log>    a new reference. One that is there keeps only what this run started too:
                                                 record a scenario a few times and what comes and goes falls out
  scripts/motions.py new <reference> <log>       a new reference in place of the one there, when Cra's animations changed

An animation the reference doesn't have is no failure: an added one is a new feature's, whose own scenario records it.
"""
from pathlib import Path
import re
import sys

VALUES = re.compile(r" (-?[0-9.]+)→(-?[0-9.]+)(?= )")


# Views AppKit makes for itself (a title bar, a scroll view's edges, a text field's caret) and the fades of its overlay
# scrollers: their animations are macOS's, and 27 has others than 26. A caret blinks only in a window that has the keys. A
# table's plain rows are moved by AppKit when their height changes, if the table had time to lay them out before it did.
APPKITS = re.compile(r"^(_NS|_Tt\w*6AppKit|NSTitlebar|NSTableRowView |NSScrollPocket|NSTextInsertionIndicator |\w+ overlayScroller(Knob|Track)Alpha )")

# The loading bar pulses for as long as a page loads and fades from where the pulse is, so its start is the page's, not
# Cra's. What it fades to, its time and its curve still count.
PULSING = re.compile(r"^(LoadingIndicatorView opacity) [-0-9.]+→(?=0\.00 )")

# Tidy Tab Titles' sparks: each lives a random time (TabRowView.sparkles), another one every run.
RANDOM = re.compile(r"^CALayer opacity \d+ ms keyframes 5 linear$")

# Which of its ways the loading bar goes away (a pill's 200 ms, the sweep's 300) and whether ↻ turns into ✕ (it does half a
# second into a load, RefreshButton.stopDelay) is how fast the page came, so they count only where a scenario decides that.
SLOW_LOADS = {"LoadingIndicatorView ": {"toolbar-colour-dark-loading", "refresh-button-arc"},
              "NSImageView group 150 ms: ": {"toolbar-colour-dark-loading", "refresh-button-arc", "refresh-swap-ease-out"},
              # The bar fades to the colour the page reports if it already showed another: a quick page's is there first.
              "PaneToolbarView backgroundColor 180 ms ": {"toolbar-colour-dark-loading"}}

# And what one scenario leaves to chance that others decide.
PEEKS = {"peek-opens-with-bounce", "peek-site-controls-boosts", "peek-sidebar-address-expand"}
CHANCES = {
    # window.open()'s Peek has no address until the engine says so: the sidebar's field shows its magnifier for that moment,
    # or never.
    "SidebarURLPill opacity 0.40→1.00 80 ms ": PEEKS,
    "SidebarURLPill transform.translation.x 110 ms ": PEEKS,
    # The toast for the original bumps the one for the translation, if that is still up: it goes 4.85 s after a translation
    # that takes about seven of the nine and a half waited for.
    "ToastView transform.scale 210 ms ": {"translate-first-part-at-once"},
}


def by_chance(line, scenario):
    """Whether it starts or not hangs on how fast a page, the engine or the Mac is, which this scenario doesn't decide."""
    # A private type's name has its file's number and its own length before it.
    line = re.sub(r"^_TtC\w+?P\d+_[0-9A-F]{32}\d+", "", line)
    return (any(line.startswith(start) and scenario not in own for start, own in SLOW_LOADS.items())
            or any(line.startswith(start) and scenario in those for start, those in CHANCES.items()))


def started(text):
    return {PULSING.sub(r"\1 *→", line) for line in text.splitlines()
            if line and not line.startswith("#") and not APPKITS.match(line) and not RANDOM.match(line)}


def alike(line, logged):
    """What this run started that is the same animation: the same words, times and curve, its from and to values within
    0.05. One that starts from where another has got to starts a hundredth off, by the frame it falls on."""
    def parts(l):
        values = VALUES.search(l)
        return VALUES.sub("", l, count=1), [float(v) for v in values.groups()] if values else []
    words, values = parts(line)
    for l in logged:
        w, v = parts(l)
        if w == words and len(v) == len(values) and all(abs(a - b) <= 0.05 for a, b in zip(v, values)):
            return True
    return False


def nearest(line, logged):
    """What now moves the same thing: the logged lines with the same owner and key path."""
    head = line.split(" ms ")[0].rsplit(" ", 1)[0]
    return sorted(l for l in logged if l.split(" ms ")[0].rsplit(" ", 1)[0] == head)


def main(argv):
    if len(argv) != 4 or argv[1] not in ("check", "record", "new"):
        sys.exit(__doc__)
    reference, log = Path(argv[2]), Path(argv[3])
    logged = started(log.read_text()) if log.is_file() else set()
    if argv[1] != "check":
        kept = {l for l in logged if not by_chance(l, reference.stem)}
        if argv[1] == "record" and reference.is_file():
            kept = {l for l in started(reference.read_text()) if alike(l, logged)}
        if not kept:
            sys.exit("no animation started")
        reference.parent.mkdir(parents=True, exist_ok=True)
        reference.write_text("\n".join(sorted(kept)) + "\n")
        print(f"{len(kept)} animations")
        return 0
    missing = sorted(l for l in started(reference.read_text()) if not alike(l, logged))
    for line in missing:
        now = nearest(line, logged)
        print(f"not started: {line}" + (f"; now {'; '.join(now[:3])}" if now else ""))
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

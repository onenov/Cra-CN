#!/usr/bin/env python3
"""Is this build slower than the one the baseline was measured with? (docs/speed.md)

  scripts/perf/slower.py measure <Cra.app> <out dir> [rounds]     bench.sh's modes, that many times (default 3), on a Mac
                                                                  nobody uses: refuses one that is busy or in use
  scripts/perf/slower.py save <baseline.json> <Cra.app> <run dir>…    what those runs measured, with the Mac they ran on
  scripts/perf/slower.py check <baseline.json> <Cra.app> <run dir>…   one line a row; exits 1 when one is slower, or was
                                                                      measured for the baseline and isn't in these runs
  scripts/perf/slower.py judge <baseline.json> <its Cra.app> <new Cra.app> <out dir> [rounds]
                                                                  the answer: measures the new build and checks it, then
                                                                  measures what looks slower again, the two builds in turn.
                                                                  Only what is slower both times counts. MODES="launch"
                                                                  keeps to some of the bench

A row is slower when every new run is worse than every baseline run and the median is worse by more than 10 % (and more than
a floor per unit, under which nobody could tell). Overlapping runs are noise. A baseline only speaks for the same model of
Mac on the same macOS.
"""
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import re
import statistics as st
import subprocess
import sys

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("report", HERE / "report.py")
report = importlib.util.module_from_spec(spec)
spec.loader.exec_module(report)

SHARE = 0.10
FLOORS = {"ms": 8, "MB": 10, "%": 0.3, "/s": 5, "mW": 30, "MB a minute": 2, "MB a round": 1}
# By row, where its unit's floor isn't the one: a film sees a frame more or less, and a share of a movement is coarser than CPU.
ROW_FLOORS = ((", late frames (%)", 8), (", first change (ms)", 17), ("page: video, CPU (%)", 2), ("page: video frames shown (/s)", 2))
MORE_IS_BETTER = {"tab switches shown (of 16)", "page: video frames shown (/s)"}


# The part of the bench (bench.sh's MODES) a row is measured in.
MODES = {"idle": ("memory ", "idle "), "latency": ("tab switch", "new tab "), "launch": ("start ", "new window "),
         "actions": ("500 tabs: ",), "feel": ("on screen: ",), "pages": ("page: ",), "soak": ("long use: ",)}


def mode_of(row):
    return next((m for m, starts in MODES.items() if row.startswith(starts)), None)


def floor(row):
    for words, least in ROW_FLOORS:
        if row.endswith(words):
            return least
    unit = re.search(r"\(([^()]*)\)$", row)
    return FLOORS.get(unit.group(1), 0) if unit else 0


def verdict(row, base, new):
    """"slower", "faster" or "same" for the runs of one row."""
    sign = -1 if row in MORE_IS_BETTER else 1
    b, n = [sign * v for v in base], [sign * v for v in new]
    by = st.median(n) - st.median(b)
    least = max(abs(st.median(b)) * SHARE, floor(row))
    if by > least and min(n) > max(b):
        return "slower"
    if -by > least and max(n) < min(b):
        return "faster"
    return "same"


def compare(base, new):
    """(lines to print, whether anything is slower or missing)"""
    lines, bad = [], False
    for row, b in base.items():
        n = new.get(row)
        if not n:
            lines.append(f"MISSING  {row}: measured for the baseline, not now")
            bad = True
            continue
        v = verdict(row, b, n)
        bad |= v == "slower"
        lines.append(f"{v.upper() if v == 'slower' else v:<8} {row}: {st.median(n):.4g} ({min(n):.4g} to {max(n):.4g}), "
                     f"was {st.median(b):.4g} ({min(b):.4g} to {max(b):.4g})")
    return lines, bad


def run(*args):
    return subprocess.run(args, capture_output=True, text=True).stdout.strip()


def mac():
    return {"model": run("sysctl", "-n", "hw.model"), "chip": run("sysctl", "-n", "machdep.cpu.brand_string"),
            "macOS": run("sw_vers", "-productVersion")}


def rows(app, folders):
    out = {}
    for folder in folders:
        for row, value in report.load(folder.rstrip("/")).items():
            out.setdefault(row, []).append(value)
    size = sum(p.lstat().st_size for p in Path(app).rglob("*") if p.is_file() and not p.is_symlink())
    out["app size (MB)"] = [round(size / 1e6, 1)]
    return out


def version(app):
    info = plistlib.loads((Path(app) / "Contents/Info.plist").read_bytes())
    return f"{info.get('CFBundleShortVersionString')} ({info.get('CFBundleVersion')})"


def idle_seconds():
    found = re.search(r'"HIDIdleTime" = (\d+)', run("ioreg", "-c", "IOHIDSystem"))
    return int(found.group(1)) / 1e9 if found else 0


def quiet():
    load = os.getloadavg()[0]
    if load > os.cpu_count() / 2:
        sys.exit(f"this Mac is busy (load {load:.0f}): the numbers would be too")
    if idle_seconds() < 120:
        sys.exit("someone is using this Mac: measure when nobody is")


def bench(app, folder, modes):
    subprocess.run(["caffeinate", "-d", str(HERE / "bench.sh"), app, folder], env={**os.environ, "MODES": " ".join(modes)}, check=True)
    return folder


def measure(app, out, rounds, modes=tuple(MODES)):
    quiet()
    return [bench(app, f"{out}/{Path(out).name}-{r}", modes) for r in range(1, rounds + 1)]


def judge(base, was, new, out, rounds, modes, measured=None, bench=bench, say=print):
    """Whether the build at `new` is slower than the one at `was`, which the baseline was measured with. Rounds of one sitting
    drift together (a new window's first paint by 18 % for the same app), so a row that looks slower than the baseline is
    measured again, the two builds in turn: what the Mac does then, it does to both."""
    first = measured or [bench(new, f"{out}/new-{r}", modes) for r in range(1, rounds + 1)]
    now = rows(new, first)
    kept = {row: values for row, values in base["rows"].items() if mode_of(row) in (*modes, None)}
    lines, bad = compare(kept, now)
    say("Beside the baseline:\n  " + "\n  ".join(lines))
    if not bad:
        return 0
    if any(row not in now for row in kept):
        return 1
    slow = [row for row, values in kept.items() if verdict(row, values, now[row]) == "slower"]
    # A size is no measurement: it is the same every time.
    certain, again = [r for r in slow if not mode_of(r)], [r for r in slow if mode_of(r)]
    if again:
        needed = [m for m in MODES if m in {mode_of(r) for r in again}]
        say(f"Again, both builds in turn, for: {', '.join(again)}")
        folders = {"was": [], "new": []}
        for r in range(1, rounds + 1):
            turn = [("was", was), ("new", new)]
            for name, app in turn if r % 2 else reversed(turn):
                folders[name].append(bench(app, f"{out}/again-{name}-{r}", needed))
        old, now = rows(was, folders["was"]), rows(new, folders["new"])
        lines, _ = compare({row: old.get(row, []) for row in again if old.get(row)}, now)
        say("Beside the baseline's build, in turn:\n  " + "\n  ".join(lines))
        certain += [r for r in again if not old.get(r) or not now.get(r) or verdict(r, old[r], now[r]) == "slower"]
    say(f"SLOWER: {', '.join(certain)}" if certain else "Not slower: what looked it was the Mac.")
    return 1 if certain else 0


def same_mac(base):
    here = mac()
    other = [k for k in ("model", "chip") if base["mac"][k] != here[k]]
    if base["mac"]["macOS"].split(".")[0] != here["macOS"].split(".")[0]:
        other.append("macOS")
    if other:
        sys.exit(f"measured on another Mac ({', '.join(other)} differ): save a baseline here first")


def main(argv):
    if len(argv) >= 4 and argv[1] == "measure":
        measure(argv[2], argv[3], int(argv[4]) if len(argv) > 4 else 3)
        return 0
    if len(argv) >= 6 and argv[1] == "judge":
        base = json.loads(Path(argv[2]).read_text())
        same_mac(base)
        if version(argv[3]) != base["version"]:
            sys.exit(f"{argv[3]} is {version(argv[3])}, the baseline {base['version']}")
        quiet()
        return judge(base, argv[3], argv[4], argv[5].rstrip("/"), int(argv[6]) if len(argv) > 6 else 3,
                     tuple(os.environ.get("MODES", " ".join(MODES)).split()))
    if len(argv) < 5 or argv[1] not in ("save", "check"):
        sys.exit(__doc__)
    path, app, new = Path(argv[2]), argv[3], rows(argv[3], argv[4:])
    if argv[1] == "save":
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps({"version": version(app), "mac": mac(), "runs": len(argv) - 4, "rows": new}, indent=1, ensure_ascii=False) + "\n")
        print(f"saved {len(new)} rows of {version(app)} in {path}")
        return 0
    base = json.loads(path.read_text())
    same_mac(base)
    lines, bad = compare(base["rows"], new)
    print(f"{version(app)} beside {base['version']}:\n  " + "\n  ".join(lines))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

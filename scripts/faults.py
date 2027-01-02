#!/usr/bin/env python3
"""Deliberate faults in a copy of Cra: does the check Tests/behaviours.tsv names for a behaviour catch it when it breaks?
(docs/behaviours.md)

  scripts/faults.py plant <copy>             in a copy of this checkout (cp -c -R, never the checkout itself): every fault
                                             below, each asleep until CRA_FAULT names it, so one build holds them all
  scripts/faults.py pick <number> [seed]     that many of them at random, one a line, spread over the kinds
  scripts/faults.py run <copy> <list> <out>  each fault's own scenarios on that copy's build: "caught" when one fails with
                                             the fault, twice, having passed without it. CRA_LANES (default 3) at a
                                             time; it goes on where it stopped

  CRA_FAULT_REACHED=<file> in a scenario's environment: that copy writes each animation the run came to in it, which says
  which scenarios can check one

  command:<id>          the command does nothing
  setting:<name>        the setting is ignored: always as in a new Cra
  file:<name>           the file is never found again and can't be written
  motion:<Type.member>  the animation takes twice as long
"""
import concurrent.futures
import contextlib
import importlib.util
import os
from pathlib import Path
import random
import re
import subprocess
import sys
import tempfile
import threading

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("behaviours", ROOT / "scripts/behaviours.py")
behaviours = importlib.util.module_from_spec(spec)
spec.loader.exec_module(behaviours)

KINDS = ("command", "setting", "file", "motion")
# A time in a line that starts an animation, or in the few after it that set it up.
TIME = re.compile(r"(\.duration = |\bduration: |\bperceptualDuration: |\bresponse: )([\w.]+)(?![\w.(\[]| \?)")
# One of two times: `duration: lit ? 0.15 : 0.6)`.
EITHER = re.compile(r"(\bduration: )(\w+ \? [\d.]+ : [\d.]+)(?=\))")
# One whole statement, whatever its expression is: `x.duration = still ? 0.2 : length / 2`.
STATEMENT = re.compile(r"^(\s*[\w.!?]*\.duration = )([^;{}/]+?)$")
# A line that is the rest of the expression above it.
GOES_ON = re.compile(r"^\s*([?:+*/&|-]|\?\?) ")
NEAR = 8


def replace_once(path, old, new):
    text = path.read_text()
    if text.count(old) != 1:
        raise SystemExit(f"faults: {path.name} has `{old.strip()[:60]}` {text.count(old)} times, not once: teach this script")
    path.write_text(text.replace(old, new))


def fault_source(settings):
    cases = "\n".join(f'        case "setting:{s}": s.{s} = fresh.{s}' for s in sorted(settings))
    return f'''import Foundation

/// The fault this copy has, by CRA_FAULT (scripts/faults.py). Never in Cra itself: only in the copies that script makes.
public enum Fault {{
    public static let on = ProcessInfo.processInfo.environment["CRA_FAULT"] ?? ""
    public static func slow(_ motion: String) -> Double {{
        reach(motion)
        return on == "motion:" + motion ? 2 : 1
    }}
    private static let lock = NSLock()
    nonisolated(unsafe) private static var reached: Set<String> = []
    /// Each animation this run came to, once, in the file CRA_FAULT_REACHED names.
    private static func reach(_ motion: String) {{
        guard let path = ProcessInfo.processInfo.environment["CRA_FAULT_REACHED"] else {{ return }}
        lock.lock()
        defer {{ lock.unlock() }}
        guard reached.insert(motion).inserted, let line = (motion + "\\n").data(using: .utf8) else {{ return }}
        if !FileManager.default.fileExists(atPath: path) {{ FileManager.default.createFile(atPath: path, contents: nil) }}
        guard let file = FileHandle(forWritingAtPath: path) else {{ return }}
        file.seekToEndOfFile()
        file.write(line)
        try? file.close()
    }}
    public static func ignored(_ settings: AppSettings) -> AppSettings {{
        guard on.hasPrefix("setting:") else {{ return settings }}
        var s = settings
        let fresh = AppSettings()
        switch on {{
{cases}
        default: break
        }}
        return s
    }}
}}
'''


def slowed(lines, starts):
    """The lines with each start's times doubled under its fault, and the motions that had one. starts: name -> line numbers"""
    out, reached = list(lines), set()
    for name, numbers in starts.items():
        for n in numbers:
            for i in range(n - 1, min(n - 1 + NEAR, len(out))):
                if "Fault.slow" in out[i] or out[i].lstrip().startswith("//"):
                    continue
                last = i
                while last + 1 < len(out) and GOES_ON.match(out[last + 1]):
                    last += 1
                if (m := STATEMENT.match(out[i])) and all(l.count("(") == l.count(")") for l in out[i:last + 1]):
                    out[i], count = f"{m[1]}({m[2]}", 1
                    out[last] += f') * Fault.slow("{name}")'
                    new = out[i]
                else:
                    new, count = TIME.subn(lambda m: f'{m[1]}{m[2]} * Fault.slow("{name}")', out[i])
                    if not count:
                        new, count = EITHER.subn(lambda m: f'{m[1]}({m[2]}) * Fault.slow("{name}")', out[i])
                if count:
                    out[i] = new
                    reached.add(name)
                    break
    return out, reached


def plant(copy):
    copy = Path(copy).resolve()
    if copy == ROOT or not (copy / "Sources/Cra").is_dir():
        raise SystemExit("faults: only in a copy of the checkout")
    model = (copy / "Packages/CraCore/Sources/CraCore/SidebarModel.swift").read_text()
    settable = {s for s in behaviours.settings(copy) if not re.search(rf"private(\(set\))? var {s}\b", model)}
    (copy / "Packages/CraCore/Sources/CraCore/Fault.swift").write_text(fault_source(settable))
    store = copy / "Sources/Cra/Services/SidebarStore.swift"
    replace_once(store, "        settings = loaded\n", "        settings = Fault.ignored(loaded)\n")
    replace_once(store, "    var settings = AppSettings() {\n        didSet {\n",
                 "    var settings = AppSettings() {\n        didSet {\n            if !Fault.on.isEmpty { let s = Fault.ignored(settings); if s != settings { settings = s } }\n")
    replace_once(copy / "Sources/Cra/App/AppDelegate.swift", "    func perform(_ id: String, unlocked: Bool = false) {\n",
                 '    func perform(_ id: String, unlocked: Bool = false) {\n        if Fault.on == "command:" + id { return }\n')
    replace_once(copy / "Sources/Cra/Services/Persistence.swift",
                 "    static func file(_ name: String) -> URL { supportDir.appendingPathComponent(name) }\n",
                 '    static func file(_ name: String) -> URL { supportDir.appendingPathComponent(Fault.on == "file:" + name ? "gone/" + name : name) }\n')
    by_file, reached = {}, set()
    for name, places in behaviours.motion_lines(copy).items():
        for file, n in places:
            by_file.setdefault(file, {}).setdefault(name, []).append(n)
    for file, starts in by_file.items():
        path = copy / file
        lines, hit = slowed(path.read_text().split("\n"), starts)
        path.write_text("\n".join(lines))
        reached |= hit
    print(f"planted: every command, {len(settable)} settings, the files in the data folder, {len(reached)} animations")


def can_have(rows, root):
    """Faults by kind for the rows a scenario checks. How each is planted decides which rows it reaches."""
    app = "\n".join(p.read_text() for p in behaviours.swift(root, "Sources/Cra"))
    found = {k: [] for k in KINDS}
    lines, starts = {}, {}
    for name, places in behaviours.motion_lines(root).items():
        for file, n in places:
            lines.setdefault(file, (root / file).read_text().split("\n"))
            starts.setdefault(file, {}).setdefault(name, []).append(n)
    timed = set().union(*(slowed(lines[f], s)[1] for f, s in starts.items())) if starts else set()
    for (kind, name), how in sorted(rows.items()):
        if not how.startswith("scenarios ") or "<n>" in name:
            continue
        if kind == "file" and f'AppPaths.file("{name}")' not in app and not re.search(rf'JSONStore(?:<[^(]*>)?\("{re.escape(name)}"', app):
            continue
        if kind == "motion" and name not in timed:
            continue
        found[kind].append(f"{kind}:{name}")
    return found


def pick(found, number, seed):
    """`number` faults, as many of each kind as there are, taken in turns."""
    order = random.Random(seed)
    piles = {k: order.sample(v, len(v)) for k, v in found.items()}
    out = []
    while len(out) < number and any(piles.values()):
        for k in KINDS:
            if piles[k] and len(out) < number:
                out.append(piles[k].pop())
    return out


def doubled(why):
    """Whether what failed is an animation that now takes twice as long: "not started: X 100 ms …; now X 200 ms …"."""
    for part in why.split("|"):
        if m := re.search(r"not started: (.*?) (\d+) ms (.*?); now (.*)", part):
            if any(l.startswith(f"{m[1]} {2 * int(m[2])} ms") for l in m[4].split("; ")):
                return True
    return False


def run(copy, listed, out):
    rows, _, _ = behaviours.read(ROOT)
    out = Path(out)
    copy = Path(copy).resolve()
    if not (copy / "build/Cra.app").is_dir():
        raise SystemExit(f"faults: no build/Cra.app in {copy}: build it there with scripts/build.sh debug")
    # A fault that isn't in the copy would look like one that got past its check.
    faults = Path(listed).read_text().split()
    source = "\n".join(p.read_text() for p in (copy / "Sources/Cra").rglob("*.swift"))
    switch = copy / "Packages/CraCore/Sources/CraCore/Fault.swift"
    switch = switch.read_text() if switch.is_file() else ""
    if absent := [f for f in faults if f.startswith("motion:") and f'Fault.slow("{f[7:]}")' not in source
                  or f.startswith("setting:") and f'case "{f}":' not in switch]:
        raise SystemExit(f"faults: not in {copy}, no time of its own to change or a setting the model keeps private: {', '.join(absent)}")
    # One that couldn't be tried is tried again.
    kept = [l for l in out.read_text().splitlines() if l.split("\t")[1] != "NOT RUN"] if out.is_file() else []
    out.write_text("".join(l + "\n" for l in kept))
    done = {l.split("\t")[0] for l in kept}
    free = set(subprocess.run([str(ROOT / "scripts/scenario.sh"), "quiet"], capture_output=True, text=True, check=True).stdout.split())
    alone, writing, well, trying = threading.Lock(), threading.Lock(), {}, {}

    def passes(scenario, fault):
        """(whether it passed, or None when it can't run here, and what failed first)"""
        # The folders and logs are this run's own; what needs a fixed port or draws snapshots never runs beside another.
        env = {**os.environ, "CRA_APP": str(copy / "build/Cra.app"), "CRA_FAULT": fault, "CRA_BUDGETS": "report", "CRA_FAIL_FAST": "1", "CRA_LAUNCH_DIR": launch,
               "CRA_SCENARIO_OUT": str(copy / "build/scenarios" / (fault or "none").replace(":", "-"))}
        with contextlib.nullcontext() if scenario in free else alone:
            ran = subprocess.run([str(ROOT / "scripts/scenario.sh"), scenario], env=env, capture_output=True, text=True)
        why = next((l.strip() for l in ran.stdout.splitlines() if "✗" in l), "")
        # A Cra that went away (stopped from outside, crashed) says nothing of the fault.
        return None if ": skipped" in ran.stdout or "Cra exited during" in why else ran.returncode == 0, why

    def judge(fault):
        kind, name = fault.split(":", 1)
        missed, untried = [], []
        for scenario in rows[(kind, name)].split(" ", 1)[1].split(","):
            # Once for all lanes: two at a time would write in the same folder.
            with writing:
                lock = trying.setdefault(scenario, threading.Lock())
            with lock:
                if scenario not in well:
                    # Twice as well: a busy Mac must not take a check away.
                    first = passes(scenario, "")
                    well[scenario] = first if first[0] else passes(scenario, "")
            if not well[scenario][0]:
                untried.append(f"{scenario} doesn't pass without a fault: {well[scenario][1] or 'skipped'}")
                continue
            # Twice: once can be a busy Mac.
            first = passes(scenario, fault)
            again = passes(scenario, fault) if not first[0] else first
            if again[0]:
                missed.append(scenario)
            elif first[0] is None or again[0] is None:
                untried.append(f"{scenario}: {again[1] or first[1] or 'skipped'}")
            # Unless what failed is an animation with twice its time, without the fault it has to pass now too: a scenario
            # the Mac got in the way of fails with and without.
            elif doubled(again[1]) or passes(scenario, "")[0]:
                return "caught", f"{scenario}: {again[1]}"
            else:
                untried.append(f"{scenario} fails without the fault too: {again[1]}")
        # Missed only when every one of its scenarios was tried.
        if untried:
            return "NOT RUN", '; '.join(untried)
        return "MISSED", f"{', '.join(missed)}: passes with it"

    def judged(fault):
        result, by = judge(fault)
        with writing, out.open("a") as f:
            f.write(f"{fault}\t{result}\t{by}\n")
        print(f"{result:<8} {fault}  {by[:160]}", flush=True)

    with tempfile.TemporaryDirectory(prefix="cra-launch-slots.", dir="/tmp") as launch:
        with concurrent.futures.ThreadPoolExecutor(int(os.environ.get("CRA_LANES", "3"))) as pool:
            list(pool.map(judged, [f for f in faults if f not in done]))
    results = [l.split("\t")[1] for l in out.read_text().splitlines()]
    print(f"{results.count('caught')} of {len(results)} caught")
    return 0 if results and all(r == "caught" for r in results) else 1


def main(argv):
    if len(argv) == 3 and argv[1] == "plant":
        plant(argv[2])
    elif len(argv) in (3, 4) and argv[1] == "pick":
        print("\n".join(pick(can_have(behaviours.read(ROOT)[0], ROOT), int(argv[2]), argv[3] if len(argv) > 3 else "cra")))
    elif len(argv) == 5 and argv[1] == "run":
        return run(*argv[2:])
    else:
        sys.exit(__doc__)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

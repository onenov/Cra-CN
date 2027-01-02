#!/usr/bin/env python3
"""Which scenarios run each animation of Cra's (docs/behaviours.md), asked of the app itself.

  CRA_COVERAGE=1 scripts/build.sh debug     a Cra that counts which of its lines run
  scripts/behaviour-trace.py [name…]        run those scenarios (default: every one that needs no screen), CRA_LANES
                                            (default 3) at a time, and add what each ran to build/trace/ran.tsv, and
                                            the animations it logged to build/trace/motions/<name>.txt (scripts/motions.py)
  scripts/behaviour-trace.py --write        build/trace/behaviours.tsv from that: each animation and up to three
                                            scenarios that passed and ran it, for scripts/behaviours.py --traced

It goes on where it stopped: a scenario already in ran.tsv isn't run again (delete the file to start over). Each
run's counters are read and deleted at once: they are tens of megabytes.
"""
import concurrent.futures
import importlib.util
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import threading

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "build/trace"
RAN = OUT / "ran.tsv"
spec = importlib.util.spec_from_file_location("behaviours", ROOT / "scripts/behaviours.py")
behaviours = importlib.util.module_from_spec(spec)
spec.loader.exec_module(behaviours)


def ran(lcov, wanted):
    """The (file, line) of `wanted` that an lcov export counted more than zero times."""
    found, file = set(), None
    for line in lcov.splitlines():
        if line.startswith("SF:"):
            file = line[3:]
            file = file[file.index("Sources/Cra/"):] if "Sources/Cra/" in file else None
        elif file and line.startswith("DA:"):
            n, count = line[3:].split(",")[:2]
            if count != "0" and (file, int(n)) in wanted:
                found.add((file, int(n)))
    return found


def trace(name, exe, wanted, launch_dir):
    folder = Path(tempfile.mkdtemp(prefix="cra-trace.", dir="/tmp"))
    env = {**os.environ, "CRA_TRACE_DIR": str(folder), "CRA_BUDGETS": "report", "CRA_LAUNCH_DIR": launch_dir}
    try:
        try:
            run = subprocess.run([str(ROOT / "scripts/scenario.sh"), name], env=env, capture_output=True, text=True, timeout=600)
            code = str(run.returncode) if ": skipped" not in run.stdout else "skipped"
        except subprocess.TimeoutExpired:
            code = "timeout"
        raws = [str(p) for p in folder.glob("*.profraw") if p.stat().st_size]
        if not raws:
            return name, code, set()
        merged = folder / "all.profdata"
        subprocess.run(["xcrun", "llvm-profdata", "merge", "-sparse", "-failure-mode=all", *raws, "-o", str(merged)],
                       capture_output=True, check=True)
        lcov = subprocess.run(["xcrun", "llvm-cov", "export", "-format=lcov", f"-instr-profile={merged}", str(exe),
                               *sorted({str(ROOT / f) for f, _ in wanted})], capture_output=True, text=True, check=True).stdout
        return name, code, ran(lcov, wanted)
    finally:
        shutil.rmtree(folder, ignore_errors=True)


def named(motions, lines):
    """The animations those lines belong to: names, since a line number is only right for the source it was built from."""
    return {name for name, own in motions.items() if own & lines}


def older_than_source(exe, sources):
    """The sources changed after the build, whose lines its counters no longer match."""
    built = exe.stat().st_mtime
    return sorted(p.name for p in sources if p.stat().st_mtime > built)


def read_ran(path):
    """scenario -> (exit code, {animation})"""
    done = {}
    if path.is_file():
        for row in path.read_text().splitlines():
            name, code, found = row.split("\t")
            done[name] = (code, {m for m in found.split(",") if m})
    return done


def pick(name, scenarios):
    """Up to three scenarios for a motion: the ones named most like it, then those that run the fewest others."""
    def words(text):
        return {w.lower() for w in re.findall(r"[A-Z]?[a-z]+|\d+", text) if len(w) > 2}
    return sorted(scenarios, key=lambda s: (-len(words(s) & words(name)), scenarios[s], s))[:3]


def write(motions, done, path):
    rows, missing = [], []
    for name in sorted(motions):
        found = {s: len(ran_) for s, (code, ran_) in done.items() if code == "0" and name in ran_}
        (rows if found else missing).append(f"motion\t{name}\t{','.join(pick(name, found))}" if found else name)
    path.write_text("\n".join(rows) + ("\n" if rows else ""))
    return missing


def main(argv):
    motions = behaviours.motion_lines(ROOT)
    OUT.mkdir(parents=True, exist_ok=True)
    done = read_ran(RAN)
    if argv[1:] == ["--write"]:
        missing = write(motions, done, OUT / "behaviours.tsv")
        print(f"{len(motions) - len(missing)} of {len(motions)} animations ran in {len(done)} scenarios; never:\n  " + "\n  ".join(missing))
        return 0
    app = Path(os.environ.get("CRA_APP", ROOT / "build/Cra.app"))
    exe = app / "Contents/MacOS/Cra"
    if b"__llvm_prf" not in subprocess.run(["otool", "-l", str(exe)], capture_output=True).stdout:
        sys.exit(f"{app} doesn't count what runs: CRA_COVERAGE=1 scripts/build.sh debug")
    if old := older_than_source(exe, behaviours.swift(ROOT, "Sources/Cra")):
        sys.exit(f"{app} is older than {', '.join(old[:3])}: build it again, the counters go by line")
    names = argv[1:] or subprocess.run([str(ROOT / "scripts/scenario.sh"), "quiet"], capture_output=True, text=True,
                                       check=True).stdout.split()
    names = [n for n in names if n not in done]
    wanted = set().union(*motions.values())
    lock, launch = threading.Lock(), tempfile.mkdtemp(prefix="cra-launch-slots.", dir="/tmp")
    with concurrent.futures.ThreadPoolExecutor(int(os.environ.get("CRA_LANES", "3"))) as pool:
        jobs = [pool.submit(trace, n, exe, wanted, launch) for n in names]
        for i, job in enumerate(concurrent.futures.as_completed(jobs), 1):
            name, code, lines = job.result()
            found = named(motions, lines)
            with lock, RAN.open("a") as out:
                out.write(f"{name}\t{code}\t{','.join(sorted(found))}\n")
            log = ROOT / "build/scenarios" / name / "motions.log"
            if code == "0" and log.is_file():
                (OUT / "motions").mkdir(exist_ok=True)
                (OUT / "motions" / f"{name}.txt").write_text("\n".join(sorted(set(log.read_text().splitlines()))) + "\n")
            print(f"{i}/{len(names)} {name}: exit {code}, {len(found)} animations", flush=True)
    shutil.rmtree(launch, ignore_errors=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

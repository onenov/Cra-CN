# report.py <run dir>...: scripts/perf/bench.sh runs as a table, the median (min–max) per build.
# Runs are grouped by name before the last "-": before-1, before-2 and after-1 give "before" and "after".
# Call a row different only when the ranges separate; overlapping ranges are noise (docs/speed.md).
import datetime, glob, json, os, statistics as st, sys
from pathlib import Path


# The things a user does in bench.sh's "actions" and "feel", by the names its files have, and how many commands one is.
DOES = {"space": "switch space", "swipe": "swipe to a space", "sidebar": "hide or show the sidebar", "bar": "open the command bar",
        "key": "type a letter in the command bar", "library": "open the Library", "scroll": "scroll the sidebar",
        "open": "open a tab", "close": "close a tab"}
OFTEN = {"space": 10, "sidebar": 10, "bar": 10, "key": 25, "scroll": 10, "open": 10, "close": 10}
# A picture later than this after the one before is a late one: a frame and a half at the 120 Hz the bench needs.
FRAME = 1000 / 120


def lines(path):
    return Path(path).read_text().splitlines()


def held(path):
    """How long each thing of "actions" held the main thread: {name: [ms, one for each time]}."""
    said = [l.split(" ", 2) for l in lines(path)]
    said = [(float(t), kind, rest) for t, kind, rest in (l for l in said if len(l) == 3)]
    marks = [(t, rest) for t, kind, rest in said if kind == "mark" and rest.startswith("cra://")]
    # The first five spaces and the first command bar are there to warm up; what puts a thing back isn't measured.
    kinds = [("space", "action/nextSpace"), ("sidebar", "action/toggleSidebar"), ("bar", "action/newTab"), ("key", "commandbar?query="),
             ("scroll", "debug?scroll="), ("open", "n=open"), ("close", "action/closeTab")]
    out = {}
    for i, (t, label) in enumerate(marks):
        end = marks[i + 1][0] if i + 1 < len(marks) else t + 1
        name = next((k for k, words in kinds if words in label), None)
        if name:
            out.setdefault(name, []).append(sum(float(ms) for at, kind, ms in said if kind == "stall" and t <= at < end))
    return {name: v[5:] if name == "space" else v[1:-1] if name == "bar" else v for name, v in out.items()}


def late(film):
    """Of a film's movement, the share (%) that waited for a picture that came late; None where nothing moved."""
    frames = film["frames"]
    # The end of a spring moves too little for a picture a frame, so it counts to where 97 % of the way is behind it.
    end = next((i for i, f in enumerate(frames) if f[1] >= 0.97), len(frames) - 1)
    if end < 3 or frames[end][0] <= 0:
        return None
    # macOS hands over pictures on time that show no movement, so only one that got further than the one before counts:
    # a main thread held 35 ms out of every 60 was not to be seen in the pictures' own times.
    at = [frames[0][0]] + [b[0] for a, b in zip(frames[:end], frames[1:end + 1]) if a[1:] != b[1:]]
    return 100 * sum(gap - FRAME for a, b in zip(at, at[1:]) if (gap := b - a) > FRAME * 1.5) / frames[end][0]


# What fp.swift gives of each process, in its order.
EACH = ("cpuNs", "wakeups", "wroteMB", "energyNj")


def spent(a, b, what):
    """What the processes used between two readings. Process by process: one that ended takes its whole count out of the sum,
    so a total can go down (Chromium ends its spare page's process half a minute after the start)."""
    was, now = a["m"]["each"], b["m"]["each"]
    i = EACH.index(what)
    return sum(v[i] - (was[pid][i] if pid in was else 0) for pid, v in now.items())


def per_second(res, name, what):
    """Over a quiet stretch (bench.sh's watch): the mean of its slices but the highest. What Cra does again and again stays in;
    what happened once in the stretch, like Chromium's 36 MB for a component in one round of four, doesn't decide."""
    readings = [res[k] for k in sorted((k for k in res if k.startswith(f"{name}-")), key=lambda k: int(k.rsplit("-", 1)[1]))]
    rates = sorted(spent(a, b, what) / (b["t"] - a["t"]) for a, b in zip(readings, readings[1:]))
    return st.mean(rates[:-1] if len(rates) > 2 else rates)


def own_cpu(reading):
    """Cra's and the GPU process's CPU time (ns): the pages' processes come and go with their tabs."""
    return sum(reading["m"]["kindsCpuNs"].get(k, 0) for k in ("browser", "gpu"))


def opened(folder):
    t0 = float(open(f"{folder}/t0").read())
    for line in open(glob.glob(f"{folder}/cra*.log")[0]):
        if " launch: opened" in line:
            return datetime.datetime.strptime(line[:23], "%Y-%m-%d %H:%M:%S.%f").timestamp() * 1000 - t0
    return None


def load(root):
    out = {}
    idle = f"{root}/idle/result.jsonl"
    if os.path.exists(idle):
        res = {r["at"]: r for r in map(json.loads, open(idle))}

        for k in ["mem1", "mem10", "mem20", "mem20settled", "memback1"]:
            if k in res:
                out[f"memory {k[3:]} (MB)"] = res[k]["m"]["fpMB"]
        for k, tabs in (("idle1", "1 tab"), ("idle20", "20 tabs")):
            out[f"idle CPU {tabs} (%)"] = per_second(res, k, "cpuNs") / 1e7
            out[f"idle wakeups {tabs} (/s)"] = per_second(res, k, "wakeups")
            out[f"idle energy {tabs} (mW)"] = per_second(res, k, "energyNj") / 1e6
            out[f"idle written to disk {tabs} (MB a minute)"] = per_second(res, k, "wroteMB") * 60
    lat = f"{root}/latency"
    if os.path.exists(f"{lat}/hitch.log"):
        off = float(open(f"{lat}/clock-offset").read())
        marks = [json.loads(l) for l in open(f"{lat}/marks.jsonl")]
        hitch = [l.split(" ", 2) for l in open(f"{lat}/hitch.log") if " mark " in l]
        switches = [(float(t) + off) * 1000 for t, _, label in hitch if "nextTab" in label]
        opens = {label.split("n=")[-1].strip(): (float(t) + off) * 1000 for t, _, label in hitch if "cra://open" in label}
        shown = sorted(m["t"] for m in marks if m["kind"] == "shown")
        sw = [min(s for s in shown if s >= c) - c for c in switches if any(0 <= s - c < 1000 for s in shown)]
        fcp = [m["t"] - opens[m["n"]] for m in marks if m["kind"] == "fcp" and m["n"] in opens and m["n"] != "1"]
        if sw:
            out["tab switch → shown (ms)"] = st.median(sw)
        out["tab switches shown (of 16)"] = len(sw)
        if fcp:
            out["new tab → first paint (ms)"] = st.median(fcp)
    launch = f"{root}/launch"
    if os.path.exists(f"{launch}/hitch.log"):
        if (at := opened(launch)) is not None:
            out["start → window open (ms)"] = at
        off = float(open(f"{launch}/clock-offset").read())
        news = [(float(t) + off) * 1000 for t, _, label in
                (l.split(" ", 2) for l in open(f"{launch}/hitch.log") if " mark " in l) if "newWindow" in label]
        fcp = {m["n"]: m["t"] for m in map(json.loads, open(f"{launch}/marks.jsonl")) if m["kind"] == "fcp"}
        win = [fcp[f"w{i + 1}"] - t for i, t in enumerate(news) if f"w{i + 1}" in fcp]
        if win:
            out["new window → first paint (ms)"] = st.median(win)
    actions = f"{root}/actions"
    if os.path.exists(f"{actions}/hitch.log"):
        res = {r["at"]: r for r in map(json.loads, lines(f"{actions}/result.jsonl"))}
        if (at := opened(actions)) is not None:
            out["500 tabs: start → window open (ms)"] = at
        if "mem500" in res:
            out["500 tabs: memory (MB)"] = res["mem500"]["m"]["fpMB"]
        stalls = held(f"{actions}/hitch.log")
        for name, times in OFTEN.items():
            if len(stalls.get(name, [])) >= times and f"{name}-end" in res:
                out[f"500 tabs: {DOES[name]}, main thread held (ms)"] = st.median(stalls[name])
                out[f"500 tabs: {DOES[name]}, CPU time (ms)"] = (own_cpu(res[f"{name}-end"]) - own_cpu(res[f"{name}-start"])) / 1e6 / times
    for name, does in DOES.items():
        films = [json.loads(Path(f).read_text()) for f in sorted(glob.glob(f"{root}/feel/{name}-*.json"))]
        moved = [f for f in films if f["frames"]]
        if len(moved) >= 4:
            out[f"on screen: {does}, first change (ms)"] = st.median(f["latency"] for f in moved)
            shares = [s for s in map(late, moved) if s is not None]
            if len(shares) >= 4:
                out[f"on screen: {does}, late frames (%)"] = st.median(shares)
    pages = f"{root}/pages"
    if os.path.exists(f"{pages}/result.jsonl"):
        res = {r["at"]: r for r in map(json.loads, lines(f"{pages}/result.jsonl"))}
        marks = [json.loads(l) for l in lines(f"{pages}/marks.jsonl")]
        work = [m["ms"] for m in marks if m["kind"] == "work"]
        if work:
            out["page: its own work (ms)"] = work[0]
        if "video-0" in res:
            during = [r["t"] * 1000 for at, r in res.items() if at.startswith("video-")]
            a, b = min(during), max(during)
            played = [m for m in marks if m["kind"] == "video" and a <= m["recv"] <= b]
            if len(played) > 2:
                first, last = played[0], played[-1]
                out["page: video frames shown (/s)"] = (last["shown"] - first["shown"] - last["dropped"] + first["dropped"]) / (last["recv"] - first["recv"]) * 1000
            out["page: video, CPU (%)"] = per_second(res, "video", "cpuNs") / 1e7
            out["page: video, energy (mW)"] = per_second(res, "video", "energyNj") / 1e6
    soak = f"{root}/soak/soak.jsonl"
    if os.path.exists(soak):
        rounds = [r for r in map(json.loads, lines(soak)) if r["at"] == "round"]
        if len(rounds) >= 3:
            first, last = rounds[0], rounds[-1]
            out["long use: memory left behind (MB a round)"] = (last["all"]["fpMB"] - first["all"]["fpMB"]) / (last["round"] - first["round"])
    return out


if __name__ == "__main__":
    groups = {}
    for d in sys.argv[1:]:
        d = d.rstrip("/")
        groups.setdefault(os.path.basename(d).rsplit("-", 1)[0], []).append(load(d))
    rows = sorted({k for runs in groups.values() for r in runs for k in r}, key=lambda k: (k.split(" ")[0], k))
    print("| | " + " | ".join(groups) + " |")
    print("|---|" + "---|" * len(groups))
    for k in rows:
        cells = []
        for runs in groups.values():
            v = [r[k] for r in runs if k in r]
            cells.append(f"{st.median(v):.4g} ({min(v):.4g}–{max(v):.4g}, n={len(v)})" if v else "–")
        print(f"| {k} | " + " | ".join(cells) + " |")

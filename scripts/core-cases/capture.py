#!/usr/bin/env python3
"""The values CraCore's own tests ask its functions with, for `scripts/core-cases.py grow --kept <file>`.

    scripts/core-cases/capture.py <folder> <file>

Copies the CraCore package to <folder>, puts a wrapper around each function there that writes down what it was asked,
runs the tests once in that copy, and writes {"values": {type: [value]}, "calls": {function: [inputs]}} to <file>.
The repo's own sources stay as they are. Takes about 1 GB in <folder>, which can go afterwards.
"""
import glob, json, os, re, shutil, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import api as core  # noqa: E402

NOTES = '''
enum Noted {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var seen: [String: Set<Int>] = [:]
    nonisolated(unsafe) private static var shapes: [String: Int] = [:]
    nonisolated(unsafe) private static var looked: [String: Int] = [:]
    nonisolated(unsafe) private static let file: UnsafeMutablePointer<FILE>? = ProcessInfo.processInfo.environment["CRA_NOTED"].flatMap { fopen($0, "a") }

    static func wants(_ id: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return file != nil && (looked[id] ?? 0) < 4_000_000
    }

    static func write(_ id: String, _ asked: [String: J], _ out: J?) {
        let text = J.obj(asked).text
        lock.lock(); defer { lock.unlock() }
        looked[id, default: 0] += text.utf8.count + 400  // A test of speed asks the same thing thousands of times.
        guard text.utf8.count < 200_000 else { return }
        guard seen[id, default: []].insert(text.hashValue).inserted else { return }
        // A test that loops over numbers or colours asks hundreds of questions alike: a few of those, and room for the other tests.
        let shape = id + String(decoding: text.utf8.filter { !(48...57).contains($0) && !(65...70).contains($0) && !(97...102).contains($0) && $0 != 45 && $0 != 46 }, as: UTF8.self)
        shapes[shape, default: 0] += 1
        guard shapes[shape]! <= 40 else { return }
        var row: [String: J] = ["id": .str(id), "in": .obj(asked)]
        if let out { row["out"] = out }
        fputs(J.obj(row).text + "\\n", file)
        fflush(file)
    }
}
'''


def wrapper(a, fn, lines):
    """(line, col of the declaration, wrapper text) for one function, or None when its source isn't the plain kind."""
    line, col = fn["line"], fn["col"]
    text = "\n".join(lines[line:line + 60])
    m = re.match(r"(`?)(\w+)\1", text[col:])
    before = re.search(r"((?:@\w+(?:\([^)]*\))?\s+|(?:public|static|mutating|nonisolated|final)\s+)*)func\s+$", text[:col])
    if not m or m.group(2) != fn["name"].strip("`") or not before or "<" == text[col + len(m.group()):][:1]:
        return None
    i, depth, quoted = col + len(m.group()), 0, False
    while i < len(text):
        c = text[i]
        if quoted:
            if c == "\\":
                i += 1
            elif c == '"':
                quoted = False
        elif c == '"':
            quoted = True
        elif c in "([":
            depth += 1
        elif c in ")]":
            depth -= 1
        elif c == "{":
            if depth == 0:
                break
        i += 1
    signature = text[col + len(m.group()):i]
    if re.search(r"\brethrows\b|\basync\b|@autoclosure", signature):
        return None
    args, asked, after = [], [], []
    for n, (label, name, t, inout) in enumerate(fn["params"]):
        real = f"`{name}`" if re.search(rf"`{name}`", signature) else name
        if not re.search(rf"\b{name}\b", signature):
            return None
        if t[0] == "func" and t[2] != ("void",):
            names = [f"a{k}" for k in range(len(t[1]))]
            j = ", ".join(a.write(x, y) for x, y in zip(t[1], names))
            w = a.write(t[2], "v") if a.can(t[2], "write") is None else None
            if w is None:
                return None
            value = "{ (" + ", ".join(f"{y}: {a.swift(x)}" for x, y in zip(t[1], names)) + f") -> {a.swift(t[2])} in let v = {real}(" + ", ".join(names) + \
                f"); told{n}.append(.arr([.arr([{j}]), {w}])); return v }}"
            after.append((f"told{n}", name))
        elif t[0] == "func" or t[0] == "opt" and t[1][0] == "func":
            return None
        else:
            asked.append(f"asked__[{json.dumps(name)}] = {a.write(t, real)}")
            value = ("&" if inout else "") + real
        args.append((f"{label}: " if label else "") + value)
    if fn["receiver"]:
        if a.can(fn["receiver"], "write"):
            return None
        asked.insert(0, f"asked__[\"self\"] = {a.write(fn['receiver'], 'self')}")
    plain = f"{fn['name'].strip('`')}__core(" + ", ".join((f"{l}: " if l else "") + ("&" if io else "") + (f"`{n}`" if f"`{n}`" in signature else n) for l, n, _, io in fn["params"]) + ")"
    call = f"{fn['name'].strip('`')}__core(" + ", ".join(args) + ")"
    t = "try " if fn["throws"] else ""
    void = fn["returns"] == ("void",)
    rows = [f"guard Noted.wants({json.dumps(fn['id'])}) else {{ return {t}{plain} }}", "var asked__: [String: J] = [:]", *asked]
    rows += [f"var {v}: [J] = []" for v, _ in after]
    rows.append(f"{'' if void else 'let r__ = '}{t}{call}")
    rows += [f"asked__[{json.dumps(n)}] = .obj([\"table\": .arr({v})])" for v, n in after]
    named = fn["returns"] if fn["returns"][0] != "opt" else fn["returns"][1]
    out = a.write(fn["returns"], "r__") if not void and "named" in json.dumps(named) else None
    rows.append(f"Noted.write({json.dumps(fn['id'])}, asked__, {out or 'nil'})")
    if not void:
        rows.append("return r__")
    start = before.start()
    return line, start, col, len(m.group()), f"{text[start:col]}{m.group()}{signature.rstrip()} {{\n" + "\n".join(rows) + "\n}\n"


def rewrite(a, fns, folder):
    """The copy's sources with a wrapper around each of `fns`: the ids that got one."""
    sources = os.path.join(folder, "Sources/CraCore")
    done, by = [], {}
    for fn in fns:
        by.setdefault(fn["file"], []).append(fn)
    for f in glob.glob(a.root + "/**/*.swift", recursive=True):
        rel = os.path.relpath(f, a.root)
        lines = list(a.lines(rel))
        for fn in sorted(by.get(rel, []), key=lambda f: (-f["line"], -f["col"])):
            w = wrapper(a, fn, a.lines(rel))
            if not w:
                continue
            line, start, col, n, text = w
            l = lines[line]
            lines[line] = l[:start] + text + l[start:col] + fn["name"].strip("`") + "__core" + l[col + n:]
            done.append(fn)
        open(os.path.join(sources, rel), "w", encoding="utf-8").write("\n".join(lines))
    seen = set()
    for fn in done:
        for p in fn["params"]:
            if p[2][0] == "func":
                for x in (*p[2][1], p[2][2]):
                    a.uses(x, "write", seen)
            else:
                a.uses(p[2], "write", seen)
        if fn["receiver"]:
            a.uses(fn["receiver"], "write", seen)
        a.uses(fn["returns"], "write", seen)
    runtime = open(os.path.join(HERE, "Runtime.swift"), encoding="utf-8").read()
    glue = "\n".join(a.helper(p, "write") for p in sorted({p for p, _ in seen})).replace("@MainActor ", "")
    open(os.path.join(sources, "Noted.swift"), "w", encoding="utf-8").write(runtime + NOTES + glue + "\n")
    return done


ID = re.compile(r"\b[0-9A-Fa-f]{8}-(?:[0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}\b")


def tidy(text, known):
    """A noted line without what belongs to this run: its random ids counted from 1, its folders named the same."""
    ids = {}

    def name(m):
        u = m.group().upper()
        return u if u in known else ids.setdefault(u, f"{len(ids) + 1:08X}-0000-4000-8000-{len(ids) + 1:012X}")
    text = ID.sub(name, text)
    text = re.sub(r"(?:/private)?/var/folders/[\w+]+/[\w+]+/\w", "/tmp", text)
    text = text.replace(os.path.expanduser("~"), "/Users/me")
    return re.sub(rf"\b{re.escape(os.path.basename(os.path.expanduser('~')))}\b", "me", text)


def split(a, v, t, values):
    """Files `v`, and every value inside it whose type is known, under its type."""
    k = t[0]
    if v is None:
        return
    if k == "opt":
        split(a, v, t[1], values)
    elif k in ("arr", "set") and isinstance(v, list):
        for x in v[:40]:
            split(a, x, t[1], values)
    elif k == "dict" and isinstance(v, dict):
        for x in v.values():
            split(a, x, t[2], values)
    elif k == "tuple" and isinstance(v, dict):
        for l, p in t[1]:
            split(a, v.get(l), p, values)
    elif k == "func" and isinstance(v, dict):
        for row in v.get("table", [])[:40]:
            split(a, row[1], t[2], values)
    elif k == "named":
        had = values.setdefault(t[1], {})
        text = json.dumps(v, sort_keys=True)
        if text not in had and len(had) < 3000:
            had[text] = v
        d = a.bypath[t[1]]
        if isinstance(v, dict) and d["kind"] == "struct":
            for n, ty, _ in d["stored"]:
                if isinstance(ty, tuple):
                    split(a, v.get(n), ty, values)


def varied(had, most):
    # Small and large alike: every nth of them by size. Of those that differ only in their numbers, a few.
    rows, shapes = [], {}
    for r in sorted(had.items(), key=lambda x: (len(x[0]), x[0])):
        if len(r[0]) < 60000:
            rows.append((shapes.setdefault(re.sub(r"[-.0-9A-Fa-f]+", "", r[0]), len(rows)), r[1]))
    turn, spread = {}, []
    for i, (shape, v) in enumerate(rows):
        turn[shape] = turn.get(shape, 0) + 1
        spread.append((turn[shape] // 8, i, v))
    if len(spread) > most:
        low = [x for x in spread if x[0] == 0]
        spread = low[::max(1, len(low) // most)][:most] if len(low) >= most else sorted(spread)[:most]
    return [v for _, _, v in sorted(spread, key=lambda x: x[1])]


def main():
    folder, out = sys.argv[1:3]
    graphs = sorted(glob.glob(os.path.join(ROOT, "build/core-cases/api-*/*.symbols.json")))
    if not graphs:
        sys.exit("Run scripts/core-cases.py grow once first: it reads the API this needs.")
    a = core.API(graphs, os.path.join(ROOT, "Packages/CraCore/Sources/CraCore"))
    a.root = os.path.join(ROOT, "Packages/CraCore/Sources/CraCore")
    every = a.functions()
    fns = [f for f in every.values() if not f["why"] and f["kind"] in ("swift.method", "swift.type.method") and f["owner"]]
    # The rest of the repo beside it as links: some tests read files there.
    top, folder = folder, os.path.join(folder, "Packages/CraCore")
    os.makedirs(folder, exist_ok=True)
    for name in os.listdir(ROOT):
        if name not in ("Packages", "build", ".git") and not os.path.lexists(os.path.join(top, name)):
            os.symlink(os.path.join(ROOT, name), os.path.join(top, name))
    subprocess.run(["rsync", "-a", "--delete", "--exclude", ".build", ROOT + "/Packages/CraCore/", folder + "/"], check=True)
    build = ["swift", "build", "--build-tests", "--package-path", folder, "-j", "4", "-Xswiftc", "-gnone", "-Xswiftc", "-suppress-warnings", "--disable-index-store"]
    tried = set()
    while True:
        done = rewrite(a, fns, folder)
        print(f"{len(done)} of {len(fns)} functions noted; building", flush=True)
        p = subprocess.run(build, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        if p.returncode == 0:
            break
        bad, again = set(), set()
        p.stdout = re.sub(r"\x1b\[[\d;]*m", "", p.stdout)
        for m in re.finditer(r"/Sources/CraCore/([^\s:]+\.swift):(\d+):\d+: error: (.*)", p.stdout):
            rows = open(os.path.join(folder, "Sources/CraCore", m.group(1)), encoding="utf-8").read().split("\n")
            at = int(m.group(2)) - 1
            # The wrapper the error is in, or, when that one is gone already, every one near it.
            named = lambda some: [x for r in some for x in re.findall(r'Noted\.w\w+\(("(?:[^"\\]|\\.)*")', r)]
            near = named(rows[max(0, at - 30):at + 1])[-1:]
            if not near or (m.group(1), m.group(3)) in tried:
                near = named(rows[max(0, at - 30):at + 12])
            again.add((m.group(1), m.group(3)))
            print(f"  {m.group(1)}:{m.group(2)}: {m.group(3)}")
            bad |= {json.loads(x) for x in near}
        if not bad:
            open(os.path.join(folder, "build.log"), "w").write(p.stdout)
            sys.exit(f"It doesn't build: {folder}/build.log")
        tried |= again
        fns = [f for f in fns if f["id"] not in bad]
    noted = os.path.join(folder, "noted.jsonl")
    if os.path.exists(noted):
        os.remove(noted)
    print("Running the tests", flush=True)
    p = subprocess.run(["swift", "test", "--skip-build", "--package-path", folder], env=dict(os.environ, CRA_NOTED=noted),
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    print("\n".join(p.stdout.strip().split("\n")[-3:]))
    known = {u.upper() for f in glob.glob(a.root + "/**/*.swift", recursive=True) for u in ID.findall(open(f, encoding="utf-8").read())}
    calls, values = {}, {}
    for line in open(noted, encoding="utf-8"):
        try:
            row = json.loads(tidy(line, known))
        except ValueError:
            continue
        fn, asked = every[row["id"]], row["in"]
        for _, name, t, _ in fn["params"]:
            v = asked.get(name)
            if t[0] == "func" and isinstance(v, dict):
                rows = []
                for r in v["table"]:
                    if r[0] not in [x[0] for x in rows]:
                        rows.append(r)
                easy = {("plain", "Bool"): False, ("plain", "String"): "", ("plain", "Int"): 0, ("plain", "Double"): 0}
                v = {"table": rows, "else": None if t[2][0] in ("opt", "void") else [] if t[2][0] == "arr" else rows[0][1] if rows else easy.get(t[2])}
                asked[name] = v
            split(a, v, t, values)
        if fn["receiver"]:
            split(a, asked.get("self"), fn["receiver"], values)
        if "out" in row:
            split(a, row["out"], fn["returns"], values)
        got = calls.setdefault(row["id"], {})
        got.setdefault(json.dumps(asked, sort_keys=True, ensure_ascii=False), asked)
    json.dump({"values": {t: varied(v, 200) for t, v in sorted(values.items())}, "calls": {i: varied(v, 250) for i, v in sorted(calls.items())}},
              open(out, "w", encoding="utf-8"), ensure_ascii=False)
    print(f"{sum(map(len, calls.values()))} questions to {len(calls)} functions, values of {len(values)} types, {os.path.getsize(out) // 1000} KB")


if __name__ == "__main__":
    main()

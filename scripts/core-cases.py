#!/usr/bin/env python3
"""CraCore's behaviour as cases any language can read: Packages/CraCore/Tests/Cases/README.md.

    scripts/core-cases.py check [name ...]        ask today's CraCore every case; exit 1 when an answer differs
    scripts/core-cases.py record [name ...]       write today's answers into the cases (their inputs stay)
    scripts/core-cases.py grow [name ...]         find cases for functions that have none (--again: for all of them, --more: more for those that have some)
    scripts/core-cases.py words [name ...]        ask every word of the tables in the code that no case has asked yet
    scripts/core-cases.py steady                  ask every case 20 times and remove those whose answer isn't always the same
    scripts/core-cases.py coverage                is every public function in coverage.tsv? No build; exit 1 when not
    scripts/core-cases.py check --with <program>  ask another program instead, such as the core in another language

A name is the start of a function's id or of its file. --library <dir> uses a CraCore already built there
(CraCore.swiftmodule and libCraCore.dylib), as scripts/test-core-cases.sh does. CRA_CASES_RECORD=1 turns check into record.
"""
import argparse, glob, hashlib, json, math, os, re, shutil, subprocess, sys, tempfile, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HERE = os.path.join(ROOT, "scripts/core-cases")
SOURCES = os.path.join(ROOT, "Packages/CraCore/Sources/CraCore")
CASES = os.environ.get("CRA_CASES_DIR") or os.path.join(ROOT, "Packages/CraCore/Tests/Cases")
BUILD = os.path.join(ROOT, "build/core-cases")
sys.path.insert(0, HERE)
import api as core  # noqa: E402

UUID = re.compile(r"\b[0-9A-Fa-f]{8}-(?:[0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}\b")
NEW_ID = "<a new id>"
LONG = 2000
MOST_MEMORY = 2 << 30
# What a function does besides answering. One that does any of it isn't recorded: the case would do it too.
TOUCHES = [
    (r"FileManager|FileHandle|\bfopen\(|\bunlink\(|contentsOfFile|contentsOf:\s*(?:url|file|URL)|write\(to|NSFileCoordinator|\bstat\(|\bopen\(|\brename\(|resourceValues|fileExists|CGImageSource", "reads or writes files"),
    (r"\bProcess\(\)|posix_spawn|\bfork\(|\bkill\(|\bsysctl|proc_pid|\bexecv", "runs or asks about processes"),
    (r"URLSession|NWConnection|(?<!\.)\bsocket\(|(?<!\.)\bconnect\(", "uses the network"),
    (r"UserDefaults|CFPreferences|SecItem", "reads this Mac's settings"),
    (r"\bBundle\.|dlsym|dlopen", "reads the app's bundle"),
    (r"Task\s*\{|Task\.sleep|DispatchQueue|DispatchSource|Timer\.|Thread\.|usleep\(|\bsleep\(", "waits or works in the background"),
]


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def canonical(v):
    return json.dumps(v, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def shorten(v):
    """Long texts as their length and SHA-256: a script or a style sheet is a file to share, not a case to read."""
    if isinstance(v, str) and len(v) > LONG:
        return {"characters": len(v), "sha256": hashlib.sha256(v.encode("utf-8", "surrogatepass")).hexdigest()}
    if isinstance(v, list):
        return [shorten(x) for x in v]
    if isinstance(v, dict):
        return {k: shorten(x) for k, x in v.items()}
    return v


def same(want, got):
    """Equal, with numbers to one part in a billion: the last bits of a power or a cosine differ between machines."""
    if isinstance(want, bool) or isinstance(got, bool) or want is None or got is None:
        return want is got
    if isinstance(want, (int, float)) and isinstance(got, (int, float)):
        return want == got or math.isclose(want, got, rel_tol=1e-9, abs_tol=1e-9)
    if type(want) is not type(got):
        return False
    if isinstance(want, str):
        if NEW_ID in want:
            parts = [re.escape(p) for p in want.split(NEW_ID)]
            return re.fullmatch(UUID.pattern.replace(r"\b", "").join(parts), got, re.S) is not None
        return want == got
    if isinstance(want, list):
        return len(want) == len(got) and all(same(a, b) for a, b in zip(want, got))
    return want.keys() == got.keys() and all(same(want[k], got[k]) for k in want)


def apart(want, got, at="out"):
    """[(where, what was there, what is there)]: the parts of an answer that differ, so one field of a sidebar can be read."""
    if same(want, got):
        return []
    if isinstance(want, dict) and isinstance(got, dict):
        gone = object()
        return [x for k in sorted(want.keys() | got.keys()) for x in
                ([(f"{at}.{k}", want.get(k, "nothing"), got.get(k, "nothing"))] if want.get(k, gone) is gone or got.get(k, gone) is gone
                 else apart(want[k], got[k], f"{at}.{k}"))]
    if isinstance(want, list) and isinstance(got, list) and len(want) == len(got):
        return [x for i, (a, b) in enumerate(zip(want, got)) for x in apart(a, b, f"{at}[{i}]")]
    return [(at, want, got)]


def settled(a, b):
    """(answer,) for two runs of one question, where ids made up in each become NEW_ID. None when they still differ."""
    if a == b:
        return (a,)
    ta, tb = canonical(a), canonical(b)
    ia, ib = set(UUID.findall(ta)), set(UUID.findall(tb))
    ua = UUID.sub(lambda m: m.group() if m.group() in ib else NEW_ID, ta)
    ub = UUID.sub(lambda m: m.group() if m.group() in ia else NEW_ID, tb)
    return (json.loads(ua),) if ua == ub else None


# -- Files ----------------------------------------------------------------------------------------------------------------

def case_file(source):
    return os.path.join(CASES, source[:-len(".swift")] + ".json")


def load(names=()):
    """{function id: {"takes", "gives", "cases", "file"}} from the case files."""
    out = {}
    for f in sorted(glob.glob(os.path.join(CASES, "**/*.json"), recursive=True)):
        if os.path.basename(f) == "types.json":
            continue
        d = json.loads(read(f))
        for fn in d["functions"]:
            if wanted(fn["id"], d["source"], names):
                out[fn["id"]] = dict(fn, file=d["source"])
    return out


def wanted(id, source, names):
    return not names or any(id.startswith(n) or source.startswith(n) for n in names)


def save(source, functions):
    """One case a line, so a changed answer is one changed line in a pull request."""
    path = case_file(source)
    functions = [f for f in functions if f["cases"]]
    if not functions:
        if os.path.exists(path):
            os.remove(path)
        return
    out = ['{"format": 1, "source": ' + json.dumps(source) + ', "functions": [']
    for i, f in enumerate(sorted(functions, key=lambda f: f["id"])):
        takes = ", ".join(f"[{json.dumps(n)}, {json.dumps(t)}]" for n, t in f["takes"])
        out.append(f'{{"id": {json.dumps(f["id"], ensure_ascii=False)}, "takes": [{takes}], "gives": {json.dumps(f["gives"])}, "cases": [')
        rows = []
        for c in f["cases"]:
            parts = [f'"name": {json.dumps(c["name"], ensure_ascii=False)}']
            if f["takes"]:
                parts.append(f'"in": {canonical(c["in"])}')
            if "out" in c:
                parts.append(f'"out": {canonical(c["out"])}')
            rows.append("  {" + ", ".join(parts) + "}")
        out.append(",\n".join(rows))
        out.append("]}" + ("," if i + 1 < len(functions) else ""))
    out.append("]}")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    text = "\n".join(out).replace("\u2028", "\\u2028").replace("\u2029", "\\u2029").replace("\x7f", "\\u007f") + "\n"
    if not os.path.exists(path) or read(path) != text:
        with open(path + ".new", "w", encoding="utf-8") as h:
            h.write(text)
        os.replace(path + ".new", path)


def store(functions):
    files = {}
    for f in functions.values():
        files.setdefault(f["file"], []).append(f)
    for source, fns in files.items():
        save(source, fns)


# -- Building and asking ----------------------------------------------------------------------------------------------------

def run(cmd, **kw):
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, **kw)
    return p.returncode, p.stdout


def read_api(library):
    """The API of the CraCore in `library`, kept until its module changes or a line moves in its source: api.py looks up each
    property there, and where it stands is in the .swiftsourceinfo beside the module."""
    module = os.path.join(library, "CraCore.swiftmodule")
    if os.path.isdir(module):
        module = sorted(glob.glob(os.path.join(module, "*.swiftmodule")))[0]
    key = hashlib.sha256()
    for path in (module, os.path.join(library, "CraCore.swiftsourceinfo")):
        if os.path.exists(path):
            with open(path, "rb") as h:
                key.update(h.read())
    key = key.hexdigest()[:12]
    into = os.path.join(BUILD, f"api-{key}")
    if not glob.glob(into + "/*.symbols.json"):
        for old in glob.glob(os.path.join(BUILD, "api-*")):
            shutil.rmtree(old, ignore_errors=True)
        tmp = tempfile.mkdtemp(prefix="reading.", dir=BUILD)
        try:
            core.extract(library, tmp)
        except BaseException:
            shutil.rmtree(tmp, ignore_errors=True)
            raise
        os.rename(tmp, into) if not os.path.exists(into) else shutil.rmtree(tmp)
    return core.API(sorted(glob.glob(into + "/*.symbols.json")), SOURCES)


def compile_answers(a, fns, flags, out, recording=False):
    """Builds the program that answers for `fns`. Functions whose call doesn't compile are left out and returned."""
    refused = {}
    work = tempfile.mkdtemp(prefix="glue.", dir=BUILD)
    try:
        while True:
            for f in glob.glob(work + "/*.swift"):
                os.remove(f)
            for name, text in a.glue(fns, recording=recording).items():
                with open(os.path.join(work, name), "w", encoding="utf-8") as h:
                    h.write(text)
            for f in ("Runtime.swift", "main.swift"):
                shutil.copy(os.path.join(HERE, f), work)
            files = sorted(glob.glob(work + "/*.swift"))
            swiftc = ["xcrun", "swiftc", "-swift-version", "5", "-suppress-warnings", "-module-name", "CoreCases"]
            # Not with -enable-batch-mode, with which this compiler removes the objects before it links them.
            code, log = run(swiftc + flags + [*files, "-o", out])
            if code == 0:
                return refused
            bad = {}
            for m in re.finditer(r"(\S+)/(\w+\.swift):(\d+):\d+: error: (.*)", log):
                rows = read(os.path.join(work, m.group(2))).split("\n")[:int(m.group(3))]
                at = next((r[3:] for r in reversed(rows) if r.startswith("// ")), None)
                if m.group(2).startswith("Calls") and at:
                    bad.setdefault(at, m.group(4))
                else:
                    sys.exit("The cases' own code doesn't compile:\n" + log[-6000:])
            if not bad:
                sys.exit("The cases' own code doesn't compile:\n" + log[-6000:])
            refused.update(bad)
            fns = [f for f in fns if f["id"] not in bad]
    finally:
        shutil.rmtree(work, ignore_errors=True)


def guarded(program, folder):
    """The command that runs `program` able to write only to `folder` and to reach neither the network nor this user's files."""
    home = os.path.expanduser("~")
    allow = " ".join(f"(subpath {json.dumps(os.path.realpath(p))})" for p in (ROOT, folder, os.path.dirname(os.path.abspath(program))))
    profile = (f"(version 1)(allow default)(deny network*)(deny process-exec*)(allow process-exec (literal {json.dumps(os.path.realpath(program))}))"
               f"(deny file-write*)(allow file-write* (subpath {json.dumps(os.path.realpath(folder))}) (literal \"/dev/null\"))"
               f"(deny file-read-data (subpath {json.dumps(home)}))(allow file-read-data {allow})(deny signal (target others))")
    return ["/usr/bin/sandbox-exec", "-p", profile, os.path.realpath(program)]


SAFE = None


# Ends a program ($1) that outgrows $3 KB, or whose asker ($2) has gone. In a session of its own, so it outlives the asker.
KEEPER = """while kill -0 "$1" 2>/dev/null; do
  rss=$(ps -o rss= -p "$1"); [ "${rss:-0}" -gt "$3" ] && { echo big; kill -9 "$1"; exit; }
  kill -0 "$2" 2>/dev/null || { kill -9 "$1"; exit; }
  sleep 0.2
done"""


def ask_some(program, questions, patience=10):
    """The answers to `questions`, in order, with the same surroundings on every Mac. A question that brings the program down
    or holds it up is answered {"died": ...}, and so is the rest of a function's once it did that a few times. It gets
    `patience` seconds and MOST_MEMORY a question, and ends with this script, however this one ends.
    scripts/coverage.py's variables stay out on purpose: a recording repeats what the code does, so running it isn't testing."""
    global SAFE
    out, deaths = [], {}
    env = {"PATH": "/usr/bin:/bin", "TZ": "UTC", "LANG": "en_US.UTF-8", "HOME": "/Users/me", "CFFIXED_USER_HOME": "/Users/me", "TMPDIR": "/tmp/"}
    with tempfile.TemporaryDirectory(prefix="core-cases.") as folder:
        q, a = os.path.join(folder, "q"), os.path.join(folder, "a")
        while len(out) < len(questions):
            id = questions[len(out)][0]
            if deaths.get(id, 0) >= 20:
                out.append({"died": "stops the program or takes too long, again and again"})
                continue
            with open(q, "w", encoding="utf-8") as h:
                h.writelines(canonical({"id": i, "in": v}) + "\n" for i, v in questions[len(out):])
            open(a, "w").close()
            command = guarded(program, folder) if SAFE is not False else [os.path.realpath(program)]
            p = subprocess.Popen(command + [q, a, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"], env=env, cwd="/", stdout=subprocess.DEVNULL,
                                 stderr=subprocess.PIPE)
            keeper = subprocess.Popen(["/bin/sh", "-c", KEEPER, "keeper", str(p.pid), str(os.getpid()), str(MOST_MEMORY >> 10)],
                                      stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, start_new_session=True)
            size, since, held = 0, time.time(), False
            while p.poll() is None:
                try:
                    p.wait(0.05 if time.time() - since < 1 else 0.25)
                except subprocess.TimeoutExpired:
                    now = os.path.getsize(a)
                    if now != size:
                        size, since = now, time.time()
                    elif time.time() - since > patience:
                        p.kill()
                        held = True
            with open(a, "rb") as h:
                lines = h.read().split(b"\n")
            err = p.stderr.read().decode(errors="replace")
            p.stderr.close()
            if p.returncode == 0:
                keeper.kill()
            big = p.returncode != 0 and "big" in keeper.stdout.read()
            keeper.stdout.close()
            keeper.wait()
            if p.returncode != 0 and not out and lines == [b""] and "sandbox" in err and SAFE is None:
                SAFE = False  # Already inside a sandbox, which can't start another.
                continue
            got = [json.loads(x) for x in lines[:-1]]
            out += got
            if len(out) < len(questions):
                if p.returncode == 0:
                    sys.exit(f"{program} answered {len(got)} of its questions and stopped: {err[-500:]}")
                why = f"uses more than {MOST_MEMORY >> 30} GB of memory" if big else f"takes more than {patience} s" if held else "stops the program"
                id, asked = questions[len(out)]
                if big or held:
                    print(f"Stopped at {id}, which {why}. Asked {canonical(asked)[:1500]}", file=sys.stderr, flush=True)
                deaths[id] = deaths.get(id, 0) + (7 if big or held else 1)
                out.append({"died": why})
    return out[:len(questions)]


def ask(program, questions, patience=10):
    """ask_some, one program at a time, each function's questions together."""
    parts, start = [], 0
    step = max(200, len(questions) // 16 + 1)
    while start < len(questions):
        end = min(len(questions), start + step)
        while end < len(questions) and questions[end][0] == questions[end - 1][0]:
            end += 1
        parts.append(questions[start:end])
        start = end
    return [x for p in parts for x in ask_some(program, p, patience)]


# -- What a function's own code says ------------------------------------------------------------------------------------------

def body(lines, line, col=0):
    """The declaration starting at `line` with its braces, as text."""
    text = "\n".join([lines[line][col:]] + lines[line + 1:line + 400])
    depth = paren = 0
    quoted = opened = False
    i = 0
    while i < len(text):
        c = text[i]
        if quoted:
            if c == "\\":
                i += 1
            elif c == '"' or c == "\n":
                quoted = False
        elif c == '"':
            quoted = True
        elif text.startswith("//", i):
            i = text.find("\n", i)
            if i < 0:
                break
        elif c in "([":
            paren += 1
        elif c in ")]":
            paren -= 1
        elif c == "{":
            depth += 1
            opened = True
        elif c == "}":
            depth -= 1
            if depth <= 0 and paren <= 0 and opened:
                return text[:i + 1]
        elif c == "\n" and not opened and paren <= 0 and not re.match(r"\s*(?:\{|->|where|\.|[?:+&|])", text[i + 1:]):
            return text[:i]
        i += 1
    return text


def touching(a):
    """{(file, name): why} for every function in CraCore that does something besides answering, itself or through another."""
    decl = re.compile(r"^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|static|private|fileprivate|internal|final|mutating|nonisolated|convenience|override|lazy)(?:\(set\))?\s+)*"
                      r"(?:func\s+(\w+)|var\s+(\w+)[^=\n]*\{|(init)\??\s*[(<])")
    bodies = {}
    for f in glob.glob(SOURCES + "/**/*.swift", recursive=True):
        rel = os.path.relpath(f, SOURCES)
        lines = a.lines(rel)
        for n, l in enumerate(lines):
            m = decl.match(l)
            if m:
                name = m.group(1) or m.group(2) or "init"
                # Without its comments: one that names URLSession doesn't use it.
                text = re.sub(r"(?m)(?<![:\"])//.*$", "", body(lines, n, m.start(m.lastindex)))
                bodies.setdefault((rel, name), []).append(text)
    bad = {}
    for key, texts in bodies.items():
        for pattern, why in TOUCHES:
            if any(re.search(pattern, t) for t in texts):
                bad[key] = why
                break
    defined = {}
    for (f, n) in bodies:
        defined.setdefault(n, set()).add(f)
    while True:
        more = {}
        sole = {n: w for (f, n), w in bad.items() if n != "init" and len(n) > 3 and len(defined[n]) == 1}
        near = {}
        for (f, n), w in bad.items():
            if n != "init":
                near.setdefault(f, {})[n] = w
        for key, texts in bodies.items():
            if key in bad:
                continue
            calls = set(re.findall(r"\b(\w+)\s*(?=[({])", "\n".join(t.split("{", 1)[-1] for t in texts)))
            hit = next((c for c in sorted(calls) if c in sole or c in near.get(key[0], {})), None)
            if hit:
                more[key] = sole.get(hit) or near[key[0]][hit]
        if not more:
            return bad
        bad.update(more)


# -- Commands -----------------------------------------------------------------------------------------------------------------

def described(a, fn):
    short = lambda t: a.swift(t).replace("CraCore.", "")
    takes = ([["self", short(fn["receiver"])]] if fn["receiver"] else []) + [[p[1], ("inout " if p[3] else "") + short(p[2])] for p in fn["params"]]
    return takes, short(fn["returns"])


def library_flags(library, objects=()):
    jobs = os.environ.get("CRA_SWIFTC_JOBS") or str(os.cpu_count() or 4)
    return ["-Onone", "-j", jobs, "-I", library, "-L", library, "-lCraCore", "-Xlinker", "-rpath", "-Xlinker", library,
            "-Xlinker", "-rpath", "-Xlinker", "@executable_path", *objects]


def program_for(args, have):
    """(program, {id: why it can't be asked any more})."""
    if args.with_program:
        return args.with_program, {}
    a = read_api(args.library)
    now = a.functions()
    gone, fns = {}, []
    for id, f in have.items():
        fn = now.get(id)
        if fn is None:
            gone[id] = "it's gone, or what it takes has other names"
        elif fn["why"]:
            gone[id] = f"it can't be asked any more: {fn['why']}"
        elif list(map(list, f["takes"])) != described(a, fn)[0] or f["gives"] != described(a, fn)[1]:
            gone[id] = "it takes or gives other types now"
        else:
            fns.append(fn)
    out = args.keep or os.path.join(BUILD, "answers")
    extra = os.environ.get("CRA_TEST_SWIFTC_FLAGS", "").split()
    for id, why in compile_answers(a, fns, library_flags(args.library) + extra, out).items():
        gone[id] = f"its call doesn't compile any more: {why}"
    return out, gone


def check(args):
    have = load(args.names)
    if not have:
        sys.exit("No cases here." if not args.names else f"No cases for {' '.join(args.names)}.")
    record = args.command == "record"
    program, gone = program_for(args, have)
    order = [(id, c) for id, f in sorted(have.items()) if id not in gone for c in f["cases"]]
    questions = [(id, c.get("in", {})) for id, c in order]
    if args.command == "steady":
        return steady(have, order, program, questions)
    answers = ask(program, questions)
    again = ask(program, questions) if record else answers
    wrong, new = [], 0
    for (id, c), got, second in zip(order, answers, again):
        if "out" not in got:
            wrong.append((id, c, "no answer: " + next(iter(got.values()), "") if "gone" not in got else "no answer: it isn't there"))
            continue
        answer = shorten(got["out"])
        if "out" in c and same(c["out"], answer):
            continue
        if record:
            answer = settled(answer, shorten(second["out"])) if "out" in second else None
            if answer is None:
                wrong.append((id, c, "it answers differently each time"))
                continue
            c["out"], new = answer[0], new + 1
        else:
            wrong.append((id, c, answer))
    if record:
        for id, why in gone.items():
            print(f"{id}: {why}. Its cases were removed; `scripts/core-cases.py grow` finds new ones.")
        everything = load()
        for id in have:
            everything[id] = have[id]
            everything[id]["cases"] = [c for c in have[id]["cases"] if "out" in c and id not in gone]
        store(everything)
        coverage_write(args, everything)
        print(f"{new} answers written, {len(order) - new} as before.")
        for id, c, why in wrong[:20]:
            print(f"  not recorded: {id}, case {c['name']}: {why}")
        return 0
    shown = {}
    for id, c, got in wrong:
        shown.setdefault(id, []).append((c, got))
    for id, rows in list(shown.items())[:25]:
        print(f"{have[id]['file']}: {id}")
        for c, got in rows[:3]:
            print(f"  case {c['name']}\n    asked  {canonical(c.get('in', {}))[:600]}")
            for at, was, now in apart(c.get("out"), got)[:4]:
                print(f"    {at} was {canonical(was)[:300]}\n    {at} is now {canonical(now)[:300]}")
        if len(rows) > 3:
            print(f"  and {len(rows) - 3} more of its cases")
    for id, why in list(gone.items())[:25]:
        print(f"{have[id]['file']}: {id}: {why}")
    total = sum(len(f["cases"]) for f in have.values())
    if wrong or gone:
        print(f"\n{len(wrong)} of {total} cases answer differently, in {len(shown)} functions" + (f"; {len(gone)} functions can't be asked" if gone else "") + ".\n"
              "Not meant? The change broke something: fix the change. Meant? CRA_CASES_RECORD=1 scripts/test-core-cases.sh writes the new\n"
              "answers, and the pull request shows each one.")
        return 1
    print(f"{total} cases for {len(have)} functions and values answer as recorded.")
    missing = coverage_missing()
    if missing:
        print(f"New since the last recording, without cases: {len(missing)}, such as {missing[0]}. `scripts/core-cases.py grow` finds some.")
    return 0


def steady(have, order, program, questions, times=20):
    """Swift gives each process its own order of a set and a dictionary, so an answer that hangs on it (two rows as good, one
    kept) changes from run to run. Such a case says nothing about another core, and would fail a check now and then."""
    odd = {}
    for turn in range(times):
        for (id, c), got in zip(order, ask(program, questions)):
            if "gone" in got:
                sys.exit(f"{program} doesn't have {id}: nothing removed. scripts/test-core-cases.sh leaves one with all of them in build/core-cases/answers.")
            if "out" not in got or not same(c.get("out"), shorten(got["out"])):
                odd.setdefault(id, {})[c["name"]] = turn
    for id, names in odd.items():
        have[id]["cases"] = [c for c in have[id]["cases"] if c["name"] not in names]
        print(f"{have[id]['file']}: {id}: {len(names)} removed, {len(have[id]['cases'])} left")
    store({id: have[id] for id in odd} | {id: f for id, f in load().items() if id not in odd})
    print(f"{sum(map(len, odd.values()))} of {len(order)} cases removed after {times} runs.")
    return 0


def quick_ids():
    """The public functions and values in the sources, read without a compiler: {(file, name)}."""
    out = set()
    for f in glob.glob(SOURCES + "/**/*.swift", recursive=True):
        rel = os.path.relpath(f, SOURCES)
        if rel.startswith("Mobile/"):
            continue
        for m in re.finditer(r"(?m)^\s*(?:@\w+(?:\([^)\n]*\))?\s+)*public\s+(?:(?:static|mutating|nonisolated|final|class)\s+)*func\s+(\w+)", read(f)):
            out.add((rel, m.group(1)))
    return out


def coverage_rows():
    """[(file, function, why it has no cases)] from coverage.tsv."""
    path = os.path.join(CASES, "coverage.tsv")
    if not os.path.exists(path):
        return []
    rows = [l.rstrip("\n").split("\t") for l in read(path).splitlines(True) if l.strip() and not l.startswith("#")]
    return [r for r in rows if len(r) == 3]


UNSEEN = "new: not looked at yet"


def coverage_missing(have=None):
    """Public functions in the sources that are neither in a case file nor in coverage.tsv, or listed there as not looked at:
    `record` does that to one that takes something else now, whose cases can't be asked any more."""
    have = have if have is not None else load()
    listed = {(f, re.split(r"[( ]", id)[0].split(".")[-1]) for f, id in
              [(r[0], r[1]) for r in coverage_rows() if r[2] != UNSEEN] + [(x["file"], id) for id, x in have.items()]}
    return sorted(f"{f}: {n}" for f, n in quick_ids() - listed)


def coverage_write(args, have, why=None):
    """coverage.tsv: each public function and value of CraCore without cases, and why. The rest are in the case files."""
    a = read_api(args.library)
    old = {r[1]: r[2] for r in coverage_rows()}
    rows, total = [], 0
    for id, fn in a.functions().items():
        if fn["file"].startswith("Mobile/"):
            continue
        total += 1
        if id not in have or not have[id]["cases"]:
            rows.append((fn["file"], id, (why or {}).get(id) or fn["why"] or old.get(id) or UNSEEN))
    with open(os.path.join(CASES, "coverage.tsv"), "w", encoding="utf-8") as h:
        h.write("# Written by scripts/core-cases.py: the public functions and values of CraCore outside Mobile/ that have no cases, and why.\n"
                "# Every other one is in the case file named after its source file. `scripts/core-cases.py coverage` counts them.\n"
                "# file\tfunction\twhy not\n")
        h.writelines("\t".join(r) + "\n" for r in sorted(rows))
    return total


def coverage(args):
    have, rows = load(), coverage_rows()
    missing = coverage_missing(have)
    values = [f for f in have.values() if not f["takes"]]
    print(f"{len(have)} of {len(have) + len(rows)} public functions and values have cases, {sum(len(f['cases']) for f in have.values())} in all: "
          f"{len(have) - len(values)} functions and {len(values)} constants.")
    files = {}
    for f in have.values():
        files.setdefault(f["file"], [0, 0])[0] += 1
    for r in rows:
        files.setdefault(r[0], [0, 0])[1] += 1
    none = sorted(f for f, (n, m) in files.items() if not n)
    print(f"Source files with none recorded: {', '.join(none) or 'none'}.")
    for m in missing:
        print(f"  neither recorded nor in coverage.tsv: {m}")
    if missing:
        print("`scripts/core-cases.py grow` looks for cases for them and lists the rest.")
    return 1 if missing else 0


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("command", choices=["check", "record", "steady", "grow", "words", "coverage"])
    p.add_argument("names", nargs="*")
    p.add_argument("--library", default=None)
    p.add_argument("--with", dest="with_program")
    p.add_argument("--keep", help="leave the answering program here")
    p.add_argument("--again", action="store_true", help="grow: also for functions that have cases")
    p.add_argument("--more", action="store_true", help="grow: add cases to functions that have some, and leave those as they are")
    p.add_argument("--kept", help="grow: a file of values the tests used, from scripts/core-cases/capture.py")
    args = p.parse_args()
    if args.command == "coverage":
        return coverage(args)
    if args.command == "check" and os.environ.get("CRA_CASES_RECORD") == "1":
        args.command = "record"
    os.makedirs(BUILD, exist_ok=True)
    if args.command == "grow":
        import grow
        return grow.main(args, sys.modules[__name__])
    if args.command == "words":
        import grow
        return grow.words(args, sys.modules[__name__])
    if not args.library and not args.with_program:
        sys.exit("Run scripts/test-core-cases.sh, which builds CraCore first, or pass --library or --with.")
    return check(args)


if __name__ == "__main__":
    sys.exit(main())

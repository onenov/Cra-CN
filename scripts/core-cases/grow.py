"""Finds cases: asks each function many inputs (inputs.py) and keeps the few that reach the most of CraCore's code or get
another answer. Run through `scripts/core-cases.py grow`."""
import glob, json, os, re, shutil, subprocess, sys, time

import api as core
import inputs
import words as tables


def build(c):
    """CraCore as a static library that counts what runs, with the answering program linked in: {id: why it can't}."""
    folder = os.path.join(c.BUILD, "recording")
    os.makedirs(folder, exist_ok=True)
    sources = sorted(glob.glob(c.SOURCES + "/**/*.swift", recursive=True))
    newest = max(os.path.getmtime(f) for f in sources)
    library = os.path.join(folder, "libCraCore.a")
    count = ["-profile-generate", "-profile-coverage-mapping"]
    if not os.path.exists(library) or os.path.getmtime(library) < newest:
        print("Building CraCore with counters", flush=True)
        objects = os.path.join(folder, "objects")
        shutil.rmtree(objects, ignore_errors=True)
        os.makedirs(objects)
        code, log = c.run(["xcrun", "swiftc", "-swift-version", "5", "-parse-as-library", "-suppress-warnings", "-Onone", "-j", "4", "-enable-batch-mode",
                           "-c", "-emit-module", "-module-name", "CraCore", "-emit-module-path", folder + "/CraCore.swiftmodule",
                           *count, *sources], cwd=objects)
        if code:
            sys.exit(log[-4000:])
        # Archived here: with -enable-batch-mode the compiler's own -emit-library -static leaves files out.
        subprocess.run(["xcrun", "libtool", "-static", "-o", library] + sorted(glob.glob(objects + "/*.o")), check=True, stderr=subprocess.DEVNULL)
        shutil.rmtree(objects)
        subprocess.run(["xcrun", "clang", "-O2", "-c", os.path.join(c.HERE, "seen.c"), "-o", folder + "/seen.o"], check=True)
    return folder


def literals_of(c, a, fns):
    """{id: (near, far)}: the texts and numbers in each function's own code and file, and in the tests that name it."""
    tests = {f: open(f, encoding="utf-8").read() for f in glob.glob(c.ROOT + "/Packages/CraCore/Tests/CraCoreTests/**/*.swift", recursive=True)}
    words = {}
    for f, t in tests.items():
        for w in set(re.findall(r"\w+", t)):
            words.setdefault(w, []).append(f)
    out, whole = {}, {}
    for fn in fns:
        lines = a.lines(fn["file"])
        if fn["file"] not in whole:
            whole[fn["file"]] = inputs.literals("\n".join(lines))
        near = inputs.literals(c.body(lines, fn["line"])) if fn["kind"] != "coded" else ([], [])
        owner = fn["owner"].split(".")[-1]
        texts, numbers = list(whole[fn["file"]][0]), list(whole[fn["file"]][1])
        for f in words.get(owner, [])[:6]:
            if fn["name"] and re.search(rf"\b{re.escape(fn['name'])}\b", tests[f]):
                t = tests[f]
                spots = [t[max(0, m.start() - 300):m.end() + 500] for m in re.finditer(rf"\b{re.escape(fn['name'])}\b", t)][:12]
                x, n = inputs.literals("\n".join(s.split("\n", 1)[-1].rsplit("\n", 1)[0] for s in spots))
                near = (near[0] + x, near[1] + n)
        out[fn["id"]] = ((near[0][:400], sorted(set(near[1]))[:200]), (texts[:600], numbers[:200]))
    return out


def smaller(c, program, cases, rounds=7):
    """{key: input} for the cases whose answer stays the same without parts of their input: fewer settings, tabs or rows to
    read past. `cases` is {key: (input, answer)}."""
    def spots(v, path=(), depth=0):
        """Every place something can be left out: a field of an object or an entry of a list, outermost first."""
        if depth > 5:
            return []
        out = []
        if isinstance(v, dict):
            for k in sorted(v):
                out += ([path + (k,)] if path else []) + spots(v[k], path + (k,), depth + 1)
        elif isinstance(v, list):
            for i, x in enumerate(v):
                out += [path + (i,)] + spots(x, path + (i,), depth + 1)
        return out

    def without(v, gone, path=()):
        if isinstance(v, dict):
            return {k: without(x, gone, path + (k,)) for k, x in v.items() if path + (k,) not in gone}
        if isinstance(v, list):
            return [without(x, gone, path + (i,)) for i, x in enumerate(v) if path + (i,) not in gone]
        return v

    now, parts = {k: v for k, (v, _) in cases.items()}, 4
    for turn in range(rounds):
        tries = []
        for k in now:
            s = sorted(spots(now[k]), key=len)[:400]
            if not s or len(c.canonical(now[k])) < 300:
                continue
            step = max(1, -(-len(s) // parts))
            tries += [(k, set(s[i:i + step])) for i in range(0, len(s), step)]
        answers = c.ask(program, [(k[0], without(now[k], g)) for k, g in tries], patience=3)
        fine = {}
        for (k, g), got in zip(tries, answers):
            if "out" in got and got["out"] == cases[k][1]:
                fine.setdefault(k, []).append(g)
        # All that could go alone, together; when that changes the answer, the largest of them.
        both = [(k, set().union(*gs)) for k, gs in fine.items()]
        for (k, g), got in zip(both, c.ask(program, [(k[0], without(now[k], g)) for k, g in both], patience=3)):
            now[k] = without(now[k], g if got.get("out", ()) == cases[k][1] else max(fine[k], key=lambda g: len(c.canonical(now[k])) - len(c.canonical(without(now[k], g)))))
        parts = min(64, parts * 2)
    return now


def main(args, c):
    t0 = time.time()
    folder = build(c)
    a = c.read_api(folder)
    have, now = c.load(), a.functions()
    have = {id: f for id, f in have.items() if id in now}
    bad = c.touching(a)
    why, fns = {}, []
    for id, fn in now.items():
        if fn["file"].startswith("Mobile/") or fn["why"]:
            continue
        if fn["kind"] != "coded" and (fn["file"], fn["name"]) in bad:
            why[id] = bad[(fn["file"], fn["name"])]
            if id not in have:
                continue
        if c.wanted(id, fn["file"], args.names) and (id not in have or args.again or args.more):
            fns.append(fn)
    print(f"Looking for cases for {len(fns)} functions and values", flush=True)
    kept = json.load(open(args.kept)) if args.kept else {"values": {}, "calls": {}}
    program = args.program = os.path.join(folder, "answers")
    for id, reason in c.compile_answers(a, fns, ["-Onone", "-j", "4", "-I", folder, os.path.join(folder, "libCraCore.a"),
                                                 os.path.join(folder, "seen.o"), "-profile-generate"], program, recording=True).items():
        why[id] = "its call doesn't compile: " + reason
    fns = [f for f in fns if f["id"] not in why or f["id"] in have]
    print(f"Built in {time.time() - t0:.0f} s; {len(why)} left out", flush=True)
    enums = {}
    names = [t["path"] for t in a.enums()]
    for path, got in zip(names, c.ask_some(program, [("enum " + p, {}) for p in names])):
        enums[path] = got.get("out") or []
    # The tests' values by type, a varied few of each: also those inside other values, where the type of a part is known.
    # Small ones: a case is there to be read, and a sidebar of forty tabs says little that one of six doesn't.
    values = {}
    for t, v in kept["values"].items():
        sized = sorted(((len(c.canonical(x)), i) for i, x in enumerate(v)))
        few = {i for n, (size, i) in enumerate(sized) if size < 5000 or n < 3}
        values[t] = [x for i, x in enumerate(v) if i in few]
    for id in have:
        for case in have[id]["cases"]:
            for name, t in have[id]["takes"]:
                if t in a.bypath and case.get("in", {}).get(name) is not None and len(values.setdefault(t, [])) < 200:
                    values[t].append(case["in"][name])
    make = inputs.Inputs(a, enums, values)
    words = literals_of(c, a, fns)

    def parts(fn):
        return ([("self", fn["receiver"])] if fn["receiver"] else []) + [(p[1], p[2]) for p in fn["params"]]

    def fresh(fn, n, salt):
        near, far = words[fn["id"]]
        out = []
        for i in range(n):
            make.begin(f"{fn['id']} {salt} {i}", near, far)
            out.append({name: make.make(t) for name, t in parts(fn)})
        return out

    def changed(fn, found, n, salt):
        near, far = words[fn["id"]]
        out = []
        for i in range(n):
            make.begin(f"{fn['id']} {salt} {i}", near, far)
            v = dict(make.r.choice(found))
            for name, t in parts(fn):
                if len(v) == 1 or make.r.random() < 0.5:
                    v[name] = make.change(v[name], t)
            out.append(v)
        return out

    asked = {f["id"]: {} for f in fns}  # {id: {input text: (input, from)}}
    replies = {f["id"]: {} for f in fns}
    order = {f["id"]: [] for f in fns}

    def put(batch):
        questions = []
        for fn, vs, origin in batch:
            # What was asked before in the same order first, or the counters would call all of it new again.
            for t in order[fn["id"]]:
                if replies[fn["id"]][t].get("new"):
                    questions.append((fn["id"], asked[fn["id"]][t][0], None))
            for v in vs:
                t = c.canonical(v)
                if t not in asked[fn["id"]] and len(t) < 60000:
                    asked[fn["id"]][t] = (v, origin)
                    order[fn["id"]].append(t)
                    questions.append((fn["id"], v, t))
        for (id, _, t), got in zip(questions, c.ask(program, [q[:2] for q in questions], patience=3)):
            if t:
                replies[id][t] = got

    simple = [f for f in fns if not parts(f)]
    put([(f, [{}], "value") for f in simple])
    rest = [f for f in fns if parts(f)]
    every = {}
    for f in rest:
        every[f["id"]] = make.all(parts(f), 160)
    put([(f, [x["in"] for x in have.get(f["id"], {}).get("cases", [])], "kept") for f in rest])
    put([(f, kept["calls"].get(f["id"], [])[:250], "tests") for f in rest])
    if args.more:
        return add(args, c, a, fns, have, order, asked, replies, enums)
    put([(f, every[f["id"]] if every[f["id"]] is not None else fresh(f, 110, "first"), "edge") for f in rest])
    print(f"First inputs asked at {time.time() - t0:.0f} s", flush=True)
    for turn in range(3):
        batch = []
        for f in rest:
            if every[f["id"]] is not None:
                continue
            r = replies[f["id"]]
            found = [asked[f["id"]][t][0] for t in order[f["id"]] if r[t].get("new")]
            fine = sum("out" in x for x in r.values())
            if found:
                batch.append((f, changed(f, found, 70, f"turn {turn}") + fresh(f, 30, f"more {turn}"), "edge"))
            elif not fine:
                batch.append((f, fresh(f, 150, f"more {turn}"), "edge"))
        put(batch)
        print(f"Turn {turn + 1} at {time.time() - t0:.0f} s", flush=True)

    # Which to keep.
    chosen = {}
    for f in fns:
        id, r = f["id"], replies[f["id"]]
        good = [t for t in order[id] if "out" in r[t] and len(c.canonical(c.shorten(r[t]["out"]))) < 60000]
        if not good:
            died = next((x["died"] for x in r.values() if "died" in x), None)
            why[id] = f"{died} on every input tried" if died else "no input it takes was found" if r else "never asked"
            continue
        chosen[id] = sorted([t for t in good if r[t].get("new")], key=lambda t: (len(t) > 12000, asked[id][t][1] == "edge", -r[t]["new"], len(t)))
    # Once more in the best order, so each one kept reaches something the ones before it don't.
    questions = [(id, asked[id][t][0], t) for id in chosen for t in chosen[id]]
    news = {}
    for (id, _, t), got in zip(questions, c.ask(program, [q[:2] for q in questions], patience=3)):
        news.setdefault(id, {})[t] = got.get("new") or 0
    for id, small in smaller(c, program, {(id, t): (asked[id][t][0], replies[id][t]["out"]) for id in chosen for t in chosen[id]
                                          if news[id][t] and len(t) > 700}).items():
        id, t = id
        u = c.canonical(small)
        if u in asked[id]:
            continue  # Another case already is this one.
        asked[id][u], replies[id][u], news[id][u] = (small, asked[id][t][1]), replies[id][t], news[id][t]
        chosen[id][chosen[id].index(t)] = u
        order[id].append(u)
    print(f"Made smaller at {time.time() - t0:.0f} s", flush=True)
    final = {}
    for f in fns:
        id = f["id"]
        if id not in chosen:
            continue
        r = replies[id]
        length = c.body(a.lines(f["file"]), f["line"]).count("\n") if f["kind"] != "coded" else 40
        most, budget = min(28, 8 + length // 3), 3500 + 120 * min(length, 100)
        if every.get(id) is not None:
            most, budget = max(most, 32), max(budget, 6000)
        if id.startswith(("SidebarMerge.", "SettingsMerge.", "EaselMerge.")):
            most, budget = 90, 200000
        pick, spent, answers = [], 0, set()
        reach = [t for t in chosen[id] if news[id][t]]
        others = [t for t in order[id] if "out" in r[t] and t not in set(reach)]
        others.sort(key=lambda t: (len(t) > 1500, asked[id][t][1] == "edge"))
        for group, limit in ((reach, most), (others, max(6, most // 2) if every.get(id) is None else most)):
            for t in group:
                if len(pick) >= limit:
                    break
                answer = c.canonical(c.shorten(r[t]["out"]))
                size = len(t) + len(answer)
                if group is others and answer in answers and every.get(id) is None:
                    continue
                if pick and spent + size > budget:
                    continue
                answers.add(answer)
                pick.append(t)
                spent += size
        final[id] = pick
    # Asked twice more, in processes of their own: an answer that depends on the moment isn't kept.
    questions = [(id, asked[id][t][0], t) for id in final for t in final[id]]
    one, two = (c.ask(program, [q[:2] for q in questions], patience=3) for _ in range(2))
    result, unsteady = {}, {}
    for (id, v, t), x, y in zip(questions, one, two):
        if "out" not in x or "out" not in y:
            unsteady[id] = unsteady.get(id, 0) + 1
            continue
        answer = c.settled(c.shorten(x["out"]), c.shorten(y["out"]))
        first = c.shorten(replies[id][t]["out"])
        if answer is None or not c.same(answer[0], first):
            unsteady[id] = unsteady.get(id, 0) + 1
            continue
        result.setdefault(id, []).append(dict({"in": v} if v else {}, out=answer[0], origin=asked[id][t][1]))
    everything = have
    for f in fns:
        id = f["id"]
        cases = result.get(id, [])
        if unsteady.get(id, 0) > len(cases):
            cases = []
        if not cases:
            why.setdefault(id, "answers differently each time (the time, chance or a set's order)" if id in unsteady else "no case found")
            everything.pop(id, None) if id in everything and not everything[id]["cases"] else None
            continue
        takes, gives = c.described(a, f)
        old = {c.canonical(x.get("in", {})): x["name"] for x in everything.get(id, {}).get("cases", [])}
        named, count = [], {}
        for x in cases:
            kind = {"tests": "from the tests", "edge": "edge", "kept": "kept", "value": "value"}[x.pop("origin")]
            name = old.get(c.canonical(x.get("in", {})))
            if not name:
                count[kind] = count.get(kind, 0) + 1
                name = kind if kind == "value" else f"{kind} {count[kind]}"
            named.append(dict(x, name=name))
        everything[id] = dict(id=id, takes=takes, gives=gives, cases=named, file=f["file"])
    tables.add(c, program, everything, [f["id"] for f in fns])
    c.store(everything)
    c.coverage_write(type("A", (), {"library": folder}), everything, why)
    types_write(c, a, enums, everything)
    print(f"{sum(len(f['cases']) for f in everything.values())} cases for {len(everything)} functions and values in {time.time() - t0:.0f} s")
    return 0


def words(args, c):
    """The words of the tables in functions that have cases already; the cases there are stay."""
    folder = build(c)
    a, have = c.read_api(folder), c.load()
    now = a.functions()
    fns = [now[id] for id, f in have.items() if id in now and not now[id]["why"] and c.wanted(id, f["file"], args.names)]
    program = os.path.join(folder, "words")
    flags = ["-Onone", "-j", "4", "-I", folder, os.path.join(folder, "libCraCore.a"), os.path.join(folder, "seen.o"), "-profile-generate"]
    refused = c.compile_answers(a, fns, flags, program)
    tables.add(c, program, have, [f["id"] for f in fns if f["id"] not in refused])
    c.store(have)
    return 0


def add(args, c, a, fns, have, order, asked, replies, enums):
    """--more: the cases there are stay as they are. Beside them come questions the tests ask that take another way through
    the code, or the same way to another kind of answer: a last `a <= b` reaches the same code whether it's true or not."""
    def kind(out):
        if isinstance(out, dict) and set(out) == {"result", "self"}:
            return kind(out["result"])
        return c.canonical(out) if out is None or isinstance(out, bool) else c.canonical(out) if isinstance(out, str) and len(out) < 24 else \
            [] if out == [] else type(out).__name__
    pick = {}
    for f in fns:
        id, r = f["id"], replies[f["id"]]
        old = {c.canonical(x.get("in", {})) for x in have.get(id, {}).get("cases", [])}
        if not old or not f["params"] and not f["receiver"]:
            continue
        ways = {(r[t].get("way"), c.canonical(kind(r[t]["out"]))) for t in old if t in r and "out" in r[t]}
        spent, some = 0, []
        for t in sorted((t for t in order[id] if t not in old and "out" in r[t] and asked[id][t][1] == "tests"), key=len):
            way = (r[t].get("way"), c.canonical(kind(r[t]["out"])))
            size = len(t) + len(c.canonical(c.shorten(r[t]["out"])))
            if way in ways or len(some) >= 8 or spent + size > 6000:
                continue
            ways.add(way)
            some.append(t)
            spent += size
        if some:
            pick[id] = some
    questions = [(id, asked[id][t][0], t) for id in pick for t in pick[id]]
    one, two = (c.ask(args.program, [q[:2] for q in questions], patience=3) for _ in range(2))
    added = 0
    for (id, v, t), x, y in zip(questions, one, two):
        answer = c.settled(c.shorten(x["out"]), c.shorten(y["out"])) if "out" in x and "out" in y else None
        if answer is None or not c.same(answer[0], c.shorten(replies[id][t]["out"])):
            continue
        names = {k["name"] for k in have[id]["cases"]}
        n = next(n for n in range(1, 10000) if f"from the tests {n}" not in names)
        have[id]["cases"].append({"name": f"from the tests {n}", "in": v, "out": answer[0]})
        added += 1
    c.store(have)
    types_write(c, a, enums, have)
    print(f"{added} cases added to {len(pick)} functions")
    return 0


def types_write(c, a, enums, have):
    """types.json: what each type named in the cases is made of."""
    seen, now = set(), a.functions()
    for id in have:
        fn = now[id]
        for p in fn["params"]:
            a.uses(p[2], "read", seen)
        if fn["receiver"]:
            a.uses(fn["receiver"], "read", seen)
        a.uses(fn["returns"], "write", seen)
    short = lambda t: a.swift(t).replace("CraCore.", "") if isinstance(t, tuple) else f"({t})"
    rows = []
    for path in sorted({p for p, _ in seen}):
        d = a.bypath[path]
        row = {"source": d["file"]}
        if d["coded"]:
            row["file form"] = True
        if d["kind"] == "enum":
            row["enum"] = {n: [[l or "", short(t)] for l, t in p] if p else None for n, p in d["cases"]}
            if enums.get(path):
                row["written"] = enums[path]
        else:
            row["struct"] = {n: short(t) for n, t, _ in d["stored"]}
            if d["init"]:
                row["made from"] = [[p[0] or p[1], short(p[2])] for p in d["init"][0]]
        rows.append(f"  {json.dumps(path)}: {json.dumps(row, ensure_ascii=False)}")
    with open(os.path.join(c.CASES, "types.json"), "w", encoding="utf-8") as h:
        h.write("{\n" + ",\n".join(rows) + "\n}\n")

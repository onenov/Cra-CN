"""CraCore's public API as the compiler describes it (swift-symbolgraph-extract), and the Swift that calls it.

Used by scripts/core-cases.py. A type is a tuple: ("plain", "String"), ("named", "SidebarItem"), ("opt", T), ("arr", T),
("set", T), ("dict", K, V), ("range", T), ("closed", T), ("tuple", ((label, T), ...)), ("func", (T, ...), R), ("any",),
("void",). Unsupported carries the reason that ends up in coverage.tsv.
"""
import json, os, re, subprocess

PLAIN = {n: n for n in "Bool String Int Int8 Int16 Int32 Int64 UInt UInt8 UInt16 UInt32 UInt64 Double CGFloat Float UUID "
         "URL Date Data Character CGPoint CGSize CGVector CGRect Substring".split()}
PLAIN["TimeInterval"] = "Double"
INTS = {n for n in PLAIN if n.startswith(("Int", "UInt"))}


class Unsupported(Exception):
    pass


class API:
    def __init__(self, graphs, source_root):
        self.root = source_root
        self.types, self.alias, self.funcs, self.members, self.coded = {}, {}, [], {}, set()
        self.sources = {}
        self.stands = set()  # The generic parameters a text stands in for, while one function is read.
        symbols, conforms = [], {}
        for g in graphs:
            with open(g, encoding="utf-8") as h:
                d = json.load(h)
            symbols += [s for s in d["symbols"] if "location" in s]
            for r in d["relationships"]:
                if r["kind"] == "conformsTo":
                    conforms.setdefault(r["source"], set()).add(r["target"])
        for s in symbols:
            k, p = s["kind"]["identifier"], s["identifier"]["precise"]
            path = ".".join(s["pathComponents"])
            if k in ("swift.struct", "swift.enum", "swift.class", "swift.protocol"):
                kind = k[6:]
                self.types[p] = dict(path=path, kind=kind, cases=[], stored=[], inits=[], file=self.file(s),
                                     generic="swiftGenerics" in s, sendable=True,
                                     coded={"s:Se", "s:SE"} <= conforms.get(p, set()),
                                     hashable="s:SH" in conforms.get(p, set()))
            elif k == "swift.typealias":
                self.alias[p] = s
        self.bypath = {t["path"]: t for t in self.types.values()}
        for s in symbols:
            self.add(s)
        self.settle()

    def file(self, s):
        return s["location"]["uri"].split("/Sources/CraCore/", 1)[1]

    def lines(self, f):
        if f not in self.sources:
            with open(os.path.join(self.root, f), encoding="utf-8") as h:
                self.sources[f] = h.read().split("\n")
        return self.sources[f]

    # -- types ------------------------------------------------------------------------------------------------------

    def tokens(self, frags):
        out = []
        for f in frags:
            k, sp = f["kind"], f["spelling"]
            if k == "typeIdentifier":
                out.append(("type", sp, f.get("preciseIdentifier")))
            elif k in ("externalParam", "internalParam"):
                out.append(("word", sp))
            elif k == "attribute":
                if sp != "@":
                    out.append(("attr", sp))
            else:
                for m in re.finditer(r"->|[A-Za-z_]\w*|`\w+`|[^\s\w]", sp):
                    t = m.group()
                    out.append(("word", t) if re.match(r"[\w`]", t) else ("sym", t))
        return out

    def parse(self, frags):
        self.t, self.i = self.tokens(frags), 0
        t = self.type()
        return t

    def peek(self, v=None):
        if self.i >= len(self.t):
            return None if v is None else False
        return self.t[self.i] if v is None else self.t[self.i][1] == v and self.t[self.i][0] == "sym"

    def eat(self, v):
        if not self.peek(v):
            raise Unsupported(f"a type this script can't read ({' '.join(x[1] for x in self.t)[:80]})")
        self.i += 1

    def type(self):
        while self.peek() and self.peek()[0] in ("attr", "word") and self.peek()[1] != "Any":
            w = self.peek()[1]
            if self.peek()[0] == "word" and w not in ("inout", "any", "borrowing", "consuming", "sending", "nonisolated"):
                raise Unsupported("a generic type")
            if w == "inout":
                raise Unsupported("a function given to it changes what it's given")
            self.i += 1
        tok = self.peek()
        if tok is None:
            raise Unsupported("a type this script can't read")
        if tok[1] == "[" and tok[0] == "sym":
            self.i += 1
            a = self.type()
            if self.peek(":"):
                self.i += 1
                t = ("dict", a, self.type())
            else:
                t = ("arr", a)
            self.eat("]")
        elif tok[1] == "(" and tok[0] == "sym":
            self.i += 1
            parts = []
            while not self.peek(")"):
                label = None
                if self.peek()[0] == "word" and self.i + 1 < len(self.t) and self.t[self.i + 1][1] == ":":
                    label = self.peek()[1]
                    self.i += 2
                elif self.peek()[0] == "word" and self.i + 2 < len(self.t) and self.t[self.i + 2][1] == ":":
                    label = self.peek()[1]
                    self.i += 3
                parts.append((None if label == "_" else label, self.type()))
                if self.peek(","):
                    self.i += 1
            self.eat(")")
            while self.peek() and self.peek()[0] == "word" and self.peek()[1] in ("throws", "async"):
                raise Unsupported("a closure that throws or waits")
            if self.peek("->"):
                self.i += 1
                return ("func", tuple(p[1] for p in parts), self.type())
            t = ("void",) if not parts else parts[0][1] if len(parts) == 1 else ("tuple", tuple(parts))
        elif tok[1] == "Any":
            self.i += 1
            t = ("any",)
        elif tok[0] == "type":
            self.i += 1
            while self.peek(".") and self.i + 1 < len(self.t) and self.t[self.i + 1][0] == "type":
                tok = (tok[0], tok[1] + "." + self.t[self.i + 1][1], self.t[self.i + 1][2])
                self.i += 2
            args = []
            if self.peek("<"):
                self.i += 1
                while not self.peek(">"):
                    args.append(self.type())
                    if self.peek(","):
                        self.i += 1
                self.eat(">")
            t = self.named(tok, args)
        else:
            raise Unsupported("a type this script can't read")
        while self.peek("?") or self.peek("!"):
            self.i += 1
            if t[0] == "opt":
                raise Unsupported("an optional of an optional")
            t = ("opt", t)
        return t

    def named(self, tok, args):
        _, name, precise = tok
        if name in self.stands:
            return ("plain", "String")
        if precise in self.alias:
            keep = self.t, self.i
            fr = self.alias[precise]["declarationFragments"]
            at = next(i for i, f in enumerate(fr) if "=" in f["spelling"])
            fr = [dict(fr[at], spelling=fr[at]["spelling"].split("=", 1)[1])] + fr[at + 1:]
            t = self.parse(fr)
            self.t, self.i = keep
            return t
        if precise in self.types:
            t = self.types[precise]
            if t["generic"]:
                raise Unsupported("a generic type")
            if t["kind"] in ("class", "protocol"):
                raise Unsupported(f"{t['path']} is a {t['kind']}")
            return ("named", t["path"])
        if name in PLAIN:
            return ("plain", PLAIN[name])
        if name == "Any":
            return ("any",)
        if name == "Void":
            return ("void",)
        if name in ("Set", "Array", "Optional") and len(args) == 1:
            return ({"Set": "set", "Array": "arr", "Optional": "opt"}[name], args[0])
        if name == "Dictionary" and len(args) == 2:
            return ("dict", *args)
        if name in ("Range", "ClosedRange") and len(args) == 1:
            return ("range" if name == "Range" else "closed", args[0])
        raise Unsupported(f"{name} has no written form here")

    # -- members ----------------------------------------------------------------------------------------------------

    def add(self, s):
        k, comp = s["kind"]["identifier"], s["pathComponents"]
        frags = s["declarationFragments"]
        text = "".join(f["spelling"] for f in frags)
        owner = ".".join(comp[:-1])
        if k == "swift.enum.case":
            t = self.bypath[owner]
            name = comp[-1].split("(")[0]
            at = next(i for i, f in enumerate(frags) if f["kind"] == "identifier")
            try:
                payload = None
                if len(frags) > at + 1:
                    p = self.parse(frags[at + 1:])
                    # One value, labelled or not, reads as itself: find its label again.
                    m = re.match(r"case \S+\((\w+): ", text)
                    if p[0] == "tuple" and not re.match(r"case \S+\(\(", text):
                        payload = p[1]
                    else:
                        payload = ((m.group(1) if m and m.group(1) != "_" else None, p),)
                t["cases"].append((name, payload))
            except Unsupported as e:
                t["cases"].append((name, e))
            return
        if k == "swift.init":
            self.bypath[owner]["inits"].append(s) if owner in self.bypath else None
            return
        if k in ("swift.property", "swift.type.property"):
            line = self.lines(self.file(s))[s["location"]["position"]["line"]]
            hidden = "private(set)" in line or "internal(set)" in line
            computed = "{ get" in text and not hidden
            if k == "swift.property" and hidden:
                # Kept, but only read from outside: part of what a value answers, never of what makes one.
                after = line[s["location"]["position"]["character"]:]
                computed = "{" in after and "didSet" not in after and "willSet" not in after
            if k == "swift.property" and not computed:
                if owner in self.bypath:
                    colon = next(i for i, f in enumerate(frags) if f["kind"] == "identifier")
                    try:
                        ty = self.parse(self.after_colon(frags[colon + 1:]))
                    except Unsupported as e:
                        ty = e
                    self.bypath[owner]["stored"].append((comp[-1], ty, "var" in [f["spelling"] for f in frags] and not hidden))
                return
        elif k not in ("swift.type.method", "swift.method", "swift.func", "swift.func.op", "swift.subscript", "swift.type.subscript"):
            return
        self.funcs.append(s)

    def after_colon(self, frags):
        out, on = [], False
        for f in frags:
            sp = f["spelling"]
            if not on:
                if ":" not in sp:
                    continue
                sp, on = sp.split(":", 1)[1], True
            if f["kind"] == "text" and ("{" in sp or "=" in sp):
                out.append(dict(f, spelling=re.split(r"[{=]", sp)[0]))
                break
            out.append(dict(f, spelling=sp))
        return out

    def params(self, s):
        """[(label or None, name, type, inout)] of a function or initializer."""
        labels = re.findall(r"([^:(]+):", s["pathComponents"][-1].split("(", 1)[1]) if "(" in s["pathComponents"][-1] else []
        out, names = [], set()
        whole = "".join(f["spelling"] for f in s["declarationFragments"])
        for i, p in enumerate(s.get("functionSignature", {}).get("parameters", [])):
            fr = p["declarationFragments"]
            name = p.get("internalName", p["name"])
            inout = re.search(rf"(?<![\w`]){re.escape(name)}: (?:@\w+ )*inout\b", whole) is not None
            if name in names or name == "_":
                name = f"{name}{i}"
            names.add(name)
            t = self.parse(self.after_colon(fr))
            if re.search(rf"(?<![\w`]){re.escape(name)}: (?:@\w+ )*@autoclosure\b", whole) and t[0] == "func":
                t = t[2]  # Written as a value where it's called, so asked for as one.
            out.append((None if labels[i] == "_" else labels[i], name.strip("`"), t,
                        inout))
        return out

    # -- which types can be written and read --------------------------------------------------------------------------

    def settle(self):
        """Marks each named type `reads` (a value can be made from JSON) and `writes`, with the reason when not."""
        for t in self.types.values():
            t["why"] = {}
            t["init"] = None
        self.pending = set()
        for t in self.types.values():
            self.can(("named", t["path"]), "write")
            self.can(("named", t["path"]), "read")

    def can(self, t, way):
        """None when it can, the reason otherwise."""
        k = t[0]
        if isinstance(t, Unsupported):
            return str(t)
        if k in ("plain", "any"):
            return None
        if k == "void":
            return None if way == "write" else "a Void value"
        if k in ("opt", "arr", "range", "closed"):
            return self.can(t[1], way)
        if k == "set":
            return "a set of anything" if t[1] == ("any",) else self.can(t[1], way)
        if k == "dict":
            return self.can(t[1], way) or self.can(t[2], way)
        if k == "tuple":
            return next((w for w in (self.can(p[1], way) for p in t[1]) if w), None)
        if k == "func":
            if way == "write":
                return "a function as a value"
            if len(t[1]) > 4:
                return "a function given to it takes more than four values"
            return next((w for w in (self.can(a, "write") for a in t[1]) if w), None) or \
                (None if t[2] == ("void",) else self.can(t[2], "read"))
        d = self.bypath[t[1]]
        if way in d["why"]:
            return d["why"][way]
        d["why"][way] = None  # A type that holds itself: decided by its other parts.
        d["why"][way] = self.decide(d, way)
        return d["why"][way]

    def decide(self, d, way):
        if d["coded"]:
            return None
        if d["kind"] == "enum":
            if not d["cases"]:
                return f"{d['path']} has no values"
            for name, payload in d["cases"]:
                if isinstance(payload, Unsupported):
                    return str(payload)
                for _, p in payload or ():
                    why = self.can(p, way)
                    if why:
                        return why
            return None
        if way == "write":
            if not d["stored"]:
                return f"{d['path']} shows none of what it holds"
            for name, ty, _ in d["stored"]:
                why = str(ty) if isinstance(ty, Unsupported) else self.can(ty, "write")
                if why:
                    return why
            return None
        why = f"{d['path']} has no public initializer"
        best = None
        for s in d["inits"]:
            if "swiftGenerics" in s or "async" in [f["spelling"] for f in s["declarationFragments"]] or s["pathComponents"][-1] == "init(from:)":
                continue
            try:
                ps = self.params(s)
            except Unsupported as e:
                why = str(e)
                continue
            bad = next((w for w in (self.can(p[2], "read") for p in ps) if w), None)
            if bad or any(p[3] for p in ps):
                why = bad or why
                continue
            text = "".join(f["spelling"] for f in s["declarationFragments"])
            stored = {n for n, ty, _ in d["stored"]}
            fits = all(p[0] in stored for p in ps)
            score = (fits, len(ps))
            if best is None or score > best[0]:
                best = (score, ps, "init?" in text, " throws" in text)
        if best is None:
            return why
        d["init"] = best[1:]
        return None

    # -- Swift --------------------------------------------------------------------------------------------------------

    def swift(self, t):
        k = t[0]
        if k == "plain":
            return t[1]
        if k == "named":
            return "CraCore." + t[1]
        if k == "opt":
            inner = self.swift(t[1])
            return f"({inner})?" if t[1][0] in ("func", "any") else inner + "?"
        if k == "arr":
            return f"[{self.swift(t[1])}]"
        if k == "set":
            return f"Set<{self.swift(t[1])}>"
        if k == "dict":
            return f"[{self.swift(t[1])}: {self.swift(t[2])}]"
        if k in ("range", "closed"):
            return f"{'Range' if k == 'range' else 'ClosedRange'}<{self.swift(t[1])}>"
        if k == "tuple":
            return "(" + ", ".join((f"{l}: " if l else "") + self.swift(p) for l, p in t[1]) + ")"
        if k == "func":
            return "(" + ", ".join(self.swift(p) for p in t[1]) + ") -> " + self.swift(t[2])
        return {"any": "Any", "void": "Void"}[k]

    def fname(self, t):
        return re.sub(r"\W", "_", t[1])

    def read(self, t, j):
        """The Swift expression (inside a `try`) that makes a `t` of the J expression `j`."""
        k = t[0]
        if k == "plain":
            return f"rInt({j}) as {t[1]}" if t[1] in INTS else f"rString({j})[...]" if t[1] == "Substring" else f"r{t[1]}({j})"
        if k == "named":
            return f"r_{self.fname(t)}({j})"
        if k == "any":
            return f"rAny({j})"
        sub = lambda x: f"{{ (j: J) throws -> {self.swift(x)} in try {self.read(x, 'j')} }}"
        if k == "opt":
            return f"rOptional({j}, {sub(t[1])})"
        if k in ("arr", "set"):
            return f"{'rArray' if k == 'arr' else 'rSet'}({j}, {sub(t[1])})"
        if k == "dict":
            return f"rObject({j}, {sub(t[2])})" if t[1] == ("plain", "String") else f"rPairs({j}, {sub(t[1])}, {sub(t[2])})"
        if k in ("range", "closed"):
            return f"{{ (b: ({self.swift(t[1])}, {self.swift(t[1])})) in b.0 {'..<' if k == 'range' else '...'} b.1 }}(try rBounds({j}, {sub(t[1])}))"
        if k == "tuple":
            parts = [(f"{l}: " if l else "") + "try " + self.read(p, f"{j}[{json.dumps(l)}]" if self.labelled(t[1]) else f"rPart({j}, {i})")
                     for i, (l, p) in enumerate(t[1])]
            return "(" + ", ".join(parts) + ")"
        if k == "func":
            names = [f"a{i}" for i in range(len(t[1]))]
            head = f"{{ ({', '.join(f'{n}: {self.swift(a)}' for n, a in zip(names, t[1]))}) -> {self.swift(t[2])} in "
            if t[2] == ("void",):
                return head + "}"
            asked = ", ".join(self.write(a, n) for n, a in zip(names, t[1]))
            return f"{{ (t: Table<{self.swift(t[2])}>) -> ({self.swift(t)}) in {head}t({asked}) }} }}(try Table({j}, {sub(t[2])}))"
        raise Unsupported("no way to read it")

    @staticmethod
    def labelled(parts):
        return all(l for l, _ in parts)

    def write(self, t, v):
        k = t[0]
        if k == "plain":
            return ("wInt" if t[1] in INTS else "wString" if t[1] == "Substring" else "w" + t[1]) + f"({v})"
        if k == "named":
            return f"w_{self.fname(t)}({v})"
        if k == "any":
            return f"wAny({v})"
        if k == "void":
            return "J.null"
        sub = lambda x: f"{{ (v: {self.swift(x)}) -> J in {self.write(x, 'v')} }}"
        if k == "opt":
            return f"wOptional({v}, {sub(t[1])})"
        if k in ("arr", "set"):
            return f"{'wArray' if k == 'arr' else 'wSet'}({v}, {sub(t[1])})"
        if k == "dict":
            return f"wObject({v}, {sub(t[2])})" if t[1] == ("plain", "String") else f"wPairs({v}, {sub(t[1])}, {sub(t[2])})"
        if k in ("range", "closed"):
            return f"J.arr([{self.write(t[1], f'{v}.lowerBound')}, {self.write(t[1], f'{v}.upperBound')}])"
        if k == "tuple":
            if self.labelled(t[1]):
                return "J.obj([" + ", ".join(f"{json.dumps(l)}: {self.write(p, f'{v}.{l}')}" for l, p in t[1]) + "])"
            return "J.arr([" + ", ".join(self.write(p, f"{v}.{i}") for i, (_, p) in enumerate(t[1])) + "])"
        raise Unsupported("no way to write it")

    def uses(self, t, way, seen):
        """The named types reading or writing `t` needs, into `seen` as (path, way)."""
        if t[0] == "func":
            for a in t[1]:
                self.uses(a, "write", seen)
            if t[2] != ("void",):
                self.uses(t[2], "read", seen)
        elif t[0] == "tuple":
            for _, p in t[1]:
                self.uses(p, way, seen)
        elif t[0] == "named":
            if (t[1], way) in seen:
                return
            seen.add((t[1], way))
            d = self.bypath[t[1]]
            if d["coded"]:
                return
            for _, payload in d["cases"]:
                for _, p in payload or ():
                    self.uses(p, way, seen)
            if d["kind"] == "struct":
                for _, ty, _ in d["stored"]:
                    if way == "write" or not isinstance(ty, Unsupported) and self.can(ty, "read") is None:
                        self.uses(ty, way, seen)
                for p in d["init"][0] if way == "read" else ():
                    self.uses(p[2], way, seen)
        else:
            for x in t[1:]:
                if isinstance(x, tuple):
                    self.uses(x, way, seen)

    def helper(self, path, way):
        """The function that reads or writes one named type."""
        d, ty, f = self.bypath[path], "CraCore." + path, re.sub(r"\W", "_", path)
        if way == "write":
            if d["coded"]:
                return f"@MainActor func w_{f}(_ v: {ty}) -> J {{ {self.order(('named', path), 'wCoded(v)')} }}"
            if d["kind"] == "enum":
                rows = []
                for name, payload in d["cases"]:
                    if not payload:
                        rows.append(f"case .{name}: return .str({json.dumps(name)})")
                        continue
                    names = [f"p{i}" for i in range(len(payload))]
                    if self.labelled(payload):
                        inner = "J.obj([" + ", ".join(f"{json.dumps(l)}: {self.write(p, n)}" for n, (l, p) in zip(names, payload)) + "])"
                    else:
                        inner = "J.arr([" + ", ".join(self.write(p, n) for n, (_, p) in zip(names, payload)) + "])"
                    rows.append(f"case let .{name}({', '.join(names)}): return .obj([{json.dumps(name)}: {inner}])")
                return f"@MainActor func w_{f}(_ v: {ty}) -> J {{\n    switch v {{\n    " + "\n    ".join(rows) + "\n    }\n}"
            rows = [f"o[{json.dumps(n)}] = {self.write(t, f'v.{n}')}" for n, t, _ in d["stored"]]
            return f"@MainActor func w_{f}(_ v: {ty}) -> J {{\n    var o: [String: J] = [:]\n    " + "\n    ".join(rows) + "\n    return .obj(o)\n}"
        if d["coded"]:
            return f"@MainActor func r_{f}(_ j: J) throws -> {ty} {{ try rCoded(j) }}"
        if d["kind"] == "enum":
            rows = []
            for name, payload in d["cases"]:
                if not payload:
                    rows.append(f"case {json.dumps(name)}: return .{name}")
                    continue
                parts = [(f"{l}: " if l else "") + "try " + self.read(p, f"p[{json.dumps(l)}]" if self.labelled(payload) else f"rPart(p, {i})")
                         for i, (l, p) in enumerate(payload)]
                rows.append(f"case {json.dumps(name)}: return .{name}({', '.join(parts)})")
            return (f"@MainActor func r_{f}(_ j: J) throws -> {ty} {{\n    let (name, p) = try rCase(j)\n    _ = p\n    switch name {{\n    "
                    + "\n    ".join(rows) + f"\n    default: throw Bad(why: \"no such {path}\")\n    }}\n}}")
        ps, fails, throws = d["init"]
        given = {p[0] for p in ps}
        rows = [f"let i{i}: {self.swift(p[2])} = try {self.read(p[2], f'j[{json.dumps(p[1] if p[0] is None else p[0])}]')}" for i, p in enumerate(ps)]
        call = ("try " if throws else "") + f"{ty}(" + ", ".join((f"{p[0]}: " if p[0] else "") + f"i{i}" for i, p in enumerate(ps)) + ")"
        later = [(n, t) for n, t, var in d["stored"] if var and n not in given and not isinstance(t, Unsupported) and self.can(t, "read") is None]
        if fails:
            rows.append(f"guard {'var' if later else 'let'} v = {call} else {{ throw Bad(why: \"no such {path}\") }}")
        else:
            rows.append(f"{'var' if later else 'let'} v = {call}")
        rows += [f"if j.has({json.dumps(n)}) {{ v.{n} = try {self.read(t, f'j[{json.dumps(n)}]')} }}" for n, t in later]
        return f"@MainActor func r_{f}(_ j: J) throws -> {ty} {{\n    " + "\n    ".join(rows) + "\n    return v\n}"

    def order(self, t, j, depth=0):
        """Swift that puts what a file form writes in no order of its own (a set, a dictionary by anything but texts) in the
        order of its texts, or `j` itself when `t` holds none."""
        if not self.loose(t, frozenset()) or depth > 8:
            return j
        k = t[0]
        if k == "opt":
            return self.order(t[1], j, depth)
        inner = lambda x: "{ (j: J) -> J in " + self.order(x, "j", depth + 1) + " }"
        if k == "arr":
            return f"oEach({j}, {inner(t[1])})"
        if k == "set":
            return f"oSet({j}, {inner(t[1])})"
        if k == "dict":
            return f"oValues({j}, {inner(t[2])})" if t[1] == ("plain", "String") else f"oPairs({j}, {inner(t[2])})"
        d = self.bypath[t[1]]
        if d["kind"] == "enum":
            # Swift's own form of an enum: {"name": {"label" or "_0": what it carries}}.
            cases = []
            for name, payload in d["cases"]:
                parts = [(l or f"_{i}", p) for i, (l, p) in enumerate(payload or ()) if self.loose(p, frozenset())] if not isinstance(payload, Unsupported) else []
                if parts:
                    cases.append(f"{json.dumps(name)}: {{ (j: J) -> J in oFields(j, [" + ", ".join(f"{json.dumps(n)}: {inner(p)}" for n, p in parts) + "]) }")
            return f"oFields({j}, [" + ", ".join(cases) + "])"
        fields = [(n, ty) for n, ty, _ in d["stored"] if isinstance(ty, tuple) and self.loose(ty, frozenset())]
        return f"oFields({j}, [" + ", ".join(f"{json.dumps(n)}: {inner(ty)}" for n, ty in fields) + "])"

    def loose(self, t, inside):
        k = t[0]
        if k in ("opt", "arr"):
            return self.loose(t[1], inside)
        if k == "set":
            return True
        if k == "dict":
            return t[1] != ("plain", "String") or self.loose(t[2], inside)
        if k == "named" and t[1] not in inside:
            d = self.bypath[t[1]]
            held = [ty for _, ty, _ in d["stored"]] + [p for _, payload in d["cases"] if isinstance(payload, tuple) for _, p in payload]
            return d["coded"] and any(isinstance(ty, tuple) and self.loose(ty, inside | {t[1]}) for ty in held)
        return False

    # -- functions ------------------------------------------------------------------------------------------------------

    def generic(self, s):
        """The names of the generic parameters a text can stand in for: anything hashable, comparable or unconstrained."""
        if "some" in [f["spelling"] for f in s["declarationFragments"]]:
            raise Unsupported("generic (some)")
        g = s.get("swiftGenerics")
        if not g:
            return set()
        owner = self.bypath.get(".".join(s["pathComponents"][:-1]))
        if owner and owner["generic"]:
            raise Unsupported("part of a generic type")
        for c in g.get("constraints", []):
            if c["kind"] != "conformance" or c["rhs"] not in ("Hashable", "Equatable", "Comparable", "Sendable", "Copyable", "Escapable"):
                raise Unsupported(f"generic over {c['rhs']}")
        return {p["name"] for p in g["parameters"]}

    def functions(self):
        """Every public function and value of CraCore's: {id: dict}, with `why` when it can't be asked for."""
        out = {}
        for s in self.funcs:
            comp, k = s["pathComponents"], s["kind"]["identifier"]
            frags, f = s["declarationFragments"], self.file(s)
            words = [x["spelling"] for x in frags]
            text = "".join(words)
            head = text.split("(")[0] if "method" in k or "func" in k else text
            tail = text.rsplit(")", 1)[-1]
            line, col = s["location"]["position"]["line"], s["location"]["position"]["character"]
            fn = dict(id=".".join(comp), file=f, line=line, col=col, kind=k, name=comp[-1].split("(")[0], owner=".".join(comp[:-1]),
                      why=None, params=[], returns=("void",), mutating="mutating" in head.split(), throws="throws" in tail or "throws" in words,
                      static="type" in k or "static" in words[:3], receiver=None, constant=False)
            try:
                self.stands = self.generic(s)
                if k in ("swift.func.op",):
                    raise Unsupported("an operator, covered by what compares with it")
                if "subscript" in k:
                    raise Unsupported("a subscript of a class")
                if "async" in words:
                    raise Unsupported("waits for something (async)")
                owner = self.bypath.get(fn["owner"])
                if "property" in k:
                    if "async" in text.split("{")[-1] or "throws" in text.split("{")[-1]:
                        raise Unsupported("waits for something (async)")
                    at = next(i for i, x in enumerate(frags) if x["kind"] == "identifier")
                    fn["returns"] = self.parse(self.after_colon(frags[at + 1:]))
                    fn["constant"] = k == "swift.type.property"
                    if fn["constant"] and ("var" in words) and "{ get }" not in text:
                        raise Unsupported("a setting tests and the app change, not an answer")
                else:
                    fn["params"] = self.params(s)
                    fn["returns"] = self.parse(s["functionSignature"].get("returns") or [dict(kind="text", spelling="()")])
                if not fn["static"] and fn["owner"]:
                    if owner is None:
                        raise Unsupported("adds to a type of Foundation's")
                    if owner["kind"] == "protocol":
                        raise Unsupported("asked for by a protocol")
                    fn["receiver"] = self.named(("type", owner["path"], next(p for p, t in self.types.items() if t is owner)), [])
                    why = self.can(fn["receiver"], "read") or (self.can(fn["receiver"], "write") if fn["mutating"] else None)
                    if why:
                        raise Unsupported(why)
                for p in fn["params"]:
                    why = self.can(p[2], "read") or (self.can(p[2], "write") if p[3] else None)
                    if why:
                        raise Unsupported(why)
                why = self.can(fn["returns"], "write")
                if why:
                    raise Unsupported(why)
                if fn["returns"] == ("void",) and not fn["mutating"] and not any(p[3] for p in fn["params"]):
                    raise Unsupported("answers nothing")
            except Unsupported as e:
                fn["why"] = str(e)
            self.stands = set()
            if fn["id"] in out:
                fn["id"] += " (" + ", ".join(self.swift(p[2]).replace("CraCore.", "") for p in fn["params"]) + ") -> " + self.swift(fn["returns"]).replace("CraCore.", "")
            out[fn["id"]] = fn
        # The file form of each type that has one: read, and written again.
        for t in self.types.values():
            if t["coded"] and not t["generic"]:
                fn = dict(id=t["path"] + " read and written", file=t["file"], line=0, col=0, kind="coded", name="", owner=t["path"], why=None,
                          params=[(None, "json", ("named", t["path"]), False)], returns=("named", t["path"]), mutating=False, throws=False,
                          static=True, receiver=None, constant=False)
                out[fn["id"]] = fn
        return out

    def call(self, fn, n):
        """The Swift function that answers one question for `fn`."""
        rows, args = [], []
        if fn["kind"] == "coded":
            return f"@MainActor func c{n}(_ a: J) throws -> J {{ {self.write(fn['returns'], 'try ' + self.read(fn['returns'], 'a[\"json\"]'))} }}".replace("{ w", "{ try w", 1)
        if fn["receiver"]:
            rows.append(f"{'var' if fn['mutating'] else 'let'} me: {self.swift(fn['receiver'])} = try {self.read(fn['receiver'], 'a[\"self\"]')}")
            if fn["mutating"]:
                rows.append(f"let wasMe = {self.write(fn['receiver'], 'me')}")
        for i, (label, name, t, inout) in enumerate(fn["params"]):
            rows.append(f"{'var' if inout else 'let'} p{i}: {self.swift(t)} = try {self.read(t, f'a[{json.dumps(name)}]')}")
            if inout:
                rows.append(f"let was{i} = {self.write(t, f'p{i}')}")
            args.append((f"{label}: " if label else "") + ("&" if inout else "") + f"p{i}")
        target = "me." if fn["receiver"] else f"CraCore.{fn['owner']}." if fn["owner"] else "CraCore."
        call = target + fn["name"] + ("" if "property" in fn["kind"] else "(" + ", ".join(args) + ")")
        changed = ([("self", fn["receiver"], "me", "wasMe")] if fn["mutating"] else []) + \
                  [(p[1], p[2], f"p{i}", f"was{i}") for i, p in enumerate(fn["params"]) if p[3]]
        if fn["throws"]:
            rows.append(f"let r: {self.swift(fn['returns'])}\n    do {{ r = try {call} }} catch {{ return thrown(error) }}")
        else:
            rows.append(f"let r: {self.swift(fn['returns'])} = {call}")
        if changed:
            parts = [f"{json.dumps(n)}: changed({was}, {self.write(t, v)})" for n, t, v, was in changed]
            if fn["returns"] != ("void",):
                parts.insert(0, f"\"result\": {self.write(fn['returns'], 'r')}")
            rows.append(f"return .obj([{', '.join(parts)}])")
        else:
            rows.append(f"return {self.write(fn['returns'], 'r')}")
        return f"@MainActor func c{n}(_ a: J) throws -> J {{\n    " + "\n    ".join(rows) + "\n}"

    def enums(self):
        """The enums written in the app's own file form, whose names there the recorder has to ask for."""
        return [t for t in self.types.values() if t["coded"] and t["kind"] == "enum" and not t["generic"]]

    def glue(self, fns, parts=8, recording=False):
        """The Swift files that answer for `fns`: helpers, one function each, and the table."""
        seen = set()
        for fn in fns:
            for p in fn["params"]:
                self.uses(p[2], "read", seen)
                if p[3]:
                    self.uses(p[2], "write", seen)
            if fn["receiver"]:
                self.uses(fn["receiver"], "read", seen)
                if fn["mutating"]:
                    self.uses(fn["receiver"], "write", seen)
            self.uses(fn["returns"], "write", seen)
        head = "import CoreGraphics\nimport CraCore\nimport Foundation\n\n"
        files = {"Types.swift": head + "\n".join(self.helper(p, w) for p, w in sorted(seen)) + "\n"}
        step = max(1, -(-len(fns) // parts))
        for i in range(0, len(fns), step):
            body = "\n".join(f"// {fn['id']}\n" + self.call(fn, i + n) for n, fn in enumerate(fns[i:i + step]))
            files[f"Calls{i // step}.swift"] = (head + body + f"\n@MainActor func table{i // step}(_ t: inout [String: @MainActor (J) throws -> J]) {{\n"
                                                + "\n".join(f"    t[{json.dumps(fn['id'], ensure_ascii=False)}] = c{i + n}" for n, fn in enumerate(fns[i:i + step])) + "\n}\n")
        count = len(files) - 1
        files["Table.swift"] = head + "@MainActor func answers() -> [String: @MainActor (J) throws -> J] {\n    var t: [String: @MainActor (J) throws -> J] = [:]\n" + \
            "\n".join(f"    table{i}(&t)" for i in range(count)) + "\n" + \
            "\n".join(f"    t[{json.dumps('enum ' + t['path'])}] = {{ _ in .arr([" + ", ".join(f"wCoded(CraCore.{t['path']}.{n})" for n, p in t["cases"] if not p) + "]) }"
                      for t in (self.enums() if recording else [])) + "\n    return t\n}\n" + \
            ("@_silgen_name(\"seen_reset\") func seenReset()\n@_silgen_name(\"seen_start\") func seenStart()\n"
             "@_silgen_name(\"seen_new\") func seenCount() -> Int64\nfunc seenNew() -> Int? { Int(seenCount()) }\n"
             "@_silgen_name(\"seen_way\") func seenHash() -> Int64\nfunc seenWay() -> Int { Int(seenHash()) }\n" if recording else
             "func seenReset() {}\nfunc seenStart() {}\nfunc seenNew() -> Int? { nil }\nfunc seenWay() -> Int { 0 }\n")
        return files


def extract(module_dir, into):
    sdk = subprocess.check_output(["/usr/bin/xcrun", "--show-sdk-path"], text=True).strip()
    target = json.loads(subprocess.check_output(["/usr/bin/xcrun", "swiftc", "-print-target-info"], text=True))["target"]["triple"]
    os.makedirs(into, exist_ok=True)
    subprocess.run(["/usr/bin/xcrun", "swift-symbolgraph-extract", "-module-name", "CraCore", "-I", module_dir, "-sdk", sdk,
                    "-target", target, "-minimum-access-level", "public", "-output-dir", into], check=True)
    return [os.path.join(into, f) for f in sorted(os.listdir(into)) if f.endswith(".symbols.json")]

"""Inputs worth asking CraCore's functions: values its tests used, the numbers and texts in a function's own code and in
its tests, those just beside them, and fixed edge cases. Everything is drawn with a seed made from the function's id, so
the same code gives the same inputs."""
import itertools, json, math, random, re

IDS = [f"{n:08X}-0000-4000-8000-{n:012X}" for n in range(1, 9)]
DAY = 86400
NOW = 1768478400  # 2026-01-15T12:00:00Z
TEXTS = ["", " ", "a", "A", "Hello World", "  spaced  out ", "https://example.com/", "https://www.example.com/path/page.html?q=1&b=two#part",
         "http://localhost:3000", "example.com", "sub.example.co.uk", "https://user:pw@example.com:8443/a%20b", "file:///Users/me/a.pdf",
         "about:blank", "chrome://settings", "mailto:a@example.com", "javascript:alert(1)", "github.com/a/b", "192.168.0.1", "what is this?",
         "æøå É 日本語", "👩‍👩‍👧🇩🇰", "a\nb\tc", "x" * 300, "0", "1", "-1", "3.5", "007", "#ff8800", "#FFF", "true", "null", "../../etc", "a/b/c.txt",
         "<b class=\"x\">&amp;</b>", "%2F%zz", "a,b;c", "key=value", "[1,2]", "{\"a\":1}", "*.example.com", "||ads.example.com^", "cmd+shift+t"]
WHOLE = [0, 1, -1, 2, 3, 4, 5, 7, 8, 10, 12, 16, 20, 24, 30, 32, 50, 60, 64, 99, 100, 101, 128, 200, 255, 256, 400, 500, 800, 1000, 1440, 3600, 10000]
PARTS = [0.5, 0.25, 0.1, 0.01, 0.9, 0.99, 1.5, 1 / 3, 2.5, -0.5, 1e-6, 1234.5]


def iso(t):
    import datetime
    d = datetime.datetime.fromtimestamp(round(t * 1000) / 1000, datetime.timezone.utc)
    ms = round(t * 1000) % 1000
    return d.strftime("%Y-%m-%dT%H:%M:%S") + (f".{ms:03d}" if ms else "") + "Z"


def literals(code):
    """The texts and numbers written in a piece of Swift."""
    code = re.sub(r"/Users/\w+", "/Users/me", code)  # A home folder in a test is somebody's.
    code = re.sub(r"(?m)^\s*//.*$|(?<=\s)//.*$", "", code)
    texts = []
    for m in re.finditer(r'"((?:[^"\\\n]|\\.)*)"', code):
        t = m.group(1)
        if "\\(" in t:
            texts += [x for x in re.split(r"\\\((?:[^()]|\([^()]*\))*\)", t) if x and "\\" not in x]
            continue
        t = re.sub(r"\\u\{([0-9a-fA-F]+)\}", lambda u: chr(int(u.group(1), 16)), t)
        t = t.replace("\\n", "\n").replace("\\t", "\t").replace("\\r", "\r").replace('\\"', '"').replace("\\0", "").replace("\\\\", "\\")
        if len(t) <= 600:
            texts.append(t)
    bare = re.sub(r'"(?:[^"\\\n]|\\.)*"', '""', code)
    numbers = [float(n.replace("_", "")) for n in re.findall(r"(?<![\w.])\d[\d_]*(?:\.\d+)?(?:e-?\d+)?(?![\w])", bare)]
    numbers += [int(n, 16) for n in re.findall(r"\b0x([0-9a-fA-F]{1,8})\b", bare)]
    return texts, sorted(set(numbers))


class Inputs:
    def __init__(self, api, enums, kept):
        self.api, self.enums = api, enums
        self.kept = kept  # {type path: [value]}: values the tests made.

    def begin(self, seed, near, far):
        self.r = random.Random(seed)
        self.texts, self.numbers = near
        self.far_texts, self.far_numbers = far
        self.recent = {}

    def note(self, kind, v):
        self.recent.setdefault(kind, []).append(v)
        return v

    def again(self, kind, chance):
        had = self.recent.get(kind)
        return self.r.choice(had) if had and self.r.random() < chance else None

    def text(self):
        r = self.r
        v = self.again("text", 0.15)
        if v is None:
            x = r.random()
            pool = self.texts if self.texts and x < 0.45 else self.far_texts if self.far_texts and x < 0.75 else TEXTS
            v = r.choice(pool)
        x = r.random()
        if x < 0.06:
            v = v.upper()
        elif x < 0.10:
            v = v.capitalize()
        elif x < 0.18:
            v = v + r.choice(self.texts or TEXTS)
        elif x < 0.24:
            v = r.choice(self.texts or TEXTS) + r.choice([" ", "", "-", "/", "."]) + v
        elif x < 0.29 and v:
            v = v[:r.randrange(len(v)) + 1]
        elif x < 0.33:
            v = f" {v} "
        elif x < 0.36 and v:
            i = r.randrange(len(v))
            v = v[:i] + v[i + 1:]
        return self.note("text", v[:1200])

    def number(self, whole):
        r = self.r
        v = self.again("number", 0.25)
        if v is None:
            x = r.random()
            if x < 0.5 and self.numbers:
                v = r.choice(self.numbers)
            elif x < 0.6 and self.far_numbers:
                v = r.choice(self.far_numbers)
            elif x < 0.9 or whole:
                v = r.choice(WHOLE)
            else:
                v = r.choice(PARTS)
        x = r.random()
        if x < 0.14:
            v += 1
        elif x < 0.28:
            v -= 1
        elif x < 0.32:
            v = -v
        elif x < 0.36 and len(self.numbers) > 1:
            v += r.choice(self.numbers)
        elif not whole and x < 0.42:
            v += 0.01
        elif not whole and x < 0.48:
            v -= 0.01
        elif not whole and x < 0.56:
            v = round(v * r.random(), 3)
        elif x < 0.6:
            v = v / 2
        if whole:
            v = int(max(-2**31, min(2**31, v)))
        elif not math.isfinite(v) or abs(v) > 1e12:
            v = 1.0
        else:
            v = round(v, 6)
        self.note("number", v)
        return int(v) if v == int(v) else v

    def date(self):
        r = self.r
        v = self.again("date", 0.25)
        if v is None:
            v = NOW
        x = r.random()
        if x < 0.45 and self.numbers:
            v += r.choice([-1, 1]) * min(r.choice(self.numbers), 1e8) * r.choice([1, 1, 60, 3600, DAY])
        elif x < 0.9:
            v += r.choice([0, 1, -1, 0.5, 59, 60, -61, 3599, -3600, DAY, -DAY, -2 * DAY, 7 * DAY, -30 * DAY, -365 * DAY, -NOW])
        v = max(-2e9, min(8e9, round(v, 3)))
        self.note("date", v)
        return iso(v)

    def make(self, t, depth=0):
        r, k = self.r, t[0]
        if k == "plain":
            n = t[1]
            if n == "Bool":
                return r.random() < 0.5
            if n in ("String", "Substring"):
                return self.text()
            if n in ("Double", "CGFloat", "Float"):
                return self.number(False)
            if n == "UUID":
                return self.note("id", self.again("id", 0.3) or r.choice(IDS))
            if n == "Date":
                return self.date()
            if n == "URL":
                for _ in range(8):
                    v = self.text().strip()
                    if v and re.match(r"^[\x21-\x7e]+$", v) and ("." in v or ":" in v):
                        return v
                return r.choice([x for x in TEXTS if x.startswith(("http", "file", "about", "chrome"))])
            if n == "Data":
                import base64
                return base64.b64encode(self.text().encode()).decode()
            if n == "Character":
                return r.choice(list("aZ09 -/\n") + ["é", "👍"] + [x for x in self.texts if len(x) == 1])
            if n == "CGPoint":
                return {"x": self.number(False), "y": self.number(False)}
            if n == "CGVector":
                return {"dx": self.number(False), "dy": self.number(False)}
            if n == "CGSize":
                return {"width": abs(self.number(False)), "height": abs(self.number(False))}
            if n == "CGRect":
                return {"x": self.number(False), "y": self.number(False), "width": abs(self.number(False)), "height": abs(self.number(False))}
            v = self.number(True)
            if n.startswith("U"):
                v = abs(v)
            bits = int(re.sub(r"\D", "", n) or 64)
            return v % (2 ** (bits - 1)) if bits < 32 and n.startswith("I") else v % 2 ** bits if bits < 32 else v
        if depth > 5 and k in ("opt", "arr", "set", "dict"):
            return None if k == "opt" else {} if k == "dict" and t[1] == ("plain", "String") else []
        if k == "opt":
            return None if r.random() < 0.3 else self.make(t[1], depth)
        if k in ("arr", "set"):
            n = r.choice([0, 1, 1, 2, 2, 3, 3, 4, 6]) if depth < 2 else r.choice([0, 1, 2])
            out = [self.make(t[1], depth + 1) for _ in range(n)]
            if k == "set":
                out = [x for i, x in enumerate(out) if x not in out[:i]]
            return out
        if k == "dict":
            n = r.choice([0, 1, 2, 3])
            keys = []
            for _ in range(n):
                x = self.make(t[1], depth + 1)
                if x not in keys:
                    keys.append(x)
            pairs = [(x, self.make(t[2], depth + 1)) for x in keys]
            return dict(pairs) if t[1] == ("plain", "String") else [list(p) for p in pairs]
        if k in ("range", "closed"):
            a, b = self.make(t[1], depth), self.make(t[1], depth)
            return sorted([a, b])
        if k == "tuple":
            if self.api.labelled(t[1]):
                return {l: self.make(p, depth) for l, p in t[1]}
            return [self.make(p, depth) for _, p in t[1]]
        if k == "any":
            return self.anything(depth)
        if k == "func":
            if t[2] == ("void",):
                return None
            rows, asked = [], []
            for _ in range(r.choice([0, 1, 2, 4, 8])):
                a = [self.as_seen(p, depth + 1) for p in t[1]]
                if a not in asked:
                    asked.append(a)
                    rows.append([a, self.make(t[2], depth + 1)])
            return {"table": rows, "else": self.make(t[2], depth + 1)}
        if k == "named":
            return self.named(t[1], depth)
        return None

    def as_seen(self, t, depth):
        """A value a given function is asked with: one already in this question when there is one."""
        if t == ("plain", "UUID"):
            return self.again("id", 0.7) or self.r.choice(IDS)
        if t == ("plain", "String"):
            return self.again("text", 0.8) or self.text()
        return self.make(t, depth)

    def anything(self, depth):
        r = self.r
        x = r.random()
        if depth > 3 or x < 0.35:
            return self.text()
        if x < 0.55:
            return self.number(r.random() < 0.7)
        if x < 0.65:
            return r.random() < 0.5
        if x < 0.68:
            return None
        if x < 0.84:
            return [self.anything(depth + 1) for _ in range(r.choice([0, 1, 2, 3]))]
        return {self.key(): self.anything(depth + 1) for _ in range(r.choice([0, 1, 2, 4]))}

    def key(self):
        words = [t for t in self.texts if re.match(r"^[\w.:-]{1,40}$", t)]
        return self.r.choice(words) if words and self.r.random() < 0.85 else self.r.choice(["id", "name", "url", "title", "type", "x"])

    def named(self, path, depth):
        r, d = self.r, self.api.bypath[path]
        had = self.kept.get(path)
        if had and r.random() < (0.75 if d["kind"] == "struct" else 0.3):
            v = r.choice(had)
            return self.change(v, ("named", path), depth) if r.random() < 0.5 else v
        if d["kind"] == "enum":
            if d["coded"] and path in self.enums and self.enums[path]:
                return r.choice(self.enums[path])
            if not d["cases"]:
                return None
            name, payload = r.choice(d["cases"])
            if not payload:
                return name
            if depth > 6:
                name, payload = next(((n, p) for n, p in d["cases"] if not p), (name, payload))
                if not payload:
                    return name
            if self.api.labelled(payload):
                return {name: {l: self.make(p, depth + 1) for l, p in payload}}
            return {name: [self.make(p, depth + 1) for _, p in payload]}
        fields = {n: t for n, t, _ in d["stored"]}
        out = {}
        if d["coded"]:
            for n, t in fields.items():
                if self.readable(t):
                    v = self.make(t, depth + 1)
                    if v is not None:
                        out[n] = v
            return out
        if not d["init"]:
            return r.choice(had) if had else None  # Only asked about, never made: a key of a given function's table.
        for label, name, t, _ in d["init"][0]:
            out[label or name] = self.make(t, depth + 1)
        given = set(out)
        for n, t, var in d["stored"]:
            if var and n not in given and self.readable(t) and r.random() < 0.6:
                out[n] = self.make(t, depth + 1)
        return out

    def readable(self, t):
        return isinstance(t, tuple) and self.api.can(t, "read") is None

    def change(self, v, t, depth=0):
        """`v` with one part of it different."""
        r, k = self.r, t[0]
        if k == "opt":
            return self.make(t, depth) if v is None or r.random() < 0.2 else self.change(v, t[1], depth)
        if k in ("arr", "set") and isinstance(v, list):
            v = list(v)
            x = r.random()
            if v and x < 0.5:
                i = r.randrange(len(v))
                v[i] = self.change(v[i], t[1], depth + 1)
            elif v and x < 0.65:
                del v[r.randrange(len(v))]
            elif len(v) > 1 and x < 0.8 and k == "arr":
                i, j = r.sample(range(len(v)), 2)
                v[i], v[j] = v[j], v[i]
            else:
                v.insert(r.randrange(len(v) + 1), self.make(t[1], depth + 1))
            return [x for i, x in enumerate(v) if x not in v[:i]] if k == "set" else v
        if k == "named" and isinstance(v, dict):
            d = self.api.bypath[t[1]]
            if d["kind"] == "struct":
                fields = [(n, ty) for n, ty, _ in d["stored"] if self.readable(ty)]
                if fields:
                    n, ty = r.choice(fields)
                    v = dict(v)
                    v[n] = self.change(v[n], ty, depth + 1) if v.get(n) is not None and r.random() < 0.7 else self.make(ty, depth + 1)
                    return v
        if k == "tuple" and isinstance(v, dict):
            l, p = r.choice(t[1])
            return {**v, l: self.change(v.get(l), p, depth + 1)}
        if k == "any" and isinstance(v, (dict, list)):
            return self.change_any(v)
        if k == "dict" and isinstance(v, dict) and v and r.random() < 0.8:
            n = r.choice(sorted(v))
            v = dict(v)
            if r.random() < 0.25:
                del v[n]
            else:
                v[n] = self.change(v[n], t[2], depth + 1)
            return v
        if k == "func" and isinstance(v, dict) and v.get("table") and r.random() < 0.8:
            rows = [list(x) for x in v["table"]]
            i = r.randrange(len(rows))
            rows[i][1] = self.make(t[2], depth + 1)
            return {**v, "table": rows}
        return self.make(t, depth)

    def change_any(self, v):
        r = self.r
        if isinstance(v, dict) and v:
            n = r.choice(sorted(v))
            v, x = dict(v), r.random()
            if x < 0.3:
                del v[n]
            elif x < 0.75 and isinstance(v[n], (dict, list)):
                v[n] = self.change_any(v[n])
            else:
                v[n] = self.anything(2)
            return v
        if isinstance(v, list) and v:
            v, i = list(v), r.randrange(len(v))
            if r.random() < 0.3:
                del v[i]
            else:
                v[i] = self.change_any(v[i])
            return v
        return self.anything(2)

    def few(self, t):
        """All values of a type with only a few, None otherwise."""
        if t == ("plain", "Bool"):
            return [False, True]
        if t[0] == "opt":
            inner = self.few(t[1])
            return inner and [None] + inner
        if t[0] == "named":
            d = self.api.bypath[t[1]]
            if d["kind"] == "enum" and d["cases"] and not any(p for _, p in d["cases"]):
                return self.enums.get(t[1]) if d["coded"] else [n for n, _ in d["cases"]]
        return None

    def all(self, parts, limit):
        """Every combination, when the parts have few enough."""
        lists = [self.few(t) for _, t in parts]
        if any(x is None for x in lists) or math.prod(len(x) for x in lists) > limit:
            return None
        return [dict(zip([n for n, _ in parts], c)) for c in itertools.product(*lists)]

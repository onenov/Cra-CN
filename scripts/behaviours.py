#!/usr/bin/env python3
"""The list of what Cra does, and the check that covers each thing (docs/behaviours.md, Tests/behaviours.tsv).

The code says what there is: this reads every app command, stored setting, file Cra keeps and function that animates
from the Swift, and Tests/behaviours.tsv says for each what fails when it breaks. A new one without a row fails
scripts/test.sh, so nothing is added unseen, and an app written in another language can be held to the whole list.

  scripts/behaviours.py            check: every behaviour has a row, every row still exists and names real checks
  scripts/behaviours.py --update   add rows for new behaviours (with the checks that already name them, else `gap`),
                                   take out the ones that are gone, and lower the number of gaps allowed
  scripts/behaviours.py --traced FILE   name in each motion's gap the scenarios that ran it (scripts/behaviour-trace.py)
  scripts/behaviours.py --report   how many of each kind have a check

A row is kind, name and how, tab-separated. `how` is one of
  scenarios a,b     Tests/Scenarios/<a>.scenario drive it in the real app; an animation's times and curves are held by
                    Tests/Motions/<a>.txt, which at least one of them needs
  tests A,B         (without the ending) A.swift, B.js…: CraCore's tests, a harness or an iPhone test
  person: <why>     only a person can judge it, with a line in docs/release-checklist.md that says `behaviour: <name>`
  gap               nothing covers it yet. The header's number of gaps may only go down: a new behaviour needs a check
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TSV = "Tests/behaviours.tsv"
KINDS = ("command", "setting", "file", "motion")
HEADER = """# What Cra does and the check that covers each: every command, stored setting, file Cra keeps and function that
# animates (scripts/behaviours.py, docs/behaviours.md). After adding one: scripts/behaviours.py --update, then put its
# check in the third column. The number of gaps only goes down.
# gaps allowed: {gaps}
"""

ANIMATES = re.compile(r"with(?:Animation|Motion)\b|\.animation\(|(?:^|[\s)}])\.motion\(|CA(?:Basic|Spring|Keyframe)Animation\(|CAAnimationGroup\(|CATransition\("
                      r"|CADisplayLink|displayLink\(|\.transition\(|runAnimationGroup|\.animator\(\)")
# Lines that only ask about an animation, keep a frame timer, are called by one or ask a spring how long it takes: the row
# is where it starts.
NOT_A_START = re.compile(r"CASpringAnimation\(\)$|\.animation\(forKey:|_ \w+: CADisplayLink|: CADisplayLink\?|CADisplayLink,|as\?? CA\w*Animation")
TYPE = re.compile(r"^\s*(?:@\w+\s+)*(?:(?:public|private|fileprivate|final)\s+)*"
                  r"(?:class|struct|enum|extension|actor)\s+(\w+)")
MEMBER = re.compile(r"^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|private|fileprivate|internal|override|static|final|nonisolated"
                    r"|class|lazy|mutating|private\(set\))\s+)*(?:(?:func|var|let)\s+(\w+)|(init)\b)")
# Files Cra reads or writes that aren't its own data: other browsers' and other apps' (each importer has its own
# fixtures, lint's importer-without-fixture), macOS's, and names inside an extension's or a plugin's folder.
OTHERS_FILES = re.compile(r"/Import/|Importers?\.swift$|DiaSidebar\.swift$")
NOT_KEPT = {"manifest.json", "Thumbs.db", "company.thebrowser.Browser.plist", "com.openai.codexextension.json",
            "easylist_cookie_specific_uBO.txt", "shipped.txt", "summary.txt", "pages.txt", "gpu.json"}


def swift(root, folder):
    return sorted((root / folder).glob("**/*.swift"))


def commands(root):
    """KeyAction ids: written out, or a constant of a CraCore enum (`SpaceLockCommand.toggle`)."""
    source = (root / "Sources/Cra/App/KeyBindings.swift").read_text()
    names = set()
    for quoted, constant in re.findall(r'KeyAction\(id: (?:"([^"]+)"|(\w+\.\w+))', source):
        if quoted:
            names.add(re.sub(r"\\\((\w+)\)", r"<\1>", quoted))
            continue
        kind, member = constant.split(".")
        for path in swift(root, "Packages/CraCore/Sources/CraCore") + swift(root, "Sources/Cra"):
            text = path.read_text()
            at = re.search(rf"\benum {kind}\b", text)
            found = at and re.search(rf'static let {member}\b[^=\n]*= "([^"]+)"', text[at.start():])
            if found:
                names.add(found[1])
                break
        else:
            raise SystemExit(f"behaviours: can't read the command id {constant} in KeyBindings.swift")
    return names


def settings(root):
    """AppSettings' stored fields, private ones too: what settings.json holds."""
    source = (root / "Packages/CraCore/Sources/CraCore/SidebarModel.swift").read_text()
    start = source.index("public struct AppSettings")
    body = source[start:source.index("\n}\n", start)]
    names = set()
    for line in body.splitlines():
        m = re.match(r"    (?:(?:public|package|internal|fileprivate|private)(?:\(set\))? )*var (\w+)\s*(:[^{=]*)?(=|\{|$)", line)
        # `var x: T {` with no default is computed; one with a default and observers (`= .on {`) is stored.
        if m and m[3] != "{":
            names.add(m[1])
    return names


def files(root):
    names = set()
    for path in swift(root, "Sources/Cra") + swift(root, "Packages/CraCore/Sources/CraCore"):
        where = str(path.relative_to(root))
        if OTHERS_FILES.search(where) or "/Mobile/" in where:
            continue
        for line in path.read_text().splitlines():
            if not line.lstrip().startswith("//"):
                names.update(re.findall(r'"([A-Za-z][\w.-]*\.(?:json|plist|txt|sqlite|db))"', line))
    return names - NOT_KEPT


def motions(root):
    """Type.member for every function or property that animates."""
    return set(motion_lines(root))


def motion_lines(root):
    """Type.member -> {(file, line number)} of the lines that animate in it."""
    names = {}
    for path in swift(root, "Sources/Cra"):
        if "DebugURL" in path.name or path.name == "Motion.swift":
            continue
        kind, member, indent = path.stem, "", 99
        for n, line in enumerate(path.read_text().splitlines(), 1):
            if line.lstrip().startswith("//"):
                continue
            if m := TYPE.match(line):
                kind, member, indent = m[1], "", 99
            elif m := MEMBER.match(line):
                at = len(line) - len(line.lstrip())
                if not member or at <= indent:
                    member, indent = m[1] or m[2], at
            if ANIMATES.search(line) and not NOT_A_START.search(line):
                names.setdefault(f"{kind}.{member}" if member else kind, set()).add((str(path.relative_to(root)), n))
    return names


def behaviours(root):
    found = {"command": commands(root), "setting": settings(root), "file": files(root), "motion": motions(root)}
    for kind, names in found.items():
        if not names:
            raise SystemExit(f"behaviours: found no {kind} in the source: the way it is declared changed, so teach this script")
    return {(kind, name) for kind in KINDS for name in found[kind]}


def read(root):
    """(rows as {(kind, name): how}, gaps allowed, problems)"""
    rows, problems, allowed = {}, [], None
    path = root / TSV
    if not path.is_file():
        return rows, 0, [f"{TSV} is missing"]
    for n, line in enumerate(path.read_text().splitlines(), 1):
        if m := re.match(r"# gaps allowed: (\d+)$", line):
            allowed = int(m[1])
        if not line.strip() or line.startswith("#"):
            continue
        cols = line.split("\t")
        if len(cols) != 3:
            problems.append(f"{TSV}:{n}: three tab-separated columns (kind, name, how), got {len(cols)}")
            continue
        if (cols[0], cols[1]) in rows:
            problems.append(f"{TSV}:{n}: {cols[0]} {cols[1]} has two rows")
        rows[(cols[0], cols[1])] = cols[2].strip()
    if allowed is None:
        problems.append(f"{TSV}: no `# gaps allowed: <n>` line")
    return rows, allowed or 0, problems


def test_files(root):
    found = {}
    for folder, pattern in (("Packages/CraCore/Tests", "**/*.swift"), ("Tests", "*.*"), ("iOS/CraUITests", "**/*.swift")):
        for path in (root / folder).glob(pattern):
            if path.suffix in (".swift", ".js", ".py", ".mm", ".sh"):
                found[path.stem] = path
    return found


def problem_with(root, name, how, scenarios, tests, checklist, moves=False):
    kind, _, rest = how.partition(" ")
    listed = [s.strip() for s in rest.split(",") if s.strip()]
    if how == "gap":
        return None
    if kind in ("scenarios", "tests"):
        real = scenarios if kind == "scenarios" else tests
        missing = [s for s in listed if s not in real]
        if not listed or missing:
            return f"names {', '.join(missing)}, which isn't there" if missing else "names no check"
        if moves and kind == "scenarios" and not any((root / f"Tests/Motions/{s}.txt").is_file() for s in listed):
            return f"no Tests/Motions for {rest}: record what one starts, CRA_MOTIONS_RECORD=1 scripts/scenario.sh {listed[0]}, three times"
        return None
    if how.startswith("person:"):
        if len(how[len("person:"):].strip()) < 12:
            return "a person has to check it: say why no test can"
        return None if f"behaviour: {name}" in checklist else f"no line with 'behaviour: {name}' in docs/release-checklist.md"
    return f"how is {how!r}: 'scenarios a,b', 'tests A,B', 'person: <why>' or 'gap'"


def check(root):
    rows, allowed, problems = read(root)
    now = behaviours(root)
    scenarios = {p.stem for p in (root / "Tests/Scenarios").glob("*.scenario")}
    tests = test_files(root)
    checklist = (root / "docs/release-checklist.md").read_text()
    for kind, name in sorted(now - rows.keys()):
        problems.append(f"{kind} {name} is new and not in {TSV}: run scripts/behaviours.py --update and name its check")
    for kind, name in sorted(rows.keys() - now):
        problems.append(f"{kind} {name} is in {TSV} and no longer in the code: run scripts/behaviours.py --update")
    for (kind, name), how in sorted(rows.items()):
        if said := problem_with(root, name, how, scenarios, tests, checklist, moves=kind == "motion"):
            problems.append(f"{kind} {name}: {said}")
    gaps = sum(how == "gap" for how in rows.values())
    if gaps > allowed:
        problems.append(f"{gaps} behaviours have no check and {allowed} are allowed: a new one needs a check in {TSV}")
    if gaps < allowed:
        problems.append(f"{gaps} gaps left, {allowed} allowed: run scripts/behaviours.py --update to keep it that way")
    return problems


def suggest(root):
    """A function (kind, name) -> how, from the checks that already name the behaviour."""
    scenarios = {p.stem: p.read_text() for p in sorted((root / "Tests/Scenarios").glob("*.scenario"))}
    tests = {stem: path.read_text(errors="replace") for stem, path in sorted(test_files(root).items())}

    named = {stem: set(re.findall(r"\w+", text)) for stem, text in tests.items()}

    def words(text):
        return {w.lower() for w in re.findall(r"[A-Z]?[a-z]+|\d+", text) if len(w) > 2}

    def best(found, name):
        return ",".join(sorted(found, key=lambda s: (-len(words(s) & words(name)), len(s), s))[:3])

    def how(kind, name):
        if kind == "command":
            stem = re.sub(r"<\w+>", r"\\d+", re.escape(name).replace(r"\<", "<").replace(r"\>", ">"))
            sc, te = rf"cra://action/{stem}\b", rf'"{stem}"'
        elif kind == "setting":
            sc, te = rf'"{name}"', rf"\.{name}\b|\b{name}:|\"{name}\""
        elif kind == "file":
            sc, te = rf"(?m)^(?:seed|expect-file|reject-file) {re.escape(name)}\b", re.escape(f'"{name}"')
        else:
            owner, _, member = name.partition(".")
            found = [s for s, names in named.items() if owner in names and (not member or member in names)]
            return "tests " + best(found, name) if found else "gap"
        if found := [s for s, text in scenarios.items() if re.search(sc, text)]:
            return "scenarios " + best(found, name)
        if found := [s for s, text in tests.items() if re.search(te, text)]:
            return "tests " + best(found, name)
        return "gap"
    return how


def write(root, rows):
    gaps = sum(how == "gap" for how in rows.values())
    order = {k: i for i, k in enumerate(KINDS)}
    lines = [f"{k}\t{n}\t{h}" for (k, n), h in sorted(rows.items(), key=lambda r: (order[r[0][0]], r[0][1].lower(), r[0][1]))]
    (root / TSV).write_text(HEADER.format(gaps=gaps) + "\n".join(lines) + "\n")


def update(root):
    rows, allowed, _ = read(root)
    first = not (root / TSV).is_file()
    now, how = behaviours(root), suggest(root)
    kept = {key: rows[key] if key in rows else how(*key) for key in now}
    new = sorted(now - rows.keys())
    without = [f"{k} {n}" for k, n in new if kept[(k, n)] == "gap"]
    write(root, kept)
    print(f"{len(new)} added, {len(rows.keys() - now)} taken out, {sum(h == 'gap' for h in kept.values())} without a check")
    if without and not first:
        # The header's number may only fall: put it back so the check still asks for these.
        path = root / TSV
        path.write_text(re.sub(r"# gaps allowed: \d+", f"# gaps allowed: {allowed}", path.read_text(), count=1))
        print("These need a check named in the third column:\n  " + "\n  ".join(without))


def traced(root, path):
    """Fill the gaps the trace (kind, name, scenarios a line) has an answer for. A row someone wrote stays."""
    rows, _, _ = read(root)
    filled = 0
    for line in Path(path).read_text().splitlines():
        kind, name, found = line.split("\t")
        if rows.get((kind, name)) == "gap" and found:
            rows[(kind, name)] = "scenarios " + found
            filled += 1
    write(root, rows)
    print(f"{filled} gaps filled, {sum(h == 'gap' for h in rows.values())} left")


def report(root):
    rows, _, _ = read(root)
    print(f"{'':10}{'all':>6}{'scenarios':>11}{'tests':>7}{'person':>8}{'gap':>6}")
    for kind in KINDS:
        hows = [h.split(" ")[0].rstrip(":") for (k, _), h in rows.items() if k == kind]
        print(f"{kind:10}{len(hows):>6}" + "".join(f"{hows.count(h):>{w}}" for h, w in
                                                 (("scenarios", 11), ("tests", 7), ("person", 8), ("gap", 6))))


def main(argv):
    if argv[1:] == ["--update"]:
        update(ROOT)
        return 0
    if len(argv) == 3 and argv[1] == "--traced":
        traced(ROOT, argv[2])
        return 0
    if argv[1:] == ["--report"]:
        report(ROOT)
        return 0
    if argv[1:]:
        print(__doc__)
        return 2
    problems = check(ROOT)
    for problem in problems:
        print(f"behaviours: {problem}")
    if not problems:
        print(f"behaviours: {len(read(ROOT)[0])} listed, each with a row")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

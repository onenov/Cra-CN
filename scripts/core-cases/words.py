"""Asks every word of CraCore's tables: a table's row is no branch, so `grow` is content with the few it happened on, and a core
in another language could have the others wrong. Run through `scripts/core-cases.py words`; `grow` ends with it."""
import re


TEXT = r'"((?:[^"\\\n]|\\.)*)"'
MOST_PLACES, MOST_FUNCTIONS = 8, 3
# A path of only this is the home folder to macOS 26 and a file of that name to 27: macOS's answer, not Cra's.
MACOS_OWN = {"~"}


def table_words(code):
    """The texts a table or a `case` is looked up by: the keys of a dictionary, what's in a list or a set, a switch's words."""
    code = re.sub(r"(?m)//(?![^\n]*\").*$", "", code)
    out = re.findall(TEXT + r"(?=\s*[:,\]])", code)
    return sorted({w for w in map(plain, out) if w and len(w) <= 60} - MACOS_OWN)


def plain(text):
    """A Swift text as it is written in the source, None when it's put together from others."""
    if "\\(" in text:
        return None
    text = re.sub(r"\\u\{([0-9A-Fa-f]+)\}", lambda m: chr(int(m.group(1), 16)), text)
    return re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t", "r": "\r", "0": "\0"}.get(m.group(1), m.group(1)), text)


def nonsense(word, letter="q"):
    """A text no table knows that is as long and has its marks in the same places."""
    some = re.sub(r"[a-z]", letter, re.sub(r"[A-Z]", letter.upper(), word))
    return {"q": "◊", "w": "◎"}[letter] * len(word) if not re.search("[A-Za-z]", word) else some


def places(value, words, path=()):
    """(path, before, after): where in an input a word can stand, as a whole text or where another word stands now."""
    if isinstance(value, str):
        yield path, "", ""
        for w in words:
            if len(w) > 1 and w != value:
                for m in re.finditer(r"(?<![A-Za-z0-9])" + re.escape(w) + r"(?![A-Za-z0-9])", value):
                    yield path, value[:m.start()], value[m.end():]
                    break
    elif isinstance(value, dict):
        for k, v in value.items():
            yield from places(v, words, path + (k,))
    elif isinstance(value, list):
        for i, v in enumerate(value):
            yield from places(v, words, path + (i,))


def put(value, path, text):
    if not path:
        return text
    if isinstance(value, dict):
        return {k: put(v, path[1:], text) if k == path[0] else v for k, v in value.items()}
    return [put(v, path[1:], text) if i == path[0] else v for i, v in enumerate(value)]


def told(c, answers, word):
    """What a word is answered, when it's known: another answer than two unknown words, which get the same one. Where those
    two differ the function only passes on what it's given (cut, split or encoded), and no word there says anything."""
    known, one, two = (said(c, got, w) for got, w in zip(answers, (word, nonsense(word), nonsense(word, "w"))))
    return known if known is not None and one == two and known != one else None


def said(c, got, word):
    """An answer without the word that was asked, so that only repeating it isn't knowing it. None when there was none."""
    if "out" not in got:
        return None
    return c.canonical(c.shorten(got["out"])).replace(c.canonical(word)[1:-1], "\0")


def add(c, program, have, ids):
    """Adds to `have` a case for each word that some function of `ids` in its file answers another way than nonsense."""
    files = {}
    for id in ids:
        if have.get(id, {}).get("takes"):
            files.setdefault(have[id]["file"], []).append(id)
    questions, meant = [], []
    for source, fns in sorted(files.items()):
        words = table_words(c.read(f"{c.SOURCES}/{source}"))
        for id in fns:
            here = sorted((x for x in have[id]["cases"] if len(c.canonical(x["in"])) < 1500), key=lambda x: len(c.canonical(x["in"])))
            asked = "\n".join(c.canonical(x["in"]) for x in have[id]["cases"])
            named = {x["name"] for x in have[id]["cases"]}
            open_ = [w for w in words if f"word {w}" not in named and (c.canonical(w)[1:-1] not in asked or c.canonical(w) not in asked and len(w) < 4)]
            seen, spots = set(), []
            for x in here:
                for path, before, after in places(x["in"], words):
                    key = (path[:1], len(path), before[-12:], after[:12])
                    if key not in seen:
                        seen.add(key)
                        spots.append((x["in"], path, before, after))
            for at in spots[:MOST_PLACES] + [s for s in spots[MOST_PLACES:] if s[2] or s[3]][:MOST_PLACES]:
                for w in open_:
                    for text in (w, nonsense(w), nonsense(w, "w")):
                        questions.append((id, put(at[0], at[1], at[2] + text + at[3])))
                    meant.append((id, w))
    print(f"Asking {len(questions)} questions about the words of {len(files)} files", flush=True)
    answers = c.ask(program, questions, patience=3)
    found, functions = {}, {}
    for i, (id, w) in enumerate(meant):
        real = told(c, answers[3 * i:3 * i + 3], w)
        if real is None or (id, w) in found or len(real) > 3000:
            continue
        place = (have[id]["file"], w)
        if functions.get(place, 0) >= MOST_FUNCTIONS:
            continue
        functions[place] = functions.get(place, 0) + 1
        found[(id, w)] = (questions[3 * i][1], answers[3 * i]["out"])
    again = [(id, v) for (id, _), (v, _) in found.items()]
    one, two = (c.ask(program, again, patience=3) for _ in range(2))
    count = 0
    for ((id, w), (v, first)), x, y in zip(found.items(), one, two):
        answer = c.settled(c.shorten(x["out"]), c.shorten(y["out"])) if "out" in x and "out" in y else None
        if answer is None or not c.same(answer[0], c.shorten(first)):
            continue
        have[id]["cases"].append({"name": f"word {w}", "in": v, "out": answer[0]})
        count += 1
    print(f"{count} cases added for words of {len({p for p in functions})} rows")
    return count

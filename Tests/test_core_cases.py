#!/usr/bin/env python3
"""scripts/core-cases.py: what counts as the same answer, the case files, and that no new public function goes unlisted."""
import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("core_cases", ROOT / "scripts/core-cases.py")
cases = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cases)
import capture  # noqa: E402
import inputs  # noqa: E402  (scripts/core-cases, which core-cases.py put on the path)
import words  # noqa: E402

A, B = "11111111-2222-4333-8444-555555555555", "66666666-2222-4333-8444-555555555555"


class SameTests(unittest.TestCase):
    def test_numbers_may_differ_in_their_last_bits_only(self):
        self.assertTrue(cases.same({"x": 0.1 + 0.2}, {"x": 0.3}))
        self.assertTrue(cases.same(5, 5.0))
        self.assertFalse(cases.same(1000000, 1000001))
        self.assertFalse(cases.same(0.5, 0.500001))

    def test_kinds_are_not_mixed(self):
        for a, b in [(True, 1), (0, False), (None, False), ("1", 1), ([], {}), (None, 0), ("", None)]:
            self.assertFalse(cases.same(a, b), (a, b))
            self.assertFalse(cases.same(b, a), (b, a))

    def test_lists_and_objects_have_to_match_whole(self):
        self.assertFalse(cases.same([1, 2], [1]))
        self.assertFalse(cases.same([1, 2], [2, 1]))
        self.assertFalse(cases.same({"a": None}, {}))
        self.assertFalse(cases.same({}, {"a": 1}))

    def test_an_id_made_on_the_spot_is_any_id_and_nothing_else(self):
        want = {"id": cases.NEW_ID, "name": f"Profile {cases.NEW_ID}"}
        self.assertTrue(cases.same(want, {"id": A, "name": f"Profile {B}"}))
        self.assertFalse(cases.same(want, {"id": "none", "name": f"Profile {B}"}))
        self.assertFalse(cases.same(want, {"id": A, "name": f"Space {B}"}))

    def test_a_difference_is_named_by_where_it_is(self):
        self.assertEqual(cases.apart({"a": [1, {"b": 2}], "c": 1}, {"a": [1, {"b": 3}]}), [("out.a[1].b", 2, 3), ("out.c", 1, "nothing")])
        self.assertEqual(cases.apart([1], [1.0]), [])


class SettledTests(unittest.TestCase):
    def test_an_answer_of_null_is_an_answer(self):
        self.assertEqual(cases.settled(None, None), (None,))

    def test_ids_new_in_each_run_are_marked_and_the_rest_kept(self):
        self.assertEqual(cases.settled([A, 1], [B, 1]), ([cases.NEW_ID, 1],))
        self.assertEqual(cases.settled([A, A], [A, B]), None)

    def test_other_differences_are_not_settled(self):
        self.assertIsNone(cases.settled(1, 2))


class FileTests(unittest.TestCase):
    def test_a_file_reads_back_as_written_with_one_case_a_line(self):
        case = {"name": "a \u2028 line", "in": {"text": "æ\n\u2028\"", "n": 1.5}, "out": {"b": [None, True], "a": "\x7f"}}
        fn = {"id": "Thing.does(_:)", "takes": [["text", "String"], ["n", "Double"]], "gives": "Thing", "cases": [case, dict(case, name="two")]}
        old = cases.CASES
        with tempfile.TemporaryDirectory() as folder:
            cases.CASES = folder
            try:
                cases.save("Design/Thing.swift", [fn])
                text = (Path(folder) / "Design/Thing.json").read_text(encoding="utf-8")
                self.assertEqual(cases.load(), {"Thing.does(_:)": dict(fn, file="Design/Thing.swift")})
                self.assertEqual(sum('"name"' in l for l in text.splitlines()), 2)
                cases.save("Design/Thing.swift", [dict(fn, cases=[])])
                self.assertFalse(os.path.exists(os.path.join(folder, "Design/Thing.json")))
            finally:
                cases.CASES = old

    def test_a_long_text_is_kept_as_its_length_and_hash(self):
        short = cases.shorten({"a": ["x" * 2001, "y"]})
        self.assertEqual(short["a"][0]["characters"], 2001)
        self.assertEqual(short["a"][1], "y")

    def test_every_case_file_is_as_the_script_writes_it(self):
        # One written by hand or merged by git still has unique names, inputs and answers.
        for id, f in cases.load().items():
            names = [c["name"] for c in f["cases"]]
            self.assertEqual(len(names), len(set(names)), id)
            for c in f["cases"]:
                self.assertIn("out", c, f"{id}, case {c['name']}: CRA_CASES_RECORD=1 scripts/test-core-cases.sh writes its answer")
                if f["takes"]:
                    self.assertLessEqual(set(c["in"]), {t[0] for t in f["takes"]}, id)

    def test_the_cases_hold_no_one_s_home_folder(self):
        for f in (ROOT / "Packages/CraCore/Tests/Cases").rglob("*.json"):
            text = f.read_text(encoding="utf-8")
            for word in ("/var/folders/", str(Path.home()) + "/"):
                self.assertNotIn(word, text, f)


class RunawayTests(unittest.TestCase):
    """A program that never ends once took 59 GB: whoever asks it, it goes at a set size, after a set time, or with its asker."""
    PROGRAM = """#!/usr/bin/env python3
import json, os, sys, time
with open(sys.argv[2], "w") as out:
    for line in open(sys.argv[1]):
        q = json.loads(line)
        if q["in"].get("pid"): open(q["in"]["pid"], "w").write(str(os.getpid()))
        held = []
        while q["id"] == "grows": held.append(bytearray(b"x" * 10_000_000)); time.sleep(0.01)
        while q["id"] == "loops": time.sleep(0.01)
        out.write('{"out":1}\\n'); out.flush()
"""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder, self.program = folder.name, os.path.join(folder.name, "program")
        with open(self.program, "w") as h:
            h.write(self.PROGRAM)
        os.chmod(self.program, 0o755)
        old = cases.SAFE, cases.MOST_MEMORY
        self.addCleanup(lambda: (setattr(cases, "SAFE", old[0]), setattr(cases, "MOST_MEMORY", old[1])))
        cases.SAFE, cases.MOST_MEMORY = False, 1 << 28

    def asked(self, id, patience):
        said = io.StringIO()
        with contextlib.redirect_stderr(said):
            got = cases.ask(self.program, [("fine", {}), (id, {"n": 7}), ("after", {})], patience=patience)
        self.assertEqual((got[0], got[2]), ({"out": 1}, {"out": 1}), "the questions around it are answered")
        self.assertIn(f"Stopped at {id}", said.getvalue())
        self.assertIn('{"n":7}', said.getvalue())
        return got[1]["died"]

    def test_one_that_grows_is_stopped_at_the_limit(self):
        self.assertIn("GB of memory", self.asked("grows", 60))

    def test_one_that_loops_is_stopped_after_its_time(self):
        # On a busy Mac the program's own start can take over 2 s, which then counted as the question before or after the loop.
        self.assertEqual(self.asked("loops", 8), "takes more than 8 s")

    def test_it_goes_with_the_script_that_asked(self):
        pid = os.path.join(self.folder, "pid")
        asker = subprocess.Popen([sys.executable, "-c", f"""
import importlib.util
spec = importlib.util.spec_from_file_location("c", {str(ROOT / 'scripts/core-cases.py')!r}); c = importlib.util.module_from_spec(spec); spec.loader.exec_module(c)
c.SAFE = False
c.ask({self.program!r}, [("loops", {{"pid": {pid!r}}})], patience=60)"""], env=dict(os.environ, TMPDIR=self.folder))
        for _ in range(200):
            if os.path.exists(pid) and os.path.getsize(pid):
                break
            time.sleep(0.05)
        asker.kill()
        asker.wait()
        for _ in range(100):
            try:
                os.kill(int(Path(pid).read_text()), 0)
            except ProcessLookupError:
                return
            time.sleep(0.05)
        self.fail("still running without its asker")


class CodeTests(unittest.TestCase):
    def test_the_texts_and_numbers_of_a_function(self):
        texts, numbers = inputs.literals('if x > 1_000 { return "a\\n\\(b)c" } // 77 "no"\nlet h = 0xFF, d = 0.25')
        self.assertIn("c", texts)
        self.assertNotIn("no", texts)
        self.assertLessEqual({1000.0, 255, 0.25}, set(numbers))
        self.assertNotIn(77.0, numbers)

    def test_a_function_ends_at_its_own_brace(self):
        lines = ['    func a(b: () -> Int = { 3 }) -> String {', '        "}" // }', '    }', '    func c() {}']
        self.assertEqual(cases.body(lines, 0).split("\n")[-1].strip(), "}")
        self.assertNotIn("func c", cases.body(lines, 0))

    def test_a_comment_about_the_network_is_not_the_network(self):
        class Sources:
            def lines(self, file):
                return cases.read(os.path.join(cases.SOURCES, file)).split("\n")
        why = cases.touching(Sources())
        self.assertNotIn(("SiteIcon.swift", "mayFetch"), why)
        self.assertIn("reads or writes files", why.values())

    def test_a_loop_over_numbers_leaves_room_for_other_questions(self):
        had = {f'{{"x":{n}}}': n for n in range(1000)} | {'{"other":1}': "other", '{"x":1,"dark":true}': "dark"}
        some = capture.varied(had, 50)
        self.assertLessEqual({"other", "dark"}, set(some))
        self.assertEqual(len(some), 50)
        self.assertEqual(len(capture.varied({"1": 1, "[2]": 2}, 50)), 2)

    def test_the_api_is_read_again_when_a_line_moved(self):
        """Where each property stands in the source is beside the module, in CraCore.swiftsourceinfo: a comment one line longer
        moved them all and left the module as it was, and `private(set)` was looked for a line off (1 Jan 2027, #3294)."""
        read, had = [], (cases.BUILD, cases.core.extract, cases.core.API)
        with tempfile.TemporaryDirectory() as home:
            library = os.path.join(home, "library")
            cases.BUILD = os.path.join(home, "build")
            os.makedirs(library)
            os.makedirs(cases.BUILD)

            def put(name, text):
                with open(os.path.join(library, name), "w") as h:
                    h.write(text)

            def extract(module, into):
                read.append(module)
                with open(os.path.join(into, "CraCore.symbols.json"), "w") as h:
                    h.write("{}")
            cases.core.extract, cases.core.API = extract, lambda graphs, sources: graphs
            try:
                put("CraCore.swiftmodule", "module")
                put("CraCore.swiftsourceinfo", "line 226")
                cases.read_api(library)
                cases.read_api(library)
                self.assertEqual(len(read), 1, "kept while nothing changed")
                put("CraCore.swiftsourceinfo", "line 227")
                self.assertEqual(len(cases.read_api(library)), 1)
                self.assertEqual(len(read), 2, "the same module, its source a line further down")
            finally:
                cases.BUILD, cases.core.extract, cases.core.API = had

    def test_new_public_functions_are_noticed(self):
        have = {"A.known(_:)": {"file": "A.swift"}}
        ids, rows = cases.quick_ids, cases.coverage_rows
        cases.quick_ids = lambda: {("A.swift", "known"), ("A.swift", "listed"), ("A.swift", "fresh")}
        cases.coverage_rows = lambda: [["A.swift", "A.listed()", "generic"]]
        try:
            self.assertEqual(cases.coverage_missing(have), ["A.swift: fresh"])
            cases.coverage_rows = lambda: [["A.swift", "A.listed()", cases.UNSEEN]]
            self.assertEqual(cases.coverage_missing(have), ["A.swift: fresh", "A.swift: listed"])
        finally:
            cases.quick_ids, cases.coverage_rows = ids, rows


class SteadyTests(unittest.TestCase):
    """`steady` removes the cases that answer differently each time, and only those."""

    def left(self, answers):
        have = {"A.a()": {"file": "A.swift", "cases": [{"name": "edge 1", "out": 1}]}, "A.b()": {"file": "A.swift", "cases": [{"name": "edge 1", "out": 2}]}}
        order = [(id, f["cases"][0]) for id, f in have.items()]
        stored, turn = [], iter(answers)
        before = cases.ask, cases.store, cases.load
        cases.ask, cases.store, cases.load = lambda *_: next(turn), stored.append, lambda: {}
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                cases.steady(have, order, "program", [], times=2)
        finally:
            cases.ask, cases.store, cases.load = before
        return {id: len(f["cases"]) for id, f in have.items()}

    def test_one_that_changes_goes_and_the_other_stays(self):
        self.assertEqual(self.left([[{"out": 1}, {"out": 2}], [{"out": 1}, {"out": 3}]]), {"A.a()": 1, "A.b()": 0})

    def test_a_program_without_the_function_removes_nothing(self):
        with self.assertRaises(SystemExit):
            self.left([[{"out": 1}, {"gone": True}]])


class WordTests(unittest.TestCase):
    CODE = '''
        // "no": a comment
        private static let byID: [String: String] = ["print": "printer", "find": "lens"]
        case "\\u{2318}", "opt": .command
        let joined = ["a\\(b)", "\\t"]
    '''

    def test_the_words_a_table_is_looked_up_by(self):
        self.assertLessEqual({"print", "find", "\u2318", "opt", "\t"}, set(words.table_words(self.CODE)))
        self.assertNotIn("a", words.table_words(self.CODE))

    def test_a_lone_tilde_is_left_to_macos(self):
        self.assertEqual(words.table_words('["~", "~1p"]'), ["~1p"])

    def test_nonsense_keeps_the_marks_of_the_word(self):
        self.assertEqual(words.nonsense("~first-Party"), "~qqqqq-Qqqqq")
        self.assertNotEqual(words.nonsense("\u2318"), words.nonsense("\u2318", "w"))

    def test_a_word_goes_where_another_one_stands(self):
        spots = list(words.places({"rule": "||ads.example^$popup,3p"}, ["popup", "3p"]))
        self.assertIn((("rule",), "||ads.example^$", ",3p"), spots)
        self.assertEqual(words.put({"a": ["x", "y"]}, ("a", 1), "z"), {"a": ["x", "z"]})

    def added(self, answer, code=CODE):
        """The cases `add` finds for a function that answers `answer(name)`."""
        class Core:
            SOURCES, canonical, shorten, settled, same = "", staticmethod(cases.canonical), staticmethod(cases.shorten), \
                staticmethod(cases.settled), staticmethod(cases.same)
            read = staticmethod(lambda path: code)
            ask = staticmethod(lambda program, questions, patience: [{"out": answer(q["name"])} for _, q in questions])
        have = {"A.name(_:)": {"file": "A.swift", "takes": [["name", "String"]], "cases": [{"name": "edge 1", "in": {"name": "x"}, "out": answer("x")}]}}
        with contextlib.redirect_stdout(io.StringIO()):
            words.add(Core, "", have, list(have))
            before = len(have["A.name(_:)"]["cases"])
            words.add(Core, "", have, list(have))
        self.assertEqual(len(have["A.name(_:)"]["cases"]), before, "asked twice")
        return {c["in"]["name"]: c["out"] for c in have["A.name(_:)"]["cases"][1:]}

    def test_every_row_of_a_table_becomes_a_case(self):
        table = {"print": "printer", "find": "lens"}
        self.assertEqual(self.added(lambda name: table.get(name, "command")), table)

    def test_a_function_that_only_passes_the_word_on_gets_none(self):
        self.assertEqual(self.added(lambda name: name.upper()), {})
        self.assertEqual(self.added(lambda name: "<" + name + ">"), {})


if __name__ == "__main__":
    unittest.main()

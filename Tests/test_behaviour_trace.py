#!/usr/bin/env python3
"""scripts/behaviour-trace.py: which scenario ran which animation, from the app's own counters."""
import importlib.util
import os
from pathlib import Path
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("behaviour_trace", ROOT / "scripts/behaviour-trace.py")
trace = importlib.util.module_from_spec(spec)
spec.loader.exec_module(trace)

A, B = "Sources/Cra/UI/A.swift", "Sources/Cra/UI/B.swift"


class RanTests(unittest.TestCase):
    def test_only_wanted_lines_that_ran(self):
        lcov = f"SF:/x/{A}\nDA:3,1\nDA:4,0\nDA:5,9\nend_of_record\nSF:/x/{B}\nDA:3,2\nend_of_record\n"
        self.assertEqual(trace.ran(lcov, {(A, 3), (A, 4), (B, 3)}), {(A, 3), (B, 3)})

    def test_other_code_is_left_out(self):
        self.assertEqual(trace.ran(f"SF:/x/{A}\nDA:1,0\nSF:/x/Packages/CraCore/C.swift\nDA:3,1\n", {(A, 3)}), set())


class NamedTests(unittest.TestCase):
    def test_lines_become_the_animations_they_belong_to(self):
        motions = {"A.go": {(A, 3), (A, 9)}, "A.stop": {(A, 12)}, "B.go": {(B, 3)}}
        self.assertEqual(trace.named(motions, {(A, 9), (B, 3)}), {"A.go", "B.go"})

    def test_a_build_older_than_its_source_is_told(self):
        with tempfile.TemporaryDirectory() as d:
            exe, old, new = Path(d) / "Cra", Path(d) / "Old.swift", Path(d) / "New.swift"
            for path, at in ((old, 100), (exe, 200), (new, 300)):
                path.write_text("")
                os.utime(path, (at, at))
            self.assertEqual(trace.older_than_source(exe, [old, new]), ["New.swift"])


class LinesTests(unittest.TestCase):
    def test_reads_what_a_run_wrote(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "ran.tsv"
            path.write_text("one\t0\tA.go,B.go\ntwo\t1\t\n")
            self.assertEqual(trace.read_ran(path), {"one": ("0", {"A.go", "B.go"}), "two": ("1", set())})

    def test_nothing_yet(self):
        self.assertEqual(trace.read_ran(Path("/nonexistent/ran.tsv")), {})


class WriteTests(unittest.TestCase):
    def written(self, motions, done):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "out.tsv"
            missing = trace.write(motions, done, path)
            return path.read_text(), missing

    def test_a_scenario_that_failed_proves_nothing(self):
        text, missing = self.written({"A.go": {(A, 3)}}, {"x": ("1", {"A.go"}), "y": ("skipped", {"A.go"})})
        self.assertEqual((text, missing), ("", ["A.go"]))

    def test_names_the_scenario_and_lists_what_never_ran(self):
        text, missing = self.written({"A.go": {(A, 3), (A, 9)}, "B.go": {(B, 1)}}, {"x": ("0", {"A.go"})})
        self.assertEqual((text, missing), ("motion\tA.go\tx\n", ["B.go"]))

    def test_the_likeliest_three(self):
        found = {"tab-close": 9, "peek-open": 40, "a": 1, "b": 2, "c": 3}
        self.assertEqual(trace.pick("PeekCard.open", found), ["peek-open", "a", "b"])


if __name__ == "__main__":
    unittest.main()

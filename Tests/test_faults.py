#!/usr/bin/env python3
"""scripts/faults.py: where the deliberate faults go in, and that they can only go into a copy."""
import contextlib
import importlib.util
import io
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("faults", ROOT / "scripts/faults.py")
faults = importlib.util.module_from_spec(spec)
spec.loader.exec_module(faults)


class SlowedTests(unittest.TestCase):
    def test_the_time_on_the_line_or_just_after_it(self):
        lines = ['withAnimation(.easeOut(duration: 0.2)) {', '}', 'let a = CABasicAnimation(keyPath: "opacity")', 'a.fromValue = 0', 'a.duration = Self.fade']
        out, reached = faults.slowed(lines, {"A.show": [1], "A.fade": [3]})
        self.assertEqual(out[0], 'withAnimation(.easeOut(duration: 0.2 * Fault.slow("A.show"))) {')
        self.assertEqual(out[4], 'a.duration = (Self.fade) * Fault.slow("A.fade")')
        self.assertEqual(reached, {"A.show", "A.fade"})

    def test_a_whole_expression_is_slowed(self):
        self.assertEqual(faults.slowed(["  a.duration = still ? max(b, 0.2) : b"], {"A.b": [1]})[0],
                         ['  a.duration = (still ? max(b, 0.2) : b) * Fault.slow("A.b")'])

    def test_an_expression_over_two_lines_is_slowed_as_one(self):
        self.assertEqual(faults.slowed(["  a.duration = shown ? up(1)", "      : down(2)", "  b()"], {"A.b": [1]})[0],
                         ["  a.duration = (shown ? up(1)", '      : down(2)) * Fault.slow("A.b")', "  b()"])

    def test_an_argument_worked_out_by_a_call_is_left_alone(self):
        lines = ["withAnimation(.easeOut(duration: time(for: x))) {", "withAnimation(.easeOut(duration: still(x) ? 0 : 1)) {"]
        self.assertEqual(faults.slowed(lines, {"A.b": [1]}), (lines, set()))

    def test_one_of_two_times_and_a_spring_by_its_perceived_time(self):
        self.assertEqual(faults.slowed([".motion(.easeOut(duration: lit ? 0.15 : 0.6), value: lit)"], {"A.b": [1]})[0],
                         ['.motion(.easeOut(duration: (lit ? 0.15 : 0.6) * Fault.slow("A.b")), value: lit)'])
        self.assertEqual(faults.slowed(["CASpringAnimation(perceptualDuration: 0.21, bounce: 0.35)"], {"A.b": [1]})[0],
                         ['CASpringAnimation(perceptualDuration: 0.21 * Fault.slow("A.b"), bounce: 0.35)'])


class RunTests(unittest.TestCase):
    TWICE = "✗ motions: not started: V opacity 100 ms linear; now V opacity 200 ms linear"

    def test_a_fault_the_copy_does_not_have_is_no_miss(self):
        with tempfile.TemporaryDirectory() as folder:
            copy = Path(folder)
            (copy / "build/Cra.app").mkdir(parents=True)
            (copy / "Sources/Cra").mkdir(parents=True)
            for fault in ("motion:Nowhere.body", "setting:keptToItself"):
                (copy / "list").write_text(fault + "\n")
                with self.assertRaisesRegex(SystemExit, fault):
                    faults.run(copy, copy / "list", copy / "out")

    def test_two_faults_with_one_scenario_try_it_without_a_fault_once(self):
        with tempfile.TemporaryDirectory() as folder:
            copy = Path(folder)
            (copy / "build/Cra.app").mkdir(parents=True)
            (copy / "Sources/Cra").mkdir(parents=True)
            (copy / "Sources/Cra/A.swift").write_text('Fault.slow("A.one") Fault.slow("A.two")')
            (copy / "list").write_text("motion:A.one\nmotion:A.two\n")
            ran = []

            def scenario(command, env=None, **_):
                if command[1] == "quiet":
                    return subprocess.CompletedProcess(command, 0, "both\n")
                ran.append(env["CRA_FAULT"])
                time.sleep(0.05)
                return subprocess.CompletedProcess(command, 1 if env["CRA_FAULT"] else 0, self.TWICE + "\n" if env["CRA_FAULT"] else "")

            rows = {("motion", "A.one"): "scenarios both", ("motion", "A.two"): "scenarios both"}
            with mock.patch.object(faults.behaviours, "read", return_value=(rows, None, None)), \
                    mock.patch.object(faults.subprocess, "run", scenario), contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(faults.run(copy, copy / "list", copy / "out"), 0)
            self.assertEqual(sorted(ran), ["", "motion:A.one", "motion:A.one", "motion:A.two", "motion:A.two"])


    def judged(self, answers):
        """What a fault gets when its scenario ends in turn as `answers` say: (fails, what it prints)."""
        with tempfile.TemporaryDirectory() as folder:
            copy = Path(folder)
            (copy / "build/Cra.app").mkdir(parents=True)
            (copy / "Sources/Cra").mkdir(parents=True)
            (copy / "Sources/Cra/A.swift").write_text('Fault.slow("A.one")')
            (copy / "list").write_text("motion:A.one\n")
            left = {"": [(0, "")] + answers.get("", []), "motion:A.one": answers["fault"]}

            def scenario(command, env=None, **_):
                if command[1] == "quiet":
                    return subprocess.CompletedProcess(command, 0, "a\n")
                code, said = left[env["CRA_FAULT"]].pop(0)
                return subprocess.CompletedProcess(command, code, said + "\n")

            with mock.patch.object(faults.behaviours, "read", return_value=({("motion", "A.one"): "scenarios a"}, None, None)), \
                    mock.patch.object(faults.subprocess, "run", scenario), contextlib.redirect_stdout(io.StringIO()):
                faults.run(copy, copy / "list", copy / "out")
            return (copy / "out").read_text().split("\t")[1]

    def test_twice_the_time_is_caught(self):
        twice = (1, self.TWICE)
        self.assertEqual(self.judged({"fault": [twice, twice]}), "caught")

    def test_another_failure_counts_only_while_the_scenario_passes_without_the_fault(self):
        other = (1, "✗ no log line matching: x")
        self.assertEqual(self.judged({"fault": [other, other], "": [(0, "")]}), "caught")
        self.assertEqual(self.judged({"fault": [other, other], "": [other]}), "NOT RUN")

    def test_a_cra_that_went_away_says_nothing(self):
        gone = (1, "✗ Cra exited during: wait 1")
        self.assertEqual(self.judged({"fault": [gone, gone]}), "NOT RUN")

    def test_passing_with_the_fault_is_a_miss(self):
        self.assertEqual(self.judged({"fault": [(0, "")]}), "MISSED")


class PickTests(unittest.TestCase):
    FOUND = {"command": ["command:a", "command:b"], "setting": ["setting:c"], "file": [], "motion": ["motion:D.e", "motion:D.f", "motion:D.g"]}

    def test_spread_over_the_kinds_and_the_same_for_a_seed(self):
        got = faults.pick(self.FOUND, 3, "x")
        self.assertEqual({f.split(":")[0] for f in got}, {"command", "setting", "motion"})
        self.assertEqual(got, faults.pick(self.FOUND, 3, "x"))

    def test_no_more_than_there_are_and_none_twice(self):
        got = faults.pick(self.FOUND, 100, "x")
        self.assertEqual(sorted(got), sorted(sum(self.FOUND.values(), [])))


class PlantTests(unittest.TestCase):
    def test_never_in_the_checkout_itself(self):
        with self.assertRaises(SystemExit):
            faults.plant(ROOT)

    def test_todays_source_takes_every_kind(self):
        with tempfile.TemporaryDirectory() as folder:
            copy = Path(folder) / "copy"
            for part in ("Sources/Cra", "Packages/CraCore/Sources"):
                shutil.copytree(ROOT / part, copy / part)
            faults.plant(copy)
            app = "\n".join(p.read_text() for p in (copy / "Sources/Cra").rglob("*.swift"))
            for hook in ('Fault.on == "command:"', 'Fault.on == "file:"', "Fault.ignored(loaded)", "Fault.slow("):
                self.assertIn(hook, app)
            # A setting the model keeps to itself can't be put back from outside: the copy didn't build with one.
            model = (copy / "Packages/CraCore/Sources/CraCore/SidebarModel.swift").read_text()
            planted = (copy / "Packages/CraCore/Sources/CraCore/Fault.swift").read_text()
            for name in re.findall(r"private(?:\(set\))? var (\w+)", model):
                self.assertNotIn(f"s.{name} = ", planted)
        self.assertFalse((ROOT / "Packages/CraCore/Sources/CraCore/Fault.swift").exists())


if __name__ == "__main__":
    unittest.main()

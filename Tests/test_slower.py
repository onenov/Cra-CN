#!/usr/bin/env python3
"""scripts/perf/slower.py: when a build counts as slower than the baseline, and when it is only noise."""
import importlib.util
import json
from pathlib import Path
import re
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("slower", ROOT / "scripts/perf/slower.py")
slower = importlib.util.module_from_spec(spec)
spec.loader.exec_module(slower)

SWITCH = "tab switch → shown (ms)"


class VerdictTests(unittest.TestCase):
    def test_every_run_worse_by_enough_is_slower(self):
        self.assertEqual(slower.verdict(SWITCH, [40, 42, 44], [60, 62, 64]), "slower")
        self.assertEqual(slower.verdict(SWITCH, [60, 62, 64], [40, 42, 44]), "faster")

    def test_overlapping_runs_are_noise(self):
        self.assertEqual(slower.verdict(SWITCH, [40, 42, 70], [60, 62, 64]), "same")

    def test_a_difference_nobody_could_tell(self):
        self.assertEqual(slower.verdict(SWITCH, [10, 10, 10], [16, 16, 16]), "same")
        self.assertEqual(slower.verdict("memory 20 (MB)", [1000, 1001, 1002], [1050, 1051, 1052]), "same")

    def test_fewer_switches_shown_is_worse(self):
        row = "tab switches shown (of 16)"
        self.assertEqual(slower.verdict(row, [16, 16, 16], [10, 11, 12]), "slower")
        self.assertEqual(slower.verdict(row, [10, 11, 12], [16, 16, 16]), "faster")

    def test_the_exception_for_more_is_better_names_a_real_row(self):
        text = (ROOT / "scripts/perf/report.py").read_text()
        for row in slower.MORE_IS_BETTER:
            self.assertIn(f'"{row}"', text)


class CompareTests(unittest.TestCase):
    def test_a_build_beside_itself(self):
        rows = {SWITCH: [40, 42, 44], "app size (MB)": [500]}
        self.assertFalse(slower.compare(rows, rows)[1])

    def test_a_row_that_wasnt_measured_fails(self):
        lines, bad = slower.compare({SWITCH: [40]}, {})
        self.assertTrue(bad)
        self.assertIn("MISSING", lines[0])


class ReportTests(unittest.TestCase):
    """What report.py makes of a run's files."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)

    def write(self, name, text):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def test_a_film_without_late_frames_and_one_with(self):
        def film(gaps):
            at = [sum(gaps[:i]) for i in range(len(gaps) + 1)]
            return {"frames": [[t, i / (len(at) - 1), 0] for i, t in enumerate(at)]}
        self.assertEqual(slower.report.late(film([8.33] * 40)), 0)
        self.assertGreater(slower.report.late(film([8.33] * 20 + [50] + [8.33] * 19)), 9)
        self.assertGreater(slower.report.late(film([16.7] * 20)), 45)

    def test_pictures_that_come_on_time_and_show_no_movement_are_a_standstill(self):
        # macOS hands over a picture every 8 ms while the movement in it waits 42 ms for the app, five times.
        smooth = [[i * 8.33, i / 40, 0] for i in range(41)]
        waits = [[i * 8.33, (i // 5) * 5 / 40, 0] for i in range(41)]
        self.assertEqual(slower.report.late({"frames": smooth}), 0)
        self.assertGreater(slower.report.late({"frames": waits}), 70)
        # A movement off the straight way (a list scrolling past itself) shows in the third number alone.
        self.assertEqual(slower.report.late({"frames": [[t, 0.5 if 0 < p < 1 else p, i % 3 / 9] for i, (t, p, _) in enumerate(smooth)]}), 0)
        self.assertIsNone(slower.report.late({"frames": [[0, 1, 0]]}))

    def test_the_slow_end_of_a_spring_is_no_late_frame(self):
        frames = [[i * 8.33, i / 40, 0] for i in range(40)] + [[400, 0.98, 0], [500, 1, 0]]
        self.assertEqual(slower.report.late({"frames": frames}), 0)

    def test_what_held_the_main_thread_belongs_to_the_command_before_it(self):
        spaces = "".join(f"{i} mark cra://action/nextSpace\n{i}.1 stall 20.0\n" for i in range(5))
        path = self.write("hitch.log", "0 clock 1\n" + spaces + "10 mark cra://action/nextSpace\n10.1 stall 9.0\n10.2 stall 11.0\n"
                          "11 mark cra://action/toggleSidebar\n11.1 mark page-shown\n11.2 stall 30.0\n")
        self.assertEqual(slower.report.held(path), {"space": [20.0], "sidebar": [30.0]})

    def test_a_round_of_long_use_and_a_video(self):
        reading = lambda n, mb: json.dumps({"round": n, "at": "round", "all": {"fpMB": mb}})
        self.write("soak/soak.jsonl", "\n".join([reading(4, 300), reading(8, 320), reading(12, 316)]))
        at = lambda i, cpu, energy: json.dumps({"at": f"video-{i}", "t": 10 + 5 * i, "m": {"each": {"1": [cpu, 0, 0, energy]}}})
        self.write("pages/result.jsonl", "\n".join(at(i, i * 5e8, i * 2.5e9) for i in range(13)))
        self.write("pages/marks.jsonl", "\n".join([json.dumps({"kind": "work", "ms": 42, "recv": 5000}),
                   *(json.dumps({"kind": "video", "recv": 10000 + i * 1000, "shown": i * 60, "dropped": i * 2}) for i in range(5))]))
        rows = slower.report.load(str(self.root))
        self.assertEqual(rows["long use: memory left behind (MB a round)"], 2)
        self.assertEqual((rows["page: its own work (ms)"], rows["page: video frames shown (/s)"]), (42, 58))
        self.assertEqual((rows["page: video, CPU (%)"], rows["page: video, energy (mW)"]), (10, 500))


class QuietStretchTests(unittest.TestCase):
    """What Cra uses while nothing happens, from the readings bench.sh takes every five seconds."""

    def rate(self, *readings):
        return slower.report.per_second({f"idle1-{i}": {"t": 5 * i, "m": {"each": each}} for i, each in enumerate(readings)}, "idle1", "energyNj")

    def test_a_process_that_ends_takes_nothing_back(self):
        # Chromium ends its spare page's process half a minute after the start: the sum went down, to an energy below zero.
        readings = [{"1": [0, 0, 0, 100 * i], **({"2": [0, 0, 0, 9000]} if i < 3 else {})} for i in range(13)]
        self.assertEqual(self.rate(*readings), 20)

    def test_a_process_that_starts_counts(self):
        readings = [{"1": [0, 0, 0, 0], **({"2": [0, 0, 0, 100 * (i - 1)]} if i > 1 else {})} for i in range(4)]
        self.assertEqual(self.rate(*readings), 10)

    def test_what_happens_once_doesnt_decide_and_what_happens_again_does(self):
        once = [{"1": [0, 0, 0, 100 * i + (9000 if i > 6 else 0)]} for i in range(13)]
        self.assertEqual(self.rate(*once), 20)
        again = [{"1": [0, 0, 0, 100 * i + 9000 * (i // 4)]} for i in range(13)]
        self.assertGreater(self.rate(*again), 300)


class BaselineTests(unittest.TestCase):
    def test_every_row_the_report_can_give_has_a_baseline(self):
        """A new measurement without a baseline would never say that a build is slower."""
        known = json.loads((ROOT / "Tests/Speed/m2-max.json").read_text())["rows"]
        source = (ROOT / "scripts/perf/report.py").read_text()
        names = re.findall(r'out\[f?"([^"]+)"\]', source)
        self.assertGreater(len(names), 20)
        for name in names:
            like = re.compile("".join(".+" if part.startswith("{") else re.escape(part) for part in re.split(r"(\{[^}]+\})", name)))
            self.assertTrue(any(like.fullmatch(row) for row in known), f"{name} has no baseline: measure the release again (docs/speed.md)")
        for what, often in slower.report.OFTEN.items():
            self.assertTrue(any(row.startswith(f"500 tabs: {slower.report.DOES[what]}, ") for row in known), what)


class BigSidebarTests(unittest.TestCase):
    def test_five_hundred_tabs_each_in_one_place(self):
        spec = importlib.util.spec_from_file_location("big", ROOT / "scripts/perf/big-sidebar.py")
        big = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(big)
        made = big.sidebar("http://127.0.0.1:1/bench.html")
        tabs = [i for i in made["items"] if "tab" in i["data"]]
        listed = [child for i in made["items"] for child in i["children"]]
        self.assertEqual((len(made["spaces"]), len(tabs), len({t["data"]["tab"]["_0"]["url"] for t in tabs})), (5, 500, 500))
        self.assertEqual(sorted(listed), sorted(t["id"] for t in tabs))
        self.assertEqual(len({i["id"] for i in made["items"]}), len(made["items"]))


class JudgeTests(unittest.TestCase):
    """The bench stands still here: each folder's rows are handed over, by build and turn."""
    WINDOW = "new window → first paint (ms)"

    def judge(self, base, first, was=None, new=None):
        taken, said = [], []

        def bench(app, folder, modes):
            taken.append((app, Path(folder).name, tuple(modes)))
            return folder

        def rows(app, folders):
            name = Path(folders[0]).name
            return first if name.startswith("new-") else was if name.startswith("again-was") else new

        kept, slower.rows = slower.rows, rows
        try:
            return slower.judge({"rows": base}, "was.app", "new.app", "/out", 3, tuple(slower.MODES), bench=bench, say=said.append), taken, said
        finally:
            slower.rows = kept

    def test_nothing_slower_is_measured_once(self):
        code, taken, _ = self.judge({SWITCH: [20, 21, 22]}, {SWITCH: [20, 21, 23]})
        self.assertEqual(code, 0)
        self.assertEqual(len(taken), 3)

    def test_a_mac_that_drifted_is_no_slower_build(self):
        # 30 Dec 2026: the same Cra 1.0.8, two sittings an hour apart.
        code, taken, said = self.judge({self.WINDOW: [119.5, 136.9, 142.3], SWITCH: [20, 21, 22]}, {self.WINDOW: [151.1, 161.7, 167.4], SWITCH: [20, 21, 22]},
                                       {self.WINDOW: [150, 160, 166]}, {self.WINDOW: [149, 158, 170]})
        self.assertEqual(code, 0)
        self.assertEqual([t for t in taken[3:]], [("was.app", "again-was-1", ("launch",)), ("new.app", "again-new-1", ("launch",)),
                                                  ("new.app", "again-new-2", ("launch",)), ("was.app", "again-was-2", ("launch",)),
                                                  ("was.app", "again-was-3", ("launch",)), ("new.app", "again-new-3", ("launch",))])
        self.assertIn("Not slower", said[-1])

    def test_slower_both_times_is_slower(self):
        code, _, said = self.judge({self.WINDOW: [120, 130, 140]}, {self.WINDOW: [180, 185, 190]}, {self.WINDOW: [125, 130, 135]}, {self.WINDOW: [181, 186, 191]})
        self.assertEqual(code, 1)
        self.assertEqual(said[-1], f"SLOWER: {self.WINDOW}")

    def test_what_wasnt_measured_fails(self):
        self.assertEqual(self.judge({SWITCH: [20], self.WINDOW: [120]}, {SWITCH: [20]})[0], 1)
        self.assertEqual(self.judge({self.WINDOW: [120, 130, 140]}, {self.WINDOW: [180, 185, 190]}, {self.WINDOW: [125, 130, 135]}, {})[0], 1)

    def test_a_larger_app_needs_no_second_look(self):
        code, taken, said = self.judge({"app size (MB)": [480]}, {"app size (MB)": [600]})
        self.assertEqual((code, len(taken), said[-1]), (1, 3, "SLOWER: app size (MB)"))

    def test_every_row_of_the_baseline_has_its_part_of_the_bench(self):
        for row in json.loads((ROOT / "Tests/Speed/m2-max.json").read_text())["rows"]:
            self.assertTrue(slower.mode_of(row) or row == "app size (MB)", row)


if __name__ == "__main__":
    unittest.main()

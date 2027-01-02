#!/usr/bin/env python3
"""scripts/motions.py: a scenario's animations beside the ones it is known to start."""
import contextlib
import importlib.util
import io
from pathlib import Path
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("motions", ROOT / "scripts/motions.py")
motions = importlib.util.module_from_spec(spec)
spec.loader.exec_module(motions)

FADE = "PeekCard opacity 0.00→1.00 200 ms curve 0.25,0.10,0.25,1.00"
SLOWER = "PeekCard opacity 0.00→1.00 400 ms curve 0.25,0.10,0.25,1.00"
SPRING = "FolderRow position.y 500 ms spring mass=1.00 stiffness=300 damping=30.0"


class MotionsTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.reference, self.log = Path(folder.name) / "a.txt", Path(folder.name) / "motions.log"

    def run_with(self, command, *lines):
        self.log.write_text("".join(l + "\n" for l in lines))
        said = io.StringIO()
        with contextlib.redirect_stdout(said):
            code = motions.main(["", command, str(self.reference), str(self.log)])
        return code, said.getvalue()

    def test_the_same_again(self):
        self.run_with("record", FADE, SPRING)
        self.assertEqual(self.run_with("check", SPRING, FADE, FADE), (0, ""))

    def test_another_time_fails_and_says_what_it_is_now(self):
        self.run_with("record", FADE)
        self.assertEqual(self.run_with("check", SLOWER), (1, f"not started: {FADE}; now {SLOWER}\n"))

    def test_one_that_went_fails(self):
        self.run_with("record", FADE, SPRING)
        self.assertEqual(self.run_with("check", FADE), (1, f"not started: {SPRING}\n"))

    def test_a_new_one_is_no_failure(self):
        self.run_with("record", FADE)
        self.assertEqual(self.run_with("check", FADE, SPRING)[0], 0)

    def test_recording_again_keeps_what_both_runs_started(self):
        self.run_with("record", FADE, SPRING)
        self.run_with("record", FADE, SLOWER)
        self.assertEqual(self.reference.read_text(), FADE + "\n")

    def test_a_start_one_frame_off_is_the_same(self):
        self.run_with("record", "Spinner opacity 0.01→0.00 200 ms linear")
        self.assertEqual(self.run_with("check", "Spinner opacity 0.00→0.00 200 ms linear")[0], 0)
        self.assertEqual(self.run_with("check", "Spinner opacity 0.50→0.00 200 ms linear")[0], 1)
        self.assertEqual(self.run_with("check", "Spinner opacity 0.01→0.00 210 ms linear")[0], 1)

    def test_the_loading_bar_counts_only_where_a_scenario_times_the_page(self):
        bar = "LoadingIndicatorView opacity 1.00→0.00 300 ms curve 0.42,0.00,1.00,1.00"
        self.run_with("new", FADE, bar)
        self.assertEqual(self.reference.read_text(), FADE + "\n")
        self.reference = self.reference.with_name("refresh-button-arc.txt")
        self.run_with("new", FADE, bar)
        self.assertIn("LoadingIndicatorView opacity *→0.00 300 ms", self.reference.read_text())

    def test_the_refresh_arrow_turning_into_a_cross_counts_only_where_a_scenario_times_the_page(self):
        swap = "NSImageView group 150 ms: opacity 0.00→1.00 150 ms linear"
        self.run_with("new", FADE, swap)
        self.assertEqual(self.reference.read_text(), FADE + "\n")
        self.reference = self.reference.with_name("refresh-swap-ease-out.txt")
        self.run_with("new", FADE, swap)
        self.assertIn(swap, self.reference.read_text())

    def test_the_bars_colour_counts_only_where_a_scenario_times_the_page(self):
        bar = "PaneToolbarView backgroundColor 180 ms curve 0.42,0.00,0.58,1.00"
        self.run_with("new", FADE, bar)
        self.assertEqual(self.reference.read_text(), FADE + "\n")
        self.reference = self.reference.with_name("toolbar-colour-dark-loading.txt")
        self.run_with("new", FADE, bar)
        self.assertIn(bar, self.reference.read_text())

    def test_what_one_scenario_leaves_to_chance_counts_in_the_others(self):
        # 31 Dec 2026: two of ten rounds went without the magnifier in a Peek that window.open() makes, two without the bump.
        toast = "_TtC3CraP33_9606FD7B579435143CA445F990095EEC9ToastView transform.scale 210 ms keyframes 3 linear"
        glass = "SidebarURLPill opacity 0.40→1.00 80 ms curve 0.00,0.00,1.00,1.00"
        for scenario, chance, counts in (("translate-first-part-at-once", toast, glass), ("peek-opens-with-bounce", glass, toast)):
            self.reference = self.reference.with_name(f"{scenario}.txt")
            self.run_with("new", FADE, toast, glass)
            self.assertNotIn(chance, self.reference.read_text())
            self.assertIn(counts, self.reference.read_text())

    def test_a_tables_plain_rows_are_appkits(self):
        self.run_with("new", FADE, "NSTableRowView bounds 200 ms curve 0.25,0.10,0.25,1.00", "EaselRowCell bounds 200 ms linear")
        self.assertEqual(self.reference.read_text(), "EaselRowCell bounds 200 ms linear\n" + FADE + "\n")

    def test_what_is_chance_in_one_scenario_is_held_by_another(self):
        held = "\n".join(f.read_text() for f in (ROOT / "Tests/Motions").glob("*.txt"))
        for start in [*motions.SLOW_LOADS, *motions.CHANCES]:
            self.assertIn(start, held)

    def test_no_reference_waits_for_what_a_quick_page_leaves_out(self):
        for f in sorted((ROOT / "Tests/Motions").glob("*.txt")):
            self.assertEqual([l for l in motions.started(f.read_text()) if motions.by_chance(l, f.stem)], [], f.name)

    def test_the_loading_bars_fade_starts_anywhere_in_its_pulse(self):
        self.reference = self.reference.with_name("refresh-button-arc.txt")
        fade = "LoadingIndicatorView opacity {} 200 ms linear"
        self.run_with("record", fade.format("0.01→0.00"), fade.format("0.13→0.00"))
        self.assertEqual(self.reference.read_text(), fade.format("*→0.00") + "\n")
        self.assertEqual(self.run_with("check", fade.format("0.40→0.00"))[0], 0)
        self.assertEqual(self.run_with("check", fade.format("0.40→0.00").replace("200", "400"))[0], 1)
        self.assertEqual(self.run_with("check", fade.format("0.01→1.00"))[0], 1)

    def test_appkits_own_scroller_fades_are_in_no_reference(self):
        self.run_with("record", FADE, "SidebarScroller overlayScrollerKnobAlpha 250 ms linear")
        self.assertEqual(self.reference.read_text(), FADE + "\n")

    def test_a_text_fields_caret_is_in_no_reference(self):
        self.run_with("record", FADE, "NSTextInsertionIndicator opacity 250 ms curve 0.25,0.10,0.25,1.00")
        self.assertEqual(self.reference.read_text(), FADE + "\n")

    def test_a_spark_with_a_random_life_is_in_no_reference(self):
        self.run_with("record", FADE, "CALayer opacity 440 ms keyframes 5 linear")
        self.assertEqual(self.reference.read_text(), FADE + "\n")

    def test_recording_from_scratch_leaves_the_old_out(self):
        self.run_with("record", FADE)
        self.run_with("new", SPRING)
        self.assertEqual(self.reference.read_text(), SPRING + "\n")

    def test_no_log_is_no_pass(self):
        self.run_with("record", FADE)
        self.log.unlink()
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(motions.main(["", "check", str(self.reference), str(self.log)]), 1)

    def test_what_appkit_animates_itself_is_not_cras(self):
        own = "FolderRow opacity 0.00→1.00 200 ms linear"
        self.run_with("new", own, "NSTitlebarContainerView opacity 0.00→0.00 250 ms linear",
                      "_NSScrollViewContentBackgroundView CABasicAnimation 50 ms linear",
                      "_TtCC6AppKit14NSScrollPocketP33_ECBackdropView CABasicAnimation 50 ms linear", "NSView position.y 400 ms linear")
        self.assertEqual(self.reference.read_text(), f"{own}\nNSView position.y 400 ms linear\n")
        self.assertEqual(self.run_with("check", own, "NSView position.y 400 ms linear"), (0, ""))


if __name__ == "__main__":
    unittest.main()

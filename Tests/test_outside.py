#!/usr/bin/env python3
"""scripts/outside/outside.swift compare-film: what counts as the same movement. Every way a rewrite can get an animation
wrong must be told from a camera that dropped frames."""
import json
import math
from pathlib import Path
import random
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


def ease(x):
    return (1 - math.cos(math.pi * x)) / 2


def film(ms=300, curve=ease, area=(0, 0, 400, 700), change=30.0, step=8.33, keep=lambda i: True, beside=lambda x: 0):
    n = int(ms / step)
    frames = [[round(i * step), round(curve(i / n), 3), round(beside(i / n), 3)] for i in range(n + 1) if keep(i) or i == n]
    return {"width": 1200, "height": 760, "latency": 60, "duration": frames[-1][0], "change": change, "area": list(area), "frames": frames}


STILL = {"width": 1200, "height": 760, "latency": 0, "duration": 0, "change": 0, "area": [0, 0, 0, 0], "frames": []}


class CompareFilm(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.dir = tempfile.TemporaryDirectory()
        cls.tool = Path(cls.dir.name) / "outside"
        subprocess.run(["xcrun", "swiftc", "-O", str(ROOT / "scripts/outside/outside.swift"), "-o", str(cls.tool)], check=True, capture_output=True)

    @classmethod
    def tearDownClass(cls):
        cls.dir.cleanup()

    def verdict(self, a, b):
        paths = []
        for name, value in (("a", a), ("b", b)):
            path = Path(self.dir.name) / f"{name}.json"
            path.write_text(json.dumps(value))
            paths.append(str(path))
        run = subprocess.run([str(self.tool), "compare-film", *paths], capture_output=True, text=True)
        return run.returncode, run.stdout.strip()

    def same(self, a, b):
        self.assertEqual(self.verdict(a, b)[0], 0, self.verdict(a, b)[1])

    def differs(self, a, b, words):
        code, said = self.verdict(a, b)
        self.assertEqual(code, 1, said)
        self.assertIn(words, said)

    def test_a_busy_mac_is_no_other_movement(self):
        for seed in range(20):
            rng = random.Random(seed)
            for ms in (150, 200, 400):
                self.same(film(ms), film(ms, keep=lambda i: i % 4 == 0 or rng.random() > 0.6))
                self.same(film(ms), film(ms, step=16.67))
                self.same(film(ms), film(ms * 1.05))

    def test_a_first_picture_one_frame_late_is_no_other_movement(self):
        # A real film of the import's folder closing. Its first picture came a frame after the reference's, and the way
        # there from standing still counted as a leap: 33 percent off for that one frame.
        late = [
            [0, 0.08, 1.394], [8, 0.151, 1.52], [17, 0.241, 1.029], [25, 0.344, 0.379], [33, 0.374, 0.529], [42,
            0.378, 1.396], [50, 0.405, 1.665], [58, 0.53, 1.352], [67, 0.633, 0.861], [75, 0.701, 0.492], [83,
            0.71, 1.14], [92, 0.674, 1.543], [100, 0.634, 1.818], [108, 0.662, 1.889], [125, 0.845, 1.317],
            [133, 0.919, 0.971], [142, 0.972, 0.599], [150, 1, 0.362], [158, 1.001, 0.094], [167, 1, 0.007]]
        reference = json.loads((ROOT / "Tests/Outside/first-folder-closes.json").read_text())[0]
        a_film = {**reference, "duration": late[-1][0], "frames": late}
        self.same(reference, a_film)
        # One without its first five pictures starts somewhere else.
        rest = [[t - late[5][0], p, q] for t, p, q in late[5:]]
        self.differs(reference, {**a_film, "duration": rest[-1][0], "frames": rest}, "")

    def test_a_folder_filmed_with_frames_missing_is_no_other_movement(self):
        """Rows that slide over each other swing far out and back in one frame. With just that one missing, one film in 36 of
        the import's folder opening was 31 percent off for a moment. Any frame or two may be missing, a wrong movement may not."""
        for name in ("first-folder-opens", "first-folder-closes"):
            known = json.loads((ROOT / f"Tests/Outside/{name}.json").read_text())
            whole = known[0]
            count = len(whole["frames"])
            missing = [{i} for i in range(1, count - 1)] + [{i, i + 2} for i in range(1, count - 3)]
            for gone in missing:
                frames = [f for i, f in enumerate(whole["frames"]) if i not in gone]
                # Held to the other films: the one it was made from fits by itself.
                self.assertTrue(any(self.verdict(other, {**whole, "frames": frames})[0] == 0 for other in known[1:]), (name, gone))
            for gone in missing[::5]:
                frames = [f for i, f in enumerate(whole["frames"]) if i not in gone]
                for wrong in ([[t * 2, p, q] for t, p, q in frames], [[round(t / 2), p, q] for t, p, q in frames],
                              [[t, p, 0] for t, p, q in frames], [[t, p, q + 1.5 * math.sin(math.pi * p)] for t, p, q in frames],
                              [[t, whole["frames"][-1 - i][1], whole["frames"][-1 - i][2]] for i, (t, _, _) in enumerate(frames)]):
                    bad = {**whole, "frames": wrong, "duration": wrong[-1][0]}
                    for other in known:
                        self.assertEqual(self.verdict(other, bad)[0], 1, (name, gone))

    def test_a_film_as_long_as_the_reference_is_not_at_another_pace(self):
        # A real film of the next Space on a busy Mac: 0.80 fitted it a hair better than its own pace, 167 ms against 175.
        busy = [
            [0, 0.024, 0.121], [17, 0.16, 0.196], [25, 0.595, 0.257], [33, 0.656, 0.229], [42, 0.705, 0.199],
            [50, 0.75, 0.178], [58, 0.797, 0.154], [75, 0.861, 0.12], [83, 0.887, 0.107], [92, 0.911, 0.091],
            [100, 0.924, 0.083], [108, 0.938, 0.074], [117, 0.951, 0.063], [125, 0.96, 0.057], [133, 0.967,
            0.051], [142, 0.973, 0.045], [150, 0.981, 0.039], [158, 0.985, 0.031], [167, 0.988, 0.024]]
        reference = json.loads((ROOT / "Tests/Outside/space-next.json").read_text())[0]
        self.same(reference, {**reference, "duration": busy[-1][0], "frames": busy})
        # The same pictures in half the time are another pace.
        half = [[round(t / 2), p, q] for t, p, q in busy]
        self.differs(reference, {**reference, "duration": half[-1][0], "frames": half}, "")

    def test_a_film_that_starts_late_is_not_faster(self):
        # A real film of the next Space at a load of 110: the camera missed the first pictures, so it lasts 25 ms less.
        late = [
            [0, 0.476, 0.325], [8, 0.605, 0.254], [17, 0.663, 0.225], [25, 0.713, 0.197], [33, 0.757, 0.174],
            [42, 0.805, 0.152], [50, 0.84, 0.135], [67, 0.892, 0.105], [75, 0.912, 0.09], [83, 0.926, 0.082],
            [92, 0.941, 0.072], [100, 0.953, 0.062], [108, 0.961, 0.056], [117, 0.968, 0.051], [125, 0.975, 0.044],
            [133, 0.982, 0.037], [150, 0.988, 0.023]]
        reference = json.loads((ROOT / "Tests/Outside/space-next.json").read_text())[0]
        self.same(reference, {**reference, "duration": late[-1][0], "frames": late})
        # The same movement that really is faster, from its first picture or from a later one, is told.
        for factor in (0.5, 0.6, 0.7, 0.75):
            for skip in (0, 1, 2):
                rest = reference["frames"][skip:]
                fast = [[round((t - rest[0][0]) * factor), p, q] for t, p, q in rest]
                self.differs(reference, {**reference, "duration": fast[-1][0], "frames": fast}, "")

    def test_two_frames_the_screen_skipped_are_no_other_movement(self):
        # A real film of the import's folder closing: after 13 ms the picture goes on by 24 ms in 8, so the rows' first swing,
        # two frames long, was never shown. Everything it does show is where it was.
        skipped = [
            [0, 0.027, 0.144], [13, 0.045, 0.564], [21, 0.263, 0.908], [29, 0.32, 0.499], [37, 0.392, 1.191],
            [46, 0.4, 1.681], [54, 0.437, 1.65], [71, 0.654, 0.681], [79, 0.716, 0.934], [87, 0.706, 1.252],
            [96, 0.645, 1.767], [104, 0.63, 1.858], [112, 0.715, 1.72], [121, 0.777, 1.565], [129, 0.882, 1.147],
            [146, 0.983, 0.522], [154, 0.999, 0.377], [162, 1.002, 0.046]]
        reference = json.loads((ROOT / "Tests/Outside/first-folder-closes.json").read_text())
        a_film = {**reference[0], "duration": skipped[-1][0], "frames": skipped}
        self.assertTrue(any(self.verdict(known, a_film)[0] == 0 for known in reference))
        # One picture that belongs nowhere is told in the same film, and so is a swing that never comes.
        for wrong in ([[t, p, q + 1.5] if i == 9 else [t, p, q] for i, (t, p, q) in enumerate(skipped)],
                      [[t, p, min(q, 0.6)] for t, p, q in skipped]):
            for known in reference:
                self.assertEqual(self.verdict(known, {**a_film, "frames": wrong})[0], 1)

    def test_a_hang_is_told(self):
        self.differs(film(300), film(300, keep=lambda i: not 10 < i < 20), "leaps")

    def test_a_hole_at_the_end_is_told_as_one(self):
        # A real film of the import's folder closing: no picture for its last 92 ms, while the rows were still beside the way.
        # That read as another movement; it is a film that can't tell.
        hole = [[0, 0.02, 0.103], [8, 0.089, 1.467], [25, 0.258, 0.908], [42, 0.381, 0.702], [50, 0.362, 1.66], [67, 0.389, 1.698],
                [75, 0.583, 1.142], [83, 0.666, 0.621], [100, 0.698, 1.396], [108, 0.63, 1.861], [125, 0.766, 1.608],
                [133, 0.804, 1.422], [158, 0.952, 0.773], [250, 1, 0.011]]
        for reference in json.loads((ROOT / "Tests/Outside/first-folder-closes.json").read_text()):
            self.differs(reference, {**reference, "duration": 250, "frames": hole}, "this film leaps from")

    def test_a_damaged_film_says_so_and_a_whole_one_decides(self):
        # A real film of the import's folder opening on a busy Mac: 11 different pictures where the recorded one has 18.
        damaged = [[0, 0.021, 0.27], [13, 0.109, 0.936], [25, 0.354, 0.909], [42, 0.441, 0.932], [50, 0.691, 1.706], [75, 0.686, 0.573],
                   [87, 0.854, 1.268], [96, 0.92, 1.509], [104, 0.92, 1.509], [129, 0.962, 1.363], [146, 0.986, 0.442], [154, 1, 0.02]]
        reference = json.loads((ROOT / "Tests/Outside/first-folder-opens.json").read_text())[0]
        self.differs(reference, {**reference, "duration": 154, "frames": damaged}, "[a damaged film: 11 pictures, the recorded one has 18")
        for wrong in (film(400), film(100), film(200, curve=lambda x: x ** 4)):
            code, said = self.verdict(film(200), wrong)
            self.assertEqual(code, 1, said)
            self.assertNotIn("damaged", said)

    def test_slower_or_faster_is_told(self):
        for ms in (150, 200, 300, 600):
            for factor in (0.5, 0.65, 1.5, 2):
                rng = random.Random(ms)
                self.differs(film(ms), film(ms * factor, keep=lambda i: i % 4 == 0 or rng.random() > 0.3), "times as long")

    def test_another_curve_is_told(self):
        bounce = lambda x: 1 - math.exp(-5 * x) * math.cos(12 * x)
        self.differs(film(400), film(400, curve=bounce), "")
        self.differs(film(400), film(400, curve=lambda x: 1 if x > 0.02 else 0), "")
        self.differs(film(400), film(400, curve=lambda x: x ** 4), "")

    def test_a_movement_past_other_pictures_is_told(self):
        self.differs(film(400), film(400, beside=lambda x: math.sin(math.pi * x) * 0.6), "another way")

    def test_a_flash_is_told(self):
        """The import's spinners were drawn across the whole window for a moment before they shrank to their place."""
        for frames in (1, 2, 8):
            self.differs(film(400), film(400, beside=lambda x: 2 if 20 <= round(x * 48) < 20 + frames else 0), "another way")

    def test_a_leap_between_two_frames_can_be_anywhere_in_a_gap(self):
        """The same split closing, filmed twice: the camera had a frame at 8 ms once and none before 33 the other time."""
        a = {**film(75), "duration": 75, "frames": [[0, 0.015, 0.141], [8, 0.015, 0.141], [25, 0.993, 0.075], [33, 0.994, 0.065], [42, 0.995, 0.054], [58, 0.997, 0.036], [75, 0.998, 0.022]]}
        b = {**a, "frames": [[0, 0.015, 0.141], [33, 0.993, 0.077], [42, 0.994, 0.065], [50, 0.995, 0.053], [67, 0.997, 0.036], [75, 0.998, 0.029]]}
        self.same(a, b)
        self.same(b, a)

    def test_a_film_with_gaps_still_tells_what_is_wrong(self):
        """Every other frame missing, as on a busy Mac: another speed, another curve and a detour are told all the same."""
        gaps = lambda i: i % 2 == 0
        right = film(300)
        for wrong in (film(600, keep=gaps), film(150, keep=gaps), film(300, keep=gaps, curve=lambda x: x ** 4),
                      film(300, keep=gaps, beside=lambda x: 0.8 * math.sin(math.pi * x))):
            self.differs(right, wrong, "")
        self.same(right, film(300, keep=gaps))

    def test_rows_that_slide_over_each_other_may_fall_a_frame_apart(self):
        beside = lambda x: 1.7 * abs(math.sin(3 * math.pi * x))
        for late in (4, 8):
            other = film(170, beside=beside)
            other["frames"] = [[0, 0.01, 0.1]] + [[f[0] + late, *f[1:]] for f in other["frames"]][1:]
            self.same(film(170, beside=beside), other)
        self.differs(film(170, beside=beside), film(170), "another way")
        self.differs(film(170, beside=beside), film(340, beside=beside), "times as long")

    def test_none_where_there_was_one_and_the_reverse(self):
        self.differs(film(), STILL, "nothing moves")
        self.differs(STILL, film(), "stood still")
        self.same(STILL, STILL)

    def test_another_place_or_another_end_is_told(self):
        self.differs(film(), film(area=(0, 0, 900, 700)), "it moves in")
        self.differs(film(), film(change=40), "changes the picture by")

    def test_at_once_stays_at_once(self):
        cut = {**film(), "duration": 0, "frames": [[0, 1, 0]]}
        self.same(cut, {**cut, "duration": 17, "frames": [[0, 0.4, 0], [17, 1, 0]]})
        self.differs(cut, film(200), "it takes")
        self.differs(film(200), cut, "it takes")

    def test_a_reference_of_several_films_takes_each_of_them_and_nothing_else(self):
        reference = Path(self.dir.name) / "set.json"
        reference.unlink(missing_ok=True)
        new = Path(self.dir.name) / "new.json"
        for a_film, kept in ((film(300), 1), (film(302), 1), (film(300, area=(0, 0, 900, 700)), 2)):
            new.write_text(json.dumps(a_film))
            subprocess.run([str(self.tool), "add-film", str(reference), str(new)], check=True, capture_output=True)
            self.assertEqual(len(json.loads(reference.read_text())), kept)
        both = json.loads(reference.read_text())
        self.same(both, film(300))
        self.same(both, film(300, area=(0, 0, 900, 700)))
        self.differs(both, film(300, area=(0, 0, 700, 300)), "unlike the other 1")
        self.differs(both, film(600), "times as long")

    def test_every_recorded_movement_is_told_when_slower_or_gone(self):
        """However many films a reference holds, none may be so far from another that a wrong movement fits between them."""
        for path in sorted((ROOT / "Tests/Outside").glob("*.json")):
            known = json.loads(path.read_text())
            for one in known:
                if one["duration"] < 120:
                    continue
                with self.subTest(film=path.stem):
                    for factor in (0.5, 2):
                        other = {**one, "duration": one["duration"] * factor, "frames": [[f[0] * factor, *f[1:]] for f in one["frames"]]}
                        self.assertEqual(self.verdict(known, other)[0], 1, f"{factor} times as long passes")
                    self.assertEqual(self.verdict(known, STILL)[0], 1, "standing still passes")
                    self.assertEqual(self.verdict(known, {**one, "duration": 0, "frames": [[0, 1, 0]]})[0], 1, "a jump passes")


if __name__ == "__main__":
    unittest.main()

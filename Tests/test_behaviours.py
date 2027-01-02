#!/usr/bin/env python3
"""scripts/behaviours.py: the list of what Cra does (docs/behaviours.md), on a throwaway copy of the layout."""
import importlib.util
from pathlib import Path
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "scripts/behaviours.py"
spec = importlib.util.spec_from_file_location("behaviours", SCRIPT)
behaviours = importlib.util.module_from_spec(spec)
spec.loader.exec_module(behaviours)

KEYS = '''
            KeyAction(id: "newTab", name: L10n.key("New Tab…"), section: .file, shortcuts: []),
            KeyAction(id: LockCommand.toggle, name: L10n.key("Lock"), section: .file, shortcuts: []),
            list.append(KeyAction(id: "space\\(n)", name: L10n.key("Space"), section: .none))
'''
MODEL = '''public struct AppSettings: Codable, Equatable {
    public var showToolbar: Bool = false
    public var archive: Threshold = .twelve {
        didSet { }
    }
    public var memberName: String?
    private var pausedUntil: [String: Date] = [:]
    private(set) var seen = false
    private var isPaused: Bool { !pausedUntil.isEmpty }
    public var isQuiet: Bool { !showToolbar }
}
'''
CORE = '''public enum LockCommand {
    public static let toggle = "lockSpace"
}
'''
VIEW = '''final class PeekCard: NSView {
    // withAnimation in a comment is nothing
    private let file = JSONStore<Peeks>("peeks.json")
    func grow() {
        let spring = CASpringAnimation(keyPath: "transform")
    }
    var body: some View {
        Text("x").transition(.opacity)
    }
}
'''
ALL = {("command", "newTab"), ("command", "lockSpace"), ("command", "space<n>"),
       ("setting", "showToolbar"), ("setting", "archive"), ("setting", "memberName"),
       ("setting", "pausedUntil"), ("setting", "seen"),
       ("file", "peeks.json"), ("motion", "PeekCard.grow"), ("motion", "PeekCard.body")}


class BehavioursTests(unittest.TestCase):
    def layout(self, view=VIEW):
        root = Path(tempfile.mkdtemp())
        for path, text in {
            "Sources/Cra/App/KeyBindings.swift": KEYS, "Sources/Cra/UI/Peek.swift": view,
            "Packages/CraCore/Sources/CraCore/SidebarModel.swift": MODEL,
            "Packages/CraCore/Sources/CraCore/Lock.swift": CORE,
            "Packages/CraCore/Tests/CraCoreTests/PeekTests.swift": "PeekCard grow archive",
            "Tests/Scenarios/new-tab.scenario": "cra://action/newTab\nseed settings.json {\"showToolbar\": true}\n",
            "Tests/Motions/new-tab.txt": "PeekCard transform 200 ms linear\n",
            "docs/release-checklist.md": "- behaviour: PeekCard.body. It fades softly.\n",
        }.items():
            (root / path).parent.mkdir(parents=True, exist_ok=True)
            (root / path).write_text(text)
        return root

    def listed(self, root, change=None, allowed=0):
        rows = {key: "scenarios new-tab" for key in ALL}
        rows.update(change or {})
        behaviours.write(root, rows)
        path = root / behaviours.TSV
        path.write_text(behaviours.re.sub(r"allowed: \d+", f"allowed: {allowed}", path.read_text()))
        return root

    def test_the_code_says_what_there_is(self):
        self.assertEqual(behaviours.behaviours(self.layout()), ALL)

    def test_a_list_with_a_check_for_everything_passes(self):
        self.assertEqual(behaviours.check(self.listed(self.layout())), [])

    def test_something_new_without_a_row_fails(self):
        root = self.listed(self.layout())
        (root / "Sources/Cra/UI/Peek.swift").write_text(VIEW.replace("    var body", "    func sink() { withAnimation { } }\n    var body"))
        self.assertIn("motion PeekCard.sink is new", behaviours.check(root)[0])

    def test_a_new_one_marked_as_a_gap_fails_too(self):
        root = self.listed(self.layout(), {("command", "newTab"): "gap"})
        self.assertIn("1 behaviours have no check and 0 are allowed", behaviours.check(root)[0])

    def test_update_does_not_raise_the_number_of_gaps(self):
        root = self.listed(self.layout())
        (root / "Sources/Cra/UI/Peek.swift").write_text(VIEW.replace("    var body", "    func sink() { withAnimation { } }\n    var body"))
        behaviours.update(root)
        self.assertEqual(behaviours.read(root)[1], 0)
        self.assertTrue(any("have no check" in p for p in behaviours.check(root)))

    def test_a_filled_gap_has_to_lower_the_number(self):
        root = self.listed(self.layout(), allowed=3)
        self.assertIn("0 gaps left, 3 allowed", behaviours.check(root)[0])

    def test_a_row_for_something_gone_fails(self):
        root = self.listed(self.layout(), {("motion", "OldCard.wave"): "scenarios new-tab"})
        self.assertIn("OldCard.wave is in", behaviours.check(root)[0])

    def test_a_check_that_is_not_there_fails(self):
        root = self.listed(self.layout(), {("setting", "archive"): "scenarios gone", ("file", "peeks.json"): "tests PeekTests"})
        problems = behaviours.check(root)
        self.assertEqual(len(problems), 1)
        self.assertIn("setting archive: names gone", problems[0])

    def test_an_animation_needs_its_times_recorded(self):
        root = self.listed(self.layout(), {("motion", "PeekCard.grow"): "scenarios peek"})
        (root / "Tests/Scenarios/peek.scenario").write_text("cra://debug?peek=1\n")
        problems = behaviours.check(root)
        self.assertEqual(len(problems), 1)
        self.assertIn("PeekCard.grow: no Tests/Motions for peek", problems[0])

    def test_a_person_needs_a_reason_and_a_checklist_line(self):
        why = "person: how soft the fade feels"
        self.assertEqual(behaviours.check(self.listed(self.layout(), {("motion", "PeekCard.body"): why})), [])
        self.assertIn("no line with", behaviours.check(self.listed(self.layout(), {("motion", "PeekCard.grow"): why}))[0])
        self.assertIn("say why", behaviours.check(self.listed(self.layout(), {("motion", "PeekCard.body"): "person: eye"}))[0])

    def test_source_it_can_no_longer_read_stops_it(self):
        with self.assertRaises(SystemExit):
            behaviours.behaviours(self.layout(view="struct Nothing {}\n"))

    def test_first_rows_name_the_checks_there_are(self):
        how = behaviours.suggest(self.layout())
        self.assertEqual(how("command", "newTab"), "scenarios new-tab")
        self.assertEqual(how("setting", "showToolbar"), "scenarios new-tab")
        self.assertEqual(how("motion", "PeekCard.grow"), "tests PeekTests")
        self.assertEqual(how("command", "lockSpace"), "gap")


    def test_a_line_that_only_reads_an_animation_or_keeps_its_timer_is_no_row(self):
        view = VIEW + '''final class Wave: NSView {
    private var link: CADisplayLink?
    var isWaving: Bool { layer?.animation(forKey: "wave") != nil }
    @objc private func step(_ link: CADisplayLink) { }
    func start() {
        link = displayLink(target: self, selector: #selector(step(_:)))
    }
}
'''
        waves = {n for k, n in behaviours.behaviours(self.layout(view)) if n.startswith("Wave")}
        self.assertEqual(waves, {"Wave.start"})


if __name__ == "__main__":
    unittest.main()

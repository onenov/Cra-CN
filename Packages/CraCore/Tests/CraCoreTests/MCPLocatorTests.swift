import CraCore
import Foundation
import Testing

/// Finding an element by role and name, and when a failed attempt may look again (#3223).
struct MCPLocatorTests {
    private func locator(_ role: String, _ name: String, exact: Bool? = nil) throws -> MCPLocator {
        var fields: [String: Any] = ["role": role, "name": name]
        if let exact { fields["exact"] = exact }
        return try #require(MCPLocator(fields))
    }
    private func row(_ role: String, _ name: String, _ ref: String? = "e-1", disabled: Bool = false) -> [String: Any] {
        var row: [String: Any] = ["role": role, "name": name]
        if let ref { row["ref"] = ref }
        if disabled { row["disabled"] = true }
        return row
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3223"))
    func partOfTheNameInAnyCaseUnlessExact() throws {
        let save = try locator("Button", " save  draft ")
        #expect(save.matches(role: "button", name: "Save draft now"))
        #expect(save.matches(role: "button", name: "Save\n  Draft"))
        #expect(!save.matches(role: "link", name: "Save draft"))
        #expect(!save.matches(role: "button", name: "Draft save"))
        let exact = try locator("button", "Save", exact: true)
        #expect(exact.matches(role: "button", name: " Save "))
        #expect(!exact.matches(role: "button", name: "save") && !exact.matches(role: "button", name: "Save all"))
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3223"))
    func oneMatchGivesItsRefAndTwoGiveNone() throws {
        let save = try locator("button", "Save")
        #expect(save.find(in: [row("link", "Save"), row("button", "Cancel")]) == .none)
        #expect(save.find(in: [row("link", "Save"), row("button", "Save", "e-7")]) == .one(ref: "e-7"))
        // The old disabled button beside its new one: still two, so it waits rather than guess.
        #expect(save.find(in: [row("button", "Save", "e-7", disabled: true), row("button", "Save", "e-8")]) == .several(2))
        #expect(save.find(in: [row("button", "Save", nil)]) == .noRef)
        for found in [MCPLocator.Found.none, .several(2), .noRef] {
            #expect(save.message(found, timeoutMs: 500).hasSuffix("No input was sent."))
        }
        #expect(save.message(.several(2), timeoutMs: 500).contains("2 elements match"))
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3223"))
    func aPressIsNeverRepeated() {
        for reason in [MCPInputOutcome.TargetFailure.Reason.disabled, .detached, .covered, .moved, .notVisible, .noHitArea, .readOnly] {
            #expect(MCPLocator.looksAgain(acted: false, reason: reason, gone: false), "\(reason)")
            #expect(!MCPLocator.looksAgain(acted: true, reason: reason, gone: false), "\(reason)")
        }
        #expect(MCPLocator.looksAgain(acted: false, reason: nil, gone: true))
        #expect(!MCPLocator.looksAgain(acted: true, reason: nil, gone: true))
        // Nothing that waiting changes: a wrong value, an element that takes no text.
        #expect(!MCPLocator.looksAgain(acted: false, reason: nil, gone: false))
        #expect(!MCPLocator.looksAgain(acted: false, reason: .notEditable, gone: false))
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3223"))
    func theToolsTakeALocatorAsTheirOneTarget() {
        let save: [String: Any] = ["role": "button", "name": "Save"]
        func problem(_ tool: String, _ arguments: [String: Any]) -> String? {
            MCPProtocol.problem(name: tool, arguments: arguments.merging(["tabId": "t"]) { old, _ in old })
        }
        #expect(problem("page_click", ["locator": save]) == nil)
        #expect(problem("page_click", ["locator": save, "timeoutMs": 2000]) == nil)
        #expect(problem("page_hover", ["locator": save]) == nil)
        #expect(problem("page_fill", ["locator": save, "text": "a"]) == nil)
        #expect(problem("page_type", ["locator": save, "text": "a"]) == nil)
        #expect(problem("page_select", ["locator": save, "value": "a"]) == nil)
        #expect(problem("page_click", ["locator": save, "ref": "e-1"]) != nil)
        #expect(problem("page_click", ["locator": save, "x": 1, "y": 1]) != nil)
        #expect(problem("page_click", ["ref": "e-1", "timeoutMs": 100]) != nil)
        #expect(problem("page_click", ["locator": save, "timeoutMs": 60_000]) != nil)
        #expect(problem("page_drag", ["locator": save, "targetRef": "e-2"]) != nil)
        for bad in [["role": "button"], ["role": "", "name": "Save"], ["role": "button", "name": " "], ["role": "button", "name": "Save", "exact": 1],
                    ["role": "button", "name": "Save", "text": "x"], ["role": 1, "name": "Save"]] as [[String: Any]] {
            #expect(problem("page_click", ["locator": bad]) != nil, "\(bad)")
            #expect(MCPLocator(bad) == nil)
        }
        #expect(problem("page_click", ["locator": "button"]) != nil)
    }

    @Test func theWaitIsBounded() {
        #expect(MCPLocator.timeoutMs(nil) == 5_000 && MCPLocator.timeoutMs(-1) == 0 && MCPLocator.timeoutMs(99_999) == 30_000)
    }
}

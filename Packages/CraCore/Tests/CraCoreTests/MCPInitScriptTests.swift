import CraCore
import Foundation
import Testing

/// page_init_script's registrations: who owns them, where they run and when they go (#3221).
struct MCPInitScriptTests {
    private let me = UUID(), other = UUID()
    private let page = "http://localhost:3000/app"

    /// The Chromium identifiers that went, nil when refused.
    private func removed(_ store: inout MCPInitScriptStore, _ id: String?, by owner: UUID) -> [String?]? {
        try? store.remove(id: id, ownerID: owner).get().map(\.identifier)
    }

    private func refuses(_ store: inout MCPInitScriptStore, at url: String) -> Bool {
        (try? store.add(script: "1", tabURL: url, ownerID: me).get()) == nil
    }

    private func added(_ store: inout MCPInitScriptStore, _ script: String = "window.a = 1", owner: UUID, at url: String? = nil) throws -> String {
        let id = try store.add(script: script, tabURL: url ?? page, ownerID: owner).get().id
        let kept = store.registered(id, as: "chromium-\(id)")
        #expect(kept)
        return id
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3221"))
    func aScriptIsKeptWithItsOwnerAndOnlyTheOwnerRemovesIt() throws {
        var store = MCPInitScriptStore()
        let first = try added(&store, owner: me), second = try added(&store, owner: me), theirs = try added(&store, owner: other)
        #expect(Set([first, second, theirs]).count == 3)
        #expect(store.owners == [me, other])
        let notMine = removed(&store, theirs, by: me), mine = removed(&store, first, by: me), twice = removed(&store, first, by: me)
        #expect(notMine == nil && mine == ["chromium-\(first)"] && twice == nil)
        // Without an id: every one of mine, never another agent's.
        let rest = removed(&store, nil, by: me)
        #expect(rest == ["chromium-\(second)"])
        #expect(store.scripts.map(\.id) == [theirs])
        // An id is never given twice.
        let next = try added(&store, owner: me)
        #expect(next != first && next != second)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3221"))
    func scriptsGoWhenTheTabLeavesTheAddress() throws {
        var store = MCPInitScriptStore()
        #expect(!store.leaves(for: "https://example.com/", unreachableURL: nil))
        _ = try added(&store, owner: me)
        #expect(!store.leaves(for: "http://localhost:3000/other?x=1", unreachableURL: nil))
        // The dev server restarts: Chromium's error page stands in for the same address.
        #expect(!store.leaves(for: "chrome-error://chromewebdata/", unreachableURL: "http://localhost:3000/app"))
        for url in ["http://localhost:3001/", "http://127.0.0.1:3000/", "https://localhost:3000/", "https://example.com/", "about:blank"] {
            #expect(store.leaves(for: url, unreachableURL: nil), "\(url)")
        }
        #expect(store.leaves(for: "chrome-error://chromewebdata/", unreachableURL: "https://example.com/"))
        let gone = store.clearAll()
        #expect(gone.count == 1)
        #expect(store.origin == nil && store.scripts.isEmpty)
        // The next address starts afresh.
        _ = try added(&store, owner: me, at: "http://127.0.0.1:8080/")
        #expect(store.origin?.originString == "http://127.0.0.1:8080")
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3221"))
    func aScriptClearedBeforeChromiumAnsweredIsNotKept() throws {
        var store = MCPInitScriptStore()
        let id = try store.add(script: "1", tabURL: page, ownerID: me).get().id
        let gone = store.clear(ownerID: me)
        #expect(gone.map(\.identifier) == [nil])
        let late = store.registered(id, as: "late")
        #expect(!late && store.scripts.isEmpty)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3221"))
    func onlyLocalPagesAndEightScriptsATab() throws {
        var store = MCPInitScriptStore()
        for url in ["https://example.com/", "file:///tmp/a.html", "about:blank", "http://localhost.example.com/"] {
            let refused = refuses(&store, at: url)
            #expect(refused, "\(url)")
        }
        #expect(store.origin == nil)
        for _ in 0..<MCPInitScript.maxScriptsPerTab { _ = try added(&store, owner: me) }
        let ninth = refuses(&store, at: page), elsewhere = refuses(&store, at: "http://localhost:9/")
        #expect(ninth && elsewhere && store.scripts.count == MCPInitScript.maxScriptsPerTab)
    }

    /// Cra hears of a navigation after the new page's first scripts ran, so the script checks the address itself.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3221"))
    func theScriptChecksItsAddressAndKeepsItsOwnScope() throws {
        let origin = try #require(LoopbackOrigin(urlString: "http://[::1]:3000/x"))
        let source = MCPInitScript.source("window.a = 1 // done", for: origin)
        #expect(source.hasPrefix("if (globalThis.location.origin === \"http://[::1]:3000\") (function () {\n"))
        #expect(source.hasSuffix("window.a = 1 // done\n}).call(globalThis);"))
    }

    @Test func listSaysWhichAreYoursAndNeverTheSource() throws {
        var store = MCPInitScriptStore()
        _ = try added(&store, "secret()", owner: me)
        _ = try added(&store, owner: other)
        let payload = store.listPayload(for: me)
        #expect((payload["scripts"] as? [[String: Any]])?.map { $0["yours"] as? Bool } == [true, false])
        #expect(!"\(payload)".contains("secret"))
        #expect(MCPInitScriptStore().listPayload(for: me)["origin"] == nil)
    }

    @Test(arguments: [
        (["action": "add", "script": "1"], true), (["action": "add"], false), (["action": "add", "script": " \n"], false),
        (["action": "add", "script": "1", "id": "init-1"], false), (["action": "list"], true), (["action": "list", "id": "init-1"], false),
        (["action": "remove"], true), (["action": "remove", "id": "init-1"], true), (["action": "remove", "script": "1"], false),
        (["action": "remove", "id": ""], false), (["action": "remove", "id": String(repeating: "a", count: 41)], false),
        (["action": "set"], false),
    ] as [([String: String], Bool)])
    func argumentsAreChecked(_ arguments: [String: String], _ fine: Bool) {
        let call = arguments.merging(["tabId": "t"]) { old, _ in old }
        #expect(MCPProtocol.validate(name: "page_init_script", arguments: call) == fine)
        #expect(MCPProtocol.validate(name: "page_init_script", arguments: ["tabId": "t", "action": "add", "script": String(repeating: "a", count: MCPInitScript.maxScriptBytes + 1)]) == false)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3221"))
    func itIsOffWithTheJavaScriptSwitch() {
        var settings = MCPSettings()
        #expect(settings.disabledTools.contains("page_init_script"))
        settings.allowsScripts = true
        #expect(!settings.disabledTools.contains("page_init_script"))
        #expect(MCPSettings.setting(forDisabledTool: "page_init_script") == "allowsScripts")
        #expect(!MCPProtocol.readTools.contains("page_init_script"))
    }
}

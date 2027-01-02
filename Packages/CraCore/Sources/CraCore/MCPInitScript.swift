import Foundation

/// Validation for `page_init_script`: scripts an agent has run on a local page before the page's own (#3221).
public enum MCPInitScript {
    public static let maxScriptsPerTab = 8
    public static let maxScriptBytes = 65_536
    public static let maxIDLength = 40
    public static let actions = ["add", "list", "remove"]
    public static let disabledReason = "page_init_script is off. The user can turn on Settings ▸ AI ▸ Agents ▸ Let agents run JavaScript in pages."
    public static let notLocal = "page_init_script works on local pages only (http or https on localhost, 127.0.0.1 or [::1])."
    public static let interrupted = "The tab changed while the script was being added, so it wasn't kept. Try again."

    public struct Failure: Error, LocalizedError, Equatable, Sendable {
        public let message: String
        public init(message: String) { self.message = message }
        public var errorDescription: String? { message }
    }

    /// Why a `page_init_script` call's arguments are refused, or nil when they are valid.
    public static func problem(arguments: [String: Any]) -> String? {
        switch arguments["action"] as? String ?? "" {
        case "add":
            guard let script = arguments["script"] as? String else { return "page_init_script add needs script." }
            if arguments["id"] != nil { return "id goes with remove; add gives the script its id." }
            if script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "script must not be empty." }
            if script.utf8.count > maxScriptBytes { return "script must be at most 64 KiB." }
            return nil
        case "list":
            return arguments["script"] != nil || arguments["id"] != nil ? "page_init_script list takes no script or id." : nil
        case "remove":
            if arguments["script"] != nil { return "page_init_script remove takes an id, not a script." }
            if let id = arguments["id"] as? String, id.isEmpty || id.count > maxIDLength { return "id must be one page_init_script add gave." }
            return nil
        default:
            return "action must be one of " + actions.joined(separator: ", ") + "."
        }
    }

    /// `script` as Chromium gets it. A document-start script runs in every document the tab loads and in its frames,
    /// and Cra hears of a navigation only after the new document's scripts began, so the script itself checks where it is.
    /// Its own function keeps "use strict" working and its variables out of the page's.
    public static func source(_ script: String, for origin: LoopbackOrigin) -> String {
        "if (globalThis.location.origin === \"\(origin.originString)\") (function () {\n\(script)\n}).call(globalThis);"
    }
}

/// The scripts agents registered on one tab, and the Chromium identifiers that take them away again.
public struct MCPInitScriptStore: Sendable {
    public struct Script: Equatable, Sendable {
        public let id: String
        public let ownerID: UUID?
        public let bytes: Int
        /// What Chromium calls it, nil until it answered.
        public var identifier: String?
    }

    public private(set) var origin: LoopbackOrigin?
    public private(set) var scripts: [Script] = []
    /// Never reused, so an old id can't remove a newer script.
    private var sequence = 0

    public init() {}

    public var owners: Set<UUID> { Set(scripts.compactMap(\.ownerID)) }

    /// Takes a place for `script` on the page at `tabURL`: the id and what to register.
    public mutating func add(script: String, tabURL: String, ownerID: UUID?) -> Result<(id: String, source: String), MCPInitScript.Failure> {
        guard let tabOrigin = LoopbackOrigin(urlString: tabURL) else { return .failure(.init(message: MCPInitScript.notLocal)) }
        guard scripts.isEmpty || origin == tabOrigin else { return .failure(.init(message: MCPInitScript.interrupted)) }
        guard scripts.count < MCPInitScript.maxScriptsPerTab else {
            return .failure(.init(message: "This tab has \(MCPInitScript.maxScriptsPerTab) scripts, the most it can hold. Remove one first."))
        }
        origin = tabOrigin
        sequence += 1
        let id = "init-\(sequence)"
        scripts.append(Script(id: id, ownerID: ownerID, bytes: script.utf8.count, identifier: nil))
        return .success((id, MCPInitScript.source(script, for: tabOrigin)))
    }

    /// Chromium registered `id` as `identifier`. False when the script was cleared meanwhile: the caller takes it out again.
    public mutating func registered(_ id: String, as identifier: String) -> Bool {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else { return false }
        scripts[index].identifier = identifier
        return true
    }

    /// Removes script `id`, or every one of `ownerID`'s when nil. An agent removes only its own.
    public mutating func remove(id: String?, ownerID: UUID?) -> Result<[Script], MCPInitScript.Failure> {
        let gone = scripts.filter { $0.ownerID == ownerID && (id == nil || $0.id == id) }
        if let id, gone.isEmpty { return .failure(.init(message: "No script \(id.prefix(40)) of yours is on this tab. page_init_script list shows them.")) }
        drop(gone)
        return .success(gone)
    }

    /// Everything goes: the tab left the address, the user took over, or the JavaScript switch went off.
    public mutating func clearAll() -> [Script] {
        let gone = scripts
        drop(gone)
        return gone
    }

    public mutating func clear(ownerID: UUID) -> [Script] {
        let gone = scripts.filter { $0.ownerID == ownerID }
        drop(gone)
        return gone
    }

    private mutating func drop(_ gone: [Script]) {
        scripts.removeAll { gone.contains($0) }
        if scripts.isEmpty { origin = nil }
    }

    /// Whether the tab's new main document is somewhere else. Chromium's error page for the same address
    /// (`unreachableURL`: the dev server is restarting) isn't.
    public func leaves(for url: String, unreachableURL: String?) -> Bool {
        guard !scripts.isEmpty, let origin else { return false }
        return !origin.isSameOrigin(as: unreachableURL ?? url)
    }

    public func listPayload(for ownerID: UUID?) -> [String: Any] {
        var payload: [String: Any] = ["scripts": scripts.map { ["id": $0.id, "bytes": $0.bytes, "yours": $0.ownerID == ownerID] as [String: Any] }]
        if let origin { payload["origin"] = origin.originString }
        return payload
    }
}

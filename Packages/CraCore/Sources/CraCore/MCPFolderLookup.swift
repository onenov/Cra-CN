import Foundation

/// The folder an agent means in folder_rename, folder_delete and tab_move: its name, its path as tabs_list shows it
/// ("Clients / Work") or its ID, ignoring case. A name that fits more than one folder is refused with each one's path and
/// ID, never guessed: the first of two folders called Work used to be renamed or deleted (Discussion #1856).
public enum MCPFolderLookup {
    public struct Folder: Equatable, Sendable {
        public let id: UUID
        /// The titles from the outermost folder to this one.
        public let path: [String]
        /// Tabs and splits in it, nested folders included.
        public let tabs: Int

        public init(id: UUID, path: [String], tabs: Int) {
            self.id = id
            self.path = path
            self.tabs = tabs
        }

        var shown: String { path.joined(separator: " / ") }
    }

    public enum Result: Equatable, Sendable {
        case found(UUID)
        /// What to tell the agent.
        case refused(String)
    }

    /// `folders`: the space's, in sidebar order. `space`: its title.
    public static func find(_ given: String, in folders: [Folder], space: String) -> Result {
        if let id = UUID(uuidString: given), folders.contains(where: { $0.id == id }) { return .found(id) }
        func same(_ a: String, _ b: String) -> Bool { a.localizedCaseInsensitiveCompare(b) == .orderedSame }
        var matches = folders.filter { same($0.path.last ?? "", given) }
        if matches.isEmpty {
            let squeezed = given.replacingOccurrences(of: " / ", with: "/")
            matches = folders.filter { same($0.path.joined(separator: "/"), squeezed) }
        }
        if matches.count == 1 { return .found(matches[0].id) }
        if matches.isEmpty {
            let all = folders.isEmpty ? "none" : folders.map(\.shown).joined(separator: ", ")
            return .refused("No folder is called \(given) in \(space). Folders: \(all).")
        }
        let list = matches.map { "\($0.shown) (\($0.tabs) tab\($0.tabs == 1 ? "" : "s")): \($0.id.uuidString)" }
        return .refused("\(matches.count) folders are called \(given) in \(space). Pass one's ID as folder. " + list.joined(separator: "; ") + ".")
    }
}

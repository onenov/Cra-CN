import AppKit
import Foundation

@MainActor
final class SidebarStore: LiveFolderPluginSidebar {
    func applyLiveFolderPluginSessionOrigins(_ origins: [UUID: [String]]) {}
    func liveFolderPluginConfigurations() -> [UUID: LiveFolderPluginConfiguration] { [:] }
    func saveSidebarNow() -> Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = SidebarStore()
}

enum AppPaths {
    static var supportDir: URL { FileManager.default.temporaryDirectory }
    static func file(_ name: String) -> URL { supportDir.appendingPathComponent(name) }
}

/// What was saved under each file name, instead of the disk.
@MainActor
enum SavedFiles {
    static var byName: [String: Any] = [:]
}

@MainActor
final class JSONStore<T: Codable> {
    private let name: String
    init(_ name: String, prettyPrinted: Bool = false) { self.name = name }
    func load(or fallback: () -> T) -> T { fallback() }
    @discardableResult func saveNow(_ value: T) -> Bool {
        SavedFiles.byName[name] = value
        return true
    }
}

@MainActor
final class LiveFolderManager {
    static let shared = LiveFolderManager()
    func migrateFolders() async {}
    func refreshStale() {}
}

struct KeyAction {
    enum Section { case file }
    let id: String
    let name: String
    let section: Section
    let shortcuts: [String]
    let triggers: [String]
}

@MainActor
final class KeyBindingRegistry {
    static let shared = KeyBindingRegistry()
    func setPluginActions(_ actions: [KeyAction]) {}
}

enum CraLog {
    static func note(_ message: String) {}
}

import Foundation

/// What the iPhone asks before a folder's Delete Folder or Move to ▸ goes to the Mac (X, @jst_tan 30 Dec 2026). The
/// phone has no ⌘Z, so a folder with tabs in it asks before it is deleted; a move asks what the Mac's asks (`ProfileMove`),
/// when a page would change profile.
public struct MobileFolderQuestion: Equatable {
    public enum Action: Equatable { case delete, move(to: UUID) }

    public var folder: UUID
    public var action: Action
    public var title: String
    public var message: String
    public var confirm: String

    /// Nil for a folder with no tabs in it, which goes at once.
    public static func deleting(_ folder: UUID, in document: SidebarDocument) -> MobileFolderQuestion? {
        guard !tabs(in: folder, of: document).isEmpty, let item = document.items.first(where: { $0.id == folder }) else { return nil }
        return MobileFolderQuestion(folder: folder, action: .delete, title: L10n.tr("Delete “\(item.title ?? L10n.tr("Folder"))”?"),
                                    message: L10n.tr("Its tabs go to the Archive on your Mac."), confirm: L10n.tr("Delete Folder"))
    }

    /// Nil when every page stays in its profile.
    public static func moving(_ folder: UUID, to spaceID: UUID, in document: SidebarDocument) -> MobileFolderQuestion? {
        guard let own = PhonePins.folderPlace(of: folder, in: document), own != spaceID,
              let from = document.spaces.first(where: { $0.id == own }), let to = document.spaces.first(where: { $0.id == spaceID }) else { return nil }
        // A profile that is gone is Default, as on the Mac.
        func profile(_ space: Space) -> String? {
            space.profileID.flatMap { id in document.profiles?.contains { $0.id == id } == true ? id.uuidString : nil }
        }
        let moved = tabs(in: folder, of: document).map { ProfileMove.Tab(profile: profile(from), inContainer: $0.containerID != nil) }
        return ProfileMove.question(moving: moved, to: to.title, on: profile(to)).map {
            MobileFolderQuestion(folder: folder, action: .move(to: spaceID), title: $0.title, message: $0.message, confirm: $0.confirm)
        }
    }

    private static func tabs(in folder: UUID, of document: SidebarDocument) -> [TabData] {
        let inside = PhonePins.subtree(of: folder, in: document)
        return document.items.filter { inside.contains($0.id) }.compactMap(\.tab)
    }
}

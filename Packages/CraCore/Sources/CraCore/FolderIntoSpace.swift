import Foundation

/// Turn “…” into Space on a folder's menu, as Arc has it after New Nested Folder… (Arc 1.174's menu read over AX, its
/// `newSpaceFromFolder`), and on a group's menu on Open folders on cards (#3239). Arc's own pick of the Space's icon was
/// not measured: the icon picked for the folder is Cra's reading of the request.
public enum FolderIntoSpace {
    public struct Plan: Equatable, Sendable {
        /// The new Space's name: the folder's.
        public var title: String
        /// The icon picked for the folder, `.none` for a folder without one: a Space then starts with no icon, as one from
        /// Create a Space does.
        public var icon: SpaceIcon
        /// The favicon cache key of a picture picked for the group, which only the app can read. `icon` is `.none` then.
        public var pictureKey: String?
        /// What the folder holds, in order: tabs, splits and folders.
        public var rows: [UUID]
    }

    /// What turning `folder` into a Space makes, nil where the row has nothing to do: a live folder, which fills itself, a
    /// folder outside Pinned and Today, and anything but a folder. `cards`: the folder is on a card, where it shows the
    /// group's icon before the folder's.
    public static func plan(_ folder: UUID, cards: Bool, item: (UUID) -> SidebarItem?) -> Plan? {
        guard let group = item(folder), group.isFolder, !group.isLiveFolder, isInPinnedOrToday(group, item: item) else { return nil }
        let own = group.folderIconPick.map(spaceIcon)
        let key = group.groupShowsFolder == true ? nil : group.groupIconKey
        let picked = key.map { TabCustomIcon.pick(of: $0) }
        var plan = Plan(title: Space.limitedTitle(group.displayTitle), icon: .none, pictureKey: nil, rows: group.children)
        if let picked, cards || own == nil {
            plan.icon = picked
            if picked == .none { plan.pictureKey = key }
        } else if let own {
            plan.icon = own
        }
        return plan
    }

    /// The menu row, naming the Space it makes.
    public static func menuTitle(_ plan: Plan) -> String {
        L10n.tr("Turn “\(plan.title)” into Space")
    }

    /// A folder's icon as a Space wears it: Arc's 24 folder symbols are all among its Space symbols.
    static func spaceIcon(_ pick: FolderIconPick) -> SpaceIcon {
        switch pick {
        case .arc(let symbol): return ArcSpaceIcon.symbol(forArcIcon: symbol.arcIconName).map(SpaceIcon.symbol) ?? .none
        case .system(let name): return .symbol(name)
        case .emoji(let emoji): return .emoji(emoji)
        }
    }

    /// The walk up stops after 64 steps, as each walk of the sidebar does.
    private static func isInPinnedOrToday(_ start: SidebarItem, item: (UUID) -> SidebarItem?) -> Bool {
        var around = start.parentID.flatMap(item)
        for _ in 0..<64 {
            guard let a = around else { return false }
            // A live folder's rows are its service's.
            if a.isLiveFolder { return false }
            switch a.container {
            case .pinned?, .today?: return true
            case .favorites?: return false
            case nil: around = a.parentID.flatMap(item)
            }
        }
        return false
    }
}

import CraCore
import Foundation
import Testing

/// Turn “…” into Space on a folder's and a group's menu (#3239).
struct FolderIntoSpaceTests {
    private let space = UUID()

    private func lookup(_ items: [SidebarItem]) -> (UUID) -> SidebarItem? {
        let all = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        return { all[$0] }
    }

    /// A folder named Trip in Pinned with a tab and a folder in it, changed by `change`.
    private func trip(in kind: ContainerKind? = nil, _ change: (inout SidebarItem) -> Void = { _ in }) -> (id: UUID, item: (UUID) -> SidebarItem?, rows: [UUID]) {
        let section = SidebarItem.container(kind ?? .pinned(spaceID: space))
        var trip = SidebarItem.folder("Trip", parent: section.id)
        let tab = SidebarItem.tab("https://a.example", parent: trip.id), inner = SidebarItem.folder("Inner", parent: trip.id)
        trip.children = [tab.id, inner.id]
        change(&trip)
        return (trip.id, lookup([section, trip, tab, inner]), trip.children)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3239"))
    func theSpaceTakesTheFoldersNameAndRows() throws {
        for kind in [ContainerKind.pinned(spaceID: space), .today(spaceID: space)] {
            let t = trip(in: kind)
            let plan = try #require(FolderIntoSpace.plan(t.id, cards: false, item: t.item))
            #expect(plan.title == "Trip" && plan.rows == t.rows)
            #expect(plan.icon == .none && plan.pictureKey == nil, "no icon picked: none, as a new Space starts")
            #expect(FolderIntoSpace.menuTitle(plan) == "Turn “Trip” into Space")
        }
        let long = trip { $0.title = String(repeating: "a", count: 200) }
        #expect(FolderIntoSpace.plan(long.id, cards: false, item: long.item)?.title.count == Space.maximumTitleLength)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3239"))
    func theSpaceWearsTheIconPickedForTheFolder() {
        func icon(cards: Bool = false, _ change: @escaping (inout SidebarItem) -> Void) -> SpaceIcon? {
            let t = trip(change)
            return FolderIntoSpace.plan(t.id, cards: cards, item: t.item)?.icon
        }
        #expect(icon { $0.folderIconPick = .arc(.planet) } == .symbol("globe.americas.fill"))
        #expect(icon { $0.folderIconPick = .system("tent.fill") } == .symbol("tent.fill"))
        #expect(icon { $0.folderIconPick = .emoji("🏝️") } == .emoji("🏝️"))
        for symbol in FolderSymbol.allCases {
            #expect(icon { $0.folderIconPick = .arc(symbol) } != SpaceIcon.none, "\(symbol) has a Space symbol")
        }
        let key = (TabCustomIcon.keyStart(for: .emoji("🚂")) ?? "") + UUID().uuidString.lowercased()
        let both: (inout SidebarItem) -> Void = { $0.folderIconPick = .arc(.star); $0.groupIconKey = key }
        #expect(icon(cards: true, both) == .emoji("🚂"), "a card shows the group's icon")
        #expect(icon(cards: false, both) == .symbol("star.fill"), "Arc's folder shows its own")
        #expect(icon(cards: false) { $0.groupIconKey = key } == .emoji("🚂"), "the only one picked")
        #expect(icon(cards: true) { both(&$0); $0.groupShowsFolder = true } == .symbol("star.fill"), "the folder was picked for the card")
    }

    /// A picture is in the app's icon cache, so the plan names its key.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3239"))
    func aPictureIsLeftToTheApp() {
        let key = TabCustomIcon.imagePrefix + UUID().uuidString.lowercased()
        let t = trip { $0.groupIconKey = key }
        let plan = FolderIntoSpace.plan(t.id, cards: true, item: t.item)
        #expect(plan?.icon == SpaceIcon.none && plan?.pictureKey == key)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3239"))
    func noRowWhereThereIsNothingToTurn() throws {
        let live = trip { $0.liveFolder = LiveFolderData() }
        #expect(FolderIntoSpace.plan(live.id, cards: false, item: live.item) == nil, "a live folder fills itself")
        #expect(FolderIntoSpace.plan(live.rows[1], cards: false, item: live.item) == nil, "nor what is in one")
        let favorite = trip(in: .favorites(spaceID: space))
        #expect(FolderIntoSpace.plan(favorite.id, cards: false, item: favorite.item) == nil)
        let t = trip()
        #expect(FolderIntoSpace.plan(t.rows[0], cards: false, item: t.item) == nil, "a tab")
        #expect(FolderIntoSpace.plan(UUID(), cards: false, item: t.item) == nil)
        #expect(FolderIntoSpace.plan(t.rows[1], cards: false, item: t.item)?.title == "Inner", "a folder in a folder turns on its own")
    }
}

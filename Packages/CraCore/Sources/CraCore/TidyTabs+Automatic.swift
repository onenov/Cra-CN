import Foundation

/// Max ▸ "Tidy new tabs automatically" (Cra's own, off by default, #3250): what Tidy does when nobody pressed its button.
/// A space's new loose tabs are sorted once they have settled, by the same model and rules as the button, with four
/// differences, because nobody is waiting for it: a tab on screen never moves, no group is made for one tab, a tab
/// someone took out of a group is never put in one again, and the groups Today has keep their places.
extension TidyTabs {
    /// What one space's automatic runs remember, while Cra runs. Nothing of it is saved.
    public struct Automatic: Equatable, Sendable {
        /// New tabs come in bursts, and a page's title comes a moment after its tab.
        public static let settle: TimeInterval = 5
        /// A page still loading after this long is sorted by the title it has.
        public static let longestLoad: TimeInterval = 30
        /// A pointer this still isn't on its way to a row.
        public static let pointerRest: TimeInterval = 5

        /// Loose tabs that need no run of their own: there when the switch came on, or considered by one. A new tab on
        /// their topic can still take them along.
        public private(set) var considered: Set<UUID>
        /// Tabs seen in a group: one that is loose now was taken out by the person, so it stays loose.
        public private(set) var wereGrouped: Set<UUID>
        /// Tabs the last run had a group for, but for a tab on screen, and those tabs: asking again before one of them is
        /// left would give the same answer.
        private var waiting: Set<UUID> = []
        private var waitingFor: Set<UUID> = []

        /// The switch came on, or Cra started with it on: the tabs already there wait for a new one.
        public init(loose: [UUID], grouped: Set<UUID>) {
            considered = Set(loose)
            wereGrouped = grouped
        }

        /// The loose tabs a run would be about now, new ones first, or nil when there is nothing to do: Today is smaller
        /// than the button asks for, or no new tab can move. `here`: the tabs with a page in this Cra. A new tab that
        /// synced from another Mac has none, and is that Mac's to sort.
        public mutating func tabs(loose: [UUID], grouped: Set<UUID>, shown: Set<UUID>, here: (UUID) -> Bool) -> [UUID]? {
            wereGrouped.formUnion(grouped)
            if !waitingFor.isSubset(of: shown) { (waiting, waitingFor) = ([], []) }
            let sortable = loose.filter { !wereGrouped.contains($0) }
            guard loose.count + grouped.count >= TidyTabs.minimumTabs,
                  sortable.contains(where: { !considered.contains($0) && !waiting.contains($0) && !shown.contains($0) && here($0) })
            else { return nil }
            return TidyTabs.requestOrder(looseTabs: sortable, tidied: considered)
        }

        /// The run is over: the tabs its request held are done, those it `moved` into a group too, except the ones
        /// `waiting` for a tab on screen (`shown`) to be left.
        public mutating func finished(_ request: [UUID], moved: Set<UUID> = [], waiting: Set<UUID> = [], shown: Set<UUID> = []) {
            wereGrouped.formUnion(moved)
            considered.formUnion(request)
            considered.subtract(waiting)
            self.waiting = waiting
            waitingFor = waiting.intersection(shown)
        }

        /// Whether a tab made `age` ago has settled. One from the future has: the Mac's clock was set back.
        public static func isSettled(age: TimeInterval, loading: Bool) -> Bool {
            age < 0 || age >= (loading ? longestLoad : settle)
        }

        /// Whether rows may not move now: one is being renamed or dragged, or the pointer is on its way to one.
        public static func sidebarInUse(editing: Bool, pointerInside: Bool, pointerStillFor still: TimeInterval) -> Bool {
            editing || (pointerInside && still < pointerRest)
        }
    }

    /// What an automatic run does with the model's `plan` for `tabs`, and the tabs that wait. Only tabs still `loose`
    /// count, and one on screen (`shown`) stays where it is. A new group needs two tabs; with two of which one is on
    /// screen, all of it waits until that tab is left.
    public static func automaticPlan(_ plan: Plan, tabs: [UUID], loose: Set<UUID>, shown: Set<UUID>) -> (plan: Plan, waiting: Set<UUID>) {
        var waiting = Set<UUID>()
        func split(_ indices: [Int]) -> (moving: [Int], staying: [Int]) {
            let members = indices.filter { tabs.indices.contains($0) && loose.contains(tabs[$0]) }
            return (members.filter { !shown.contains(tabs[$0]) }, members.filter { shown.contains(tabs[$0]) })
        }
        var joins: [UUID: [Int]] = [:]
        for (group, indices) in plan.joins {
            let (moving, staying) = split(indices)
            if !moving.isEmpty { joins[group] = moving }
            waiting.formUnion(staying.map { tabs[$0] })
        }
        var newGroups: [Proposal] = []
        for group in plan.newGroups {
            let (moving, staying) = split(group.tabs)
            guard moving.count + staying.count > 1 else { continue }
            if moving.count > 1 { newGroups.append(Proposal(name: group.name, tabs: moving)) }
            waiting.formUnion((moving.count > 1 ? staying : moving + staying).map { tabs[$0] })
        }
        return (Plan(newGroups: newGroups, joins: joins), waiting)
    }
}

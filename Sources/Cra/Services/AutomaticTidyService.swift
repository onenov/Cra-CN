import Foundation

/// Max ▸ "Tidy new tabs automatically" (#3250, TidyTabs.Automatic decides): after a change to the sidebar it looks, a
/// moment later, for new loose tabs in the spaces on screen and sorts them as Tidy's button does, with the same model.
/// No broom runs, and nothing moves while the sidebar is in use. Incognito and locked spaces are left alone.
@MainActor
final class AutomaticTidyService {
    static let shared = AutomaticTidyService()

    /// What the windows show, read at the moment it counts.
    struct Surroundings {
        /// Tabs on screen, a split's panes too.
        var shown: Set<UUID> = []
        var sidebarInUse = false
        /// A tab's page in this Cra: nil without one, else whether it is loading.
        var loading: (UUID) -> Bool? = { _ in nil }
    }

    /// While the sidebar is in use an answer waits this long and looks again.
    static let retry: TimeInterval = 1

    private struct Run {
        let token = UUID()
        var task: Task<Void, Never>?
        var delay: ScheduledWork?
    }

    private var spaces: [UUID: TidyTabs.Automatic] = [:]
    private var waits: [UUID: ScheduledWork] = [:]
    private var runs: [UUID: Run] = [:]
    private let generate: TidyTabsService.Generate
    private let name: TidyTabsService.Name
    private let modelAvailable: @MainActor () -> Bool

    init(generate: @escaping TidyTabsService.Generate = TidyTabsService.ask, name: @escaping TidyTabsService.Name = TidyTabsService.askName,
         modelAvailable: @escaping @MainActor () -> Bool = { TidyTabsService.shared.modelAvailable }) {
        self.generate = generate
        self.name = name
        self.modelAvailable = modelAvailable
    }

    /// `onScreen`: the spaces the windows show. Called after every change, so it only notes spaces it hasn't met and sets
    /// a timer; the tabs are read when that fires.
    func sidebarChanged(store: SidebarStore, onScreen: [UUID], surroundings: @escaping @MainActor () -> Surroundings) {
        guard isOn(store) else { stop(); return }
        for sid in store.spaces.keys where spaces[sid] == nil {
            let (loose, grouped) = Self.today(sid, store)
            spaces[sid] = .init(loose: loose, grouped: grouped)
        }
        for sid in onScreen { look(at: sid, store: store, surroundings: surroundings) }
    }

    /// The switch went off, or the model did: nothing it started may still change the sidebar.
    private func stop() {
        guard !spaces.isEmpty else { return }
        waits.values.forEach { $0.cancel() }
        for run in runs.values { run.task?.cancel(); run.delay?.cancel() }
        waits = [:]
        runs = [:]
        spaces = [:]
    }

    private func isOn(_ store: SidebarStore) -> Bool {
        store.settings.autoTidyTabs && store.settings.tidyTabs && modelAvailable()
    }

    private static func today(_ sid: UUID, _ store: SidebarStore) -> (loose: [UUID], grouped: Set<UUID>) {
        guard let space = store.space(sid) else { return ([], []) }
        let loose = store.looseTodayTabs(sid).map(\.id)
        return (loose, Set(store.tabs(under: space.todayContainerID).map(\.id)).subtracting(loose))
    }

    private func look(at sid: UUID, store: SidebarStore, surroundings: @escaping @MainActor () -> Surroundings) {
        guard waits[sid] == nil, runs[sid] == nil, !store.isIncognito(space: sid) else { return }
        waits[sid] = store.clock.after(TidyTabs.Automatic.settle) { [weak self, weak store] in
            guard let self, let store else { return }
            self.waits[sid] = nil
            self.settled(sid, store: store, surroundings: surroundings)
        }
    }

    private func settled(_ sid: UUID, store: SidebarStore, surroundings: @escaping @MainActor () -> Surroundings) {
        guard isOn(store), runs[sid] == nil, store.space(sid) != nil, !store.isLocked(space: sid), var space = spaces[sid] else { return }
        let (loose, grouped) = Self.today(sid, store), around = surroundings()
        let tabs = space.tabs(loose: loose, grouped: grouped, shown: around.shown, here: { around.loading($0) != nil })
        spaces[sid] = space
        guard let tabs else { return }
        let fresh = tabs.filter { !space.considered.contains($0) }
        let isReady = fresh.allSatisfy { id in
            guard let item = store.item(id) else { return true }
            return TidyTabs.Automatic.isSettled(age: store.clock.now.timeIntervalSince(item.createdAt), loading: around.loading(id) == true)
        }
        guard isReady, !around.sidebarInUse, !store.tidyingSpaces.contains(sid) else {
            return look(at: sid, store: store, surroundings: surroundings)
        }
        guard let request = TidyTabsService.request(tabs.compactMap { store.item($0) }, in: sid, store: store) else { return }
        var run = Run()
        let token = run.token, generate = self.generate, name = self.name
        run.task = Task { @MainActor [weak self, weak store] in
            var answer: (request: TidyTabs.Request, plan: TidyTabs.Plan)?
            do {
                let reply = try await generate(request)
                answer = (reply.request, try await TidyTabsService.named(reply, by: name))
            } catch {
                if !Task.isCancelled { CraLog.note("Tidy Tabs by itself: no answer from the model") }
            }
            guard let self, let store, !Task.isCancelled, self.runs[sid]?.token == token else { return }
            guard let answer else {
                // As after the button: a run that failed isn't tried again for the same tabs.
                self.runs[sid] = nil
                self.spaces[sid]?.finished(request.tabIDs)
                return
            }
            self.apply(answer.plan, tabs: answer.request.tabIDs, in: sid, token: token, store: store, surroundings: surroundings)
        }
        runs[sid] = run
    }

    private func apply(_ plan: TidyTabs.Plan, tabs: [UUID], in sid: UUID, token: UUID, store: SidebarStore,
                       surroundings: @escaping @MainActor () -> Surroundings) {
        guard runs[sid]?.token == token else { return }
        guard isOn(store), store.space(sid) != nil, !store.isLocked(space: sid) else { runs[sid] = nil; return }
        let around = surroundings()
        guard !around.sidebarInUse, !store.tidyingSpaces.contains(sid) else {
            runs[sid]?.delay = store.clock.after(Self.retry) { [weak self, weak store] in
                guard let self, let store else { return }
                self.apply(plan, tabs: tabs, in: sid, token: token, store: store, surroundings: surroundings)
            }
            return
        }
        runs[sid] = nil
        let (done, waiting) = TidyTabs.automaticPlan(plan, tabs: tabs, loose: Set(store.looseTodayTabs(sid).map(\.id)), shown: around.shown)
        // Before the change: an undo right after it finds them noted.
        let moved = Set((done.newGroups.flatMap(\.tabs) + done.joins.values.joined()).map { tabs[$0] })
        spaces[sid]?.finished(tabs, moved: moved, waiting: waiting, shown: around.shown)
        CraLog.note("Tidy Tabs by itself: \(tabs.count) tabs, \(done.newGroups.count) new, "
            + "\(done.joins.values.reduce(0) { $0 + $1.count }) joined, \(waiting.count) waiting")
        store.applyTidy(done, tabIDs: tabs, in: sid, automatic: true)
        // A tab that came while the model was thinking set no timer of its own.
        look(at: sid, store: store, surroundings: surroundings)
    }
}

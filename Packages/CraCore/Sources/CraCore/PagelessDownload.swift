/// A download that no page is left to report: a link's own tab closes as its download begins, and the page used last in
/// the profile, which reported it from then on, was closed too. Its row stood still: a cancelled download kept running
/// in the list, and Cra asked about it at every quit. The engine now tells the app, and this picks the browser window
/// that hears of it.
public enum PagelessDownload {
    /// A browser window: whether it has listed this download, is an incognito one, and is the one in use.
    public struct Window: Equatable, Sendable {
        public var lists: Bool
        public var incognito: Bool
        public var inUse: Bool

        public init(lists: Bool, incognito: Bool, inUse: Bool) {
            self.lists = lists
            self.incognito = incognito
            self.inUse = inUse
        }
    }

    /// The window's place in `windows`: the one that lists the download, else the normal one in use, else any normal one.
    /// An incognito download no window lists is no window's: a normal one would keep it in its history.
    public static func window(_ windows: [Window], incognito: Bool) -> Int? {
        if let own = windows.firstIndex(where: { $0.lists && $0.incognito == incognito }) { return own }
        guard !incognito else { return nil }
        return windows.firstIndex { $0.inUse && !$0.incognito } ?? windows.firstIndex { !$0.incognito }
    }
}

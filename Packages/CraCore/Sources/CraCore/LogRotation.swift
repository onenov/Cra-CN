import Foundation

/// How many earlier sessions' logs Cra keeps beside the running one's. It kept one, so whoever opened Cra twice after
/// something went wrong had lost the log of it (#3313).
public enum LogRotation {
    /// An earlier session's log: its size, and when its last line was written.
    public struct Session: Equatable, Sendable {
        public let bytes: Int, ended: Date
        public init(bytes: Int, ended: Date) { self.bytes = bytes; self.ended = ended }
    }

    /// The most earlier sessions kept.
    public static let most = 5
    /// What they may take together, and how long one stays: a log names the sites of its session.
    static let bytes = 20 << 20
    static let age: TimeInterval = 14 * 86400

    /// The file of each earlier session's log, newest first: cra.previous.log, cra.previous-2.log…
    public static func previousNames(of name: String) -> [String] {
        (1...most).map { "\(name).previous\($0 == 1 ? "" : "-\($0)").log" }
    }

    /// How many of `sessions`, newest first, stay. The newest always does, however big or old: it is the one a report is
    /// most often about.
    public static func kept(_ sessions: [Session], now: Date) -> Int {
        var total = 0
        for (i, session) in sessions.enumerated() {
            total += max(0, session.bytes)
            if i > 0, i >= most || total > bytes || now.timeIntervalSince(session.ended) > age { return i }
        }
        return sessions.count
    }

    /// As Cra starts: the last session's log becomes the newest earlier one, each of those one older, and what isn't kept
    /// goes. `previous`: the earlier sessions' files, newest first.
    public static func rotate(_ current: URL, into previous: [URL], now: Date = Date()) {
        let fm = FileManager.default
        func session(_ url: URL) -> Session? {
            guard let info = try? fm.attributesOfItem(atPath: url.path) else { return nil }
            return .init(bytes: (info[.size] as? NSNumber)?.intValue ?? 0, ended: info[.modificationDate] as? Date ?? .distantPast)
        }
        guard session(current) != nil else { return }
        // A name with no file is passed over, so a gap closes.
        let found = ([current] + previous).compactMap { url in session(url).map { (url: url, session: $0) } }
        let stays = min(kept(found.map(\.session), now: now), previous.count)
        for old in found[stays...] { try? fm.removeItem(at: old.url) }
        // Oldest first: each name is free by the time a newer log takes it.
        for i in (0..<stays).reversed() where found[i].url != previous[i] {
            try? fm.moveItem(at: found[i].url, to: previous[i])
        }
    }
}

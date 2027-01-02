import Foundation

/// A downloaded update waits until Cra restarts, for days on a Mac that never quits, and Sparkle looks for nothing newer
/// meanwhile. A restart then installed the release that waited, and the next check found the newest: two updates in a row
/// (1.0.5 → 1.0.6 → 1.0.8, Discord, 30 Dec 2026). So Cra reads the feed again while an update waits, and swaps it for a
/// newer one: it takes back the staged copy (Sparkle keeps one at a time), and downloads the newest.
public enum StagedUpdateRefresh {
    /// How often the feed is read while an update waits: Sparkle's own interval (`SUScheduledCheckInterval`).
    public static let interval: TimeInterval = 8 * 60 * 60

    /// The automatic restart reads it again first unless it was read this recently. Nobody waits for that restart, so it
    /// may as well be into the newest release.
    public static let freshForRestart: TimeInterval = 60 * 60

    /// A person who clicked waits for the feed this long at most, then gets the update that is there.
    public static let answerTimeout: TimeInterval = 4

    /// Sparkle's installer takes a moment to end after it was cancelled, and may be met again until it has.
    public static let cancelAttempts = 5

    /// A swap whose staged copy hasn't been taken back by then is given up, and that copy stays the update.
    public static let giveUpAfter: TimeInterval = 60

    public static func isDue(lastRead: Date?, now: Date, beforeRestart: Bool) -> Bool {
        guard let lastRead else { return true }
        return now.timeIntervalSince(lastRead) >= (beforeRestart ? freshForRestart : interval)
    }

    /// The release that replaces `waiting` (its build): the newest in the feed this Cra (`running`) can install on this
    /// macOS (`system`), when it is newer. One already swapped for in this run (`tried`) isn't again: if Sparkle came back
    /// with something else, trying anew would download the same update over and over.
    public static func replacement(for waiting: String, running: String, system: String, in feed: [AppcastRelease],
                                   tried: Set<String> = []) -> AppcastRelease? {
        let newest = feed
            .filter { release in
                release.minimumUpdateBuild.map { !isOlder(running, than: $0) } ?? true
                    && release.minimumSystem.map { !isOlder(system, than: $0) } ?? true
            }
            .max { isOlder($0.build, than: $1.build) }
        guard let newest, isOlder(waiting, than: newest.build), !tried.contains(newest.build) else { return nil }
        return newest
    }

    /// When the newest is downloaded again after that failed (the network went away), so the Mac isn't left without an
    /// update until Sparkle's next check. nil: that check is soon enough.
    public static func retryDelay(afterFailures failures: Int) -> TimeInterval? {
        let delays: [TimeInterval] = [1, 5, 15, 60].map { $0 * 60 }
        return failures >= 1 && failures <= delays.count ? delays[failures - 1] : nil
    }

    private static func isOlder(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedAscending }

    /// A swap under way.
    public struct Swap: Equatable, Sendable {
        public enum Step: Equatable, Sendable {
            /// Sparkle's session that holds the staged copy ends; its installer keeps the copy.
            case lettingGo
            /// The installer is told to throw the copy away.
            case cancelling
            /// Sparkle downloads the newest release.
            case fetching
        }

        public var step = Step.lettingGo
        public let waiting: String
        public let newest: String
        /// A person asked for the update: the window shows the download, and Cra restarts once it is ready.
        public var restarts: Bool
        public private(set) var cancels = 0

        public init(waiting: String, newest: String, restarts: Bool) {
            self.waiting = waiting
            self.newest = newest
            self.restarts = restarts
        }

        /// What Sparkle hears when it offers a release during the swap.
        public enum Answer: Equatable, Sendable {
            /// Throw the staged copy away.
            case cancelStaged
            /// Download it and go on to the restart.
            case install
            /// Not now: the background check downloads it.
            case dismiss
            /// The swap is over; the offer is an ordinary one.
            case giveUp
        }

        public mutating func answer(stagedCopy: Bool, userInitiated: Bool) -> Answer {
            if stagedCopy {
                guard cancels < StagedUpdateRefresh.cancelAttempts else { return .giveUp }
                cancels += 1
                step = .cancelling
                return .cancelStaged
            }
            if restarts { step = .fetching; return .install }
            return userInitiated ? .dismiss : .giveUp
        }
    }
}

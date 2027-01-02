import Foundation
import Testing
@testable import CraCore

@Suite(.bug("https://github.com/crabrowser/cra/issues/3313"))
struct LogRotationTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func session(_ bytes: Int = 1000, daysAgo: Double = 0) -> LogRotation.Session {
        .init(bytes: bytes, ended: now.addingTimeInterval(-daysAgo * 86400))
    }

    /// Cra opened again a few times after something went wrong: the session it went wrong in is still there.
    @Test func theLastFiveSessionsStay() {
        #expect(LogRotation.kept([], now: now) == 0)
        #expect(LogRotation.kept(Array(repeating: session(), count: 3), now: now) == 3)
        #expect(LogRotation.kept(Array(repeating: session(), count: 6), now: now) == 5)
    }

    @Test func bigOrOldOnesGoOldestFirst() {
        #expect(LogRotation.kept([session(8 << 20), session(8 << 20), session(8 << 20), session()], now: now) == 2)
        #expect(LogRotation.kept([session(10 << 20), session(10 << 20)], now: now) == 2)
        #expect(LogRotation.kept([session(daysAgo: 1), session(daysAgo: 13), session(daysAgo: 15), session(daysAgo: 16)], now: now) == 2)
    }

    @Test func theNewestAlwaysStays() {
        #expect(LogRotation.kept([session(64 << 20, daysAgo: 90)], now: now) == 1)
        #expect(LogRotation.kept([session(64 << 20), session()], now: now) == 1)
    }

    @Test func theNamesKeepTheOneReportsKnow() {
        #expect(LogRotation.previousNames(of: "cra") == ["cra.previous.log", "cra.previous-2.log", "cra.previous-3.log",
                                                        "cra.previous-4.log", "cra.previous-5.log"])
    }

    /// Seven starts in a row, on real files: the last five sessions are there, each under its name, and nothing else.
    @Test func eachStartMovesTheLogsOneDown() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("log-rotation-\(UUID().uuidString)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let current = folder.appendingPathComponent("cra.log")
        let previous = LogRotation.previousNames(of: "cra").map { folder.appendingPathComponent($0) }
        LogRotation.rotate(current, into: previous)
        #expect(try fm.contentsOfDirectory(atPath: folder.path).isEmpty)
        for start in 1...7 {
            LogRotation.rotate(current, into: previous)
            try Data("session \(start)".utf8).write(to: current)
        }
        #expect(try previous.map { try String(contentsOf: $0, encoding: .utf8) } == (2...6).reversed().map { "session \($0)" })
        #expect(try fm.contentsOfDirectory(atPath: folder.path).count == 6)
        // One taken away by hand, and the last session's log gone: nothing moves until there is a log to keep.
        try fm.removeItem(at: previous[1])
        try fm.removeItem(at: current)
        LogRotation.rotate(current, into: previous)
        #expect(!fm.fileExists(atPath: previous[1].path))
        try Data("session 8".utf8).write(to: current)
        LogRotation.rotate(current, into: previous)
        #expect(try previous.map { try String(contentsOf: $0, encoding: .utf8) } == [8, 6, 4, 3, 2].map { "session \($0)" })
    }
}

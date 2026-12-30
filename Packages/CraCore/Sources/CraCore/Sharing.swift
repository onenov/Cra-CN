import Foundation

/// Crash reports and the base URL used by user-created share links.
public enum Sharing {
    public static let base = "https://crabrowser.app"

    /// Release builds of the real app report; dev builds (no SUFeedURL), CRA_DATA_DIR test copies
    /// and renamed bundles never do, unless CRA_SHARING_ENDPOINT points them somewhere on purpose.
    public static func mayReport(hasUpdateFeed: Bool, testDataFolder: Bool, bundleID: String?, endpointOverride: Bool) -> Bool {
        endpointOverride || (hasUpdateFeed && !testDataFolder && bundleID == "dk.kildahl.cra")
    }

    public static func crashURL(base: String?) -> URL {
        let site = base ?? Self.base
        return URL(string: site + (site.hasSuffix("/") ? "" : "/") + "api/crash")!
    }
}

/// Old sharing.json files may also contain a check-in identifier and statistics.
/// Decode only the crash watermark so those values are never used or written back.
public struct SharingState: Codable, Equatable, Sendable {
    public var crashesSeenUntil: Date?
    public init(crashesSeenUntil: Date? = nil) {
        self.crashesSeenUntil = crashesSeenUntil
    }
}

/// After a crash: ask before sending the report (the default), send it without asking, or never.
public enum CrashReportChoice: String, Codable, CaseIterable, Sendable {
    case ask, send, never
}

// MARK: - Crash reports

/// macOS's crash reports (~/Library/Logs/DiagnosticReports/*.ips), cut down to what finds the bug.
public enum CrashReports {
    public static let maxPerLaunch = 5
    public static let maxBytes = 512 * 1024

    public struct File: Equatable, Sendable {
        public var name: String
        public var modified: Date
        public init(name: String, modified: Date) {
            self.name = name
            self.modified = modified
        }
    }

    /// Cra's reports written since `seenUntil`, newest first. The first look (no `seenUntil`)
    /// sends nothing: reports from before the user chose are not theirs to send.
    public static func pending(_ files: [File], seenUntil: Date?, now: Date) -> (send: [String], seenUntil: Date) {
        guard let seenUntil else { return ([], now) }
        let new = files.filter { $0.name.hasSuffix(".ips") && DiagnosticsRedaction.isCraCrashReport($0.name) && $0.modified > seenUntil }
            .sorted { $0.modified > $1.modified }
            .prefix(maxPerLaunch)
            .map(\.name)
        return (Array(new), max(now, seenUntil))
    }

    /// Cra itself, not one of its helpers: the report of Cra quitting.
    public static func isAppQuit(_ name: String) -> Bool { name.hasPrefix("Cra-") }

    private static let headerKeys: Set<String> = [
        "app_name", "app_version", "build_version", "slice_uuid", "bundleID", "bug_type", "os_version", "name", "platform",
    ]
    private static let bodyKeys: Set<String> = [
        "bug_type", "cpuType", "translated", "procName", "procRole", "modelCode", "osVersion", "bundleInfo",
        "exception", "termination", "asi", "ktriageinfo", "faultingThread", "threads", "lastExceptionBacktrace",
        "usedImages", "legacyInfo", "sharedCache", "uptime",
    ]
    private static let threadKeys: Set<String> = ["triggered", "id", "name", "queue", "frames"]
    private static let imageKeys: Set<String> = [
        "source", "arch", "base", "size", "uuid", "name", "CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion",
    ]

    /// The report as sent: `{ "id", "header", "body" }` with only the fields above, thread
    /// registers and file paths dropped, and addresses and the home folder redacted as in
    /// Help ▸ Export Diagnostics. `craMemory` is Cra's own addition to the body (CrashMemory), when `last`
    /// is the session that crashed. Nil for a file that isn't an .ips report.
    public static func reduce(ips: String, id: UUID, home: String, last: CrashMemory.Session? = nil, thisLaunch: Date = .distantFuture) -> Data? {
        let lines = ips.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        guard lines.count == 2,
              let header = try? JSONSerialization.jsonObject(with: Data(lines[0].utf8)) as? [String: Any],
              let body = try? JSONSerialization.jsonObject(with: Data(lines[1].utf8)) as? [String: Any] else { return nil }
        var keptBody = body.filter { bodyKeys.contains($0.key) }
        if let threads = body["threads"] as? [[String: Any]] {
            keptBody["threads"] = threads.map { $0.filter { threadKeys.contains($0.key) } }
        }
        if let images = body["usedImages"] as? [[String: Any]] {
            keptBody["usedImages"] = images.map { $0.filter { imageKeys.contains($0.key) } }
        }
        if let memory = CrashMemory.of(crashBody: body, last: last, thisLaunch: thisLaunch) { keptBody["craMemory"] = memory.json }
        let keptHeader = header.filter { headerKeys.contains($0.key) }
        guard var data = encode(id: id, header: keptHeader, body: keptBody, home: home) else { return nil }
        if data.count > maxBytes, let threads = keptBody["threads"] as? [[String: Any]] {
            keptBody["threads"] = threads.filter { $0["triggered"] as? Bool == true }
            guard let smaller = encode(id: id, header: keptHeader, body: keptBody, home: home) else { return nil }
            data = smaller
        }
        return data.count <= maxBytes ? data : nil
    }

    private static func encode(id: UUID, header: [String: Any], body: [String: Any], home: String) -> Data? {
        let report: [String: Any] = ["id": id.uuidString, "header": header, "body": body]
        guard let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return nil }
        let text = DiagnosticsRedaction.redact(String(decoding: data, as: UTF8.self), home: home)
        // Any user's home, not only this one's: a report can name a folder of another account,
        // or Cra can run with another home (CFFIXED_USER_HOME). crabrowser.app refuses /Users/.
        return Data(text.replacingOccurrences(of: #"/Users/[^/\s"']+"#, with: "~", options: .regularExpression).utf8)
    }
}

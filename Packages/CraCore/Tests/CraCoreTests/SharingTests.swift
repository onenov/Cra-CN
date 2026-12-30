import CoreFoundation
import CraCore
import Foundation
import Testing

/// Upstream feature tests check how settings are classified. Keep the schema in the
/// test target only. The shipping app contains no usage report or installation ID.
enum UsageStats {
    /// On/off, choice and number settings: the ones a report may name when they differ from the default.
    static let reportedSettings: Set<String> = [
        "askOnPage", "autoArchive", "autoArchiveEnabled", "autoArchiveToast", "autoPictureInPicture", "backgroundTabsBelowCurrent", "adAwayEnabled", "adBlocker", "anudeepEnabled", "personalFiltersEnabled", "blockCookieBanners",
        "boostsEnabled", "calendarHoverPreview", "commandBarCurrentSpaceOnly", "calendarMeetingLink", "calendarTimeToNextMeeting", "chatGPTInCommandBar", "chromeEngine",
        "crashReports", "defaultLinkDestination", "edgeToEdgeContent", "editAddressInPlace", "favoriteLogoOutline", "favoritePreviews", "fingerprintingProtection", "fiveSecondPreviews",
        "folderPreviews", "followSidebarOrderOnClose", "sidebarCloseDirection", "fullscreenVideosOwnSpace", "hapticFeedbackOnReorder", "hapticFeedbackOnSpaceSwipe", "httpsOnly", "instantLinks", "keepInMenuBar", "littleWindowArchiveAfter",
        "littleWindowOnOptionCommandClick", "notifyMe", "notionCalendarPreviews", "outlookCalendarPreviews", "outlookMailPreviews", "littleWindowShortcutEverywhere", "liveCalendar", "manualTabHeaders", "mediaLibraryEnabled", "newTabButtonAtTop", "newTabsAtTop",
        "openLinksInForeground", "pageTopWindowDrag", "disableSidebarEmptyWindowDrag", "peekExpandInSourceTab", "peekInEveryTab", "peekLinksToOtherSites", "peekOnShiftClick",
        "perfRecording", "powerSavingMode", "powerSavingOnBatteryOnly", "powerSavingLowBatteryOnly", "pullRequestPreviews", "recentPagesPreviews", "reopenClosedTabCurrentSpaceOnly", "reopenClosedTabKeepsSelection", "restoreWindows", "searchEngine", "searchSuggestions", "shareThemeWithWebsites",
        "reuseExistingTabs", "sharedFavorites", "showLaunchAnimation", "showSpaceHeaderOnSingleSpace", "showStatusBar", "showToolbar", "soundEffects", "splitMiddleClickAddsPane", "splitMorePanes", "splitGrid", "splitStacks",
        "startOnNewTab", "tabContainersEnabled", "tabSleepAfter", "tabSleepAtCriticalMemory", "tabSleepOnMemoryPressure", "tabSleepTimerEnabled", "translateWithGoogle", "tidyDownloads",
        "tidyGroupNames", "groupAutoColor", "groupEmoji", "tidyTabTitles", "tidyTabs", "toolbarShowsFullURL", "warnBeforeQuitting", "websiteAppearance",
        "allowAppleEventsJavaScript", "perfHidesSiteNames", "tabColors",
        "autoHideToolbar", "revealToolbarAtOnce", "autoHideLittleWindowToolbar", "autoHidePeekToolbar", "peekClosesOnBack", "commandBarSiteColor", "liquidGlassCommandBar", "sidebarSide", "edgeToEdgeRoundedCorners", "pageMargin", "darkenWebsites", "translucentSidebar", "sidebarFollowsPage", "liquidGlassSidebarControls", "glassStyle", "selectedTabGlow", "sidebarGlassActiveOnly", "sidebarGlassMonochromeTint", "sidebarGlassOpacity", "floatingSidebarOutline", "nowPlayingTint", "nowPlayingStyle", "sidebarPlayer", "commandBarRecentRows", "commandBarRows",
        "sidebarDensity", "tabHeight", "tabTextSize", "cornerRoundness", "showSpaceHeader", "folderCards", "siteIconsOnFolders", "moreFolderIcons", "groupCommandClickedLinks", "switchTabsFromBehind", "recentTabsInCurrentSpace", "tabSwitcherRingsAcrossSpaces", "fadeUnloadedPinnedTabs", "fadeUnloadedTodayTabs", "fadeUnloadedFavorites", "resetPinnedTabsOnLaunch", "loadPinnedTabsOnLaunch", "renamedPinnedTabsShowPage", "newFoldersAtTop", "suggestionsUnderToolbarAddress", "showReaderButton", "showLoadedTabsInClosedFolders", "swipeBetweenSpaces", "autoPictureInPictureOnSpaceSwitch", "narrowSidebar", "favoritesPerRow", "stretchLastFavoritesRow", "revealHiddenSidebarAtOnce", "tabHoverCard",
        "sidePanelHeaderAbove", "extensionPopupsAttachedToIcon", "appLinks", "libraryClickBesideCloses", "optionShiftClickOpensTabInGroup", "linksStayInPinnedFolders", "newTabOpens",
        "readerFont", "readerTextSize", "readerWidth", "readerTheme",
    ]

    /// Lists, folders, sites and one-time marks: never in a report. Sharing itself is always on
    /// when a report goes out. A feature Arc never had is reported like any other switch (Victor, 1 Dec 2026), so
    /// its use shows and an unused one can be cleaned up.
    static let unreportedSettings: Set<String> = [
        "developerHosts", "disabledDefaultDeveloperHosts", "ignoreCacheHosts", "autoPictureInPictureSites", "keepActiveSites", "linkRoutes", "mediaFolders", "mediaHidden",
        "downloadLocations", "newDocumentApps", "newTabPageAddress", "profileAutoArchive", "hasSeenImportPrompt", "introPlayed", "toolbarDefaultMigrated", "newTabButtonDefaultMigrated", "commandBarScopeMigrated", "splitStacksDefaultMigrated", "backgroundTabsBelowCurrentDefaultMigrated",
        "littleWindowOnOptionCommandClickDefaultMigrated", "warnBeforeQuittingDefaultMigrated",
        "autoArchiveDays", "askedToStar", "customBlocklists", "disabledCustomBlocklists", "strictListsVersion",
        "recentGroupColors", "homeHiddenSites", "homePage", "memberName", "customSearchEngines",
        "adaptiveDarkSites", "favoriteBadgeOffHosts", "lightWebsites", "pausedFilterHosts", "personalBlockFilters",
    ]

    static func changedSettings(_ settings: AppSettings) -> [String: String] {
        guard let now = scalars(settings), let defaults = scalars(AppSettings()) else { return [:] }
        var out: [String: String] = [:]
        for key in reportedSettings {
            guard let value = now[key], value != defaults[key] else { continue }
            out[key] = value
        }
        return out
    }

    /// The settings file's top-level values that are a switch, a choice or a number, as text.
    private static func scalars(_ settings: AppSettings) -> [String: String]? {
        guard let data = try? JSONEncoder().encode(settings),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var out: [String: String] = [:]
        for (key, value) in json {
            if let n = value as? NSNumber {
                out[key] = CFGetTypeID(n) == CFBooleanGetTypeID() ? (n.boolValue ? "true" : "false") : n.stringValue
            } else if let s = value as? String, s.count <= 40, !s.contains("/"), !s.contains(".") {
                out[key] = s
            }
        }
        // Where links from other apps open is written as an object, as it can hold a space's id: only its kind goes.
        out["defaultLinkDestination"] = switch settings.defaultLinkDestination {
        case .mostRecentSpace: "mostRecentSpace"
        case .space: "space"
        case .littleWindow: "littleWindow"
        }
        return out
    }
}

struct SharingTests {
    // MARK: - Who may report

    struct Copy: Sendable, CustomTestStringConvertible {
        let feed: Bool, dataDir: Bool, bundle: String, override: Bool, may: Bool
        var testDescription: String { "\(bundle) feed=\(feed) dataDir=\(dataDir) override=\(override)" }
    }

    static let copies: [Copy] = [
        Copy(feed: true, dataDir: false, bundle: "dk.kildahl.cra", override: false, may: true),
        Copy(feed: false, dataDir: false, bundle: "dk.kildahl.cra", override: false, may: false),    // dev build: no SUFeedURL
        Copy(feed: true, dataDir: true, bundle: "dk.kildahl.cra", override: false, may: false),      // test copy on its own data folder
        Copy(feed: true, dataDir: false, bundle: "dk.kildahl.cra.dev", override: false, may: false), // renamed bundle
        Copy(feed: false, dataDir: true, bundle: "dk.kildahl.cra.test", override: true, may: true),  // CRA_SHARING_ENDPOINT: on purpose
    ]

    @Test(arguments: copies)
    func onlyTheReleasedAppReports(_ c: Copy) {
        #expect(Sharing.mayReport(hasUpdateFeed: c.feed, testDataFolder: c.dataDir, bundleID: c.bundle, endpointOverride: c.override) == c.may)
    }

    @Test func existingCrashReportingEligibilityIsPreserved() {
        #expect(!Sharing.mayReport(hasUpdateFeed: true, testDataFolder: false, bundleID: "browser.cra.orevx", endpointOverride: false))
        #expect(Sharing.crashURL(base: nil).absoluteString == "https://crabrowser.app/api/crash")
        #expect(Sharing.crashURL(base: "http://localhost/").absoluteString == "http://localhost/api/crash")
    }

    @Test func upgradeKeepsTheEffectiveCrashPreferenceAndDropsUsageSettings() throws {
        let old = Data(#"{"sendAnonymousData":false,"shareUsageStats":true,"askedToShare":true,"crashReports":"send"}"#.utf8)
        let settings = try JSONDecoder().decode(AppSettings.self, from: old)
        #expect(settings.crashReports == .never)
        #expect(settings.applyingSynced(AppSettings()).crashReports == .never)
        let saved = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any])
        for key in ["sendAnonymousData", "shareUsageStats", "askedToShare"] { #expect(saved[key] == nil) }
        let enabled = Data(#"{"sendAnonymousData":true,"crashReports":"send"}"#.utf8)
        let restored = try JSONDecoder().decode(AppSettings.self, from: enabled)
        #expect(restored.crashReports == .send)
        #expect(restored.forSync().crashReports == .ask)
        #expect(AppSettings().crashReports == .ask)
    }

    @Test func oldInstallIdentifiersAreDiscarded() throws {
        let old = Data(#"{"installID":"old","statsSentAt":10,"checkInSentAt":20,"crashesSeenUntil":30}"#.utf8)
        let state = try JSONDecoder().decode(SharingState.self, from: old)
        #expect(state.crashesSeenUntil == Date(timeIntervalSinceReferenceDate: 30))
        let saved = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        #expect(Set(saved.keys) == ["crashesSeenUntil"])
    }

    @Test func everySettingIsSortedIntoReportedOrNot() throws {
        let written = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(AppSettings())) as? [String: Any]).keys
        // The settings file leaves out a setting that is nil by default; Mirror names it too.
        let keys = Set(written).union(Mirror(reflecting: AppSettings()).children.compactMap(\.label))
        let sorted = UsageStats.reportedSettings.union(UsageStats.unreportedSettings)
        // A new setting has to be put in one list or the other before it ships.
        #expect(keys.subtracting(sorted).isEmpty, "unsorted: \(keys.subtracting(sorted).sorted())")
        #expect(UsageStats.reportedSettings.isDisjoint(with: UsageStats.unreportedSettings))
        #expect(sorted.subtracting(keys).isEmpty, "not settings: \(sorted.subtracting(keys).sorted())")
    }

    @Test func onlyChangedSettingsAreReportedAndNeverText() {
        var s = AppSettings()
        #expect(UsageStats.changedSettings(s).isEmpty)
        s.blockCookieBanners = true
        s.tabSleepAfter = AppSettings().tabSleepAfter == .fourHours ? .oneHour : .fourHours
        s.developerHosts = ["intranet.example.com"]
        s.mediaHidden = ["/Users/someone/Movies/private.mov"]
        s.setDownloadLocation(DownloadLocation(folder: "/Users/someone/Secret", askWhereToSave: true), profileID: nil)
        let changed = UsageStats.changedSettings(s)
        #expect(changed["blockCookieBanners"] == "true")
        #expect(changed["tabSleepAfter"] != nil)
        #expect(changed.keys.allSatisfy { UsageStats.reportedSettings.contains($0) })
        let text = changed.values.joined(separator: " ")
        #expect(!text.contains("example.com") && !text.contains("/Users"))
    }

    /// Victor, 1 Dec 2026: the switches of features Arc never had are reported like every other one, so their use
    /// can be seen and the unused ones cleaned up later.
    @Test func featuresArcNeverHadAreReportedToo() {
        var s = AppSettings()
        s.folderCards = true
        s.swipeBetweenSpaces = false
        s.autoPictureInPictureOnSpaceSwitch = true
        s.sidebarSide = .right
        s.tabHeight = AppSettings().tabHeight + 4
        let changed = UsageStats.changedSettings(s)
        #expect(changed["folderCards"] == "true")
        #expect(changed["swipeBetweenSpaces"] == "false")
        #expect(changed["autoPictureInPictureOnSpaceSwitch"] == "true")
        #expect(changed["sidebarSide"] == "right")
        #expect(changed["tabHeight"] != nil)
    }

    /// Where links from other apps open is a choice that can hold a space's id. The settings file writes it as an
    /// object, so it never went out: now its kind does, and never the space.
    @Test func whereLinksFromOtherAppsOpenIsReportedByItsKindOnly() {
        let space = UUID(uuidString: "00000000-0000-4000-8000-0000000000AB")!
        var s = AppSettings()
        s.defaultLinkDestination = .mostRecentSpace
        #expect(UsageStats.changedSettings(s)["defaultLinkDestination"] == "mostRecentSpace")
        s.defaultLinkDestination = .space(space)
        let changed = UsageStats.changedSettings(s)
        #expect(changed["defaultLinkDestination"] == "space")
        #expect(!changed.values.joined(separator: " ").contains(space.uuidString))
        // The default is a Little Window, so one in a picked space is the same kind and is not reported.
        s.defaultLinkDestination = .littleWindow(space: space)
        #expect(UsageStats.changedSettings(s)["defaultLinkDestination"] == nil)
    }

    // MARK: - Crash reports

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func theFirstLookOnlyMarksWhereToStart() {
        let files = [CrashReports.File(name: "Cra-2026-11-01-120000.ips", modified: t0.addingTimeInterval(-60))]
        let r = CrashReports.pending(files, seenUntil: nil, now: t0)
        #expect(r.send.isEmpty)
        #expect(r.seenUntil == t0)
    }

    @Test func newCraReportsAreFoundNewestFirstAtMostFive() {
        var files = (0..<7).map { CrashReports.File(name: "Cra Helper (Renderer)-\($0).ips", modified: t0.addingTimeInterval(Double($0 + 1))) }
        files.append(.init(name: "Craft-2026-11-01.ips", modified: t0.addingTimeInterval(30)))
        files.append(.init(name: "Cra-old.ips", modified: t0.addingTimeInterval(-1)))
        files.append(.init(name: "Cra-main.ips", modified: t0.addingTimeInterval(20)))
        files.append(.init(name: "Cra-notes.txt", modified: t0.addingTimeInterval(20)))
        let r = CrashReports.pending(files, seenUntil: t0, now: t0.addingTimeInterval(100))
        #expect(r.send == ["Cra-main.ips", "Cra Helper (Renderer)-6.ips", "Cra Helper (Renderer)-5.ips",
                           "Cra Helper (Renderer)-4.ips", "Cra Helper (Renderer)-3.ips"])
        #expect(r.seenUntil == t0.addingTimeInterval(100))
    }

    @Test func aMainProcessCrashIsCraQuitting() {
        #expect(CrashReports.isAppQuit("Cra-2026-11-10-120000.ips"))
        #expect(!CrashReports.isAppQuit("Cra Helper (GPU)-2026-11-10-120000.ips"))
    }

    private func fixture() throws -> String {
        let url = try #require(Bundle.module.url(forResource: "Cra-2026-11-10-120000", withExtension: "ips", subdirectory: "Fixtures/Sharing"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test func aCrashReportLeavesWithoutAnythingThatIdentifiesTheMacOrUser() throws {
        let id = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
        let data = try #require(CrashReports.reduce(ips: try fixture(), id: id, home: "/Users/someone"))
        let text = String(decoding: data, as: UTF8.self)
        for marker in ["CRASH-REPORTER-KEY-MARKER", "SLEEP-WAKE-MARKER", "BOOT-SESSION-MARKER", "INCIDENT-ID-MARKER",
                       "VENDOR-ID-MARKER", "ROLLOUT-MARKER", "secretSelector", "someone", "secret.db", "inbox", "q=secret",
                       "\"userID\"", "\"path\"", "procPath", "parentProc", "responsibleProc", "threadState", "TEAMID"] {
            #expect(!text.contains(marker), "still holds \(marker)")
        }
    }

    @Test func aCrashReportKeepsWhatFindsTheBug() throws {
        let id = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
        let data = try #require(CrashReports.reduce(ips: try fixture(), id: id, home: "/Users/someone"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["id"] as? String == id.uuidString)
        let header = try #require(json["header"] as? [String: Any])
        #expect(header["app_version"] as? String == "0.1.38")
        #expect(header["os_version"] as? String == "macOS 26.7.1 (25G241)")
        #expect(header["slice_uuid"] as? String == "11111111-2222-3333-4444-555555555555")
        let body = try #require(json["body"] as? [String: Any])
        #expect((body["exception"] as? [String: Any])?["type"] as? String == "EXC_BAD_ACCESS")
        #expect(body["faultingThread"] as? Int == 0)
        let threads = try #require(body["threads"] as? [[String: Any]])
        #expect(threads.count == 2)
        #expect(((threads[0]["frames"] as? [[String: Any]])?.first?["symbol"]) as? String == "CraBrowser::Close()")
        let images = try #require(body["usedImages"] as? [[String: Any]])
        #expect(images.map { $0["name"] as? String } == ["Chromium Embedded Framework", "Cra", "libsystem_kernel.dylib"])
        #expect(images[0]["uuid"] as? String == "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")
        // The app's own message keeps the site, not the page, and the home folder becomes ~.
        let asi = try #require((body["asi"] as? [String: [String]])?["Cra"]?.first)
        #expect(asi == "loading https://mail.example.com/… from ~/Desktop")
    }

    /// A report from another user's home (or a home Cra was started with, CFFIXED_USER_HOME) still
    /// names no user: crabrowser.app refuses any report with /Users/ in it.
    @Test func anyUsersFolderIsCut() throws {
        let data = try #require(CrashReports.reduce(ips: try fixture(), id: UUID(), home: "/private/tmp/elsewhere"))
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("/Users/"))
        #expect(!text.contains("someone"))
        #expect(text.contains("from ~/Desktop"))
    }

    // The fixture's Cra started at 11:50:00 and crashed at 12:00:00, +0100.
    private static let crashedAt = ISO8601DateFormatter().date(from: "2026-11-10T11:00:00Z")!

    private func blackBox(started: TimeInterval = -599, written: TimeInterval = -41, processes: [PerfProcessGroup]? = nil) throws -> CrashMemory.Session {
        let groups = processes ?? [
            PerfProcessGroup(kind: .browser, count: 1, footprintBytes: 412 << 20),
            PerfProcessGroup(kind: .renderer, count: 9, footprintBytes: 1830 << 20),
            PerfProcessGroup(kind: .utility, count: 2, footprintBytes: 0, available: false),
            PerfProcessGroup(kind: .other, count: 1, footprintBytes: 77 << 20),
        ]
        let session = PerfSessionInfo(id: "SESSION-MARKER", launch: 7, startedAt: Self.crashedAt.addingTimeInterval(started), uptimeSeconds: 1,
                                      craVersion: "1.0.8", chromiumVersion: "159", onboarding: false, firstLaunchAt: nil, previous: nil, writesFiles: true)
        var report = PerfState().report(generatedAt: Self.crashedAt.addingTimeInterval(written), session: session, selfCost: PerfSelfCost())
        report.processes = groups
        return try #require(CrashMemory.Session.read(try PerfReport.encoder(pretty: false).encode(report)))
    }

    private func memorySent(_ last: CrashMemory.Session?, ips: String? = nil, thisLaunch: TimeInterval = 60) throws -> [String: Int]? {
        let data = try #require(CrashReports.reduce(ips: try ips ?? fixture(), id: UUID(), home: "/Users/someone", last: last,
                                                    thisLaunch: Self.crashedAt.addingTimeInterval(thisLaunch)))
        #expect(!String(decoding: data, as: UTF8.self).contains("SESSION-MARKER"))
        let body = try #require((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["body"] as? [String: Any])
        return body["craMemory"] as? [String: Int]
    }

    @Test func aCrashReportSaysHowMuchMemoryCraUsed() throws {
        #expect(try memorySent(blackBox()) == ["craMB": 412, "pagesMB": 1830, "secondsBefore": 41])
        let all = [PerfProcessKind.browser, .renderer, .gpu, .utility].map { PerfProcessGroup(kind: $0, footprintBytes: 5 << 20) }
        #expect(try memorySent(blackBox(processes: all)) == ["craMB": 5, "pagesMB": 5, "gpuMB": 5, "utilityMB": 5, "secondsBefore": 41])
    }

    /// No numbers rather than another session's.
    @Test func memoryOfAnotherSessionIsNotSent() throws {
        #expect(try memorySent(nil) == nil)
        #expect(try memorySent(blackBox(started: -4000)) == nil, "an earlier session's file")
        #expect(try memorySent(blackBox(started: 5, written: 60)) == nil, "a later session's file")
        #expect(try memorySent(blackBox(written: 30)) == nil, "written after the crash")
        #expect(try memorySent(blackBox(processes: [])) == nil, "nothing measured")
        #expect(CrashMemory.Session.read(Data("{}".utf8)) == nil)
    }

    /// A helper starts long after Cra does, so only the time of its crash says which session it was in.
    @Test func aHelpersCrashTakesTheSessionItWasIn() throws {
        let helper = try fixture().replacingOccurrences(of: #""procName" : "Cra""#, with: #""procName" : "Cra Helper (Renderer)""#)
        #expect(helper != (try fixture()))
        #expect(try memorySent(blackBox(started: -4000), ips: helper)?["craMB"] == 412)
        #expect(try memorySent(blackBox(started: -4000), ips: helper, thisLaunch: -10) == nil, "it crashed after this Cra started")
    }

    @Test func notACrashReportIsNothing() {
        #expect(CrashReports.reduce(ips: "hello", id: UUID(), home: "/Users/someone") == nil)
        #expect(CrashReports.reduce(ips: "{}\nnot json", id: UUID(), home: "/Users/someone") == nil)
    }

    @Test func aHugeReportKeepsOnlyTheCrashedThread() throws {
        var ips = try fixture()
        let filler = String(repeating: "x", count: 2000)
        let many = (0..<400).map { #"{"id":\#($0),"name":"\#(filler)","frames":[]}"# }.joined(separator: ",")
        ips = ips.replacingOccurrences(of: #"    {"id" : 7002"#, with: "    \(many),\n    {\"id\" : 7002")
        let data = try #require(CrashReports.reduce(ips: ips, id: UUID(), home: "/Users/someone"))
        #expect(data.count <= CrashReports.maxBytes)
        let body = try #require((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["body"] as? [String: Any])
        let threads = try #require(body["threads"] as? [[String: Any]])
        #expect(threads.count == 1)
        #expect(threads[0]["triggered"] as? Bool == true)
    }
}

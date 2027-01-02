import Foundation

/// Arc's Live Calendar for a Google Calendar favorite (Arc 1.172.1, Victor's signed-in Arc, 8 Nov
/// 2026): hovering the tile shows today as a timeline card, the tile counts down to the next
/// meeting, and a link to join it shows shortly before it starts. Arc reads the calendar with a
/// hidden page (its LiveCalendarClient); in 1.172.1 that page no longer reads and Arc says
/// "Failed to update", so Cra reads the events the way Google's own Calendar embed does: a hidden
/// `calendar.google.com/calendar/u/<n>/embed` page asks the Calendar API through the page's own
/// signed-in client (`gapi.client`) for the primary calendar. Nothing leaves the Mac but that
/// request to Google, made by the space's own sign-in.
public enum CalendarPreview {
    public struct Event: Equatable, Sendable {
        public var title: String
        public var start: Date
        public var end: Date
        public var allDay: Bool
        /// The video call to join (Meet, Zoom, Teams…), when the event has one.
        public var meetingURL: String?
        /// The event in Google Calendar.
        public var link: String?

        public init(title: String, start: Date, end: Date, allDay: Bool = false, meetingURL: String? = nil, link: String? = nil) {
            (self.title, self.start, self.end, self.allDay, self.meetingURL, self.link) = (title, start, end, allDay, meetingURL, link)
        }

        /// An all-day event, or a timed one of 24 hours or more, which Google Calendar's own views put with them: a
        /// reminder that runs for days, never a meeting that is on now (#2819).
        var runsAllDay: Bool { allDay || end.timeIntervalSince(start) >= 86400 }
    }

    public enum Fetch: Equatable, Sendable {
        case events([Event])
        /// The calendar answered that nobody is signed in (Arc's CalendarPreviewLoginView).
        case signedOut
        case failed
    }

    // MARK: The favorite

    private static func calendarURL(_ url: String) -> URL? {
        guard let u = URL(string: url), u.host?.lowercased() == "calendar.google.com" else { return nil }
        return u
    }

    public static func isCalendar(_ url: String) -> Bool {
        calendarURL(url) != nil
    }

    /// The hidden page for the favorite's account (u/0 unless the favorite names another).
    public static func embedURL(for favorite: String) -> String? {
        guard let u = calendarURL(favorite) else { return nil }
        let parts = u.path.split(separator: "/")
        let raw = parts.firstIndex(of: "u").flatMap { parts.indices.contains($0 + 1) ? parts[$0 + 1] : nil }
        let account = raw.flatMap { !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } ? String($0) : nil } ?? "0"
        return "https://calendar.google.com/calendar/u/\(account)/embed"
    }

    /// Arc's ＋ on the card: a new event in the favorite's account.
    public static func newEventURL(for favorite: String) -> String? {
        guard let embed = embedURL(for: favorite), embed.hasSuffix("/embed") else { return nil }
        return String(embed.dropLast("/embed".count)) + "/r/eventedit"
    }

    // MARK: Reading

    /// Run in the hidden embed page (awaits a promise, returns a JSON string): today and tomorrow
    /// of the primary calendar, once the page's client is ready. A signed-out profile ends up on Google's
    /// sign-in page, which never loads that client: it answers 401 instead of waiting 15 s for one.
    public static func fetchScript(from: Date, to: Date) -> String {
        let iso = ISO8601DateFormatter()
        return """
            new Promise(done => {
              const started = Date.now();
              if (location.hostname === 'accounts.google.com') { done(JSON.stringify({error: 'status', status: 401})); return; }
              const ask = () => {
                const c = window.gapi && gapi.client && gapi.client.request;
                if (!c) { if (Date.now() - started > 15000) done(JSON.stringify({error: 'no client'})); else setTimeout(ask, 100); return; }
                gapi.client.request({path: 'https://clients6.google.com/calendar/v3/calendars/primary/events',
                  params: {singleEvents: true, orderBy: 'startTime', maxResults: 100, timeMin: '\(iso.string(from: from))', timeMax: '\(iso.string(from: to))'}})
                  .then(r => done(JSON.stringify({items: r.result.items || []})),
                        e => done(JSON.stringify({error: 'status', status: (e && e.status) || 0})));
              };
              ask();
            })
            """
    }

    /// The script's answer. 401/403 mean the space isn't signed in to Google.
    public static func parse(_ json: String) -> Fetch {
        guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { return .failed }
        if object["error"] != nil {
            let status = object["status"] as? Int ?? 0
            return status == 401 || status == 403 ? .signedOut : .failed
        }
        guard let items = object["items"] as? [[String: Any]] else { return .failed }
        return .events(items.compactMap(event))
    }

    private static func event(_ item: [String: Any]) -> Event? {
        if item["status"] as? String == "cancelled" { return nil }
        // Declined invitations stay off the card, as in Google Calendar's own day view.
        if let people = item["attendees"] as? [[String: Any]],
           people.contains(where: { $0["self"] as? Bool == true && $0["responseStatus"] as? String == "declined" }) { return nil }
        guard let start = item["start"] as? [String: Any], let end = item["end"] as? [String: Any] else { return nil }
        let allDay = start["date"] != nil
        guard let s = time(start), let e = time(end) else { return nil }
        return Event(title: (item["summary"] as? String) ?? L10n.tr("(No title)"), start: s, end: max(e, s), allDay: allDay,
                     meetingURL: meetingURL(in: item), link: item["htmlLink"] as? String)
    }

    private static func time(_ field: [String: Any]) -> Date? {
        if let s = field["dateTime"] as? String {
            let f = ISO8601DateFormatter()
            if let d = f.date(from: s) { return d }
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return f.date(from: s)
        }
        if let s = field["date"] as? String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            return f.date(from: s)
        }
        return nil
    }

    /// The call: the event's Meet link, its conference's video entry, else a known meeting
    /// address in its location or notes.
    static func meetingURL(in item: [String: Any]) -> String? {
        if let meet = item["hangoutLink"] as? String { return meet }
        if let points = (item["conferenceData"] as? [String: Any])?["entryPoints"] as? [[String: Any]],
           let video = points.first(where: { $0["entryPointType"] as? String == "video" })?["uri"] as? String { return video }
        if let location = item["location"] as? String, let url = meetingAddress(in: location) { return url }
        guard let notes = item["description"] as? String else { return nil }
        // An address or email in angle brackets alone is still plain text. Look for a link, break or closing tag.
        let tag = #"<(?:a\s[^<>]*|br\s*/?|/[a-z][a-z0-9-]*\s*)>"#
        guard notes.contains("<"), notes.range(of: tag, options: [.regularExpression, .caseInsensitive]) != nil
        else { return meetingAddress(in: notes) }
        // Keep the detector from including a closing tag in the address. Decode query separators once (#3291).
        let text = notes.replacingOccurrences(of: #"[<>]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"&(?:amp|AMP|#0*38|#[xX]0*26);"#, with: "&", options: .regularExpression)
        return meetingAddress(in: text)
    }

    private static let meetingHosts = ["meet.google.com", "zoom.us", "teams.microsoft.com", "teams.live.com", "whereby.com", "webex.com", "around.co"]

    static func meetingAddress(in text: String) -> String? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let url = match.url, let host = url.host?.lowercased(), url.scheme?.hasPrefix("http") == true else { continue }
            if meetingHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return url.absoluteString }
        }
        return nil
    }

    // MARK: The card

    /// Arc's hour labels ("8 AM", "12 PM"), in English whatever the Mac's clock says.
    public static func hourLabel(_ hour: Int) -> String {
        let h = hour % 12 == 0 ? 12 : hour % 12
        return "\(h) \(hour % 24 < 12 ? "AM" : "PM")"
    }

    /// Where the card scrolls to: the current hour's line 13 pt under the top, as in Arc.
    public static func initialScroll(now: Date, calendar: Calendar = .current, hourHeight: CGFloat) -> CGFloat {
        let hour = calendar.component(.hour, from: now)
        return max(0, CGFloat(hour) * hourHeight - 13)
    }

    /// How far down `day`'s timeline `date` is, in hour rows: by the clock, so an event stays at its label on the days the
    /// clocks change, which last 23 or 25 hours under the same 24 rows (GitHub #3231). 0 before the day, 24 after it.
    public static func rows(to date: Date, day: Date, calendar: Calendar = .current) -> CGFloat {
        let start = calendar.startOfDay(for: day)
        guard date > start else { return 0 }
        guard let end = calendar.date(byAdding: .day, value: 1, to: start), date < end else { return 24 }
        let clock = calendar.dateComponents([.hour, .minute, .second], from: date)
        return CGFloat(clock.hour ?? 0) + CGFloat((clock.minute ?? 0) * 60 + (clock.second ?? 0)) / 3600
    }

    /// A timed event on the day's timeline: points from the top of midnight, its width share and
    /// column (Arc's CalendarLayout: events that overlap share the row side by side).
    public struct Placement: Equatable, Sendable {
        public var event: Event
        public var top: CGFloat
        public var height: CGFloat
        public var column: Int
        public var columns: Int
    }

    public static func layout(_ events: [Event], day: Date, calendar: Calendar = .current, hourHeight: CGFloat, minHeight: CGFloat = 18) -> [Placement] {
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }
        let timed = events.filter { !$0.allDay && $0.end > dayStart && $0.start < dayEnd }
            .sorted { ($0.start, $1.end) < ($1.start, $0.end) }
        func y(_ d: Date) -> CGFloat { rows(to: d, day: day, calendar: calendar) * hourHeight }

        var out: [Placement] = []
        var group: [Placement] = []
        var groupEnd: CGFloat = -1
        var columnEnds: [CGFloat] = []
        func close() {
            let n = columnEnds.count
            out += group.map { var p = $0; p.columns = n; return p }
            group = []; columnEnds = []
        }
        for e in timed {
            let top = y(e.start), height = max(minHeight, y(e.end) - top)
            if top >= groupEnd { close() }
            let column = columnEnds.firstIndex { $0 <= top } ?? columnEnds.count
            if column == columnEnds.count { columnEnds.append(top + height) } else { columnEnds[column] = top + height }
            group.append(Placement(event: e, top: top, height: height, column: column, columns: 1))
            groupEnd = max(groupEnd, top + height)
        }
        close()
        return out
    }

    // MARK: Meetings

    /// Arc's Show Next Meeting Link (Never, On Start, Two Minutes Before (its default), Five, Ten).
    public enum LinkTiming: String, Codable, CaseIterable, Sendable {
        case never, onStart, twoMinutes, fiveMinutes, tenMinutes

        public var title: String {
            switch self {
            case .never: return L10n.tr("Never")
            case .onStart: return L10n.tr("On Start")
            case .twoMinutes: return L10n.tr("Two Minutes Before")
            case .fiveMinutes: return L10n.tr("Five Minutes Before")
            case .tenMinutes: return L10n.tr("Ten Minutes Before")
            }
        }

        public var lead: TimeInterval? {
            switch self {
            case .never: return nil
            case .onStart: return 0
            case .twoMinutes: return 120
            case .fiveMinutes: return 300
            case .tenMinutes: return 600
            }
        }
    }

    /// The meeting whose link shows now: the soonest call that starts within the lead time and
    /// hasn't ended, skipping ones the person dismissed.
    public static func meetingToJoin(in events: [Event], now: Date, timing: LinkTiming, dismissed: Set<String> = []) -> Event? {
        guard let lead = timing.lead else { return nil }
        return events.filter { $0.meetingURL != nil && !$0.runsAllDay && !dismissed.contains(key($0)) }
            .filter { now.isAtOrAfter($0.start.addingTimeInterval(-lead)) && now < $0.end }
            .min { $0.start < $1.start }
    }

    /// For the Join command: the call that is on now, else the next one today. An event that runs for days gives its
    /// call only when there is no other.
    public static func nextCall(in events: [Event], now: Date, calendar: Calendar = .current) -> Event? {
        let timed = events.filter { !$0.allDay }
        return call(in: timed.filter { !$0.runsAllDay }, now: now, calendar: calendar)
            ?? call(in: timed.filter(\.runsAllDay), now: now, calendar: calendar)
    }

    private static func call(in events: [Event], now: Date, calendar: Calendar) -> Event? {
        let calls = events.filter { $0.meetingURL != nil && $0.end > now }
        if let current = calls.filter({ $0.start.isAtOrBefore(now) }).min(by: { $0.start < $1.start }) { return current }
        return calls.filter { calendar.isDate($0.start, inSameDayAs: now) }.min { $0.start < $1.start }
    }

    /// Show Time to Next Meeting, as Arc wrote it under the tile's icon ("in 2m", then "6m ago" while the call runs: The
    /// Verge's captures of Arc 1.47, 14 June 2024, #3093): the next timed event within the hour, nil when none is near.
    /// Arc's captures show no call older than minutes: from an hour on it reads in hours.
    public static func timeToNext(in events: [Event], now: Date) -> String? {
        let timed = events.filter { !$0.runsAllDay && $0.end > now }
        if let on = timed.filter({ $0.start.isAtOrBefore(now) && $0.meetingURL != nil }).max(by: { $0.start < $1.start }) {
            let minutes = Int(now.timeIntervalSince(on.start) / 60)
            if minutes < 1 { return L10n.tr("Now") }
            return minutes < 60 ? L10n.tr("\(minutes)m ago") : L10n.tr("\(minutes / 60)h ago")
        }
        guard let next = timed.filter({ $0.start > now }).min(by: { $0.start < $1.start }) else { return nil }
        let minutes = Int(ceil(next.start.timeIntervalSince(now) / 60))
        return minutes <= 60 ? L10n.tr("in \(minutes)m") : nil
    }

    /// Where the countdown and the icon go on a favorite's tile. Arc's 47 pt tile (same captures) lifts the icon's middle
    /// to 15.5 pt and centres the words 35.5 pt down, in a pill 15.5 pt tall. Nil on a tile too small for both, which
    /// keeps the icon where it is and shows no countdown.
    public struct TileCountdown: Equatable, Sendable {
    /// The pill's fill: the sidebar's ink at this strength (measured on Arc's "in 2m").
    public static let fill: CGFloat = 0.08
        /// The icon's middle and the pill, from the tile's top.
        public var iconMidY: CGFloat
        public var pill: CGRect

        public init?(tile: CGSize, icon: CGFloat, text: CGSize) {
            let pillHeight = max(15.5, text.height + 3)
            let width = min(text.width + 10, tile.width - 4)
            // Icon, 4 pt, pill, with at least 2 pt over and under them.
            guard text.width <= width, icon + 4 + pillHeight + 4 <= tile.height else { return nil }
            // Arc leaves twice as much over the icon as under the words.
            let top = (tile.height - (icon + 4 + pillHeight)) * 2 / 3
            iconMidY = top + icon / 2
            pill = CGRect(x: (tile.width - width) / 2, y: top + icon + 4, width: width, height: pillHeight)
        }
    }

    /// The meeting's row under the favorites (Arc's LiveCalendarItemView): an emoji the title begins with takes the icon's
    /// place and leaves the title, as Arc's "🎙️ Podcast recording" did; any other meeting gets a camera (nil).
    public static func rowTitle(_ event: Event) -> (emoji: String?, title: String) {
        let title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = title.first, let scalar = first.unicodeScalars.first else { return (nil, title) }
        // A pictograph often comes without its variation selector ("\u{1F399}"), and is drawn as an emoji all the same;
        // a digit or © is one only with it.
        let kind = scalar.properties
        guard kind.isEmojiPresentation || (kind.isEmoji && (scalar.value >= 0x1F000 || first.unicodeScalars.count > 1))
        else { return (nil, title) }
        let rest = title.dropFirst().trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? (nil, title) : (String(first), rest)
    }

    /// Identifies a call for dismissal: where it is held, and its start, as a repeated call keeps its address. Two calls can
    /// share a title and start (#3290). Not the event's link: one call on two accounts' calendars has a link on each.
    public static func key(_ e: Event) -> String { "\(e.meetingURL ?? e.title)|\(e.start.timeIntervalSince1970)" }

    /// "9:10 – 9:30" on the Mac's own 12- or 24-hour clock.
    public static func timeRange(_ e: Event, locale: Locale = L10n.dateLocale()) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.timeStyle = .short
        f.dateStyle = .none
        return "\(f.string(from: e.start)) – \(f.string(from: e.end))"
    }

    /// The gear menu's "Last fetch: …" line ("Just now", "5 min ago").
    public static func lastFetch(_ date: Date?, now: Date) -> String {
        guard let date else { return L10n.tr("Last fetch: Never") }
        let s = Int(now.timeIntervalSince(date))
        if s < 60 { return L10n.tr("Last fetch: Just now") }
        if s < 3600 { return L10n.tr("Last fetch: \(s / 60) min ago") }
        return L10n.tr("Last fetch: \(s / 3600) h ago")
    }

    // MARK: Polling

    /// How often Live Calendar polls while the user is at the Mac (5 minutes).
    public static let pollInterval: TimeInterval = 5 * 60
    /// Without keyboard or mouse input for this long, background calendar polling pauses so Cra
    /// doesn't keep spawning hidden Chromium renderers while the Mac is unattended.
    public static let idleThreshold: TimeInterval = 5 * 60

    /// Background polls wait for input and a main window on screen. On activation the window's
    /// visibility can lag behind; catch up at once, but still space out attempts after failures.
    public static func shouldPoll(secondsSinceInput: TimeInterval, lastAttempt: Date?, now: Date,
                                  windowSeen: Bool = true, force: Bool = false) -> Bool {
        guard force || (windowSeen && secondsSinceInput < idleThreshold) else { return false }
        guard let lastAttempt else { return true }
        return now.timeIntervalSince(lastAttempt) >= pollInterval
    }
}

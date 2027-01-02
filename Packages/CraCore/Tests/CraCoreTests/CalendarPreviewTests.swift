import CraCore
import Foundation
import JavaScriptCore
import Testing

/// Arc's Live Calendar on a Google Calendar favorite, read through the Calendar embed's client.
struct CalendarPreviewTests {
    static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// A signed-out profile's embed goes to Google's sign-in page: "Not signed in" at once, not "Failed to update" after
    /// 15 s. The embed itself keeps waiting for its client.
    @Test func aSignedOutPageAnswersWithoutWaitingForTheClient() throws {
        func answer(host: String) throws -> String? {
            let js = try #require(JSContext())
            js.evaluateScript("""
            var window = this, answer = null;
            var location = {hostname: '\(host)'};
            function setTimeout() {}
            """)
            js.evaluateScript(CalendarPreview.fetchScript(from: Self.at(0), to: Self.at(23)) + ".then(a => { answer = a })")
            #expect(js.exception == nil)
            return js.objectForKeyedSubscript("answer").flatMap { $0.isNull ? nil : $0.toString() }
        }
        #expect(CalendarPreview.parse(try #require(try answer(host: "accounts.google.com"))) == .signedOut)
        #expect(try answer(host: "calendar.google.com") == nil)
    }

    static func at(_ h: Int, _ m: Int = 0) -> Date {
        utc.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: h, minute: m))!
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3291"))
    func joinReadsTheAddressOfALinkInAnHTMLDescription() {
        let address = "https://us02web.zoom.us/j/123?from=calendar&pwd=abc"
        let literal = "https://zoom.us/j/123?one=1&amp;two=2"
        let times = #""start":{"dateTime":"2027-01-01T09:00:00Z"},"end":{"dateTime":"2027-01-01T09:15:00Z"}"#
        let json = """
        {"items":[
        {\(times),"description":"<a href='https://us02web.zoom.us/j/123?from=calendar&amp;pwd=abc'>Join</a>"},
        {\(times),"description":"<a href='https://us02web.zoom.us/j/123?from=calendar&#38;pwd=abc'>Join</a>"},
        {\(times),"description":"<a href='https://us02web.zoom.us/j/123?from=calendar&#x26;pwd=abc'>Join</a>"},
        {\(times),"location":"\(literal)"},{\(times),"description":"\(literal)"},
        {\(times),"description":"<a href='https://zoom.us/j/123?one=1&amp;amp;two=2'>Join</a>"},
        {\(times),"description":"Join <\(literal)>"},
        {\(times),"description":"Ask <host@example.org> about \(literal)"},
        {\(times),"description":"<div>https://us02web.zoom.us/j/123?from=calendar&amp;pwd=abc</div>"}
        ]}
        """
        guard case let .events(events) = CalendarPreview.parse(json) else {
            Issue.record("Expected a calendar response")
            return
        }
        #expect(events.compactMap(\.meetingURL) == [address, address, address, literal, literal, literal, literal, literal, address])
    }

    /// Zoom's invitation puts a line break right after the address: it went into the password, and Join opened a broken link.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3291"), arguments: ["<br>", "<br/>", "<BR />"])
    func aLineBreakEndsTheAddressOfACall(lineBreak: String) {
        let json = """
        {"items":[{"start":{"dateTime":"2027-01-01T09:00:00Z"},"end":{"dateTime":"2027-01-01T09:15:00Z"},
        "description":"Join Zoom Meeting\(lineBreak)https://us02web.zoom.us/j/123?pwd=a.1\(lineBreak)\(lineBreak)Meeting ID: 123"}]}
        """
        guard case let .events(events) = CalendarPreview.parse(json) else {
            Issue.record("Expected a calendar response")
            return
        }
        #expect(events.map(\.meetingURL) == ["https://us02web.zoom.us/j/123?pwd=a.1"])
    }

    /// The answer Google gave the embed's client on 8 Nov 2026 (one Meet event), trimmed.
    static let answer = """
    {"items":[{"summary":"Cra preview test","start":{"dateTime":"2026-11-08T09:10:00+01:00"},"end":{"dateTime":"2026-11-08T09:30:00+01:00"},
    "hangoutLink":"https://meet.google.com/ope-ucwb-mfe","conferenceData":{"entryPoints":[{"entryPointType":"video","uri":"https://meet.google.com/ope-ucwb-mfe"}]},
    "htmlLink":"https://www.google.com/calendar/event?eid=abc"},
    {"summary":"Holiday","start":{"date":"2026-11-09"},"end":{"date":"2026-11-10"}},
    {"summary":"Declined","start":{"dateTime":"2026-11-08T12:00:00Z"},"end":{"dateTime":"2026-11-08T13:00:00Z"},"attendees":[{"self":true,"responseStatus":"declined"}]},
    {"status":"cancelled","summary":"Gone","start":{"dateTime":"2026-11-08T12:00:00Z"},"end":{"dateTime":"2026-11-08T13:00:00Z"}},
    {"summary":"Zoom sync","location":"https://us02web.zoom.us/j/123?pwd=x","start":{"dateTime":"2026-11-08T14:00:00Z"},"end":{"dateTime":"2026-11-08T14:30:00Z"}},
    {"start":{"dateTime":"2026-11-08T15:00:00Z"},"end":{"dateTime":"2026-11-08T15:15:00Z"},"description":"no call here, see https://example.com"}]}
    """

    @Test func readsTheEventsAndTheirCalls() throws {
        guard case .events(let events) = CalendarPreview.parse(Self.answer) else { Issue.record("no events"); return }
        #expect(events.map(\.title) == ["Cra preview test", "Holiday", "Zoom sync", "(No title)"])
        let meet = try #require(events.first)
        #expect(meet.start == Self.at(8, 10))
        #expect(meet.end == Self.at(8, 30))
        #expect(meet.meetingURL == "https://meet.google.com/ope-ucwb-mfe")
        #expect(meet.link == "https://www.google.com/calendar/event?eid=abc")
        #expect(events[1].allDay)
        #expect(events[2].meetingURL == "https://us02web.zoom.us/j/123?pwd=x")
        #expect(events[3].meetingURL == nil)
    }

    @Test func aSignedOutCalendarAsksToSignIn() {
        #expect(CalendarPreview.parse(#"{"error":"status","status":401}"#) == .signedOut)
        #expect(CalendarPreview.parse(#"{"error":"no client"}"#) == .failed)
        #expect(CalendarPreview.parse("not json") == .failed)
    }

    @Test(arguments: [("https://calendar.google.com/calendar/u/0/r", "https://calendar.google.com/calendar/u/0/embed"),
                      ("https://calendar.google.com/calendar/u/2/r/week", "https://calendar.google.com/calendar/u/2/embed"),
                      ("https://calendar.google.com/", "https://calendar.google.com/calendar/u/0/embed")])
    func theHiddenPageOfTheFavoritesAccount(favorite: String, embed: String) {
        #expect(CalendarPreview.embedURL(for: favorite) == embed)
        #expect(CalendarPreview.isCalendar(favorite))
    }

    @Test func otherSitesAreNoCalendar() {
        #expect(CalendarPreview.embedURL(for: "https://mail.google.com/mail/u/0/") == nil)
        #expect(!CalendarPreview.isCalendar("https://example.com/calendar"))
        #expect(CalendarPreview.newEventURL(for: "https://calendar.google.com/calendar/u/1/r") == "https://calendar.google.com/calendar/u/1/r/eventedit")
    }

    @Test func parsesFractionalISO8601Timestamps() throws {
        let json = """
        {"items":[
          {"summary":"Zero fraction","start":{"dateTime":"2026-11-08T09:00:00.000Z"},"end":{"dateTime":"2026-11-08T09:30:00.000Z"}},
          {"summary":"Offset fraction","start":{"dateTime":"2026-11-08T10:15:00.500+01:00"},"end":{"dateTime":"2026-11-08T10:45:00.500+01:00"}},
          {"summary":"Mixed end fraction","start":{"dateTime":"2026-11-08T11:00:00Z"},"end":{"dateTime":"2026-11-08T11:20:00.250Z"}},
          {"summary":"Mixed start fraction","start":{"dateTime":"2026-11-08T12:00:00.750Z"},"end":{"dateTime":"2026-11-08T12:30:00Z"}},
          {"summary":"Bad date","start":{"dateTime":"not-a-date"},"end":{"dateTime":"2026-11-08T13:00:00.000Z"}},
          {"summary":"Impossible hour","start":{"dateTime":"2026-11-08T25:00:00.000Z"},"end":{"dateTime":"2026-11-08T26:00:00.000Z"}}
        ]}
        """
        guard case .events(let events) = CalendarPreview.parse(json) else { Issue.record("no events"); return }
        #expect(events.map(\.title) == ["Zero fraction", "Offset fraction", "Mixed end fraction", "Mixed start fraction"])
        guard events.count == 4 else { return }
        #expect(events[0].start == Self.at(9, 0) && events[0].end == Self.at(9, 30))
        #expect(events[1].start == Self.at(9, 15).addingTimeInterval(0.5) && events[1].end == Self.at(9, 45).addingTimeInterval(0.5))
        #expect(events[2].start == Self.at(11, 0) && events[2].end == Self.at(11, 20).addingTimeInterval(0.25))
        #expect(events[3].start == Self.at(12, 0).addingTimeInterval(0.75) && events[3].end == Self.at(12, 30))
    }

    @Test(arguments: [
        ("https://CALENDAR.GOOGLE.COM/calendar/u/0/r", "0"),
        ("https://Calendar.Google.com/calendar/u/2/r", "2"),
        ("https://CALENDAR.GOOGLE.COM/", "0")
    ])
    func acceptsUppercaseAndMixedCaseHosts(favorite: String, account: String) {
        #expect(CalendarPreview.isCalendar(favorite))
        #expect(CalendarPreview.embedURL(for: favorite) == "https://calendar.google.com/calendar/u/\(account)/embed")
        #expect(CalendarPreview.newEventURL(for: favorite) == "https://calendar.google.com/calendar/u/\(account)/r/eventedit")
    }

    @Test(arguments: [
        ("https://calendar.google.com/calendar/u/embed/r", "0"),
        ("https://calendar.google.com/calendar/u/embed/embed", "0"),
        ("https://calendar.google.com/calendar/u/foo/r", "0"),
        ("https://calendar.google.com/calendar/u/1a/r", "0"),
        ("https://calendar.google.com/calendar/u/٢/r", "0"),
        ("https://calendar.google.com/calendar/u/", "0"),
        ("https://calendar.google.com/calendar/u/embed/u/2/r", "0"),
        ("https://calendar.google.com/calendar/u/0/r", "0"),
        ("https://calendar.google.com/calendar/u/12/r", "12")
    ])
    func requiresASCIIDigitsForAccountSegment(favorite: String, account: String) {
        #expect(CalendarPreview.embedURL(for: favorite) == "https://calendar.google.com/calendar/u/\(account)/embed")
        #expect(CalendarPreview.newEventURL(for: favorite) == "https://calendar.google.com/calendar/u/\(account)/r/eventedit")
    }

    /// Arc's labels on 8 Nov 2026 read "8 AM" … "12 PM" … "1 PM" on a Mac with a 24-hour clock.
    @Test func hourLabelsLikeArc() {
        #expect([0, 8, 11, 12, 13, 23].map(CalendarPreview.hourLabel) == ["12 AM", "8 AM", "11 AM", "12 PM", "1 PM", "11 PM"])
    }

    @Test func theCardOpensAtTheCurrentHour() {
        let morning = CalendarPreview.initialScroll(now: Self.at(8, 32), calendar: Self.utc, hourHeight: 42)
        let midnight = CalendarPreview.initialScroll(now: Self.at(0, 5), calendar: Self.utc, hourHeight: 42)
        #expect(morning == 323)
        #expect(midnight == 0)
    }

    @Test func overlappingEventsShareTheRow() {
        let a = CalendarPreview.Event(title: "A", start: Self.at(9), end: Self.at(10))
        let b = CalendarPreview.Event(title: "B", start: Self.at(9, 30), end: Self.at(11))
        let c = CalendarPreview.Event(title: "C", start: Self.at(10), end: Self.at(10, 30))
        let d = CalendarPreview.Event(title: "D", start: Self.at(13), end: Self.at(13, 5))
        let allDay = CalendarPreview.Event(title: "Holiday", start: Self.at(0), end: Self.at(23), allDay: true)
        let placed = CalendarPreview.layout([d, c, b, a, allDay], day: Self.at(12), calendar: Self.utc, hourHeight: 42)
        #expect(placed.map(\.event.title) == ["A", "B", "C", "D"])
        #expect(placed.map(\.column) == [0, 1, 0, 0])
        #expect(placed.map(\.columns) == [2, 2, 2, 1])
        #expect(placed[0].top == 9 * 42 && placed[0].height == 42)
        #expect(placed[3].height == 18, "a five-minute event keeps a readable height")
    }

    /// The days the clocks change in Los Angeles (asahasrabuddhe, #3231): a 3 PM event is at the 3 PM label, not an hour
    /// off, and so is the line for the time now.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3231"), arguments: [(2027, 3, 14), (2027, 11, 7), (2027, 6, 1)])
    func anEventStaysAtItsHourWhenTheClocksChange(year: Int, month: Int, day: Int) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        func at(_ hour: Int, _ minute: Int = 0) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
        }
        let early = CalendarPreview.Event(title: "Early", start: try at(0, 30), end: try at(1))
        let call = CalendarPreview.Event(title: "Call", start: try at(15), end: try at(16, 30))
        let late = CalendarPreview.Event(title: "Late", start: try at(23), end: try at(23).addingTimeInterval(7200))
        let placed = CalendarPreview.layout([late, call, early], day: try at(12), calendar: calendar, hourHeight: 42)
        #expect(placed.map(\.top) == [21, 15 * 42, 23 * 42])
        #expect(placed.map(\.height) == [21, 63, 42], "the last one ends with the day")
        #expect(CalendarPreview.rows(to: try at(15, 45), day: try at(12), calendar: calendar) == 15.75)
        let before = CalendarPreview.rows(to: try at(0).addingTimeInterval(-60), day: try at(12), calendar: calendar)
        #expect(before == 0)
    }

    static let meeting = CalendarPreview.Event(title: "Standup", start: at(9), end: at(9, 15), meetingURL: "https://meet.google.com/x")

    /// Arc's default is Two Minutes Before; the link stays until the meeting ends.
    @Test func theJoinLinkShowsAtTheChosenLead() {
        let events = [Self.meeting]
        #expect(CalendarPreview.meetingToJoin(in: events, now: Self.at(8, 57), timing: .twoMinutes) == nil)
        #expect(CalendarPreview.meetingToJoin(in: events, now: Self.at(8, 58), timing: .twoMinutes) == Self.meeting)
        #expect(CalendarPreview.meetingToJoin(in: events, now: Self.at(8, 55), timing: .fiveMinutes) == Self.meeting)
        #expect(CalendarPreview.meetingToJoin(in: events, now: Self.at(8, 59), timing: .onStart) == nil)
        #expect(CalendarPreview.meetingToJoin(in: events, now: Self.at(9, 14), timing: .onStart) == Self.meeting)
        #expect(CalendarPreview.meetingToJoin(in: events, now: Self.at(9, 15), timing: .tenMinutes) == nil)
        #expect(CalendarPreview.meetingToJoin(in: events, now: Self.at(9), timing: .never) == nil)
        #expect(CalendarPreview.meetingToJoin(in: events, now: Self.at(9), timing: .twoMinutes, dismissed: [CalendarPreview.key(Self.meeting)]) == nil)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3290"))
    func dismissingACallLeavesAnotherWithTheSameTitleAndStart() {
        var first = Self.meeting, second = Self.meeting
        first.link = "https://calendar.google.com/calendar/event?eid=first"
        second.link = "https://calendar.google.com/calendar/event?eid=second"
        second.meetingURL = "https://meet.google.com/another"
        let now = Self.at(9)
        #expect(CalendarPreview.meetingToJoin(in: [first, second], now: now, timing: .onStart,
                                             dismissed: [CalendarPreview.key(first)]) == second)
        var refreshed = first
        refreshed.title = "Renamed"
        #expect(CalendarPreview.key(refreshed) == CalendarPreview.key(first))
        var next = first
        next.start = Self.at(10)
        #expect(CalendarPreview.key(next) != CalendarPreview.key(first))
        first.link = nil
        second.link = nil
        #expect(CalendarPreview.key(first) != CalendarPreview.key(second))
    }

    /// Invited on a work and a private account, with a calendar favorite for each: one call, dismissed once.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3290"))
    func aCallOnTwoCalendarsIsDismissedOnBoth() {
        var work = Self.meeting, home = Self.meeting
        work.link = "https://www.google.com/calendar/event?eid=abc-work"
        home.link = "https://www.google.com/calendar/event?eid=abc-home"
        #expect(CalendarPreview.meetingToJoin(in: [home], now: Self.at(9), timing: .onStart, dismissed: [CalendarPreview.key(work)]) == nil)
    }

    @Test func theJoinCommandTakesTheCallOnNowElseTheNextToday() {
        let later = CalendarPreview.Event(title: "Review", start: Self.at(14), end: Self.at(15), meetingURL: "https://zoom.us/j/1")
        let tomorrow = CalendarPreview.Event(title: "Tomorrow", start: Self.at(9).addingTimeInterval(86400), end: Self.at(10).addingTimeInterval(86400), meetingURL: "https://zoom.us/j/2")
        #expect(CalendarPreview.nextCall(in: [later, Self.meeting], now: Self.at(9, 5), calendar: Self.utc) == Self.meeting)
        #expect(CalendarPreview.nextCall(in: [later, Self.meeting], now: Self.at(10), calendar: Self.utc) == later)
        #expect(CalendarPreview.nextCall(in: [tomorrow], now: Self.at(10), calendar: Self.utc) == nil)
    }

    @Test func theTileCountsDownToTheNextMeeting() {
        let lunch = CalendarPreview.Event(title: "Lunch", start: Self.at(12), end: Self.at(13))
        #expect(CalendarPreview.timeToNext(in: [Self.meeting, lunch], now: Self.at(8, 48)) == "in 12m")
        #expect(CalendarPreview.timeToNext(in: [Self.meeting, lunch], now: Self.at(9)) == "Now")
        #expect(CalendarPreview.timeToNext(in: [Self.meeting, lunch], now: Self.at(9, 5)) == "5m ago")
        #expect(CalendarPreview.timeToNext(in: [Self.meeting, lunch], now: Self.at(10)) == nil, "lunch is two hours away")
        #expect(CalendarPreview.timeToNext(in: [Self.meeting, lunch], now: Self.at(11, 0)) == "in 60m")
        // Of two calls that are on, the one that began last; a long one reads in hours.
        let link = "https://meet.google.com/abc-defg-hij"
        let long = CalendarPreview.Event(title: "Workshop", start: Self.at(6), end: Self.at(12), meetingURL: link)
        #expect(CalendarPreview.timeToNext(in: [long], now: Self.at(8, 10)) == "2h ago")
        #expect(CalendarPreview.timeToNext(in: [long, Self.meeting], now: Self.at(9, 5)) == "5m ago")
    }

    /// Arc's 47 pt tile: the icon's middle about 15.5 pt down, the words' about 35.5.
    @Test func theCountdownSitsUnderTheIcon() throws {
        let text = CGSize(width: 26, height: 12)
        let arc = try #require(CalendarPreview.TileCountdown(tile: CGSize(width: 72, height: 47), icon: 16, text: text))
        #expect(abs(arc.iconMidY - 15.5) <= 1.5)
        #expect(abs(arc.pill.midY - 35.5) <= 1.5)
        #expect(arc.pill.midX == 36)
        #expect(arc.pill.width == 36)
        #expect(arc.pill.maxY <= 45)
        // Too short or too narrow for both: the icon alone.
        #expect(CalendarPreview.TileCountdown(tile: CGSize(width: 72, height: 34), icon: 16, text: text) == nil)
        #expect(CalendarPreview.TileCountdown(tile: CGSize(width: 28, height: 47), icon: 16, text: text) == nil)
    }

    @Test func aMeetingsEmojiIsItsRowsIcon() {
        func row(_ title: String) -> [String?] {
            let r = CalendarPreview.rowTitle(CalendarPreview.Event(title: title, start: Self.at(9), end: Self.at(10)))
            return [r.emoji, r.title]
        }
        #expect(row("🎙️ Podcast recording") == ["🎙️", "Podcast recording"])
        #expect(row("\u{1F399} Podcast") == ["\u{1F399}", "Podcast"], "typed without its variation selector")
        #expect(row("© Rights") == [nil, "© Rights"])
        #expect(row("🇩🇰Dansk") == ["🇩🇰", "Dansk"])
        #expect(row(" Weekly sync ") == [nil, "Weekly sync"])
        #expect(row("1:1 Toni") == [nil, "1:1 Toni"])
        #expect(row("🎉") == [nil, "🎉"], "a title that is only an emoji stays the title")
    }

    /// A timed event of 24 hours or more is one of the all-day events in Google Calendar's own views: a reminder that
    /// runs for days (its start days ago, "09.00 – 10.00") was "Now" with a Join link on every one of them.
    @Test(.bug("https://github.com/crabrowser/cra/issues/2819"))
    func anEventThatRunsForDaysIsNoMeeting() {
        let link = "https://meet.google.com/abc-defg-hij"
        let days = CalendarPreview.Event(title: "Read the meter", start: Self.at(9).addingTimeInterval(-3 * 86400),
                                         end: Self.at(10).addingTimeInterval(86400), meetingURL: link)
        #expect(CalendarPreview.meetingToJoin(in: [days], now: Self.at(9), timing: .twoMinutes) == nil)
        #expect(CalendarPreview.timeToNext(in: [days], now: Self.at(9)) == nil)
        // Nor does it hide the day's own meetings, or take the Join command from them.
        #expect(CalendarPreview.meetingToJoin(in: [days, Self.meeting], now: Self.at(9), timing: .twoMinutes) == Self.meeting)
        #expect(CalendarPreview.timeToNext(in: [days, Self.meeting], now: Self.at(8, 48)) == "in 12m")
        #expect(CalendarPreview.nextCall(in: [days, Self.meeting], now: Self.at(9, 5), calendar: Self.utc) == Self.meeting)
        #expect(CalendarPreview.nextCall(in: [days, Self.meeting], now: Self.at(8), calendar: Self.utc) == Self.meeting)
        // Asked for by hand, its call still opens when there is no other.
        #expect(CalendarPreview.nextCall(in: [days], now: Self.at(9), calendar: Self.utc) == days)
        // It starts within the hour: still no countdown and no link, as for an all-day event.
        let starting = CalendarPreview.Event(title: "Fair", start: Self.at(9), end: Self.at(9).addingTimeInterval(86400), meetingURL: link)
        #expect(CalendarPreview.timeToNext(in: [starting], now: Self.at(8, 48)) == nil)
        #expect(CalendarPreview.meetingToJoin(in: [starting], now: Self.at(9), timing: .twoMinutes) == nil)
        // A call over midnight is a meeting until it ends.
        let night = CalendarPreview.Event(title: "Launch", start: Self.at(0).addingTimeInterval(-2 * 3600), end: Self.at(2), meetingURL: link)
        #expect(CalendarPreview.meetingToJoin(in: [night], now: Self.at(1), timing: .twoMinutes) == night)
        #expect(CalendarPreview.timeToNext(in: [night], now: Self.at(1)) == "3h ago")
    }

    @Test func theGearMenusLastFetch() {
        #expect(CalendarPreview.lastFetch(Self.at(9), now: Self.at(9, 0)) == "Last fetch: Just now")
        #expect(CalendarPreview.lastFetch(Self.at(9), now: Self.at(9, 5)) == "Last fetch: 5 min ago")
        #expect(CalendarPreview.lastFetch(nil, now: Self.at(9)) == "Last fetch: Never")
    }

    @Test func theScriptAsksForThePrimaryCalendar() {
        let js = CalendarPreview.fetchScript(from: Self.at(0), to: Self.at(23))
        #expect(js.contains("calendars/primary/events"))
        #expect(js.contains("2026-11-08T00:00:00Z"))
    }

    @Test func backgroundPollingSkipsWhileIdleAndCatchesUpOnReturn() {
        let t0 = Self.at(9, 0)
        // First poll while active runs immediately.
        #expect(CalendarPreview.shouldPoll(secondsSinceInput: 10, lastAttempt: nil, now: t0))
        // Too soon after the last attempt stays quiet even while active.
        #expect(!CalendarPreview.shouldPoll(secondsSinceInput: 10, lastAttempt: t0, now: Self.at(9, 4)))
        // At 5 minutes while active, polls again.
        #expect(CalendarPreview.shouldPoll(secondsSinceInput: 10, lastAttempt: t0, now: Self.at(9, 5)))
        // Once idle reaches the threshold, polling pauses even when overdue or never fetched.
        #expect(!CalendarPreview.shouldPoll(secondsSinceInput: CalendarPreview.idleThreshold, lastAttempt: t0, now: Self.at(12, 0)))
        #expect(!CalendarPreview.shouldPoll(secondsSinceInput: 3600, lastAttempt: nil, now: Self.at(12, 0)))
        // As soon as input resumes after an idle stretch, the overdue poll catches up right away.
        #expect(CalendarPreview.shouldPoll(secondsSinceInput: 1, lastAttempt: t0, now: Self.at(12, 0)))
    }

    @Test func activationCatchesUpBeforeVisibilityButRespectsThePollInterval() {
        let now = Self.at(10), old = Self.at(9, 55), recent = Self.at(9, 58)
        #expect(!CalendarPreview.shouldPoll(secondsSinceInput: 1, lastAttempt: old, now: now, windowSeen: false))
        #expect(!CalendarPreview.shouldPoll(secondsSinceInput: 1, lastAttempt: nil, now: now, windowSeen: false))
        #expect(CalendarPreview.shouldPoll(secondsSinceInput: 999, lastAttempt: old, now: now, windowSeen: false, force: true))
        #expect(!CalendarPreview.shouldPoll(secondsSinceInput: 0, lastAttempt: recent, now: now, windowSeen: false, force: true))
    }
}

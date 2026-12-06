import Foundation

/// The words Settings ▸ Max ▸ Notify Me puts on a watched page's row. `now` comes from the caller so the line is a
/// function of the watch alone and tests don't wait for a clock.
public enum PageWatchStatus {
    /// What the page is watched for: the person's sentence, or "Any change".
    public static func lookFor(_ watch: PageWatch) -> String {
        watch.watchesAnyChange ? "Any change" : watch.lookFor
    }

    /// The name the row goes by: the page's title, or its host when it had none.
    public static func name(_ watch: PageWatch) -> String {
        if !watch.title.isEmpty { return watch.title }
        return URL(string: watch.url)?.host(percentEncoded: false) ?? watch.url
    }

    /// The result of the last check, as a line: "Checked 2 hours ago: no change", "Matched yesterday: $89.00,
    /// was $99.00", "Matched today: In stock - ships within 24 hours", "Changed 3 hours ago, not what you asked for",
    /// "Couldn't load the page 5 minutes ago", "The page asked to sign in 2 hours ago", "Not checked yet".
    public static func line(for watch: PageWatch, now: Date, locale: Locale = Locale(identifier: "en_US"),
                            localize: (String) -> String = { $0 }) -> String {
        guard let checked = watch.lastCheckedAt else { return localize("Not checked yet") }
        guard let event = watch.lastEvent else {
            // The first look at a page records no event: it is the baseline later checks are set against.
            return String(format: localize("Checked %1$@: now watching"), age(checked, now: now, locale: locale, localize: localize))
        }
        let when = age(event.checkedAt, now: now, locale: locale, localize: localize)
        switch event.outcome {
        case .unchanged:
            return String(format: localize("Checked %1$@: no change"), when)
        case .matched:
            let summary = event.summary.map(PageWatch.oneLine) ?? ""
            return summary.isEmpty ? String(format: localize("Matched %1$@"), when) : String(format: localize("Matched %1$@: %2$@"), when, summary)
        case .changed:
            // Watching for any change, a change that isn't a match was only noise (a date, a rotating teaser).
            return watch.watchesAnyChange ? String(format: localize("Changed %1$@, only in small details"), when) : String(format: localize("Changed %1$@, not what you asked for"), when)
        case .failed:
            return "\(localize(failure(event.reason))) \(when)"
        }
    }

    /// A failed check in words, to go before when it was.
    static func failure(_ reason: PageWatchFailure?) -> String {
        switch reason {
        case .load, nil: "Couldn't load the page"
        case .signIn: "The page asked to sign in"
        case .errorStatus: "The page answered with an error"
        case .notAllowed: "The page led somewhere Cra doesn't watch"
        case .model: "Couldn't judge a change"
        case .timeout: "The check took too long"
        }
    }

    /// "just now", "5 minutes ago", "yesterday". English whatever the Mac's language, like the rest of Cra's wording.
    static func age(_ date: Date, now: Date, locale: Locale = Locale(identifier: "en_US"), localize: (String) -> String = { $0 }) -> String {
        if now.timeIntervalSince(date) < 60 { return localize("just now") }
        let f = RelativeDateTimeFormatter()
        f.locale = locale
        f.unitsStyle = .full
        f.dateTimeStyle = .named
        return f.localizedString(for: date, relativeTo: now)
    }
}

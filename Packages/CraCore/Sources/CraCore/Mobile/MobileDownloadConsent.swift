import Foundation

/// Whether a page may save a file just now (#3233): a page with hidden frames saved three files as it loaded, with no
/// tap and no question. As Chrome does on the Mac, a tap gets one file, and so does a page itself, for a link opened in
/// a new tab or "your download starts shortly". Anything past that asks, and so does a frame's file no tap asked for.
/// One per tab. Counted per site, by the page on screen: a page going round its own addresses starts nothing over.
public struct MobileDownloadConsent: Equatable, Sendable {
    public enum Decision: Equatable, Sendable { case save, ask, refuse }

    /// How long after a touch a file still counts as what it asked for.
    public static let touchLasts: TimeInterval = 5

    private var site: String?
    /// The touch that has had its file.
    private var spentTouch: TimeInterval?
    private var savedOne = false
    private var allowed: Bool?

    public init() {}

    /// `site` is the host of the page the tab is on; `lastTouch` and `now` are on one clock.
    public mutating func decide(site: String?, fromFrame: Bool, lastTouch: TimeInterval?, now: TimeInterval) -> Decision {
        let site = site?.lowercased() ?? ""
        if site != self.site {
            self.site = site
            savedOne = false
            allowed = nil
        }
        if let lastTouch, lastTouch != spentTouch, now - lastTouch <= Self.touchLasts {
            spentTouch = lastTouch
            savedOne = true
            return .save
        }
        if let allowed { return allowed ? .save : .refuse }
        guard !fromFrame, !savedOne else { return .ask }
        savedOne = true
        return .save
    }

    /// What the question was answered with. It holds until the tab goes to another site; a tap still gets its file.
    public mutating func answered(allow: Bool, site: String?) {
        guard (site?.lowercased() ?? "") == self.site else { return }
        allowed = allow
    }

    /// The question, in the Mac's words for what a page asks for.
    public static func question(site: String?) -> String {
        guard let site, !site.isEmpty else { return L10n.tr("Allow this page to download files?") }
        return L10n.tr("Allow \(site) to download files?")
    }
}

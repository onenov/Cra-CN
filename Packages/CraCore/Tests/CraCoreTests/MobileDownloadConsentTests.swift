import Foundation
import Testing
@testable import CraCore

/// A page on the iPhone saves a file for a tap, and one on its own; the rest ask first (#3233).
struct MobileDownloadConsentTests {
    private func decide(_ consent: inout MobileDownloadConsent, _ site: String? = "a.example", frame: Bool = false,
                        touched: TimeInterval? = nil, at now: TimeInterval = 100) -> MobileDownloadConsent.Decision {
        consent.decide(site: site, fromFrame: frame, lastTouch: touched, now: now)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3233"))
    func aFramesFileNobodyTappedForAsks() {
        var consent = MobileDownloadConsent()
        #expect(decide(&consent, frame: true) == .ask)
        #expect(decide(&consent, frame: true) == .ask)
        #expect(decide(&consent, frame: true, touched: 94) == .ask, "a touch longer ago than 5 s isn't what asked for it")
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3233"))
    func aTapGetsOneFile() {
        var consent = MobileDownloadConsent()
        #expect(decide(&consent, frame: true, touched: 95) == .save)
        #expect(decide(&consent, frame: true, touched: 95) == .ask, "the same tap's second file")
        #expect(decide(&consent, touched: 95) == .ask)
        #expect(decide(&consent, touched: 99) == .save, "the next tap's")
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3233"))
    func aPageGetsOneFileOnItsOwn() {
        var consent = MobileDownloadConsent()
        #expect(decide(&consent, nil) == .save, "a link to a file opened in a new tab")
        #expect(decide(&consent, nil) == .ask)
        #expect(decide(&consent) == .save, "another site's first")
        #expect(decide(&consent, "A.example") == .ask, "the same site's second, however it's written")
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3233"))
    func theAnswerHoldsUntilAnotherSite() {
        var consent = MobileDownloadConsent()
        #expect(decide(&consent, frame: true) == .ask)
        consent.answered(allow: false, site: "a.example")
        #expect(decide(&consent, frame: true) == .refuse && decide(&consent) == .refuse)
        #expect(decide(&consent, touched: 99) == .save, "a tap still gets its file")
        #expect(decide(&consent, "b.example", frame: true) == .ask)
        consent.answered(allow: false, site: "a.example")
        #expect(decide(&consent, "b.example", frame: true) == .ask, "a late answer about the site before says nothing here")
        consent.answered(allow: true, site: "b.example")
        #expect(decide(&consent, "b.example", frame: true) == .save && decide(&consent, "b.example") == .save)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3233"))
    func theQuestionNamesTheSite() {
        #expect(MobileDownloadConsent.question(site: "a.example") == "Allow a.example to download files?")
        #expect(MobileDownloadConsent.question(site: nil) == "Allow this page to download files?")
        #expect(MobileDownloadConsent.question(site: "") == "Allow this page to download files?")
    }
}

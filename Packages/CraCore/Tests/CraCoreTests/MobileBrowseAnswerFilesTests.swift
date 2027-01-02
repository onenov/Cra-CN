import Foundation
import Testing
@testable import CraCore

/// Browse for Me saves each answer, question and all, in a file of its tab's.
struct MobileBrowseAnswerFilesTests {
    @Test(.bug("https://github.com/crabrowser/cra/issues/3232"))
    func answersWhoseTabIsGoneAreLeftovers() {
        let open = UUID(), archived = UUID(), gone = UUID()
        let files = [open, gone, archived].map(MobileBrowseForMe.answerFile) + ["half-written.tmp"]
        #expect(MobileBrowseForMe.leftoverAnswers(among: files, tabs: [open, archived])
            == [MobileBrowseForMe.answerFile(of: gone), "half-written.tmp"])
        #expect(MobileBrowseForMe.leftoverAnswers(among: files, tabs: []) == files)
        #expect(MobileBrowseForMe.leftoverAnswers(among: [], tabs: [open]).isEmpty)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3232"))
    func anAnswersFileKeepsTheNameEarlierVersionsGaveIt() throws {
        let id = try #require(UUID(uuidString: "3F2504E0-4F89-41D3-9A0C-0305E82C3301"))
        #expect(MobileBrowseForMe.answerFile(of: id) == "3F2504E0-4F89-41D3-9A0C-0305E82C3301.html")
    }
}

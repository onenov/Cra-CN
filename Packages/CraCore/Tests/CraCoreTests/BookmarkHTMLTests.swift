import CraCore
import Testing

struct BookmarkHTMLTests {
    @Test(.bug("https://github.com/crabrowser/cra/issues/3260"))
    func aTermWithAttributesStillStartsAFolderOrBookmark() {
        let html = """
            <dt class='bar' title="A > B"><H3 PERSONAL_TOOLBAR_FOLDER="true">Work</H3>
            <DL><p>
            <DT id=first><A HREF="https://docs.test/one">One</A>
            <DT data-href="other" title='>'>
                <a href=https://docs.test/two>Two</a>
            <DTextra><A HREF="https://docs.test/extra">Not a term</A>
            <DT><A HREF="https://docs.test/three">Three</A>
            </DL>
            """
        #expect(BookmarkHTML.entries(in: html) == [
            .folder("Work", toolbar: true),
            .bookmark("One", url: "https://docs.test/one"),
            .bookmark("Two", url: "https://docs.test/two"),
            .bookmark("Three", url: "https://docs.test/three"),
            .endFolder,
        ])
    }

    @Test func unquotedValuesKeepTheToolbarAndItsLinks() {
        let html = """
            <DT><H3 PERSONAL_TOOLBAR_FOLDER=true>Bar</H3>
            <DL><p>
            <DT><A HREF=https://example.org/a>One</A>
            <DT><A data-href=other href = https://example.org/b?x=1&amp;y=2#top ADD_DATE=123>Two</A>
            <DT><A HREF="https://example.org/c d">Three</A>
            </DL>
            """
        #expect(BookmarkHTML.entries(in: html) == [
            .folder("Bar", toolbar: true),
            .bookmark("One", url: "https://example.org/a"),
            .bookmark("Two", url: "https://example.org/b?x=1&amp;y=2#top"),
            .bookmark("Three", url: "https://example.org/c d"),
            .endFolder,
        ])
    }

    @Test func whitespaceAndQuotesKeepTheFolderAndItsLinks() {
        let html = """
            <dt> <h3 personal_toolbar_folder = 'TRUE'>Bar</H3>
            <dl><p>
            <DT>
                <a title='1 > 0' data-href="other" HREF = 'https://example.com/a?x=1&amp;y=2'>One</a>
            <DT><A
                href = "https://example.com/b" ICON="icon">Two</A>
            </dl>
            """
        #expect(BookmarkHTML.entries(in: html) == [
            .folder("Bar", toolbar: true),
            .bookmark("One", url: "https://example.com/a?x=1&amp;y=2"),
            .bookmark("Two", url: "https://example.com/b"),
            .endFolder,
        ])
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3261"))
    func commentsCannotAddLinksOrCloseTheFolder() {
        let html = """
            <DT><H3>Work</H3><DL>
            <!-- <DT><A HREF="https://old.test/">Old</A>
            </DL><DT><H3>Retired</H3> -->
            <DT><A HREF="https://docs.test/" TITLE="<!-- text -->">Docs</A>
            <!-- </DL> -->
            <DT><A HREF="https://news.test/">News</A>
            </DL>
            """
        #expect(BookmarkHTML.entries(in: html) == [
            .folder("Work", toolbar: false),
            .bookmark("Docs", url: "https://docs.test/"),
            .bookmark("News", url: "https://news.test/"),
            .endFolder,
        ])
    }

    /// Where a page ends a comment: a short or misspelt one doesn't take the links after it.
    @Test(arguments: ["<!-->", "<!--->", "<!-- old --!>", "<!---->"])
    func aCommentEndsWhereAPageEndsIt(_ comment: String) {
        let html = #"<DT><A HREF="https://one.test/">One</A>"# + comment + #"<DT><A HREF="https://two.test/">Two</A>"#
        #expect(BookmarkHTML.entries(in: html) == [
            .bookmark("One", url: "https://one.test/"),
            .bookmark("Two", url: "https://two.test/"),
        ])
    }

    @Test func onlyTheNamedAttributeCounts() {
        let html = """
            <DT><H3 DATA-PERSONAL_TOOLBAR_FOLDER="true">Folder</H3>
            <DT><A DATA-HREF="other">No address</A>
            <DT><A DATA-HREF=other TITLE=HREF=wrong>No address</A>
            <DT><A TITLE='the HREF="wrong" one'>No address either</A>
            <DT><A HREF="right" DATA-HREF="other">Keep</A>
            """
        #expect(BookmarkHTML.entries(in: html) == [.folder("Folder", toolbar: false), .bookmark("Keep", url: "right")])
    }

    /// A page reads these, and Cra did before it told attributes apart: a quote only opens a value after its `=`.
    @Test(arguments: [
        #"<A HREF="right" TAGS="a"b">One</A>"#,
        #"<A TAGS="a"b" HREF="right">One</A>"#,
        #"<A HREF="right" TITLE=don't>One</A>"#,
        #"<A ADD_DATE="1"HREF="right" PRIVATE>One</A>"#,
    ])
    func untidyAttributesStillImport(_ link: String) {
        let next = #"<DT><A HREF="next">it's "Two"</A>"#
        #expect(BookmarkHTML.entries(in: "<DT>" + link + "\n" + next)
            == [.bookmark("One", url: "right"), .bookmark(#"it's "Two""#, url: "next")])
    }
}

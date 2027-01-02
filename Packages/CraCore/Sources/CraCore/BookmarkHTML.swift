import Foundation

/// The Netscape bookmark format used by browser exports and Safari's Bookmarks.html.
/// Leave the text and addresses escaped for the importer to decode once.
public enum BookmarkHTML {
    public enum Entry: Equatable {
        case folder(String, toolbar: Bool)
        case bookmark(String, url: String)
        case endFolder
    }

    public static func entries(in html: String) -> [Entry] {
        // A DT can be on its own line. A quoted value can itself contain a >. As in a page, a quote opens a value only
        // after its =, so a stray one (TAGS="a"b", TITLE=don't) doesn't take the entry, or the next, with it.
        let fields = #"(?:[^>=]++|=\s*"[^"]*"|=\s*'[^']*'|=)*+"#
        let tag = #"<DT(?=\s|>)\#(fields)>\s*<(H3|A)(?=\s|>)(\#(fields))>(.*?)</\1\s*>|</DL\s*>"#
        // An unquoted address ends at whitespace or the tag's end. Keep the = signs in its query.
        let attribute = #"([^\s"'=<>/]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'<>][^\s<>]*))"#
        // Consume comments as one match, including any entries or closing folder tags inside. As in a page, <!--> and <!--->
        // are whole comments, --!> ends one too, and one that never ends takes the rest of the file.
        let comment = #"(<!--)(?:-?>|.*?(?:--!?>|\z))"#
        guard let tags = try? NSRegularExpression(pattern: tag + "|" + comment, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let attributes = try? NSRegularExpression(pattern: attribute) else { return [] }
        let source = html as NSString
        func value(_ name: String, in range: NSRange) -> String? {
            for match in attributes.matches(in: html, range: range) {
                guard source.substring(with: match.range(at: 1)).caseInsensitiveCompare(name) == .orderedSame else { continue }
                for i in 2..<match.numberOfRanges where match.range(at: i).location != NSNotFound {
                    return source.substring(with: match.range(at: i))
                }
            }
            return nil
        }
        return tags.matches(in: html, range: NSRange(location: 0, length: source.length)).compactMap { match in
            if match.range(at: 4).location != NSNotFound { return nil }
            guard match.range(at: 1).location != NSNotFound else { return .endFolder }
            let title = source.substring(with: match.range(at: 3))
            if source.substring(with: match.range(at: 1)).lowercased() == "h3" {
                let toolbar = value("PERSONAL_TOOLBAR_FOLDER", in: match.range(at: 2))
                return .folder(title, toolbar: toolbar?.lowercased() == "true")
            }
            return value("HREF", in: match.range(at: 2)).map { .bookmark(title, url: $0) }
        }
    }
}

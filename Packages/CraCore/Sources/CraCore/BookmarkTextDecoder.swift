import Foundation

/// Safari and Netscape bookmark files escape folder names, titles and addresses alike.
public struct BookmarkTextDecoder {
    private let reference = #/&(lt|LT|gt|GT|quot|QUOT|amp|AMP|apos|#(?:[0-9]+|[xX][0-9a-fA-F]+));/#

    public init() {}

    public func decode(_ text: String) -> String {
        // Match the original text only. A decoded ampersand must never start another reference.
        let decoded = text.replacing(reference) { match in
            switch match.1 {
            case "lt", "LT": return "<"
            case "gt", "GT": return ">"
            case "quot", "QUOT": return "\""
            case "apos": return "'"
            case "amp", "AMP": return "&"
            default:
                let body = match.1.dropFirst()
                let hex = body.first == "x" || body.first == "X"
                guard let value = UInt32(hex ? body.dropFirst() : body, radix: hex ? 16 : 10),
                      value != 0, let scalar = Unicode.Scalar(value) else { return String(match.0) }
                return String(scalar)
            }
        }
        return decoded.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

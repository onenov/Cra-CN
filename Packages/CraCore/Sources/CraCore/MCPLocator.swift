import Foundation

/// An element named by its role and accessible name, looked up again until it can take the input (#3223). A ref keeps
/// its node, and a node the page swaps for a new one takes no input; a locator finds the new one.
public struct MCPLocator: Equatable, Sendable {
    public static let tools: Set<String> = ["page_click", "page_hover", "page_type", "page_fill", "page_select"]
    public static let defaultTimeoutMs = 5_000
    /// Between two looks at the page.
    public static let pauseMs = 100
    public static let nameLimit = 500

    public let role: String
    /// Runs of white space count as one space, as in the names Chromium computes.
    public let name: String
    public let exact: Bool

    public init?(_ value: Any?) {
        guard let fields = value as? [String: Any], Self.problem(fields) == nil else { return nil }
        role = Self.normal(fields["role"] as? String ?? "").lowercased()
        name = Self.normal(fields["name"] as? String ?? "")
        exact = fields["exact"] as? Bool ?? false
    }

    /// Why a `locator` argument is refused, or nil when it is valid.
    public static func problem(_ value: Any) -> String? {
        let shape = "locator must be an object like {\"role\": \"button\", \"name\": \"Save\"}, with exact optional."
        guard let fields = value as? [String: Any], fields.keys.allSatisfy(["role", "name", "exact"].contains),
              let role = fields["role"] as? String, let name = fields["name"] as? String else { return shape }
        if let exact = fields["exact"], !((exact as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() } ?? false) { return "exact must be true or false." }
        if normal(role).isEmpty || role.count > 100 { return "locator role must be 1–100 characters." }
        if normal(name).isEmpty || name.count > nameLimit { return "locator name must be 1–\(nameLimit) characters." }
        return nil
    }

    public static func timeoutMs(_ requested: Int?) -> Int {
        min(MCPProtocol.waitTimeoutLimitMs, max(0, requested ?? defaultTimeoutMs))
    }

    private static func normal(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public func matches(role: String, name: String) -> Bool {
        guard role.lowercased() == self.role else { return false }
        let name = Self.normal(name)
        return exact ? name == self.name : name.range(of: self.name, options: .caseInsensitive) != nil
    }

    public enum Found: Equatable, Sendable {
        case none
        case one(ref: String)
        /// More than one shows, a disabled one included: which of them the agent meant isn't for Cra to guess.
        case several(Int)
        /// The page has more elements than Cra hands out refs for.
        case noRef
    }

    /// The match among page_snapshot's rows.
    public func find(in rows: [[String: Any]]) -> Found {
        let found = rows.filter { matches(role: $0["role"] as? String ?? "", name: $0["name"] as? String ?? "") }
        guard let first = found.first else { return .none }
        guard found.count == 1 else { return .several(found.count) }
        return (first["ref"] as? String).map { .one(ref: $0) } ?? .noRef
    }

    /// Why no element was found in time.
    public func message(_ found: Found, timeoutMs: Int) -> String {
        let what = "\(role) \"\(name.prefix(100))\""
        switch found {
        case .several(let count):
            return "\(count) elements match \(what), and Cra doesn't choose between them. Use a longer name, exact=true, or a ref from page_snapshot. No input was sent."
        case .noRef:
            return "The \(what) has no ref: this document used all of its refs. Reload it, or use selector. No input was sent."
        case .none, .one:
            return "No \(what) showed up within \(timeoutMs) ms. page_snapshot lists the roles and names. No input was sent."
        }
    }

    /// Whether a failed attempt may look the element up and try again: only when nothing but pointer moves went in, and
    /// only for reasons that pass by themselves. A press, a key or a focus is never repeated.
    public static func looksAgain(acted: Bool, reason: MCPInputOutcome.TargetFailure.Reason?, gone: Bool) -> Bool {
        guard !acted else { return false }
        switch reason {
        case .disabled, .detached, .covered, .moved, .notVisible, .noHitArea, .readOnly: return true
        case .notEditable, .focusChanged: return false
        case nil: return gone
        }
    }
}

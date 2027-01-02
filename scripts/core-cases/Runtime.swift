// The answering side of the core's cases (Packages/CraCore/Tests/Cases/README.md). scripts/core-cases.py writes the
// table that calls each function next to this file, and compiles both on top of CraCore.
//
//     answers <questions> <answers>
//
// reads one question a line, {"id": "SidebarMerge.merge(base:local:remote:)", "in": {...}}, and writes one answer a
// line: {"out": ...}, or {"bad": "why"} when the inputs aren't values the function takes.
import CoreGraphics
import Foundation

/// A JSON value that keeps whole numbers apart from the others and writes one text for one value.
indirect enum J: Equatable {
    case null, bool(Bool), int(Int), num(Double), str(String), arr([J]), obj([String: J])
}

struct Bad: Error { let why: String }

extension J {
    init(parsing data: Data) throws {
        self.init(try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
    }

    /// What JSONSerialization, or a function that answers with `Any`, holds.
    init(_ any: Any) {
        switch any {
        case is NSNull: self = .null
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { self = .bool(n.boolValue) }
            else if CFNumberIsFloatType(n) { self = J.number(n.doubleValue) }
            else { self = .int(n.intValue) }
        case let s as String: self = .str(s)
        case let u as UUID: self = .str(u.uuidString)
        case let u as URL: self = .str(u.absoluteString)
        case let d as Date: self = .str(date(d))
        case let d as Data: self = .str(d.base64EncodedString())
        case let a as [Any]: self = .arr(a.map { J($0) })
        case let o as [String: Any]: self = .obj(o.mapValues { J($0) })
        default:
            let mirror = Mirror(reflecting: any)
            if mirror.displayStyle == .optional { self = mirror.children.first.map { J($0.value) } ?? .null }
            else { self = .str(String(describing: any)) }
        }
    }

    static func number(_ d: Double) -> J {
        if d.isNaN { return .str("NaN") }
        if d.isInfinite { return .str(d > 0 ? "Infinity" : "-Infinity") }
        return .num(d == 0 ? 0 : d)
    }

    var foundation: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .int(let i): return i
        case .num(let d): return d
        case .str(let s): return s
        case .arr(let a): return a.map(\.foundation)
        case .obj(let o): return o.mapValues(\.foundation)
        }
    }

    func write(_ out: inout String) {
        switch self {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .int(let i): out += String(i)
        case .num(let d): out += d == d.rounded() && abs(d) < 1e15 ? String(Int(d)) : "\(d)"
        case .str(let s): J.quote(s, &out)
        case .arr(let a):
            out += "["
            for (i, v) in a.enumerated() { if i > 0 { out += "," }; v.write(&out) }
            out += "]"
        case .obj(let o):
            out += "{"
            for (i, k) in o.keys.sorted(by: { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }).enumerated() {
                if i > 0 { out += "," }
                J.quote(k, &out); out += ":"; o[k]!.write(&out)
            }
            out += "}"
        }
    }

    private static func quote(_ s: String, _ out: inout String) {
        out += "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if u.value < 0x20 || u.value == 0x7f || (0x2028...0x2029).contains(u.value) || u.value == 0xfeff {
                    out += String(format: "\\u%04x", u.value)
                } else { out.unicodeScalars.append(u) }
            }
        }
        out += "\""
    }

    var text: String { var s = ""; write(&s); return s }

    subscript(_ key: String) -> J {
        if case .obj(let o) = self { return o[key] ?? .null }
        return .null
    }

    func has(_ key: String) -> Bool {
        if case .obj(let o) = self { return o[key] != nil }
        return false
    }
}

// MARK: Dates: ISO 8601 in UTC, with thousandths only when there are some.

private let whole: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.timeZone = TimeZone(identifier: "UTC"); return f }()
private let split: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.timeZone = TimeZone(identifier: "UTC")
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
}()

func date(_ d: Date) -> String {
    if d == .distantPast { return "distantPast" }
    if d == .distantFuture { return "distantFuture" }
    let ms = (d.timeIntervalSince1970 * 1000).rounded()
    let r = Date(timeIntervalSince1970: ms / 1000)
    return ms.truncatingRemainder(dividingBy: 1000) == 0 ? whole.string(from: r) : split.string(from: r)
}

func date(_ s: String) throws -> Date {
    if s == "distantPast" { return .distantPast }
    if s == "distantFuture" { return .distantFuture }
    guard let d = whole.date(from: s) ?? split.date(from: s) else { throw Bad(why: "not a date: \(s)") }
    // To the thousandth exactly, whatever the formatter's last bits were.
    return Date(timeIntervalSince1970: (d.timeIntervalSince1970 * 1000).rounded() / 1000)
}

// MARK: Reading a value of each plain type

func rBool(_ j: J) throws -> Bool { if case .bool(let b) = j { return b }; throw Bad(why: "not true or false") }
func rString(_ j: J) throws -> String { if case .str(let s) = j { return s }; throw Bad(why: "not a text") }
func rInt<T: BinaryInteger>(_ j: J) throws -> T {
    switch j {
    case .int(let i): if let v = T(exactly: i) { return v }
    case .num(let d): if let v = T(exactly: d) { return v }
    default: break
    }
    throw Bad(why: "not a whole number that fits")
}
func rDouble(_ j: J) throws -> Double {
    switch j {
    case .int(let i): return Double(i)
    case .num(let d): return d
    case .str("NaN"): return .nan
    case .str("Infinity"): return .infinity
    case .str("-Infinity"): return -.infinity
    default: throw Bad(why: "not a number")
    }
}
func rCGFloat(_ j: J) throws -> CGFloat { CGFloat(try rDouble(j)) }
func rFloat(_ j: J) throws -> Float { Float(try rDouble(j)) }
func rUUID(_ j: J) throws -> UUID {
    guard let u = UUID(uuidString: try rString(j)) else { throw Bad(why: "not a UUID") }
    return u
}
func rURL(_ j: J) throws -> URL {
    guard let u = URL(string: try rString(j)) else { throw Bad(why: "not a URL") }
    return u
}
func rDate(_ j: J) throws -> Date { try date(try rString(j)) }
func rData(_ j: J) throws -> Data {
    guard let d = Data(base64Encoded: try rString(j)) else { throw Bad(why: "not base64") }
    return d
}
func rCharacter(_ j: J) throws -> Character {
    let s = try rString(j)
    guard s.count == 1 else { throw Bad(why: "not one character") }
    return Character(s)
}
func rCGPoint(_ j: J) throws -> CGPoint { CGPoint(x: try rDouble(j["x"]), y: try rDouble(j["y"])) }
func rCGSize(_ j: J) throws -> CGSize { CGSize(width: try rDouble(j["width"]), height: try rDouble(j["height"])) }
func rCGVector(_ j: J) throws -> CGVector { CGVector(dx: try rDouble(j["dx"]), dy: try rDouble(j["dy"])) }
func rCGRect(_ j: J) throws -> CGRect { CGRect(origin: try rCGPoint(j), size: try rCGSize(j)) }
func rAny(_ j: J) throws -> Any { j.foundation }

func rOptional<T>(_ j: J, _ f: (J) throws -> T) throws -> T? { if case .null = j { return nil }; return try f(j) }
func rArray<T>(_ j: J, _ f: (J) throws -> T) throws -> [T] {
    guard case .arr(let a) = j else { throw Bad(why: "not a list") }
    return try a.map(f)
}
func rSet<T: Hashable>(_ j: J, _ f: (J) throws -> T) throws -> Set<T> { Set(try rArray(j, f)) }
/// {"key": value} when the keys are texts, a list of [key, value] otherwise.
func rObject<V>(_ j: J, _ f: (J) throws -> V) throws -> [String: V] {
    guard case .obj(let o) = j else { throw Bad(why: "not an object") }
    return try o.mapValues(f)
}
func rPairs<K: Hashable, V>(_ j: J, _ k: (J) throws -> K, _ v: (J) throws -> V) throws -> [K: V] {
    var out: [K: V] = [:]
    for pair in try rArray(j, { $0 }) {
        guard case .arr(let p) = pair, p.count == 2 else { throw Bad(why: "not a [key, value]") }
        out[try k(p[0])] = try v(p[1])
    }
    return out
}
func rBounds<T: Comparable>(_ j: J, _ f: (J) throws -> T) throws -> (T, T) {
    let a = try rArray(j, f)
    guard a.count == 2, a[0] <= a[1] else { throw Bad(why: "not a [low, high]") }
    return (a[0], a[1])
}
func rPart(_ j: J, _ i: Int) throws -> J {
    guard case .arr(let a) = j, a.indices.contains(i) else { throw Bad(why: "part \(i) is missing") }
    return a[i]
}
/// The one name of an enum value: "name" alone, or {"name": what it carries}.
func rCase(_ j: J) throws -> (String, J) {
    switch j {
    case .str(let s): return (s, .null)
    case .obj(let o) where o.count == 1: return (o.first!.key, o.first!.value)
    default: throw Bad(why: "not an enum value")
    }
}

/// The app's own file form, for the types that have one.
func rCoded<T: Decodable>(_ j: J) throws -> T {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .custom { decoder in
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { return try date(s) }
        return Date(timeIntervalSinceReferenceDate: try c.decode(Double.self))
    }
    d.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
    do { return try d.decode(T.self, from: Data(j.text.utf8)) } catch { throw Bad(why: "\(T.self) can't be read from it") }
}
func wCoded<T: Encodable>(_ v: T) -> J {
    let e = JSONEncoder()
    e.dateEncodingStrategy = .custom { d, encoder in
        var c = encoder.singleValueContainer()
        try c.encode(date(d))
    }
    e.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
    guard let data = try? e.encode(v), let j = try? J(parsing: data) else { return .str("can't be written") }
    return j
}

/// What a file form writes in no order of its own, in the order of its texts.
func oEach(_ j: J, _ f: (J) -> J) -> J { if case .arr(let a) = j { return .arr(a.map(f)) }; return j }
func oValues(_ j: J, _ f: (J) -> J) -> J { if case .obj(let o) = j { return .obj(o.mapValues(f)) }; return j }
func oFields(_ j: J, _ fields: [String: (J) -> J]) -> J {
    guard case .obj(var o) = j else { return j }
    for (n, f) in fields { if let v = o[n] { o[n] = f(v) } }
    return .obj(o)
}
func oSet(_ j: J, _ f: (J) -> J) -> J {
    guard case .arr(let a) = j else { return j }
    return .arr(a.map { let v = f($0); return (v.text, v) }.sorted { $0.0 < $1.0 }.map(\.1))
}
/// Swift writes a dictionary by anything but texts as [key, value, key, value, ...].
func oPairs(_ j: J, _ f: (J) -> J) -> J {
    guard case .arr(let a) = j, a.count % 2 == 0 else { return j }
    let pairs = stride(from: 0, to: a.count, by: 2).map { (a[$0].text, a[$0], f(a[$0 + 1])) }
    return .arr(pairs.sorted { $0.0 < $1.0 }.flatMap { [$0.1, $0.2] })
}

// MARK: Writing a value of each plain type

func wBool(_ v: Bool) -> J { .bool(v) }
func wString<S: StringProtocol>(_ v: S) -> J { .str(String(v)) }
func wCharacter(_ v: Character) -> J { .str(String(v)) }
func wInt<T: BinaryInteger>(_ v: T) -> J { Int(exactly: v).map(J.int) ?? .str("\(v)") }
func wDouble(_ v: Double) -> J { .number(v) }
func wCGFloat(_ v: CGFloat) -> J { .number(Double(v)) }
func wFloat(_ v: Float) -> J { .number(Double("\(v)") ?? Double(v)) }
func wUUID(_ v: UUID) -> J { .str(v.uuidString) }
func wURL(_ v: URL) -> J { .str(v.absoluteString) }
func wDate(_ v: Date) -> J { .str(date(v)) }
func wData(_ v: Data) -> J { .str(v.base64EncodedString()) }
func wCGPoint(_ v: CGPoint) -> J { .obj(["x": wCGFloat(v.x), "y": wCGFloat(v.y)]) }
func wCGSize(_ v: CGSize) -> J { .obj(["width": wCGFloat(v.width), "height": wCGFloat(v.height)]) }
func wCGVector(_ v: CGVector) -> J { .obj(["dx": wCGFloat(v.dx), "dy": wCGFloat(v.dy)]) }
func wCGRect(_ v: CGRect) -> J {
    if v.isNull { return .str("null") }
    if v.isInfinite { return .str("infinite") }
    return .obj(["x": wCGFloat(v.origin.x), "y": wCGFloat(v.origin.y), "width": wCGFloat(v.size.width), "height": wCGFloat(v.size.height)])
}
func wAny(_ v: Any) -> J { J(v) }
func wOptional<T>(_ v: T?, _ f: (T) -> J) -> J { v.map(f) ?? .null }
func wArray<S: Sequence>(_ v: S, _ f: (S.Element) -> J) -> J { .arr(v.map(f)) }
/// In the order of their texts: a set has none of its own.
func wSet<T>(_ v: Set<T>, _ f: (T) -> J) -> J { .arr(v.map { let j = f($0); return (j.text, j) }.sorted { $0.0 < $1.0 }.map(\.1)) }
func wObject<V>(_ v: [String: V], _ f: (V) -> J) -> J { .obj(v.mapValues(f)) }
func wPairs<K, V>(_ v: [K: V], _ k: (K) -> J, _ f: (V) -> J) -> J {
    .arr(v.map { let key = k($0.key); return (key.text, J.arr([key, f($0.value)])) }.sorted { $0.0 < $1.0 }.map(\.1))
}

// MARK: A function given to a function: {"table": [[[what it's asked with], what it says], ...], "else": what it says to the rest}

struct Table<R> {
    var answers: [String: R] = [:]
    var other: R

    init(_ j: J, _ f: (J) throws -> R) throws {
        other = try f(j["else"])
        for row in try rArray(j["table"], { $0 }) {
            answers[try rPart(row, 0).text] = try f(try rPart(row, 1))
        }
    }

    func callAsFunction(_ asked: J...) -> R { answers[J.arr(asked).text] ?? other }
}

/// What a function did to a value it may change: only the fields that differ, null for one that's gone.
func changed(_ was: J, _ now: J) -> J {
    guard case .obj(let a) = was, case .obj(let b) = now else { return now }
    var out: [String: J] = [:]
    for k in Set(a.keys).union(b.keys) where a[k] != b[k] { out[k] = b[k] ?? .null }
    return .obj(["changed": .obj(out)])
}

func thrown(_ e: Error) -> J {
    let ns = e as NSError
    // Swift's own errors by name; Foundation's by domain and code, whose words change with macOS.
    return .obj(["throws": type(of: e) is NSError.Type ? .str("\(ns.domain) \(ns.code)") : .str("\(type(of: e)).\(e)")])
}

// outside: an app checked from another process, by what macOS shows and says of its window, so it works the same for any
// app that draws the same thing, whatever it is written in (docs/testing.md, "From outside the app").
//   outside film <pid> <seconds> <out.json> <command file> <command>
//                              films the app's window while <command> runs and writes how it moved: every frame's place on
//                              the way from the first picture to the last ("p", 0 to 1) and how far beside that way it was
//                              ("q"), by milliseconds since the first change
//                              A <command> `press <name>` is a press through Accessibility, `click <x>,<y>` a real one, as below
//   outside named <pid> <name>       the button, row or box with that name pressed as VoiceOver presses it, or the action of
//                              that name something has
//   outside look <pid> <out.png>     the window as it is on screen, 1 pixel a point
//   outside axtree <pid> <out.txt>   what VoiceOver gets: every element's role, name, value, state and frame in the window
//   outside keys <pid> <chord>…      real presses through the window server, as "cmd+t", "cmd+shift+c", "return", "escape"
//   outside type <pid> <text>        real typing, a character at a time
//   outside scroll <pid> <x>,<y> <dx>,<dy>   the pointer to that point of the window and two fingers on a trackpad: they
//                              land, move that far in points over a third of a second and lift
//   outside press <pid> <x>,<y>      a real click on that point of the window
//   outside drag <pid> <x>,<y> <x>,<y>   pressed at the first point, moved to the second over half a second, held there and
//                              let go
//                              These five send nothing unless the app is in front and, for a point, its window is what is
//                              there, and stop the moment it isn't: they never reach another app
//   outside compare-film <reference.json> <new.json>    "same …", or what differs and exits 1. A reference holds the ways the
//                              movement goes from one run to the next (frames fall differently); one of them has to match
//   outside add-film <reference.json> <new.json>    puts it there unless one that matches already is
// Only that app's windows are read, also when others cover them. Built by scripts/scenario.sh.
import AppKit
import ScreenCaptureKit

func fail(_ why: String, _ code: Int32 = 2) -> Never { print(why); exit(code) }

struct Film: Codable {
    var width: Int, height: Int
    /// Milliseconds from the command to the first change, and from that to the last.
    var latency: Double, duration: Double
    /// How much of the picture changes: the mean difference between its first and its last look, 0 to 255.
    var change: Double
    /// The part of the window that changes, in points: x, y, width, height.
    var area: [Int]
    /// Milliseconds since the first change, `p` and `q` of each frame.
    var frames: [[Double]]
}

let columns = 64, rows = 48

/// A frame as `columns` × `rows` mean colours.
func grid(_ buffer: CVPixelBuffer) -> [Float] {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer), stride = CVPixelBufferGetBytesPerRow(buffer)
    let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
    var out = [Float](repeating: 0, count: columns * rows * 3)
    for r in 0..<rows {
        for c in 0..<columns {
            var sum = (0, 0, 0), n = 0
            for y in Swift.stride(from: r * h / rows, to: (r + 1) * h / rows, by: 2) {
                for x in Swift.stride(from: c * w / columns, to: (c + 1) * w / columns, by: 2) {
                    let p = base + y * stride + x * 4
                    sum.0 += Int(p[0]); sum.1 += Int(p[1]); sum.2 += Int(p[2]); n += 1
                }
            }
            let i = (r * columns + c) * 3
            out[i] = Float(sum.0) / Float(max(1, n)); out[i + 1] = Float(sum.1) / Float(max(1, n)); out[i + 2] = Float(sum.2) / Float(max(1, n))
        }
    }
    return out
}

func distance(_ a: [Float], _ b: [Float]) -> Double {
    var s: Float = 0
    for i in a.indices { s += (a[i] - b[i]) * (a[i] - b[i]) }
    return Double(s).squareRoot()
}

final class Frames: NSObject, SCStreamOutput {
    private let lock = NSLock()
    private var all: [(at: Double, grid: [Float])] = []
    /// CRA_OUTSIDE_FRAMES=<folder> keeps every frame there, a picture named after its time, to see what a film saw.
    let keep = ProcessInfo.processInfo.environment["CRA_OUTSIDE_FRAMES"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    var count: Int { lock.withLock { all.count } }
    func taken() -> [(at: Double, grid: [Float])] { lock.withLock { all } }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              info[.status] as? Int == SCFrameStatus.complete.rawValue, let buffer = sample.imageBuffer else { return }
        let g = grid(buffer), at = sample.presentationTimeStamp.seconds
        lock.withLock { all.append((at, g)) }
        if let keep {
            let image = CIImage(cvPixelBuffer: buffer).transformed(by: CGAffineTransform(scaleX: 0.5, y: 0.5))
            try? CIContext().writeJPEGRepresentation(of: image, to: keep.appendingPathComponent("\(Int(at * 1000)).jpg"), colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        }
    }
}

/// The app's main window: the standard window its accessibility tree names first. The largest on screen can be a clear one
/// that only draws the shadow, and other copies of the app have the same name.
func mainFrame(_ pid: pid_t) -> CGRect? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 5)
    // On a busy Mac the app can be too late with its answer, which reads as no window at all: asked again for three seconds.
    var windows: [AXUIElement] = []
    for _ in 0..<30 {
        windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        if !windows.isEmpty { break }
        usleep(100_000)
    }
    return (windows.first { attribute($0, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole } ?? windows.first).flatMap(axFrame)
}

func axFrame(_ e: AXUIElement) -> CGRect? {
    var p = CGPoint.zero, s = CGSize.zero
    guard let pv = attribute(e, kAXPositionAttribute), let sv = attribute(e, kAXSizeAttribute) else { return nil }
    AXValueGetValue(pv as! AXValue, .cgPoint, &p); AXValueGetValue(sv as! AXValue, .cgSize, &s)
    return CGRect(origin: p, size: s)
}

/// The main window's place and a filter with the app's own windows, also the ones not shown yet, wherever others cover them.
/// By window: a filter by app holds every running copy of it, and "all but the others" came out black behind them.
func target(_ pid: pid_t) async throws -> (filter: SCContentFilter, frame: CGRect, display: SCDisplay, windows: Set<Int>) {
    guard let frame = mainFrame(pid) else { fail("no window in the accessibility tree") }
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
    let own = content.windows.filter { $0.owningApplication?.processID == pid }
    guard own.contains(where: { $0.isOnScreen }) else { fail("no window on screen") }
    guard let display = content.displays.max(by: { a, b in
        let l = a.frame.intersection(frame), r = b.frame.intersection(frame)
        return l.width * l.height < r.width * r.height
    }) else { fail("no display") }
    return (SCContentFilter(display: display, including: own), frame, display, Set(own.map { Int($0.windowID) }))
}

func configuration(_ rect: CGRect, on display: SCDisplay) -> SCStreamConfiguration {
    let c = SCStreamConfiguration()
    c.sourceRect = rect.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
    c.width = Int(rect.width); c.height = Int(rect.height)
    c.showsCursor = false
    c.pixelFormat = kCVPixelFormatType_32BGRA
    c.colorSpaceName = CGColorSpace.sRGB
    c.backgroundColor = .white
    return c
}

func windowNumbers(_ pid: pid_t) -> [Int] {
    (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? [])
        .filter { $0[kCGWindowOwnerPID as String] as? pid_t == pid }.compactMap { $0[kCGWindowNumber as String] as? Int }
}

func film(_ pid: pid_t, seconds: Double, to out: String, commands: String, command: String) async throws {
    // ScreenCaptureKit can leave a call without an answer for ever: one film of 1 January 2027 held its round for five hours.
    let late = DispatchSource.makeTimerSource(queue: .global())
    late.schedule(deadline: .now() + seconds + 60)
    late.setEventHandler { fail("no film: macOS's screen recording gave no answer in \(Int(seconds) + 60) s") }
    late.resume()
    defer { late.cancel() }
    let (filter, rect, display, windows) = try await target(pid)
    let c = configuration(rect, on: display)
    c.minimumFrameInterval = CMTime(value: 1, timescale: 120)
    c.queueDepth = 8
    let frames = Frames()
    let stream = SCStream(filter: filter, configuration: c, delegate: nil)
    try stream.addStreamOutput(frames, type: .screen, sampleHandlerQueue: DispatchQueue(label: "frames", qos: .userInteractive))
    try await stream.startCapture()
    for _ in 0..<100 where frames.count == 0 { try await Task.sleep(nanoseconds: 20_000_000) }
    try await Task.sleep(nanoseconds: 300_000_000)
    guard let handle = FileHandle(forWritingAtPath: commands) else { fail("no command file") }
    handle.seekToEndOfFile()
    if command.hasPrefix("click ") {
        // The pointer is there first, so the film has the press alone.
        onlyInFront(pid)
        mouse(.mouseMoved, place(String(command.dropFirst(6)), pid: pid))
        try await Task.sleep(nanoseconds: 500_000_000)
    }
    let sent = CMClockGetTime(CMClockGetHostTimeClock()).seconds
    if command.hasPrefix("click ") {
        let p = place(String(command.dropFirst(6)), pid: pid)
        onlyInFront(pid)
        mouse(.leftMouseDown, p); mouse(.leftMouseUp, p)
    } else if command.hasPrefix("press ") {
        if let why = pressNamed(String(command.dropFirst(6)), pid: pid) { fail(why) }
    } else {
        handle.write((command + "\n").data(using: .utf8)!)
    }
    // A window made for the movement (a panel, a menu) joins the film as soon as macOS lists it.
    // Known is what the film holds: a window can be on macOS's list a moment before it can be filmed.
    var known = windows
    while CMClockGetTime(CMClockGetHostTimeClock()).seconds < sent + seconds {
        try await Task.sleep(nanoseconds: 8_000_000)
        let now = Set(windowNumbers(pid))
        if !now.isSubset(of: known), let next = try? await target(pid), !next.windows.isSubset(of: known) {
            known.formUnion(next.windows)
            try await stream.updateContentFilter(next.filter)
        }
    }
    try await stream.stopCapture()
    let all = frames.taken()
    guard let first = all.last(where: { $0.at <= sent }) ?? all.first, let last = all.last else { fail("no frames") }
    let after = all.filter { $0.at > sent }
    let far = after.map { distance($0.grid, first.grid) }.max() ?? 0
    // A picture counts as changed from 3 % of the furthest one on, and at all from a mean of 0.05 of a colour step.
    let floor = max(far * 0.03, 0.05 * Double(first.grid.count).squareRoot())
    guard far > floor, let start = after.firstIndex(where: { distance($0.grid, first.grid) > floor }) else {
        try JSONEncoder().encode(Film(width: Int(rect.width), height: Int(rect.height), latency: 0, duration: 0, change: 0, area: [0, 0, 0, 0], frames: [])).write(to: URL(fileURLWithPath: out))
        print("still"); return
    }
    let end = after.lastIndex { distance($0.grid, last.grid) > floor }.map { min($0 + 1, after.count - 1) } ?? start
    // The way: from the first picture to the last, or to the furthest where it comes back to how it began.
    let goal = distance(last.grid, first.grid) > floor * 3 ? last.grid : after.max { distance($0.grid, first.grid) < distance($1.grid, first.grid) }!.grid
    let way = zip(goal, first.grid).map { $0 - $1 }
    let length = Double(way.reduce(0) { $0 + $1 * $1 })
    let t0 = after[start].at
    var rowsOut: [[Double]] = []
    var changed = [Bool](repeating: false, count: columns * rows)
    for f in after[start...max(start, end)] {
        let from = zip(f.grid, first.grid).map { $0 - $1 }
        let p = Double(zip(from, way).reduce(0) { $0 + $1.0 * $1.1 }) / length
        let beside = zip(from, way).reduce(0.0) { $0 + pow(Double($1.0) - p * Double($1.1), 2) }
        rowsOut.append([((f.at - t0) * 1000).rounded(), (p * 1000).rounded() / 1000, ((beside / length).squareRoot() * 1000).rounded() / 1000])
        for i in changed.indices where abs(from[i * 3]) + abs(from[i * 3 + 1]) + abs(from[i * 3 + 2]) > 6 { changed[i] = true }
    }
    let on = changed.indices.filter { changed[$0] }
    let x = on.map { $0 % columns }, y = on.map { $0 / columns }
    let cw = Double(rect.width) / Double(columns), ch = Double(rect.height) / Double(rows)
    let area = on.isEmpty ? [0, 0, 0, 0] : [Int(Double(x.min()!) * cw), Int(Double(y.min()!) * ch), Int(Double(x.max()! - x.min()! + 1) * cw), Int(Double(y.max()! - y.min()! + 1) * ch)]
    let result = Film(width: Int(rect.width), height: Int(rect.height), latency: ((t0 - sent) * 1000).rounded(), duration: rowsOut.last![0],
                      change: (length.squareRoot() / Double(way.count).squareRoot() * 100).rounded() / 100, area: area, frames: rowsOut)
    let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
    try e.encode(result).write(to: URL(fileURLWithPath: out))
    print("filmed \(result.frames.count) frames in \(Int(result.duration)) ms, \(Int(result.latency)) ms after the command, change \(result.change) in \(area)")
}

/// Where a film can have been at a moment, `p` and `q`, each from the least to the most: between two frames that follow each
/// other on the line between them, and where the camera left some out anywhere from the one to the next.
struct Place { var p: ClosedRange<Double>, q: ClosedRange<Double> }
func place(_ f: Film, at t: Double) -> Place {
    func only(_ p: Double, _ q: Double) -> Place { Place(p: p...p, q: q...q) }
    guard let i = f.frames.lastIndex(where: { $0[0] <= t }) else {
        // Still until one frame before the first that moved, and on the line to it in between, as between any two frames.
        guard let first = f.frames.first, t > -1000 / 120 else { return only(0, 0) }
        let k = 1 + t * 120 / 1000
        return only(first[1] * k, first[2] * k)
    }
    guard i + 1 < f.frames.count else { return only(f.frames[i][1], f.frames[i][2]) }
    let a = f.frames[i], b = f.frames[i + 1], gap = b[0] - a[0]
    // Over a pause, still where it was: a leap after one is told by itself.
    if gap >= 60 { return only(a[1], a[2]) }
    let k = (t - a[0]) / gap
    let on = (a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k)
    // A frame is 8.3 ms at 120 Hz, so up to 9 nothing is missing.
    if gap <= 9 || t == a[0] { return only(on.0, on.1) }
    // Rows that slide over each other go far out and back in one frame. When that is the one the camera left out, the pictures
    // on both sides still say so: over a frame or two it may have gone on as it was going before, and as it came after.
    func reach(_ n: Int) -> ClosedRange<Double> {
        var ends = [a[n], b[n]]
        if gap <= 26 {
            if i > 0, case let before = f.frames[i - 1], a[0] - before[0] <= 9 { ends.append(a[n] + (a[n] - before[n]) * min(1, (t - a[0]) / 8.4)) }
            if i + 2 < f.frames.count, case let after = f.frames[i + 2], after[0] - b[0] <= 9 { ends.append(b[n] + (b[n] - after[n]) * min(1, (b[0] - t) / 8.4)) }
        }
        return ends.min()!...ends.max()!
    }
    return Place(p: reach(1), q: reach(2))
}

func compareFilms(_ a: Film, _ b: Film) -> String? {
    guard a.width == b.width, a.height == b.height else { return "the window is \(b.width)x\(b.height), was \(a.width)x\(a.height)" }
    if a.frames.isEmpty != b.frames.isEmpty { return a.frames.isEmpty ? "it moves, and stood still" : "nothing moves" }
    if a.frames.isEmpty { return nil }
    if abs(a.change - b.change) > max(0.4, a.change * 0.12) { return "it changes the picture by \(b.change), was \(a.change)" }
    let cell = Double(max(a.width / columns, a.height / rows)) * 2 + 2
    if zip(a.area, b.area).contains(where: { abs(Double($0 - $1)) > cell }) { return "it moves in \(b.area), was \(a.area)" }
    // Under four frames at 60 Hz there is no way to judge, only that it stays this short.
    if min(a.duration, b.duration) < 60 {
        return abs(a.duration - b.duration) > 60 ? "it takes \(Int(b.duration)) ms, took \(Int(a.duration))" : nil
    }
    // The camera sends a frame for every change, so a leap after a long gap is frames it lost, or an app that hung. Along the
    // way or beside it: rows that slide over each other end mostly beside.
    for (f, which) in [(a, "the reference"), (b, "this film")] {
        if let i = f.frames.indices.dropFirst().first(where: { f.frames[$0][0] - f.frames[$0 - 1][0] >= 60 && max(abs(f.frames[$0][1] - f.frames[$0 - 1][1]), abs(f.frames[$0][2] - f.frames[$0 - 1][2])) > 0.15 }) {
            return "\(which) leaps from \(f.frames[i - 1][1]) (\(f.frames[i - 1][2]) beside it) to \(f.frames[i][1]) (\(f.frames[i][2])) of the way in \(Int(f.frames[i][0] - f.frames[i - 1][0])) ms: the Mac was too busy to film, or the app hung"
        }
    }
    // How much slower or faster it is, and what is left of the difference at that pace. Not frame against frame: a busy Mac
    // drops some, and the first change is seen a frame early or late. So the new film is laid over the reference at every
    // pace and start, and the best fit says both.
    // Rows that slide over each other take a small change past pictures several times as far away: off is off from that.
    let far = max(1, a.frames.map { max(abs($0[1]), abs($0[2])) }.max() ?? 1)
    func between(_ x: ClosedRange<Double>, _ y: ClosedRange<Double>) -> Double { max(0, x.lowerBound - y.upperBound, y.lowerBound - x.upperBound) }
    func apart(_ x: Place, _ y: Place) -> Double { max(between(x.p, y.p), between(x.q, y.q)) / far }
    let frameBeside = [-8.0, -4, 0, 4, 8]
    // Two ways to be off. A picture the reference doesn't have (`shown`) is wrong however short it is. One of the reference's
    // that this film hasn't (`gone`) is a frame the screen skipped, up to two of them: scripts/perf counts those as late.
    var best = (mean: Double.infinity, shown: 0.0, gone: 0.0, pace: 1.0)
    func off(_ shown: Double, _ gone: Double) -> Bool { shown > 0.25 || gone > 0.3 }
    // A pace off by a frame or two at each end is the camera's; more is the app's.
    let slack = max(0.2, 34 / a.duration)
    /// The best fit at a pace that counts as the same.
    var asRecorded = (mean: Double.infinity, shown: 0.0, gone: 0.0, late: 0.0)
    // From the same pace outwards: with frames missing several fit alike, and the nearest is what it was.
    for pace in stride(from: 0.4, through: 2.6, by: 0.05).sorted(by: { abs(log($0)) < abs(log($1)) }) {
        for shift in stride(from: -34.0, through: 34.0, by: 4) {
            let end = max(a.duration, b.duration / pace)
            var shown = 0.0, gone = 0.0, skipped = 0.0, sum = 0.0, n = 0.0
            for t in stride(from: 0.0, through: end, by: 4) {
                // A frame is shown up to 8 ms from when it was drawn, so each film is held to the other at that moment or a
                // frame beside it. Both ways: a picture only one of them has is far from everything in the other.
                var onA = Double.infinity, onB = Double.infinity
                for beside in frameBeside {
                    onA = min(onA, apart(place(a, at: t + beside), place(b, at: (t + shift) * pace)))
                    onB = min(onB, apart(place(a, at: t), place(b, at: (t + shift + beside) * pace)))
                }
                sum += max(onA, onB); n += 1
                shown = max(shown, onA)
                skipped = onB > 0.3 ? skipped + 4 : 0
                if skipped == 0 || skipped > 20 { gone = max(gone, onB) }
            }
            if sum / n < best.mean - 0.002 { best = (sum / n, shown, gone, pace) }
            if pace <= 1 + slack, pace >= 1 / (1 + slack), sum / n < asRecorded.mean { asRecorded = (sum / n, shown, gone, max(0, -shift)) }
        }
    }
    if best.mean > 0.05 || off(best.shown, best.gone) {
        return "it moves another way: \(Int(best.mean * 100)) % off on average, \(Int(max(best.shown, best.gone) * 100)) % at most, \(Int(b.duration)) ms long, was \(Int(a.duration))"
    }
    // With frames missing, a slow end fits at several paces almost alike. Then the film's own length decides: one that lasts
    // as long as the reference, and fits it nearly as well at its pace, doesn't run at another.
    // The first pictures can be the ones left out: then it starts that much later, and is that much shorter.
    let asLong = min(abs(b.duration - a.duration), abs(b.duration + asRecorded.late - a.duration)) <= max(17, a.duration * 0.1)
    let another = !asLong || asRecorded.mean > best.mean + 0.01 || off(asRecorded.shown, asRecorded.gone)
    if another, best.pace > 1 + slack || best.pace < 1 / (1 + slack) {
        return "it takes \(String(format: "%.2f", best.pace)) times as long: \(Int(b.duration)) ms, was \(Int(a.duration))"
    }
    return nil
}

func attribute(_ e: AXUIElement, _ name: String) -> AnyObject? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}

func axtree(_ pid: pid_t) -> String {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 5)
    guard mainFrame(pid) != nil, let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement], !windows.isEmpty else { fail("no window in the accessibility tree") }
    var out: [String] = []
    func clean(_ s: String) -> String {
        s.replacingOccurrences(of: #"127\.0\.0\.1:\d+"#, with: "127.0.0.1", options: .regularExpression)
            // Chrome puts a tab's memory in its name, another number every time.
            .replacingOccurrences(of: #"Memory usage - [\d.,]+ [KMG]B"#, with: "Memory usage", options: .regularExpression)
            .replacingOccurrences(of: "\n", with: "⏎").prefix(120).description
    }
    func walk(_ e: AXUIElement, _ depth: Int, _ origin: CGPoint) {
        guard depth < 40, out.count < 4000 else { return }
        let role = attribute(e, kAXRoleAttribute) as? String ?? "?"
        var line = String(repeating: "  ", count: depth) + role
        if let s = attribute(e, kAXSubroleAttribute) as? String { line += "/" + s }
        for (key, name) in [("title", kAXTitleAttribute), ("label", kAXDescriptionAttribute), ("help", kAXHelpAttribute)] {
            if let s = attribute(e, name) as? String, !s.isEmpty { line += " \(key)=\"\(clean(s))\"" }
        }
        if let v = attribute(e, kAXValueAttribute) {
            if let s = v as? String, !s.isEmpty { line += " value=\"\(clean(s))\"" } else if let n = v as? NSNumber { line += " value=\(n)" }
        }
        if (attribute(e, kAXEnabledAttribute) as? Bool) == false { line += " off" }
        if (attribute(e, kAXSelectedAttribute) as? Bool) == true { line += " selected" }
        if let f = axFrame(e) { line += " [\(Int((f.minX - origin.x).rounded())),\(Int((f.minY - origin.y).rounded())) \(Int(f.width.rounded()))x\(Int(f.height.rounded()))]" }
        var actions: CFArray?
        if AXUIElementCopyActionNames(e, &actions) == .success, let a = actions as? [String], !a.isEmpty { line += " " + a.map { $0.replacingOccurrences(of: "\n", with: " ") }.map { String($0.prefix(40)) }.sorted().joined(separator: ",") }
        out.append(line)
        // The page is Chromium's own tree, the same whatever draws the window round it.
        guard role != "AXWebArea" else { return }
        for c in attribute(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(c, depth + 1, origin) }
    }
    for w in windows { walk(w, 0, axFrame(w)?.origin ?? .zero) }
    return out.joined(separator: "\n") + "\n"
}

// MARK: Real input

func inFront(_ pid: pid_t) -> Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == pid }

/// Stops unless the app is in front: asked before every single event.
func onlyInFront(_ pid: pid_t) {
    // NSWorkspace learns of a change on the run loop.
    RunLoop.current.run(until: Date().addingTimeInterval(0.004))
    if !inFront(pid) { fail("not in front: \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "nothing") is", 3) }
}

let keyCodes: [String: CGKeyCode] = {
    // By place on the board, as Cra's own shortcuts are matched: the letters below sit there on a US and a Danish one.
    var codes: [String: CGKeyCode] = ["return": 36, "tab": 48, "space": 49, "delete": 51, "escape": 53, "left": 123, "right": 124,
                                      "down": 125, "up": 126, "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28,
                                      "9": 25, "0": 29]
    for (letter, code) in zip("asdfhgzxcv", 0...9) { codes[String(letter)] = CGKeyCode(code) }
    for (letter, code) in zip("bqweryt", 11...17) { codes[String(letter)] = CGKeyCode(code) }
    for (letter, code) in [("o", 31), ("u", 32), ("i", 34), ("p", 35), ("l", 37), ("j", 38), ("k", 40), ("n", 45), ("m", 46)] { codes[letter] = CGKeyCode(code) }
    return codes
}()
let modifiers: [String: (CGEventFlags, CGKeyCode)] = ["cmd": (.maskCommand, 55), "shift": (.maskShift, 56), "opt": (.maskAlternate, 58), "ctrl": (.maskControl, 59)]
let source = CGEventSource(stateID: .hidSystemState)

func post(_ code: CGKeyCode, down: Bool, flags: CGEventFlags, text: String? = nil) {
    guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
    e.flags = flags
    if let text { let u = Array(text.utf16); e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u) }
    e.post(tap: .cghidEventTap)
    usleep(25_000)
}

func press(_ chord: String, pid: pid_t) {
    let parts = chord.lowercased().split(separator: "+").map(String.init)
    let held = parts.dropLast().map { name -> (CGEventFlags, CGKeyCode) in
        guard let m = modifiers[name] else { fail("no key \(name) in \(chord)") }
        return m
    }
    guard let last = parts.last, let code = keyCodes[last] else { fail("no key \(chord)") }
    onlyInFront(pid)
    var flags: CGEventFlags = []
    for (flag, key) in held { flags.insert(flag); post(key, down: true, flags: flags) }
    post(code, down: true, flags: flags)
    // Let go whatever is in front now: a key that stays down is worse than one let go in another app.
    post(code, down: false, flags: flags)
    for (flag, key) in held.reversed() { flags.remove(flag); post(key, down: false, flags: flags) }
}

func type(_ text: String, pid: pid_t) {
    for c in text {
        onlyInFront(pid)
        post(0, down: true, flags: [], text: String(c)); post(0, down: false, flags: [], text: String(c))
    }
}

/// The first button, row or box with that name in the app's windows, or with an action of that name, pressed as VoiceOver
/// presses it: also in a window behind others, and with no pointer.
func pressNamed(_ name: String, pid: pid_t) -> String? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 5)
    var queue = attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? [], seen = 0
    while !queue.isEmpty, seen < 8000 {
        let e = queue.removeFirst()
        seen += 1
        let names = [kAXTitleAttribute, kAXDescriptionAttribute, kAXIdentifierAttribute, kAXValueAttribute].compactMap { attribute(e, $0) as? String }
        var found: CFArray?
        let actions = AXUIElementCopyActionNames(e, &found) == .success ? found as? [String] ?? [] : []
        // An app's own actions are named "Name:Copy URL", then where it goes, on lines of their own.
        if let action = names.contains(name) && actions.contains(kAXPressAction) ? kAXPressAction : actions.first(where: { $0.hasPrefix("Name:\(name)\n") }) {
            let result = AXUIElementPerformAction(e, action as CFString)
            // A press that opens a modal question answers late; it was still made.
            return result == .success || result == .cannotComplete ? nil : "\(name) can't be pressed (\(result.rawValue))"
        }
        queue += attribute(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    return "nothing named \(name) to press"
}

/// A point of the app's main window, on the screen; stops when anything else is what a click there would reach, and still is
/// after three seconds: an app told to come to the front takes a moment.
func place(_ point: String, pid: pid_t) -> CGPoint {
    let xy = point.split(separator: ",").compactMap { Double($0) }
    guard xy.count == 2 else { fail("no point \(point)") }
    func frame(_ w: [String: Any]) -> CGRect { (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero }
    let owners = ["Dock", "Window Server", "Notification Centre", "Notification Center"]
    let until = Date().addingTimeInterval(3)
    while true {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        guard let window = mainFrame(pid) else { fail("no window in the accessibility tree") }
        let p = CGPoint(x: window.minX + xy[0], y: window.minY + xy[1])
        let top = list.first { w in
            frame(w).contains(p) && (w[kCGWindowAlpha as String] as? Double ?? 1) > 0 && (w[kCGWindowLayer as String] as? Int ?? 0) < 1000
                && !owners.contains(w[kCGWindowOwnerName as String] as? String ?? "")
        }
        if let owner = top?[kCGWindowOwnerPID as String] as? pid_t, owner == pid { return p }
        guard Date() < until else { fail("\(top?[kCGWindowOwnerName as String] as? String ?? "nothing") is at \(point)", 3) }
        usleep(100_000)
    }
}

func mouse(_ type: CGEventType, _ p: CGPoint) {
    let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
    // A click is the first of its kind, as a mouse says; Chromium drops a press that is none.
    if type != .mouseMoved { e?.setIntegerValueField(.mouseEventClickState, value: 1) }
    e?.post(tap: .cghidEventTap)
    // As long as a hand takes, and long enough to arrive before this process ends.
    usleep(type == .mouseMoved ? 150_000 : 80_000)
}

func drag(from: CGPoint, to: CGPoint, pid: pid_t) {
    onlyInFront(pid)
    mouse(.mouseMoved, from); mouse(.leftMouseDown, from)
    let steps = 30
    for i in 1...steps {
        let k = Double(i) / Double(steps)
        let p = CGPoint(x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k)
        // The button goes up wherever it is, before anything else: a press left down is worse than a drop.
        guard inFront(pid) else { mouse(.leftMouseUp, p); fail("not in front any more", 3) }
        CGEvent(mouseEventSource: source, mouseType: .leftMouseDragged, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
        usleep(16_667)
    }
    usleep(400_000)
    mouse(.leftMouseUp, to)
}

func scroll(at p: CGPoint, by way: CGPoint, pid: pid_t) {
    mouse(.mouseMoved, p)
    let steps = 40
    func send(_ dx: Double, _ dy: Double, phase: Int64) {
        guard let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: Int32(dy.rounded()), wheel2: Int32(dx.rounded()), wheel3: 0) else { return }
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        e.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        e.post(tap: .cghidEventTap)
        usleep(8_333)
    }
    onlyInFront(pid)
    // The phases a trackpad reports: 1 the fingers begin, 2 they move, 4 they lift.
    var sent = CGPoint.zero
    for i in 1...steps {
        if i % 8 == 0 { guard inFront(pid) else { send(0, 0, phase: 4); fail("not in front any more", 3) } }
        let k = Double(i) / Double(steps), x = (way.x * k).rounded(), y = (way.y * k).rounded()
        send(x - sent.x, y - sent.y, phase: i == 1 ? 1 : 2)
        sent = CGPoint(x: x, y: y)
    }
    send(0, 0, phase: 4)
}

/// Whose overlay above every window covers a point (a dictation app's, a screen recorder's): one that takes the mouse is why
/// nothing answered.
func overlay(at p: CGPoint) -> String? {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.first { w in
        let r = (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
        let bundle = NSRunningApplication(processIdentifier: w[kCGWindowOwnerPID as String] as? pid_t ?? 0)?.bundleIdentifier
        return (w[kCGWindowLayer as String] as? Int ?? 0) >= 1000 && (w[kCGWindowAlpha as String] as? Double ?? 1) > 0 && r.contains(p)
            && bundle.map { !$0.hasPrefix("com.apple.") } ?? false
    }?[kCGWindowOwnerName as String] as? String
}

/// The pointer to the middle of what the accessibility tree calls `name` in any of the app's windows, and off it again
/// after a second, back where it was.
func hover(_ name: String, pid: pid_t) {
    let app = AXUIElementCreateApplication(pid)
    var queue = attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? [], seen = 0
    while !queue.isEmpty, seen < 8000 {
        let e = queue.removeFirst()
        seen += 1
        let names = [kAXTitleAttribute, kAXDescriptionAttribute, kAXIdentifierAttribute].compactMap { attribute(e, $0) as? String }
        if names.contains(name), let f = axFrame(e), !f.isEmpty {
            // A card still growing carries it along: pointed at when it has stood still for 0.3 s, as a hand would wait.
            var at = f, still = 0
            for _ in 0..<50 where still < 3 {
                usleep(100_000)
                guard let now = axFrame(e), !now.isEmpty else { fail("\(name) went away") }
                still = now == at ? still + 1 : 0
                at = now
            }
            guard still == 3 else { fail("\(name) keeps moving") }
            if let who = overlay(at: CGPoint(x: at.midX, y: at.midY)) { print("\(name) is under an overlay of \(who)") }
            if at != f { print("\(name) was still moving: \(Int(f.midX)),\(Int(f.midY)), then \(Int(at.midX)),\(Int(at.midY))") }
            onlyInFront(pid)
            let was = CGEvent(source: nil)?.location
            mouse(.mouseMoved, CGPoint(x: at.midX - 2, y: at.midY)); mouse(.mouseMoved, CGPoint(x: at.midX, y: at.midY))
            usleep(1_000_000)
            if let was { mouse(.mouseMoved, was) }
            return
        }
        queue += attribute(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    fail("nothing named \(name) to point at")
}

let a = CommandLine.arguments
guard a.count >= 3 else { fail("outside film|look|axtree|named|keys|type|scroll|press|drag|hover|compare-film|add-film …") }
/// How a film is damaged, if it is: it holds under three quarters of the pictures a recorded one has for the same time. A busy
/// Mac leaves them out, or gives one twice. What such a film shows of a movement is no proof that it changed, so scenario.sh
/// (films_with_holes) films it again; a whole film decides the first time.
func damage(_ new: Film, beside known: [Film]) -> String? {
    func pictures(_ f: Film) -> Int { f.frames.indices.filter { $0 == 0 || f.frames[$0][1...] != f.frames[$0 - 1][1...] }.count }
    guard new.duration >= 60, let whole = known.filter({ $0.duration >= 60 }).max(by: { Double(pictures($0)) / $0.duration < Double(pictures($1)) / $1.duration }) else { return nil }
    let expected = Double(pictures(whole)) / whole.duration * new.duration
    return Double(pictures(new)) < expected * 0.75 ? "a damaged film: \(pictures(new)) pictures, the recorded one has \(Int(expected.rounded())) in that time" : nil
}
func films(_ path: String) -> [Film]? {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
    return (try? JSONDecoder().decode([Film].self, from: data)) ?? (try? JSONDecoder().decode(Film.self, from: data)).map { [$0] }
}
if a[1] == "compare-film" || a[1] == "add-film" {
    guard a.count == 4, var known = films(a[2]) ?? (a[1] == "add-film" ? [] : nil), let new = films(a[3])?.first else { fail("cannot read the films") }
    let differences = known.map { compareFilms($0, new) }
    if let i = differences.firstIndex(where: { $0 == nil }) {
        print("same movement: \(Int(new.duration)) ms, was \(Int(known[i].duration))")
        exit(0)
    }
    if a[1] == "add-film" {
        known.append(new)
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        // A film a line.
        let lines = known.map { String(decoding: try! e.encode($0), as: UTF8.self) }
        try! ("[" + lines.joined(separator: ",\n") + "]\n").write(toFile: a[2], atomically: true, encoding: .utf8)
        print(known.count == 1 ? "recorded" : "recorded as well, \(known.count) now: \(differences[0]!)")
        exit(0)
    }
    fail(differences[0]! + (known.count > 1 ? " (and unlike the other \(known.count - 1) recorded)" : "")
         + (damage(new, beside: known).map { " [\($0)]" } ?? ""), 1)
}
guard let pid = pid_t(a[2]) else { fail("no process id") }
if a.count >= 4, a[1] == "named" {
    if let why = pressNamed(a[3...].joined(separator: " "), pid: pid) { fail(why, 3) }
    exit(0)
}
if a.count >= 4, ["keys", "type", "scroll", "press", "drag", "hover"].contains(a[1]) {
    guard AXIsProcessTrusted() else { fail("no Accessibility permission for real input") }
    switch a[1] {
    case "keys": for chord in a[3...] { press(chord, pid: pid); usleep(60_000) }
    case "type": type(a[3...].joined(separator: " "), pid: pid)
    case "press":
        let p = place(a[3], pid: pid)
        onlyInFront(pid)
        mouse(.mouseMoved, p); mouse(.leftMouseDown, p); mouse(.leftMouseUp, p)
    case "hover": hover(a[3...].joined(separator: " "), pid: pid)
    case "drag":
        guard a.count == 5 else { fail("drag <x>,<y> <x>,<y>") }
        let from = place(a[3], pid: pid), to = place(a[4], pid: pid)
        drag(from: from, to: to, pid: pid)
    default:
        let by = (a.count > 4 ? a[4] : "").split(separator: ",").compactMap { Double($0) }
        guard by.count == 2 else { fail("scroll <x>,<y> <dx>,<dy>") }
        scroll(at: place(a[3], pid: pid), by: CGPoint(x: by[0], y: by[1]), pid: pid)
    }
    exit(0)
}
if a[1] == "axtree", a.count == 4 {
    try! axtree(pid).write(toFile: a[3], atomically: true, encoding: .utf8)
    exit(0)
}
Task {
    do {
        if a[1] == "film", a.count == 7 {
            try await film(pid, seconds: Double(a[3]) ?? 1, to: a[4], commands: a[5], command: a[6])
        } else if a[1] == "look", a.count == 4 {
            let (filter, rect, display, _) = try await target(pid)
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration(rect, on: display))
            guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { fail("no picture") }
            try png.write(to: URL(fileURLWithPath: a[3]))
        } else { fail("outside film|look|axtree|named|keys|type|scroll|press|drag|hover|compare-film|add-film …") }
        exit(0)
    } catch { fail("\(a[1]): \(error.localizedDescription)") }
}
dispatchMain()

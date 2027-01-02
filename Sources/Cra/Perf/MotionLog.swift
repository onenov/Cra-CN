import AppKit
import ObjectiveC
import QuartzCore
import SwiftUI

/// CRA_MOTION_LOG=<file> (scripts/scenario.sh): every Core Animation the app starts, one line each, so a scenario can say what
/// moves, for how long and on which curve (Tests/Motions, docs/testing.md). Without the variable nothing is hooked.
@MainActor
enum MotionLog {
    private static var out: FileHandle?
    private static var original: (@convention(c) (CALayer, Selector, CAAnimation, NSString?) -> Void)?

    static func startIfAsked() {
        guard out == nil, let path = ProcessInfo.processInfo.environment["CRA_MOTION_LOG"], !path.isEmpty else { return }
        // A relaunched copy goes on in the same file.
        if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
        guard let file = FileHandle(forWritingAtPath: path) else {
            fputs("motion log: cannot write \(path)\n", stderr)
            return
        }
        let add = #selector(CALayer.add(_:forKey:))
        guard let method = class_getInstanceMethod(CALayer.self, add) else { return }
        file.seekToEndOfFile()
        out = file
        original = unsafeBitCast(method_getImplementation(method), to: (@convention(c) (CALayer, Selector, CAAnimation, NSString?) -> Void).self)
        let noted: @convention(block) (CALayer, CAAnimation, NSString?) -> Void = { layer, animation, key in
            if Thread.isMainThread { MainActor.assumeIsolated { note(animation, key as String?, on: layer) } }
            original?(layer, add, animation, key)
        }
        method_setImplementation(method, imp_implementationWithBlock(noted))
        listen(to: NSView.self) { !layers.contains($0) }
        listen(to: NSWindow.self) { _ in true }
    }

    /// What of a view its layer moves, which the hook above hears.
    private static let layers: Set<String> = ["alphaValue", "frame", "frameOrigin", "frameSize", "frameRotation", "frameCenterRotation"]

    /// A window's place and opacity, a list's scrolling and a glyph's tint are moved by AppKit, with no layer to hear it from.
    /// `animator()` asks for the animation of each thing it is told to change.
    private static func listen(to type: AnyClass, _ logs: @escaping (String) -> Bool) {
        let ask = #selector(NSAnimatablePropertyContainer.animation(forKey:))
        guard let method = class_getInstanceMethod(type, ask) else { return }
        let answer = unsafeBitCast(method_getImplementation(method), to: (@convention(c) (AnyObject, Selector, NSString) -> AnyObject?).self)
        let noted: @convention(block) (AnyObject, NSString) -> AnyObject? = { owner, key in
            let animation = answer(owner, ask, key)
            if Thread.isMainThread, logs(key as String), let moving = animation as? CAAnimation {
                MainActor.assumeIsolated {
                    // The group's curve goes before the animation's own, as AppKit plays it.
                    let context = NSAnimationContext.current
                    let timing = moving is CASpringAnimation ? nil : context.timingFunction
                    for line in lines(moving, key: key as String, inherited: context.duration, timing: timing) {
                        out?.write(Data("\(name(of: owner)) \(line)\n".utf8))
                    }
                }
            }
            return animation
        }
        method_setImplementation(method, imp_implementationWithBlock(noted))
    }

    private static func note(_ animation: CAAnimation, _ key: String?, on layer: CALayer) {
        let owner = (layer.delegate ?? layer.superlayer?.delegate).map { name(of: $0) } ?? name(of: layer)
        for line in lines(animation, key: key) { out?.write(Data("\(owner) \(line)\n".utf8)) }
    }

    /// One SwiftUI plays (`withMotion`, `.motion`) or a display link steps, which Core Animation never hears of. A view's own
    /// is told each time the view is made, moving or not.
    nonisolated static func starts(_ animation: Animation?, _ function: String, _ file: String, _ line: Int) {
        guard isOn, let animation else { return }
        write("SwiftUI \(described("\(animation)"))", function, file, line)
    }

    nonisolated static func frames(_ duration: Double, function: String = #function, file: String = #fileID, line: Int = #line) {
        guard isOn, duration > 0 else { return }
        write("frames \(Int((duration * 100).rounded()) * 10) ms", function, file, line)
    }

    private nonisolated static let isOn = !(ProcessInfo.processInfo.environment["CRA_MOTION_LOG"] ?? "").isEmpty

    /// The places in the code that have started each line, as they came.
    private static var places: [String: [Int]] = [:]

    /// Two places with the same words are told apart by how many there are ("(place 2)" for the second), never by where: a
    /// file's `body`s all have one name, and one that got another time hid behind the other.
    private nonisolated static func write(_ line: String, _ function: String, _ file: String, _ place: Int) {
        guard Thread.isMainThread else { return }
        let owner = (file.split(separator: "/").last ?? "").replacingOccurrences(of: ".swift", with: "")
        let words = "\(owner).\(function.prefix { $0 != "(" }) \(line)"
        MainActor.assumeIsolated {
            if places[words]?.contains(place) != true { places[words, default: []].append(place) }
            let number = (places[words]?.firstIndex(of: place) ?? 0) + 1
            out?.write(Data("\(words)\(number > 1 ? " (place \(number))" : "")\n".utf8))
        }
    }

    /// "120 ms curve 0.42,0.00,0.58,1.00" or "300 ms spring damping=0.70" from what SwiftUI says of an animation, which is the
    /// only place it says it; that itself where the words are others.
    nonisolated static func described(_ animation: String) -> String {
        func number(_ name: String) -> Double? {
            animation.range(of: "\\b\(name): -?[0-9.e-]+", options: .regularExpression)
                .flatMap { Double(animation[$0].split(separator: " ").last ?? "") }
        }
        var line: String
        if let duration = number("duration"), let bx = number("bx"), let cx = number("cx"),
           let by = number("by"), let cy = number("cy") {
            line = String(format: "%d ms curve %.2f,%.2f,%.2f,%.2f", Int((duration * 1000).rounded()), cx / 3, cy / 3,
                          (bx + 2 * cx) / 3, (by + 2 * cy) / 3)
        } else if let response = number("response"), let damping = number("dampingFraction") {
            line = String(format: "%d ms spring damping=%.2f", Int((response * 1000).rounded()), damping)
        } else {
            line = animation
        }
        // macOS 27 says a spring's delay when there is none.
        if let delay = number("delay"), delay != 0 { line += " after \(Int((delay * 1000).rounded())) ms" }
        if let speed = number("speed") { line += String(format: " at %.2f times the speed", speed) }
        if animation.contains("RepeatAnimation(") { line += number("repeatCount").map { " \(Int($0)) times" } ?? " for ever" }
        return line
    }

    /// Without the address a private type's name has, which is another each time the app starts.
    private static func name(_ type: AnyClass) -> String {
        (NSStringFromClass(type).split(separator: ".").last.map(String.init) ?? "?")
            .replacingOccurrences(of: "\\$[0-9a-f]{6,}", with: "", options: .regularExpression)
    }
    private static func name(of object: AnyObject) -> String { name(type(of: object)) }

    /// "<what moves> <ms> ms <curve>", one for each animation of a group. One without a time of its own takes its group's, or
    /// that of the transaction it starts in, as Core Animation does; none at all is no movement and gives no line.
    static func lines(_ animation: CAAnimation, key: String? = nil, inherited: Double = CATransaction.animationDuration(),
                      timing: CAMediaTimingFunction? = nil) -> [String] {
        let duration = animation.duration > 0 ? animation.duration : inherited
        guard duration > 0 else { return [] }
        if let group = animation as? CAAnimationGroup {
            return (group.animations ?? []).flatMap { lines($0, inherited: duration) }.map { "group \(milliseconds(group, duration)) ms: \($0)" }
        }
        var what = (animation as? CAPropertyAnimation)?.keyPath ?? (animation as? CATransition).map { "transition \($0.type.rawValue)" } ?? key ?? name(of: animation)
        if let basic = animation as? CABasicAnimation, what == "opacity", let from = basic.fromValue as? Double, let to = basic.toValue as? Double {
            what += String(format: " %.2f→%.2f", from, to)
        }
        var line = "\(what) \(milliseconds(animation, duration)) ms \(curve(animation, timing))"
        if animation.autoreverses { line += " and back" }
        if animation.repeatCount > 1 { line += animation.repeatCount > 1000 ? " for ever" : " \(Int(animation.repeatCount)) times" }
        return [line]
    }

    /// The time it is on screen, to 10 ms.
    private static func milliseconds(_ animation: CAAnimation, _ duration: Double) -> Int {
        let speed = animation.speed > 0 ? Double(animation.speed) : 1
        return Int((duration / speed * 100).rounded()) * 10
    }

    private static func curve(_ animation: CAAnimation, _ timing: CAMediaTimingFunction?) -> String {
        if let s = animation as? CASpringAnimation {
            return String(format: "spring mass=%.2f stiffness=%.0f damping=%.1f", s.mass, s.stiffness, s.damping)
        }
        if let k = animation as? CAKeyframeAnimation { return "keyframes \(k.values?.count ?? 0) \(k.calculationMode.rawValue)" }
        guard let f = timing ?? animation.timingFunction else { return "linear" }
        var a: [Float] = [0, 0], b: [Float] = [0, 0]
        f.getControlPoint(at: 1, values: &a); f.getControlPoint(at: 2, values: &b)
        return String(format: "curve %.2f,%.2f,%.2f,%.2f", a[0], a[1], b[0], b[1])
    }
}

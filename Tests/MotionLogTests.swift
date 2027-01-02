import AppKit
import SwiftUI

final class Card: NSView {}
private struct Hidden: View { var body: some View { Color.red } }

/// What the log says of each kind of animation, word for word: Tests/Motions holds these lines, so another wording would
/// make every reference wrong at once.
@main
@MainActor
enum MotionLogTests {
    static var checks = 0, failures = 0
    static func expect(_ got: some Equatable & CustomStringConvertible, _ want: some Equatable & CustomStringConvertible, _ what: String) {
        checks += 1
        if got.description != want.description { failures += 1; print("✗ \(what): \(got), not \(want)") }
    }

    struct Faded: View {
        @ReducedMotion var reduceMotion
        var on: Bool
        var read: (Bool) -> Void
        var body: some View {
            read(reduceMotion)
            return Color.red.opacity(on ? 1 : 0).motion(.easeOut(duration: 0.2), value: on)
        }
    }

    static func main() {
        let path = ProcessInfo.processInfo.environment["CRA_MOTION_LOG"]!
        // What an earlier copy of the app wrote stays.
        try! "Earlier opacity 100 ms linear\n".write(toFile: path, atomically: true, encoding: .utf8)
        MotionLog.startIfAsked()
        MotionLog.startIfAsked()
        var read = 0
        func logged() -> [String] {
            let all = try! String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").map(String.init)
            defer { read = all.count }
            return Array(all[read...])
        }
        expect(logged(), ["Earlier opacity 100 ms linear"], "the log goes on")

        let card = Card(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        card.wantsLayer = true
        let layer = card.layer!

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0; fade.toValue = 1.0; fade.duration = 0.2
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "fade")
        expect(logged(), ["Card opacity 0.00→1.00 200 ms curve 0.00,0.00,0.58,1.00"], "a fade, once")
        expect(layer.animation(forKey: "fade") != nil, true, "it still plays")

        let spring = CASpringAnimation(keyPath: "position.y")
        spring.mass = 1; spring.stiffness = 300; spring.damping = 30; spring.duration = 0.5
        layer.add(spring, forKey: nil)
        expect(logged(), ["Card position.y 500 ms spring mass=1.00 stiffness=300 damping=30.0"], "a spring")

        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.duration = 1.2; turn.repeatCount = .infinity; turn.autoreverses = true
        let sub = CALayer()
        layer.addSublayer(sub)
        sub.add(turn, forKey: nil)
        expect(logged(), ["Card transform.rotation.z 1200 ms linear and back for ever"], "a layer of a view goes by the view")

        let jump = CAKeyframeAnimation(keyPath: "position")
        jump.values = [0, 1, 2]
        let group = CAAnimationGroup()
        group.animations = [jump]; group.duration = 0.6; group.speed = 2
        layer.add(group, forKey: nil)
        expect(logged(), ["Card group 300 ms: position 600 ms keyframes 3 linear"], "a group's time is its animations' own")

        let twice = CATransition()
        twice.type = .fade; twice.duration = 0.1; twice.repeatCount = 2
        layer.add(twice, forKey: nil)
        expect(logged(), ["Card transition fade 100 ms linear 2 times"], "a transition")

        CATransaction.begin()
        CATransaction.setAnimationDuration(0.35)
        layer.add(CABasicAnimation(keyPath: "bounds"), forKey: nil)
        CATransaction.setAnimationDuration(0)
        layer.add(CABasicAnimation(keyPath: "bounds"), forKey: nil)
        CATransaction.commit()
        expect(logged(), ["Card bounds 350 ms linear"], "the transaction's time, and none is no movement")

        // AppKit's own: what it moves through a layer has its name from there, the rest is asked of the view or the window.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView!.wantsLayer = true
        window.contentView!.addSubview(card)
        let list = NSScrollView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        list.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 900))
        window.contentView!.addSubview(list)
        _ = logged()
        func moved(_ change: () -> Void) -> [String] {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.3
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                change()
            }
            return logged()
        }
        expect(moved { window.animator().alphaValue = 0.5 }, ["NSWindow alphaValue 300 ms curve 0.00,0.00,0.58,1.00"], "a window's opacity")
        expect(moved { window.animator().setFrame(NSRect(x: 0, y: 0, width: 150, height: 200), display: false) },
               ["NSWindow frame 300 ms curve 0.00,0.00,0.58,1.00"], "a window's frame")
        expect(moved { list.contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: 200)) },
               ["NSClipView boundsOrigin 300 ms curve 0.00,0.00,0.58,1.00"], "a list's scrolling")
        expect(moved { card.setFrameOrigin(NSPoint(x: 5, y: 0)); window.alphaValue = 1 }, [String](), "set at once")
        let opacity = CABasicAnimation()
        opacity.duration = 0.2
        layer.add(opacity, forKey: "opacity")
        expect(logged(), ["Card opacity 200 ms linear"], "one without a key path goes by its key")
        let host = NSHostingView(rootView: Hidden())
        host.wantsLayer = true
        host.layer!.add(opacity, forKey: "opacity")
        let named = logged().first ?? ""
        expect(named.contains("Hidden") && named.hasSuffix(" opacity 200 ms linear"), true, "a private view's name: \(named)")
        expect(named.contains("$"), false, "without the address it has this time: \(named)")

        MotionLog.frames(0.25)
        MotionLog.frames(0)
        expect(logged(), ["MotionLogTests.main frames 250 ms"], "a display link's")

        // SwiftUI's own words are private: when a macOS changes them, this says so before the references do.
        expect(withMotion(.spring(response: 0.3, dampingFraction: 0.7)) { 7 }, 7, "withMotion gives back what it ran")
        expect(logged(), ["MotionLogTests.main SwiftUI 300 ms spring damping=0.70"], "withMotion's spring")
        withMotion(.easeInOut(duration: 0.4).delay(0.1).repeatForever(autoreverses: true), { }, completion: {})
        expect(logged(), ["MotionLogTests.main SwiftUI 400 ms curve 0.42,0.00,0.58,1.00 after 100 ms for ever"], "a delay and a repeat")
        // What macOS 27 says of a spring without a delay.
        expect([MotionLog.described("DelayAnimation(delay: 0.0, animation: FluidSpringAnimation(response: 0.4, dampingFraction: 0.75, blendDuration: 0.0))")],
               ["400 ms spring damping=0.75"], "no delay is no delay")
        // A second place with the same words has a number, however often each of them runs.
        for _ in 0..<2 {
            withMotion(.linear(duration: 0.7)) {}
            withMotion(.linear(duration: 0.7)) {}
        }
        let same = "MotionLogTests.main SwiftUI 700 ms curve 0.00,0.00,1.00,1.00"
        expect(logged(), [same, "\(same) (place 2)", same, "\(same) (place 2)"], "two places")
        withMotion(nil) {}
        expect(logged(), [String](), "no animation")
        expect(MotionLog.described("A new kind"), "A new kind", "words it doesn't know stay")
        expect(MotionLog.described("SpeedAnimation(speed: 2.0, BezierAnimation(duration: 0.2, ax: 1, bx: 0, cx: 0, ay: 1, by: 0, cy: 0))"),
               "200 ms curve 0.00,0.00,0.00,0.00 at 2.00 times the speed", "a speed")

        var seen: [Bool] = []
        func show(_ on: Bool) {
            let host = NSHostingView(rootView: Faded(on: on) { seen.append($0) })
            host.frame = NSRect(x: 0, y: 0, width: 50, height: 50)
            host.layoutSubtreeIfNeeded()
        }
        ReduceMotion.force(true); show(true)
        expect(seen.last ?? false, true, "a view reads Reduce Motion as a scenario switched it on")
        ReduceMotion.force(false); show(true)
        expect(seen.last ?? true, false, "and off, whatever the Mac says")
        expect(ReduceMotion.isOn, false, "AppKit's side too")
        expect(logged().contains("MotionLogTests.body SwiftUI 200 ms curve 0.00,0.00,0.58,1.00"), true, ".motion")

        print(failures == 0 ? "Motion log: \(checks) checks passed" : "Motion log: \(failures) of \(checks) failed")
        exit(failures == 0 ? 0 : 1)
    }
}

import UIKit

/// Follows the finger on a page without taking part in its gestures, so the link menu opens only once the finger has been
/// held on the link (#3256). It never recognizes anything: WebKit's taps, scrolls and presses go on as if it weren't there.
final class PageTouchWatch: UIGestureRecognizer {
    private var start = CGPoint.zero
    private var began: TimeInterval = 0
    private var fingers = 0
    private(set) var moved: CGFloat = 0
    /// Counts the presses, so a menu that waited for one isn't opened by the next.
    private(set) var press = 0

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    /// How long one finger has been down; nil with none, or with a pointer, whose secondary click opens a menu at once.
    var heldFor: TimeInterval? { fingers == 1 ? ProcessInfo.processInfo.systemUptime - began : nil }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        let held = touches.filter { $0.type != .indirectPointer }
        if fingers == 0, let touch = held.first {
            press += 1
            start = touch.location(in: view?.window)
            began = ProcessInfo.processInfo.systemUptime
            moved = 0
        }
        fingers += held.count
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, touch.type != .indirectPointer else { return }
        let point = touch.location(in: view?.window)
        moved = max(moved, hypot(point.x - start.x, point.y - start.y))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lifted(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lifted(touches) }

    private func lifted(_ touches: Set<UITouch>) {
        fingers = max(0, fingers - touches.filter { $0.type != .indirectPointer }.count)
        if fingers == 0 { state = .failed }
    }

    override func reset() {
        super.reset()
        fingers = 0
    }
}

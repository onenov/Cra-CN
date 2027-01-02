import AppKit
import ObjectiveC

/// Scenario input for #2773. Feed two contacts through Chromium's own HistorySwiper, with
/// the delegate of the actual page. There is no public constructor for a trackpad touch.
@MainActor
enum DebugHistorySwipe {
    private static var gesture: NSObject?
    /// The swiper of the last gesture, which also gets what follows the lift.
    private static var last: NSObject?
    private static var sign: CGFloat = 1

    /// A thumb rests beside the two fingers for the whole gesture (#3109).
    private static var thumb = false

    static func send(_ step: String, thumb resting: Bool = false, in root: NSView) -> String {
        guard ProcessInfo.processInfo.environment["CRA_TEST_BACKGROUND"] == "1" else { return "test only" }
        if step == "visible" {
            guard let parent = root.window,
                  let menu = parent.childWindows?.compactMap({ ($0 as? SidebarCreationMenuWindow)?.menuView as? BackForwardMenuView }).first,
                  let frame = menu.menuScreenFrame, let screen = menu.window?.screen, let selected = menu.selected,
                  screen.visibleFrame.contains(frame), parent.convertToScreen(root.convert(root.visibleRect, to: nil)).contains(frame),
                  let button = menu.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.tag == selected }),
                  !button.isHidden, menu.bounds.contains(button.frame) else { return "offscreen" }
            return "visible row \(button.tag)"
        }
        if step.hasPrefix("mouse") { return mouse(String(step.dropFirst(5)), in: root) }
        if step == "back" || step == "forward" {
            guard let page = EmbeddedPages.renderView(in: root),
                  let ivar = class_getInstanceVariable(type(of: page), "_responderDelegate"),
                  let delegate = object_getIvar(page, ivar),
                  let cls = NSClassFromString("HistorySwiper"),
                  let raw = class_createInstance(cls, 0) as? NSObject,
                  let swiper = raw.perform(NSSelectorFromString("initWithDelegate:"), with: delegate)?.takeUnretainedValue() as? NSObject
            else { return "no swiper" }
            gesture = swiper
            last = swiper
            thumb = resting
            sign = step == "back" ? 1 : -1
            _ = swiper.perform(#selector(NSResponder.touchesBegan(with:)), with: Sample())
            let wheel = Sample()
            wheel.step = .began
            _ = swiper.perform(NSSelectorFromString("handleScrollWheelEvent:"), with: wheel)
            // The test page has no horizontal scroll. Supply the two renderer acknowledgements.
            swiper.setValue(true, forKey: "firstScrollUnconsumed")
            swiper.setValue(true, forKey: "overscrollTriggeredByRenderer")
            wheel.step = .changed
            wheel.dx = sign * 64
            _ = swiper.perform(#selector(NSResponder.touchesMoved(with:)), with: wheel)
            _ = swiper.perform(NSSelectorFromString("handleScrollWheelEvent:"), with: wheel)
        }
        // What a vertical scroll does now: "wheel" with the fingers down, "momentum" after a lift, and
        // "scroll" for a new gesture, from its first event.
        if step == "wheel" || step == "momentum" || step == "scroll" {
            typealias Handles = @convention(c) (AnyObject, Selector, NSEvent) -> Bool
            let selector = NSSelectorFromString("handleScrollWheelEvent:")
            guard let last, let method = class_getInstanceMethod(type(of: last), selector) else { return "no wheel" }
            let handles = unsafeBitCast(method_getImplementation(method), to: Handles.self)
            let scroll = Sample()
            scroll.dy = 0.07
            if step == "scroll" {
                scroll.step = .began
                _ = handles(last, selector, scroll)
                scroll.step = .changed
            }
            if step == "momentum" { scroll.step = []; scroll.momentum = .changed }
            return handles(last, selector, scroll) ? "consumed" : "page"
        }
        guard let swiper = gesture else { return "idle" }
        let event = Sample()
        // Movement relative to the hold, in normalized trackpad coordinates.
        let axes = step.split(separator: ",")
        event.dx = sign * 100 + (axes.count == 2 ? CGFloat(Double(axes[0]) ?? 0) * 500 : 0)
        event.dy = CGFloat(Double(axes.last ?? "0") ?? 0)
        if step == "lift" || step == "oneUp" || step == "cancel" {
            event.step = step == "cancel" ? .cancelled : .ended
            event.single = step == "oneUp"
            let end = step == "cancel" ? #selector(NSResponder.touchesCancelled(with:)) : #selector(NSResponder.touchesEnded(with:))
            _ = swiper.perform(end, with: event)
            gesture = nil
        } else {
            _ = swiper.perform(#selector(NSResponder.touchesMoved(with:)), with: event)
        }
        return HistorySwipeMenu.current == nil ? "idle" : "tracking"
    }

    /// A Magic Mouse's swipe (#3109), whose events have no touches: "mouseBack" and "mouseForward" swipe far enough and
    /// stay there, "mouse<x>,<y>" moves the finger that many scroll points on, "mouseLift" ends it. AppKit's tracker is
    /// played here, as it behaves: it calls back for every event until it is told to stop, and only what follows that
    /// reaches the app's event queue, as real scroll events.
    private static func mouse(_ step: String, in root: NSView) -> String {
        var stop = ObjCBool(false)
        if step == "Back" || step == "Forward" {
            tracker = nil
            guard let page = EmbeddedPages.renderView(in: root),
                  let ivar = class_getInstanceVariable(type(of: page), "_responderDelegate"),
                  let delegate = object_getIvar(page, ivar),
                  let cls = NSClassFromString("HistorySwiper"),
                  let raw = class_createInstance(cls, 0) as? NSObject,
                  let swiper = raw.perform(NSSelectorFromString("initWithDelegate:"), with: delegate)?.takeUnretainedValue() as? NSObject
            else { return "no swiper" }
            gesture = nil
            last = swiper
            let handles = NSSelectorFromString("handleScrollWheelEvent:")
            let wheel = Sample()
            wheel.step = .began
            _ = swiper.perform(handles, with: wheel)
            swiper.setValue(true, forKey: "firstScrollUnconsumed")
            swiper.setValue(true, forKey: "overscrollTriggeredByRenderer")
            sign = step == "Back" ? 1 : -1
            wheel.step = .changed
            wheel.dx = sign * 64
            _ = swiper.perform(handles, with: wheel)
            guard let tracker else { return "not tracked" }
            tracker(sign * 0.1, .began, false, &stop)
            tracker(sign * 0.4, .changed, false, &stop)
            return HistorySwipeMenu.current == nil ? "idle" : "tracking"
        }
        if let tracker {
            tracker(sign * 0.4, step == "Lift" ? .ended : .changed, false, &stop)
            if stop.boolValue || step == "Lift" { Self.tracker = nil }
            return stop.boolValue ? "stopped" : "tracked"
        }
        let points = step.split(separator: ",").compactMap { Int32($0) }
        guard step == "Lift" || points.count == 2,
              let scroll = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: points.last ?? 0, wheel2: points.first ?? 0, wheel3: 0)
        else { return "no such step" }
        scroll.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        scroll.setIntegerValueField(.scrollWheelEventScrollPhase, value: step == "Lift" ? 4 : 2)
        guard let event = NSEvent(cgEvent: scroll) else { return "no event" }
        NSApp.postEvent(event, atStart: false)
        return "sent"
    }

    private static var tracker: HistoryMouseSwipe.Handler?

    private final class Sample: NSEvent {
        override func trackSwipeEvent(options: NSEvent.SwipeTrackingOptions = [], dampenAmountThresholdMin minimum: CGFloat, max maximum: CGFloat,
                                      usingHandler handler: @escaping HistoryMouseSwipe.Handler) {
            MainActor.assumeIsolated { DebugHistorySwipe.tracker = handler }
        }
        var dx: CGFloat = 0
        var dy: CGFloat = 0
        var step: NSEvent.Phase = .changed
        var momentum: NSEvent.Phase = []
        var single = false
        let thumb = MainActor.assumeIsolated { DebugHistorySwipe.thumb }
        override var type: NSEvent.EventType { .scrollWheel }
        override var phase: NSEvent.Phase { step }
        override var momentumPhase: NSEvent.Phase { momentum }
        override var scrollingDeltaX: CGFloat { dx }
        override var scrollingDeltaY: CGFloat { dy * 500 }
        override var isDirectionInvertedFromDevice: Bool { true }
        override func touches(matching phases: NSTouch.Phase, in view: NSView?) -> Set<NSTouch> {
            let phase: NSTouch.Phase = step == .ended ? .ended : step == .cancelled ? .cancelled : .moved
            guard phases.contains(phase) else { return [] }
            var fingers = Set<NSTouch>((single ? [0.45] : [0.45, 0.55]).map { x in
                let t = Finger()
                t.point = CGPoint(x: x + dx / 500, y: 0.5 + dy)
                t.step = phase
                return t
            })
            if thumb, phases.contains(.stationary) {
                let t = Finger()
                t.point = CGPoint(x: 0.4, y: 0.05)
                t.step = .stationary
                fingers.insert(t)
            }
            return fingers
        }
    }

    private final class Finger: NSTouch, @unchecked Sendable {
        var point = CGPoint.zero
        var step: NSTouch.Phase = .moved
        override var normalizedPosition: NSPoint { point }
        override var phase: NSTouch.Phase { step }
    }
}

import AppKit

/// A Magic Mouse's history swipe held (#3109). Chromium gets no touches from that mouse: it hands the swipe to AppKit's
/// own tracker (HistorySwiper's initiateMagicMouseHistorySwipe:), which calls back with how far it is. Cra only counted
/// the hold from touches, so with the mouse the list never opened. This stands in for the event Chromium asks to
/// track, and passes the tracker's calls on to Chromium until the list opens.
///
/// The tracker keeps the gesture's scroll events to itself until it is told to stop, which only a call of its handler
/// can. So the first event after the list opened stops it, and the rest come to a monitor here, which moves the
/// selection and picks at the lift.
final class HistoryMouseSwipe: NSEvent {
    typealias Handler = (CGFloat, NSEvent.Phase, Bool, UnsafeMutablePointer<ObjCBool>) -> Void
    private var real: NSEvent?
    private var swipe: HistorySwipeMenu?

    static func standIn(for event: NSEvent, swipe: HistorySwipeMenu) -> HistoryMouseSwipe {
        let e = HistoryMouseSwipe()
        e.real = event
        e.swipe = swipe
        return e
    }

    override func trackSwipeEvent(options: NSEvent.SwipeTrackingOptions = [], dampenAmountThresholdMin minimum: CGFloat, max maximum: CGFloat,
                                  usingHandler chromium: @escaping Handler) {
        guard let real, let swipe else { return }
        let follow = MainActor.assumeIsolated { Follow(swipe: swipe, chromium: chromium) }
        real.trackSwipeEvent(options: options, dampenAmountThresholdMin: minimum, max: maximum) { amount, phase, done, stop in
            MainActor.assumeIsolated { follow.tracked(amount, phase, done, stop) }
        }
    }

    @MainActor
    private final class Follow {
        private weak var swipe: HistorySwipeMenu?
        private let chromium: Handler
        private var monitor: Any?
        private var opened = false
        private var stopped = false

        init(swipe: HistorySwipeMenu, chromium: @escaping Handler) {
            self.swipe = swipe
            self.chromium = chromium
            swipe.listOpened = { [self] in listOpened() }
            swipe.ended = { [weak self] in self?.removeMonitor() }
        }

        func tracked(_ amount: CGFloat, _ phase: NSEvent.Phase, _ done: Bool, _ stop: UnsafeMutablePointer<ObjCBool>) {
            guard !opened else {
                stop.pointee = true
                stopped = true
                // The finger lifted without moving again: the page highlighted as the list opened.
                if phase == .ended || phase == .cancelled { swipe?.finish(pick: phase == .ended) }
                return
            }
            chromium(amount, phase, done, stop)
            if phase == .ended || phase == .cancelled || done {
                swipe?.finish(pick: false)
            } else {
                swipe?.observe(CGPoint(x: amount, y: 0.5), ready: HeldHistorySwipe.mouseIsFarEnough(amount))
            }
        }

        /// The arrow goes as for a swipe given up, and Chromium hears no more of this one.
        private func listOpened() {
            opened = true
            var stop = ObjCBool(false)
            chromium(0, .cancelled, true, &stop)
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                MainActor.assumeIsolated { self?.keeps(event) ?? false } ? nil : event
            }
        }

        private func keeps(_ event: NSEvent) -> Bool {
            guard stopped, let swipe else { return false }
            switch event.phase {
            case .changed: swipe.move(byMouse: CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
            case .stationary: break
            case .ended: swipe.finish(pick: true)
            case .cancelled: swipe.finish(pick: false)
            default:
                // Another gesture or a wheel's click.
                swipe.finish(pick: false)
                return false
            }
            return true
        }

        private func removeMonitor() {
            monitor.map(NSEvent.removeMonitor)
            monitor = nil
        }
    }
}

import CoreGraphics
import Foundation

/// A pause during a two-finger history swipe (#2773). The browser decides when the gesture
/// is far enough to navigate. Before that, even a long pause leaves the swipe to the browser.
public struct HeldHistorySwipe {
    public struct Hold {
        public static let delay: TimeInterval = 0.5
        private var pause: (time: TimeInterval, position: CGPoint)?

        public init() {}

        /// Trackpad coordinates run from 0 to 1. Count from the last deliberate movement, so
        /// slowly completing an ordinary swipe doesn't open the menu under the fingers.
        public mutating func update(at time: TimeInterval, position: CGPoint, ready: Bool) -> Bool {
            guard ready else { pause = nil; return false }
            guard let pause, abs(position.x - pause.position.x) < 0.025, abs(position.y - pause.position.y) < 0.025 else {
                pause = (time, position)
                return false
            }
            return hasElapsed(at: time)
        }

        public var deadline: TimeInterval? { pause.map { $0.time + Self.delay } }

        public func hasElapsed(at time: TimeInterval) -> Bool { deadline.map { time >= $0 } ?? false }
    }

    /// The contacts on the trackpad during the swipe. Until the list opens they are Chromium's to judge, and it
    /// follows any number of them: a thumb resting beside the two fingers keeps its arrow, so it keeps the hold (#3109).
    public struct Contacts {
        public enum Step: Equatable, Sendable { case follow, lift, interrupt }
        public private(set) var count: Int?

        public init() {}

        /// `lifted`: one of them left, which ends the gesture. `landed`: one is new. The open list closes when the
        /// contacts are no longer those it opened under.
        public mutating func read(count: Int, lifted: Bool, landed: Bool, cancelled: Bool, listOpen: Bool) -> Step {
            let more = listOpen && (landed || self.count.map { count > $0 } ?? false)
            if cancelled || count < 1 || more { return .interrupt }
            if lifted { return .lift }
            if listOpen, let was = self.count, count != was { return .interrupt }
            self.count = count
            return .follow
        }
    }

    /// What is left of a gesture once its list has closed: fingers that are still down, and the speed
    /// they lift with. Chromium has let go of the swipe by then and would scroll the page with it
    /// (#3110). The next gesture is the page's own again.
    public struct Rest {
        private var isListGesture = false

        public init() {}

        public mutating func listClosed() { isListGesture = true }

        /// Whether to keep a scroll event from the page. `began`: it starts a new gesture. `moves`: it
        /// carries a gesture's movement or its momentum, which a mouse wheel's clicks don't.
        public mutating func takes(began: Bool, moves: Bool) -> Bool {
            if began { isListGesture = false }
            return isListGesture && moves
        }
    }

    /// How far a Magic Mouse's finger has gone, in the trackpad's measure, for the scroll points it has sent since the
    /// list opened (#3109). Its events carry no place on the mouse. A row of a short list is then 40 points.
    /// `inverted`: natural scrolling, where the points follow the finger.
    public static func mouseTravel(_ points: CGSize, inverted: Bool) -> CGPoint {
        let share: CGFloat = (inverted ? 1 : -1) / 500
        return CGPoint(x: points.width * share, y: -points.height * share)
    }

    /// Whether letting go of a Magic Mouse's swipe navigates, for AppKit's amount (-1 to 1): Chromium's 0.3.
    public static func mouseIsFarEnough(_ amount: CGFloat) -> Bool { abs(amount) >= 0.3 }

    private let direction: BackForwardMenu.Direction
    private let rows: Int
    private let inverted: Bool
    private let rowTravel: CGFloat
    public var travel = CGPoint.zero { didSet { reach = max(reach, abs(travel.y)) } }
    /// The furthest the fingers have been along the list.
    private var reach: CGFloat = 0

    public init(direction: BackForwardMenu.Direction, rows: Int, inverted: Bool, startY: CGFloat = 0.5) {
        self.direction = direction
        self.rows = rows
        self.inverted = inverted
        // One row per 8% of trackpad height. Tighten the spacing only when the
        // remaining surface wouldn't let the fingers reach the last entry.
        let available = direction == .back ? startY : 1 - startY
        let room = available - min(0.04, available * 0.25)
        rowTravel = min(0.08, max(0.001, room / CGFloat(max(1, rows - 1))))
    }

    /// Measure from where the list opened. Half a row releases the first detent.
    /// Crossing the same midpoint in reverse immediately restores the previous row.
    private var distance: CGFloat { direction == .back ? -travel.y : travel.y }
    private var position: CGFloat { distance / rowTravel }

    private var offset: Int { min(max(0, Int(position.rounded())), max(0, rows - 1)) }

    /// The page a lift goes to. Past either end it stays the page there (#3110).
    public var selected: Int? {
        guard rows > 0, !cancels(travel: travel) else { return nil }
        return direction == .back ? rows - 1 - offset : offset
    }

    /// Keep the nearest row next to the arrow at either edge. Reverse only after the
    /// button menu has filtered out unusable entries and applied its limit.
    public static func rows(history: String, direction: BackForwardMenu.Direction) -> [BackForwardMenu.Row] {
        let rows = BackForwardMenu.rows(history: history, direction: direction)
        return direction == .back ? rows.reversed() : rows
    }

    /// A critically damped step reaches half a row in 42 ms and 90% in 97 ms.
    /// Keep velocity across changes of target, including quick reversals. Integrating
    /// analytically keeps the same timing on 60 and 120 Hz displays.
    public struct Motion {
        public private(set) var origin: CGPoint
        private var velocity = CGPoint.zero

        public init(origin: CGPoint) { self.origin = origin }

        public mutating func advance(towards target: CGPoint, by interval: TimeInterval) {
            guard interval > 0 else { return }
            let rate: CGFloat = 40
            let decay = exp(-rate * interval)
            func advanceAxis(_ position: inout CGFloat, _ speed: inout CGFloat, _ end: CGFloat) {
                let delta = position - end
                let drift = (speed + rate * delta) * interval
                position = end + (delta + drift) * decay
                speed = (speed - rate * drift) * decay
                if abs(position - end) < 0.01, abs(speed) < 0.5 {
                    position = end
                    speed = 0
                }
            }
            advanceAxis(&origin.x, &velocity.x, target.x)
            advanceAxis(&origin.y, &velocity.y, target.y)
        }
    }

    /// Keep a window of complete rows around the selection. Indices always refer to the
    /// full history, including when a short pane only has room for one row.
    public func visibleRows(height: CGFloat, selected: Int) -> Range<Int> {
        typealias L = BackForwardMenu.Layout
        let capacity = Int(floor((height - L.size(rows: 0).height) / L.rowHeight))
        let count = min(rows, max(1, capacity))
        let first = min(max(0, selected - count / 2), rows - count)
        return first..<(first + count)
    }

    /// A fixed transparent window containing the full sweep. Only the list inside
    /// moves, so small finger movements survive window-server pixel rounding.
    public func layout(page: CGRect, screen: CGRect) -> (menu: CGRect, track: CGRect) {
        typealias L = BackForwardMenu.Layout
        let area = screen.insetBy(dx: L.screenMargin, dy: L.screenMargin)
        let visible = page.intersection(area)
        let space = visible.height >= L.size(rows: 1).height ? visible : area
        let index = selected ?? (direction == .back ? rows - 1 : 0)
        let range = visibleRows(height: space.height, selected: index)
        let size = L.size(rows: range.count)
        let edge = direction == .back ? page.minX + L.gap : page.maxX - size.width - L.gap
        let drift: CGFloat = 12
        let x = edge + drift * tanh(travel.x * 10)
        // Give slightly against the current detent. The pull changes sign at the
        // same midpoint as the selection and remains bounded beyond either end.
        let remainder = (position - CGFloat(offset)) * (direction == .back ? -1 : 1)
        let give = L.rowHeight * remainder / (10 + abs(remainder))
        let y = page.midY + L.rowRect(index - range.lowerBound).midY - size.height + give
        let menu = CGRect(x: min(max(x, area.minX), area.maxX - size.width),
                          y: min(max(y, space.minY), space.maxY - size.height), width: size.width, height: size.height)
        let limits = CGRect(x: area.minX, y: space.minY, width: area.width, height: space.height)
        let sweep = CGRect(x: edge - drift, y: page.midY - size.height,
                           width: size.width + 2 * drift, height: size.height * 2)
        return (menu, sweep.intersection(limits).union(menu).integral)
    }

    /// A short horizontal pull towards the starting edge ends the gesture before lift.
    /// Trackpad coordinates run from 0 to 1. Leave a little room for sideways drift, and more
    /// after a long slide: fingers going up and down the list curve to the side (#3110).
    public func cancels(travel: CGPoint) -> Bool {
        let along = (direction == .back ? travel.x : -travel.x) * (inverted ? 1 : -1)
        return along <= -max(0.04, 0.25 * max(reach, abs(travel.y)))
    }
}

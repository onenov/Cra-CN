import CoreGraphics
import CraCore
import Testing

struct HeldHistorySwipeTests {
    /// Nothing opened on a held swipe, a held Back or a right-click, and cra.log didn't say why.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3109"))
    func theLogSaysWhyNoHistoryOpened() {
        #expect(BackForwardMenu.logLine(.back, rows: nil, error: "no DevTools session for this page")
            == "back-forward menu: back, no history from the page (no DevTools session for this page)")
        #expect(BackForwardMenu.logLine(.forward, rows: nil, error: nil) == "back-forward menu: forward, no history from the page (no reason given)")
        #expect(BackForwardMenu.logLine(.back, rows: 2, error: nil) == "back-forward menu: back, 2 rows")
    }

    /// Chromium kept its arrow and went back on the lift, but the list never opened with a third contact on the trackpad.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3109"), arguments: [1, 2, 3, 4])
    func aRestingThumbKeepsTheHold(contacts: Int) {
        var hand = HeldHistorySwipe.Contacts()
        for _ in 0..<3 {
            #expect(hand.read(count: contacts, lifted: false, landed: false, cancelled: false, listOpen: false) == .follow)
        }
        #expect(hand.read(count: contacts, lifted: false, landed: false, cancelled: false, listOpen: true) == .follow)
        #expect(hand.read(count: contacts, lifted: true, landed: false, cancelled: false, listOpen: true) == .lift)
    }

    @Test func theOpenListClosesWhenTheContactsChange() {
        func open(under contacts: Int) -> HeldHistorySwipe.Contacts {
            var hand = HeldHistorySwipe.Contacts()
            _ = hand.read(count: contacts, lifted: false, landed: false, cancelled: false, listOpen: false)
            return hand
        }
        var third = open(under: 2)
        #expect(third.read(count: 3, lifted: false, landed: false, cancelled: false, listOpen: true) == .interrupt)
        var landing = open(under: 2)
        #expect(landing.read(count: 2, lifted: false, landed: true, cancelled: false, listOpen: true) == .interrupt)
        var swapped = open(under: 2)
        #expect(swapped.read(count: 3, lifted: true, landed: false, cancelled: false, listOpen: true) == .interrupt)
        var gone = open(under: 3)
        #expect(gone.read(count: 2, lifted: false, landed: false, cancelled: false, listOpen: true) == .interrupt)
        // macOS can report two lifts one at a time: the first ends the gesture.
        var one = open(under: 2)
        #expect(one.read(count: 1, lifted: true, landed: false, cancelled: false, listOpen: true) == .lift)
        // A system interruption is no lift, with the list open or not.
        for listOpen in [true, false] {
            var cut = open(under: 2)
            #expect(cut.read(count: 2, lifted: true, landed: false, cancelled: true, listOpen: listOpen) == .interrupt)
            #expect(cut.read(count: 0, lifted: false, landed: false, cancelled: false, listOpen: listOpen) == .interrupt)
        }
    }

    @Test(arguments: [BackForwardMenu.Direction.back, .forward])
    func everyPageCanBePickedInAShortWindowAtEitherEdge(direction: BackForwardMenu.Direction) {
        let count = BackForwardMenu.maxRows
        let back = direction == .back
        let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
        // Steps tighten near the edge. Sweep the remaining surface in small increments.
        let room: CGFloat = 0.13 * 0.75
        for height: CGFloat in [96, 264, 540, 800] {
            for y in [0, screen.height - height] {
                let page = CGRect(x: 0, y: y, width: 1000, height: height)
                var swipe = HeldHistorySwipe(direction: direction, rows: count, inverted: true, startY: back ? 0.13 : 0.87)
                let track = swipe.layout(page: page, screen: screen).track
                var seen: [Int] = []
                for step in 0...100 {
                    let travel = CGPoint(x: 0, y: (back ? -1 : 1) * CGFloat(step) * room / 100)
                    swipe.travel = travel
                    guard let row = swipe.selected else {
                        Issue.record("Lost selection while sliding into the list")
                        break
                    }
                    if row == seen.last { continue }
                    seen.append(row)
                    let frame = swipe.layout(page: page, screen: screen).menu
                    #expect(page.contains(frame))
                    #expect(track.contains(frame))
                    let visible = swipe.visibleRows(height: frame.height, selected: row)
                    #expect(visible.contains(row))
                    for index in visible {
                        #expect(BackForwardMenu.Layout.fillRect(rows: visible.count).contains(BackForwardMenu.Layout.rowRect(index - visible.lowerBound)))
                    }
                }
                #expect(seen == (back ? Array((0..<count).reversed()) : Array(0..<count)))
            }
        }
    }

    @Test(arguments: [BackForwardMenu.Direction.back, .forward])
    func selectionUsesTheNearestDetentInBothDirections(direction: BackForwardMenu.Direction) {
        var swipe = HeldHistorySwipe(direction: direction, rows: 4, inverted: true)
        let sign: CGFloat = direction == .back ? -1 : 1
        func pick(_ distance: CGFloat) -> Int? {
            swipe.travel = .init(x: 0, y: sign * distance)
            return swipe.selected.map { direction == .back ? 3 - $0 : $0 }
        }
        // Small movements on the same side of a midpoint don't advance the list.
        #expect(pick(0.0399) == 0)
        #expect(pick(0.0401) == 1)
        #expect(pick(0.0402) == 1)
        #expect(pick(0.1199) == 1)
        #expect(pick(0.1201) == 2)
        #expect(pick(0.1199) == 1)
        #expect(pick(0.0399) == 0)
        // One fast sample can cross several rows. Reversing uses the same thresholds.
        #expect(pick(0.21) == 3)
        #expect(pick(0.21) == 3)
        #expect(pick(0.1999) == 2)
        #expect(pick(0.08) == 1)
    }

    @Test func theListGivesSlightlyThenSpringsIntoTheNextDetent() {
        var swipe = HeldHistorySwipe(direction: .forward, rows: 4, inverted: true)
        let page = CGRect(x: 0, y: 0, width: 900, height: 700)
        let height = BackForwardMenu.Layout.rowHeight
        let start = swipe.layout(page: page, screen: page).menu
        func displacement(_ distance: CGFloat) -> CGFloat {
            swipe.travel = .init(x: 0, y: distance)
            return (swipe.layout(page: page, screen: page).menu.minY - start.minY) / height
        }
        #expect((0.04...0.05).contains(displacement(0.0399)))
        #expect((0.95...0.96).contains(displacement(0.0401)))
        #expect(displacement(0.08) == 1)
        #expect((1.04...1.05).contains(displacement(0.1199)))
        #expect((1.95...1.96).contains(displacement(0.1201)))
        #expect((1.04...1.05).contains(displacement(0.1199)))
    }

    @Test func glidePreservesSubpixelMovementAndMomentumOnReversal() {
        var motion = HeldHistorySwipe.Motion(origin: .zero)
        let destination = CGPoint(x: 0.25, y: BackForwardMenu.Layout.rowHeight)
        motion.advance(towards: destination, by: 1.0 / 60)
        #expect(motion.origin.x > 0 && motion.origin.x < 0.25)
        let before = motion.origin.y
        motion.advance(towards: .zero, by: 1.0 / 120)
        #expect(motion.origin.y > before)
        motion.advance(towards: .zero, by: 0.3)
        #expect(motion.origin == .zero)
    }

    @Test(arguments: [60, 120])
    func aDetentCoversTheSameDistanceAtEitherRefreshRate(hz: Int) {
        let target = CGPoint(x: 1, y: 1)
        var motion = HeldHistorySwipe.Motion(origin: .zero)
        for frame in 1...hz / 2 {
            motion.advance(towards: target, by: 1.0 / Double(hz))
            #expect(motion.origin.y <= 1)
            if frame == hz / 20 { #expect((0.58...0.61).contains(motion.origin.y)) }
            if frame == hz / 10 { #expect((0.89...0.93).contains(motion.origin.y)) }
        }
        #expect(motion.origin == target)
    }

    @Test func aLiftWhileWaitingForHistoryInvalidatesTheDeadline() {
        var hold = HeldHistorySwipe.Hold()
        #expect(!hold.hasElapsed(at: 100))
        #expect(hold.update(at: 0, position: .zero, ready: true) == false)
        #expect(hold.hasElapsed(at: HeldHistorySwipe.Hold.delay))
        #expect(hold.update(at: 1, position: .zero, ready: false) == false)
        #expect(hold.deadline == nil)
        #expect(!hold.hasElapsed(at: 2))
    }

    @Test func samePagesAsTheButtonWithTheNearestAtTheGesture() {
        let history = """
        {"currentIndex":3,"entries":[
          {"id":1,"url":"https://a.com/","title":"A"},
          {"id":2,"url":"","title":"No address"},
          {"id":3,"url":"https://b.com/","title":"B"},
          {"id":4,"url":"https://c.com/","title":"C"},
          {"id":5,"url":"https://d.com/","title":"D"},
          {"id":6,"url":"https://e.com/","title":"E"}]}
        """
        let back = HeldHistorySwipe.rows(history: history, direction: .back)
        let forward = HeldHistorySwipe.rows(history: history, direction: .forward)
        #expect(back == Array(BackForwardMenu.rows(history: history, direction: .back).reversed()))
        #expect(forward == BackForwardMenu.rows(history: history, direction: .forward))
        #expect(back.map(\.entryID) == [1, 3])
        #expect(forward.map(\.entryID) == [5, 6])
    }

    @Test func thePageRatherThanTheWindowSetsTheEdgesAndTheMenuStaysOnScreen() {
        let screen = CGRect(x: 1500, y: -300, width: 1400, height: 900)
        let page = CGRect(x: 1760, y: -190, width: 900, height: 700)
        var back = HeldHistorySwipe(direction: .back, rows: 4, inverted: true)
        var forward = HeldHistorySwipe(direction: .forward, rows: 4, inverted: true)
        let left = back.layout(page: page, screen: screen).menu
        let right = forward.layout(page: page, screen: screen).menu
        #expect(left.minX > page.minX && left.maxX < page.midX)
        #expect(right.maxX < page.maxX && right.minX > page.midX)
        #expect(left.maxY - BackForwardMenu.Layout.rowRect(3).midY == page.midY)
        #expect(right.maxY - BackForwardMenu.Layout.rowRect(0).midY == page.midY)
        let low = page.offsetBy(dx: -360, dy: -400)
        let high = page.offsetBy(dx: 400, dy: 400)
        back.travel = .init(x: -1, y: 1)
        #expect(screen.contains(back.layout(page: low, screen: screen).menu))
        forward.travel = .init(x: 1, y: -1)
        #expect(screen.contains(forward.layout(page: high, screen: screen).menu))
    }

    @Test(arguments: [BackForwardMenu.Direction.back, .forward])
    func theListFollowsBothAxesUnderTheSameScreenPoint(direction: BackForwardMenu.Direction) {
        var swipe = HeldHistorySwipe(direction: direction, rows: 4, inverted: true)
        let page = CGRect(x: 50, y: 50, width: 900, height: 700)
        let sign: CGFloat = direction == .back ? 1 : -1
        func frame(_ x: CGFloat, _ y: CGFloat) -> CGRect {
            swipe.travel = .init(x: x, y: -y * sign)
            return swipe.layout(page: page, screen: page).menu
        }
        let start = frame(0, 0)
        let drift = frame(0.02, 0.0175)
        #expect(drift.minX > start.minX && frame(-0.02, 0).minX < start.minX)
        #expect((start.minY - drift.minY) * sign > 0)
        #expect((start.minY - drift.minY) * sign < BackForwardMenu.Layout.rowHeight / 2)
        #expect((frame(0, -0.02).minY - start.minY) * sign > 0)
        for step in 0..<4 {
            let travel = CGFloat(step) * 0.08
            let row = direction == .back ? 3 - step : step
            #expect(abs(frame(0, travel).maxY - BackForwardMenu.Layout.rowRect(row).midY - page.midY) < 0.001)
            #expect(swipe.selected == row)
        }
        let end = frame(0, 0.24)
        #expect(abs(frame(0, 0.9).minY - end.minY) < BackForwardMenu.Layout.rowHeight)
    }

    @Test func onlyAPauseOnAReadySwipeCounts() {
        var hold = HeldHistorySwipe.Hold()
        #expect(hold.update(at: 0, position: .zero, ready: false) == false)
        #expect(hold.update(at: 1, position: .zero, ready: true) == false)
        #expect(hold.update(at: 1.4, position: .zero, ready: true) == false)
        // Still swiping. Start counting the pause from here, tolerate a little jitter.
        #expect(hold.update(at: 1.6, position: .init(x: 0.1, y: 0), ready: true) == false)
        #expect(hold.update(at: 2.099, position: .init(x: 0.102, y: 0), ready: true) == false)
        #expect(hold.update(at: 2.1, position: .init(x: 0.1, y: 0), ready: true) == true)
        #expect(hold.update(at: 2.4, position: .zero, ready: false) == false)
        #expect(hold.update(at: 2.5, position: .zero, ready: true) == false)
    }

    @Test func backStartsAtTheBottomAndSlidingDownPicksOlderPages() {
        var swipe = HeldHistorySwipe(direction: .back, rows: 4, inverted: true)
        swipe.travel = .zero
        #expect(swipe.selected == 3)
        swipe.travel = .init(x: 0, y: -0.02)
        #expect(swipe.selected == 3)
        swipe.travel = .init(x: 0, y: -0.04)
        #expect(swipe.selected == 2)
        swipe.travel = .init(x: 0, y: -0.12)
        #expect(swipe.selected == 1)
        swipe.travel = .init(x: 0, y: -0.8)
        #expect(swipe.selected == 0)
    }

    @Test func forwardStartsAtTheTopAndSlidingUpPicksNewerPages() {
        var swipe = HeldHistorySwipe(direction: .forward, rows: 3, inverted: true)
        swipe.travel = .zero
        #expect(swipe.selected == 0)
        swipe.travel = .init(x: 0, y: 0.04)
        #expect(swipe.selected == 1)
        swipe.travel = .init(x: 0, y: 0.6)
        #expect(swipe.selected == 2)
    }

    @Test(arguments: [true, false])
    func pullBackToClearThePickEvenWithOnePage(inverted: Bool) {
        let pull: CGFloat = inverted ? 0.041 : -0.041
        var back = HeldHistorySwipe(direction: .back, rows: 1, inverted: inverted)
        var forward = HeldHistorySwipe(direction: .forward, rows: 1, inverted: inverted)
        #expect(!back.cancels(travel: .init(x: -pull * 0.8, y: 0.08)))
        #expect(back.cancels(travel: .init(x: -pull, y: 0.08)))
        #expect(forward.cancels(travel: .init(x: pull, y: -0.08)))
        #expect(!forward.cancels(travel: .init(x: -pull, y: -0.08)))
        #expect(!back.cancels(travel: .init(x: 0, y: -0.08)))
        back.travel = .init(x: pull, y: 0)
        #expect(back.selected == 0)
        back.travel = .init(x: -pull, y: 0)
        #expect(back.selected == nil)
        forward.travel = .init(x: -pull, y: 0)
        #expect(forward.selected == 0)
        forward.travel = .init(x: pull, y: 0)
        #expect(forward.selected == nil)
        #expect(HeldHistorySwipe(direction: .back, rows: 0, inverted: inverted).selected == nil)
    }

    /// The list closed under fingers that were still down, or they were lifted with speed left: the
    /// rest of that gesture scrolled the page behind it.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3110"))
    func theRestOfAGestureThatHadTheListNeverScrollsThePage() {
        var rest = HeldHistorySwipe.Rest()
        func takes(began: Bool, moves: Bool) -> Bool { rest.takes(began: began, moves: moves) }
        #expect(!takes(began: false, moves: true))
        rest.listClosed()
        #expect(takes(began: false, moves: true))
        // Its ending and a mouse wheel's clicks, which belong to no gesture, still arrive.
        #expect(!takes(began: false, moves: false))
        #expect(takes(began: false, moves: true))
        // The next gesture is the page's own from its first event.
        #expect(!takes(began: true, moves: false))
        #expect(!takes(began: false, moves: true))
    }

    /// Slid past the end it opened at, the list lost its highlight and a lift went nowhere. It keeps the
    /// nearest page, as it keeps the last one at the other end; a pull to the side is the way out.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3110"), arguments: [BackForwardMenu.Direction.back, .forward])
    func aSlidePastEitherEndKeepsThePageThereHighlighted(direction: BackForwardMenu.Direction) {
        let away: CGFloat = direction == .back ? -1 : 1
        var swipe = HeldHistorySwipe(direction: direction, rows: 4, inverted: true)
        let (nearest, last) = direction == .back ? (3, 0) : (0, 3)
        for step in 0...50 {
            swipe.travel = .init(x: 0, y: -away * CGFloat(step) * 0.01)
            #expect(swipe.selected == nearest)
        }
        swipe.travel = .init(x: 0, y: away * 0.5)
        #expect(swipe.selected == last)
        // Pulled to the side from past the end, it still lets go of the page.
        var pulled = HeldHistorySwipe(direction: direction, rows: 4, inverted: true)
        pulled.travel = .init(x: away * 0.05, y: -away * 0.07)
        #expect(pulled.selected == nil)
    }

    /// Fingers sliding along the list never move quite straight. The drift of a long slide closed the
    /// list while it was still held; a pull to the side still closes it, wherever the fingers are.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3110"), arguments: [BackForwardMenu.Direction.back, .forward])
    func aLongSlideThatDriftsSidewaysKeepsTheListOpen(direction: BackForwardMenu.Direction) {
        let away: CGFloat = direction == .back ? -1 : 1
        var swipe = HeldHistorySwipe(direction: direction, rows: 5, inverted: true)
        // Along the whole list, a sixth as far to the side as along it.
        for step in 1...40 {
            let along = CGFloat(step) * 0.01
            swipe.travel = .init(x: away * along / 6, y: away * along)
            #expect(!swipe.cancels(travel: swipe.travel))
            #expect(swipe.selected != nil)
        }
        // Back where it started, with the drift still there.
        swipe.travel = .init(x: away * 0.065, y: 0)
        #expect(!swipe.cancels(travel: swipe.travel))
        #expect(swipe.selected == (direction == .back ? 4 : 0))
        swipe.travel = .init(x: away * 0.11, y: 0)
        #expect(swipe.cancels(travel: swipe.travel))
        // A short pull is still enough before the fingers have gone anywhere.
        let fresh = HeldHistorySwipe(direction: direction, rows: 5, inverted: true)
        #expect(fresh.cancels(travel: .init(x: away * 0.041, y: 0)))
    }

    /// A Magic Mouse sends scroll points and no touches, so a swipe held with it never opened the list.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3109"), arguments: [true, false])
    func aMagicMousesPointsMoveTheSelectionAsFingersDo(inverted: Bool) {
        // The finger slides towards the user: with natural scrolling the points go down with it, without it up.
        let down: CGFloat = inverted ? 1 : -1
        var swipe = HeldHistorySwipe(direction: .back, rows: 3, inverted: inverted)
        #expect(swipe.selected == 2, "the nearest page")
        swipe.travel = HeldHistorySwipe.mouseTravel(CGSize(width: 0, height: 41 * down), inverted: inverted)
        #expect(swipe.selected == 1, "a row is 40 points")
        swipe.travel = HeldHistorySwipe.mouseTravel(CGSize(width: 3, height: 82 * down), inverted: inverted)
        #expect(swipe.selected == 0)
        // Points to the left take a swipe back away again, whichever way the finger went for them.
        #expect(swipe.cancels(travel: HeldHistorySwipe.mouseTravel(CGSize(width: -60, height: 0), inverted: inverted)))
        #expect(!swipe.cancels(travel: HeldHistorySwipe.mouseTravel(CGSize(width: 60, height: 0), inverted: inverted)))
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3109"))
    func aMagicMousesSwipeHoldsOnceLettingGoWouldNavigate() {
        #expect(HeldHistorySwipe.mouseIsFarEnough(0.3) && HeldHistorySwipe.mouseIsFarEnough(-0.4))
        #expect(!HeldHistorySwipe.mouseIsFarEnough(0.29) && !HeldHistorySwipe.mouseIsFarEnough(-0.1))
    }
}

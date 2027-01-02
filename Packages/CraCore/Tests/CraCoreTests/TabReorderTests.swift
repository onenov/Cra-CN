import Foundation
import Testing
@testable import CraCore

struct TabReorderTests {
    static let rows = (0..<4).map { _ in UUID() }

    /// The list after the row went to its gap, as SidebarStore.moveItem puts it there.
    static func moved(_ i: Int, down: Bool) -> [Int]? {
        guard let gap = TabReorder.gap(for: rows[i], in: rows, down: down) else { return nil }
        var order = Array(rows.indices)
        order.remove(at: i)
        order.insert(i, at: i < gap ? gap - 1 : gap)
        return order
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3087"))
    func aRowGoesOnePlaceAndStopsAtTheEnds() {
        #expect(Self.moved(1, down: true) == [0, 2, 1, 3])
        #expect(Self.moved(2, down: true) == [0, 1, 3, 2])
        #expect(Self.moved(2, down: false) == [0, 2, 1, 3])
        #expect(Self.moved(1, down: false) == [1, 0, 2, 3])
        #expect(Self.moved(0, down: false) == nil, "the first row stays, it doesn't go round")
        #expect(Self.moved(3, down: true) == nil, "nor does the last")
        #expect(TabReorder.gap(for: UUID(), in: Self.rows, down: true) == nil, "a row that isn't in the list")
        #expect(TabReorder.gap(for: Self.rows[0], in: [Self.rows[0]], down: true) == nil, "a list of one")
    }
}

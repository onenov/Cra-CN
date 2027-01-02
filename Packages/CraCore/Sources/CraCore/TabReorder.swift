import Foundation

/// Move Tab Up and Move Tab Down (GitHub #3087; Arc has neither): the open tab's row goes one place up or down among the
/// rows beside it, as if dragged there. It stays in its list (Favorites, Pinned, Today or a folder): stepping out of one
/// would pin, unpin or file a tab with a key meant for its order. A folder or split it passes counts as one row.
public enum TabReorder {
    public static let up = "moveTabUp"
    public static let down = "moveTabDown"

    /// The gap in `rows` the row goes to, counted with the row still in its place, as a drop's is; nil at the list's end.
    public static func gap(for row: UUID, in rows: [UUID], down: Bool) -> Int? {
        guard let at = rows.firstIndex(of: row) else { return nil }
        if down { return at + 1 < rows.count ? at + 2 : nil }
        return at > 0 ? at - 1 : nil
    }
}

import AppKit

extension NSPopover {
    /// The last one shown with `showClearOfCorners` and the view it hangs on, for `cra://debug?iconPickerArrow=`.
    private static weak var lastShown: NSPopover?
    private static weak var lastAnchor: NSView?
    static var lastArrowPlace: (anchor: Double, body: ClosedRange<Double>)? { lastAnchor.flatMap { lastShown?.arrowPlace(on: $0) } }

    /// `show` over or under `rect`, the arrow kept off the body's rounded corners where the edge of the screen pushed the
    /// body aside (PopoverArrow, #3114). The body stays where macOS put it.
    func showClearOfCorners(relativeTo rect: NSRect, of view: NSView, preferredEdge: NSRectEdge) {
        show(relativeTo: rect, of: view, preferredEdge: preferredEdge)
        Self.lastShown = self
        Self.lastAnchor = view
        guard let place = arrowPlace(on: view) else { return }
        let shift = PopoverArrow.shift(anchor: place.anchor, body: place.body)
        if shift != 0 { positioningRect = positioningRect.offsetBy(dx: shift, dy: 0) }
    }

    /// Across the screen: the middle of what the arrow points at in `view`, and the body's two sides.
    private func arrowPlace(on view: NSView) -> (anchor: Double, body: ClosedRange<Double>)? {
        guard let body = contentViewController?.view, let window = body.window, let host = view.window else { return nil }
        let across = window.convertToScreen(body.convert(body.bounds, to: nil))
        let anchor = host.convertToScreen(view.convert(positioningRect, to: nil))
        return (anchor.midX, across.minX...max(across.minX, across.maxX))
    }
}

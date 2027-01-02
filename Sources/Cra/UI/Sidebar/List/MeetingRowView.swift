import AppKit

/// Live Calendar's Show Next Meeting Link: the meeting as a row under the favorites, over the space's name, with a Join
/// button at its end. Arc's LiveCalendarItemView, from The Verge's captures of Arc 1.47 (14 June 2024, #3093): a tab
/// row's icon and name, a camera in the space's folder colour (or the emoji the meeting's name starts with), and a
/// 44 × 22 pt button in that colour with white 13 pt words. Until 30 Dec 2026 Cra hung a card of its own beside the tile,
/// made before those captures were found.
///
/// The row belongs to the favorites, so it goes where they go: into the floating sidebar, across the spaces that share
/// them, and never to another desktop or over another app (#758, #1930, #1983).
final class MeetingRowView: NSView {
    var onJoin: () -> Void = {}
    var onDismiss: () -> Void = {}
    var onOpen: () -> Void = {}

    private let icon = NSImageView()
    private let emoji = NSTextField.sidebarLabel(size: 14)
    private let title = NSTextField.sidebarLabel(size: CraMetrics.titleSize)
    private let join = MeetingRowButton()
    private let close = NSButton()
    private let fill = CALayer()
    private var colors = SidebarColors()
    private var hovered = false { didSet { if hovered != oldValue { refresh() } } }
    private var pressed = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        fill.cornerCurve = .continuous
        fill.actions = ["backgroundColor": NSNull(), "position": NSNull(), "bounds": NSNull()]
        layer?.addSublayer(fill)
        icon.image = SidebarSymbols.image("video", size: 13, weight: .medium)
        icon.imageScaling = .scaleNone
        emoji.alignment = .center
        title.lineBreakMode = .byTruncatingTail
        join.onPress = { [weak self] in self?.onJoin() }
        close.isBordered = false
        close.image = SidebarSymbols.image("xmark", size: 10, weight: .semibold)
        close.imagePosition = .imageOnly
        close.target = self
        close.action = #selector(dismiss)
        close.setAccessibilityLabel(L10n.tr("Dismiss"))
        close.isHidden = true
        for v in [icon, emoji, title, join, close] as [NSView] { addSubview(v) }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    func show(_ event: CalendarPreview.Event, palette: SpacePalette) {
        colors = SidebarColors(palette)
        let name = CalendarPreview.rowTitle(event)
        emoji.stringValue = name.emoji ?? ""
        icon.isHidden = name.emoji != nil
        title.stringValue = name.title
        title.font = .systemFont(ofSize: CraMetrics.titleSize)
        icon.contentTintColor = NSColor(palette.folderTint)
        join.color = NSColor(palette.isDark ? palette.countBadgeFill : palette.folderTint)
        setAccessibilityLabel(event.title)
        toolTip = CalendarPreview.timeRange(event)
        refresh()
        needsLayout = true
    }

    private func refresh() {
        title.textColor = colors.textPrimary
        close.contentTintColor = colors.textSecondary
        close.isHidden = !hovered
        fill.backgroundColor = (hovered ? colors.hoverFill : .clear).cgColor
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let h = bounds.height, w = bounds.width
        // A tab row's fill, icon and name (SidebarRowView, TabRowView).
        fill.frame = CGRect(x: 0, y: SidebarRowView.fillInset, width: w, height: max(0, h - 2 * SidebarRowView.fillInset))
        fill.cornerRadius = CraMetrics.rowFillCorner
        let side = CraMetrics.favicon
        icon.frame = NSRect(x: CraMetrics.rowLeading - 2, y: (h - 20) / 2, width: side + 4, height: 20)
        let eh = emoji.intrinsicContentSize.height
        emoji.frame = NSRect(x: CraMetrics.rowLeading - 4, y: (h - eh) / 2, width: side + 8, height: eh)
        let size = join.size
        // Arc's button ends where the row does. Under the pointer the row's fill needs its own margin round it.
        let inset = (h - 2 * SidebarRowView.fillInset - size.height) / 2
        join.frame = NSRect(x: w - size.width - (hovered ? max(0, inset) : 0), y: (h - size.height) / 2, width: size.width, height: size.height)
        var end = join.frame.minX - 8
        if !close.isHidden {
            close.frame = NSRect(x: end - 16, y: (h - 20) / 2, width: 20, height: 20)
            end = close.frame.minX - 4
        }
        let x = CraMetrics.rowLeading + side + CGFloat(SidebarRowLook.tabTitleGap)
        let th = title.intrinsicContentSize.height
        title.frame = NSRect(x: x - SidebarText.inset, y: (h - th) / 2, width: max(0, end - x) + SidebarText.inset, height: th)
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        !PageFirstClickPatch.bringsCraForward(event) || event.map(TestGesture.posted) == true
    }
    override func mouseDown(with event: NSEvent) { pressed = true }
    override func mouseUp(with event: NSEvent) {
        defer { pressed = false }
        if pressed, bounds.contains(convert(event.locationInWindow, from: nil)) { onOpen() }
    }
    override func accessibilityPerformPress() -> Bool { onOpen(); return true }
    @objc private func dismiss() { onDismiss() }

    /// "join=<w>x<h> end=<gap to the row's end> title=<0|1 cut short>", for cra://debug?meetingRow.
    var debugLook: String {
        layoutSubtreeIfNeeded()
        let cut = title.frame.width < title.intrinsicContentSize.width
        return String(format: "join=%.0fx%.0f end=%.0f cut=%d", join.frame.width, join.frame.height, bounds.maxX - join.frame.maxX, cut ? 1 : 0)
    }
}

/// The row's Join button: the space's colour with white words.
private final class MeetingRowButton: NSView {
    var onPress: () -> Void = {}
    var color = NSColor.controlAccentColor { didSet { refresh() } }
    private let label = NSTextField.sidebarLabel(size: 13, weight: .semibold)
    private var pressed = false { didSet { refresh() } }

    /// Arc's is 44 × 22 pt round "Join", 8 pt either side of it; a longer word makes it wider.
    var size: NSSize { NSSize(width: max(44, ceil(label.intrinsicContentSize.width - 2 * SidebarText.inset) + 16), height: 22) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        label.stringValue = L10n.tr("Join")
        label.alignment = .center
        label.textColor = .white
        addSubview(label)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(L10n.tr("Join"))
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    private func refresh() {
        layer?.backgroundColor = (pressed ? color.blended(withFraction: 0.15, of: .black) ?? color : color).cgColor
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = CraMetrics.roundness.radius(arc: 5, side: bounds.height)
        let h = label.intrinsicContentSize.height
        label.frame = NSRect(x: 0, y: (bounds.height - h) / 2, width: bounds.width, height: h)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        !PageFirstClickPatch.bringsCraForward(event) || event.map(TestGesture.posted) == true
    }
    override func mouseDown(with event: NSEvent) { pressed = true }
    override func mouseUp(with event: NSEvent) {
        defer { pressed = false }
        if pressed, bounds.contains(convert(event.locationInWindow, from: nil)) { onPress() }
    }
    override func accessibilityPerformPress() -> Bool { onPress(); return true }
}

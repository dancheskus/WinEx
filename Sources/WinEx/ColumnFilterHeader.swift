import AppKit

// Column filters in the Details view's header, as in Windows 11's Explorer: a header cell shows
// a small «⌄» at its right while the mouse is over it; the «⌄» opens the column's values with
// checkmarks. A filtered column keeps a funnel there. The model is `FileFilters`; the list
// (`FileListViewController`) keeps one per tab and applies it in `refilter`.

extension FileFilters {
    /// What the status bar says while something is filtered: «Фильтр: Тип, Размер» (nil: nothing is).
    var summary: String? {
        guard !isEmpty else { return nil }
        return L("Фильтр: %@", activeColumns.map(\.title).joined(separator: ", "))
    }

    /// A line of a column's filter menu: a value and whether it's checked.
    struct MenuEntry: Equatable {
        let value: Value
        let checked: Bool
    }

    /// What a column's filter menu lists: the values the items have plus the checked ones they
    /// no longer have, in the groups' order.
    func menuEntries(for column: FileColumn, of items: [FileItem], now: Date = Date(), calendar: Calendar = .current) -> [MenuEntry] {
        menuValues(for: column, of: items, now: now, calendar: calendar).map { MenuEntry(value: $0, checked: isChecked($0, in: column)) }
    }

    /// Whether a tab going from `old` to `new` keeps its filters: only while it stays in the same
    /// place (a refresh, the same folder loaded again); anywhere else starts unfiltered.
    static func survive(from old: Location?, to new: Location) -> Bool { old == new }
}

/// The menu of one column's filter, as Explorer's dropdown: its values as checkboxes that stay
/// open while several are checked (the list follows each click), then «Сбросить фильтр»
/// (enabled once something is checked; it closes the menu).
enum ColumnFilterMenu {
    static func make(for column: FileColumn, filters: FileFilters, items: [FileItem], now: Date = Date(),
                     toggle: @escaping (FileFilters.Value) -> Void, reset: @escaping () -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let entries = filters.menuEntries(for: column, of: items, now: now)
        if entries.isEmpty {
            let none = menu.addItem(withTitle: L("Нет значений"), action: nil, keyEquivalent: "")
            none.isEnabled = false
            return menu
        }
        let resetItem = NSMenuItem(title: L("Сбросить фильтр"), action: #selector(MenuAction.run), keyEquivalent: "")
        let resetHandler = MenuAction(reset)
        resetItem.target = resetHandler
        resetItem.representedObject = resetHandler
        var checked = Set(entries.filter(\.checked).map(\.value))
        resetItem.isEnabled = !checked.isEmpty

        var views: [FilterCheckboxView] = []
        for entry in entries {
            let view = FilterCheckboxView(title: entry.value.title, checked: entry.checked)
            view.onToggle = { isOn in
                if isOn { checked.insert(entry.value) } else { checked.remove(entry.value) }
                resetItem.isEnabled = !checked.isEmpty
                toggle(entry.value)
            }
            let item = NSMenuItem(title: entry.value.title, action: #selector(FilterCheckboxView.flip), keyEquivalent: "")
            // (Return on the highlighted line checks it too)
            item.target = view
            item.view = view
            menu.addItem(item)
            views.append(view)
        }
        // One width for every line: the widest title's
        let width = views.map(\.fittingWidth).max() ?? 0
        views.forEach { $0.setFrameSize(NSSize(width: width, height: $0.frame.height)) }
        menu.addItem(.separator())
        menu.addItem(resetItem)
        return menu
    }
}

/// A line of a filter menu: a checkbox across the whole line, highlighted under the mouse like
/// a menu item; clicking it doesn't close the menu.
final class FilterCheckboxView: NSView {
    let checkbox: NSButton
    var onToggle: ((Bool) -> Void)?
    private var hovered = false {
        didSet { if hovered != oldValue { needsDisplay = true } }
    }

    init(title: String, checked: Bool) {
        checkbox = NSButton(checkboxWithTitle: title, target: nil, action: nil)
        super.init(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        checkbox.state = checked ? .on : .off
        checkbox.font = .menuFont(ofSize: 0)
        checkbox.target = self
        checkbox.action = #selector(changed)
        checkbox.frame = NSRect(x: 14, y: 2, width: bounds.width - 28, height: 20)
        checkbox.autoresizingMask = [.width]
        addSubview(checkbox)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Wide enough for the checkbox and its title.
    var fittingWidth: CGFloat { max(160, ceil(checkbox.fittingSize.width) + 28 + 16) }

    var isChecked: Bool { checkbox.state == .on }

    @objc private func changed() { onToggle?(isChecked) }

    /// Checks or unchecks it (the menu item's action: Return on the highlighted line).
    @objc func flip() {
        checkbox.state = isChecked ? .off : .on
        changed()
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    // The whole line is the checkbox: a click anywhere on it — right of the title too — flips it
    // (the button itself only takes clicks on its box and title)
    // (`point` is in the superview's coordinates)
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }

    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { released(at: convert(event.locationInWindow, from: nil)) }

    /// The mouse let go at `point` (own coordinates): flips it when still on the line.
    func released(at point: NSPoint) { if bounds.contains(point) { flip() } }

    override func draw(_ dirtyRect: NSRect) {
        guard hovered || enclosingMenuItem?.isHighlighted == true else { return }
        NSColor.labelColor.withAlphaComponent(0.08).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 5, dy: 1), xRadius: 4, yRadius: 4).fill()
    }
}

/// The header of the Details view: remembers which column a right click hit (for «Столбец по
/// размеру содержимого») and draws the filter «⌄» and the funnel.
final class FileHeaderView: NSTableHeaderView {
    private(set) var menuColumn = -1

    /// Whether the column at an index can be filtered / is filtered (asked while drawing).
    var isFilterable: (Int) -> Bool = { _ in false }
    var isFiltered: (Int) -> Bool = { _ in false }
    /// The «⌄» of a column clicked.
    var onFilter: ((Int) -> Void)?

    /// The column under the mouse (-1: none) — its «⌄» is shown.
    private(set) var hoveredColumn = -1 {
        didSet { if hoveredColumn != oldValue { needsDisplay = true } }
    }
    /// The «⌄» under the mouse is lit.
    private var chevronHovered = false {
        didSet { if chevronHovered != oldValue { needsDisplay = true } }
    }
    private var tracking: NSTrackingArea?

    override func menu(for event: NSEvent) -> NSMenu? {
        menuColumn = column(at: convert(event.locationInWindow, from: nil))
        return super.menu(for: event)
    }

    /// Room kept free at a filterable cell's right for the «⌄» (`FilterHeaderCell`).
    static let chevronSpace: CGFloat = 20

    /// Where the «⌄» of a header cell with these bounds is: a small square at its right.
    static func chevronRect(inCell cell: NSRect) -> NSRect {
        let side = min(18, max(cell.height - 6, 10))
        return NSRect(x: cell.maxX - side - 4, y: cell.midY - side / 2, width: side, height: side)
    }

    func chevronRect(ofColumn column: Int) -> NSRect {
        Self.chevronRect(inCell: headerRect(ofColumn: column))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        hover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        hover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hoveredColumn = -1
        chevronHovered = false
    }

    private func hover(at point: NSPoint) {
        let column = column(at: point)
        hoveredColumn = column >= 0 && isFilterable(column) ? column : -1
        chevronHovered = hoveredColumn >= 0 && chevronRect(ofColumn: hoveredColumn).contains(point)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let column = column(at: point)
        // The «⌄»: the filter's menu, not sorting by the column
        if column >= 0, isFilterable(column), chevronRect(ofColumn: column).contains(point), let onFilter {
            onFilter(column)
            return
        }
        super.mouseDown(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let tableView else { return }
        for index in tableView.tableColumns.indices where !tableView.tableColumns[index].isHidden && isFilterable(index) {
            let box = chevronRect(ofColumn: index)
            guard box.intersects(dirtyRect) else { continue }
            if index == hoveredColumn {
                // Windows 11: a soft square behind the chevron, darker under the mouse
                NSColor.labelColor.withAlphaComponent(chevronHovered ? 0.12 : 0.06).setFill()
                NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
                Self.symbol(isFiltered(index) ? "line.3.horizontal.decrease" : "chevron.down",
                            color: isFiltered(index) ? .controlAccentColor : .secondaryLabelColor)?
                    .draw(centeredIn: box)
            } else if isFiltered(index) {
                Self.symbol("line.3.horizontal.decrease", color: .controlAccentColor)?.draw(centeredIn: box)
            }
        }
    }

    private static func symbol(_ name: String, color: NSColor) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
    }
}

/// A header cell that leaves room at its right for the filter «⌄» (its title and sort arrow
/// stop short of it), so the «⌄» never covers them.
final class FilterHeaderCell: NSTableHeaderCell {
    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        var frame = cellFrame
        frame.size.width = max(0, frame.width - FileHeaderView.chevronSpace)
        super.drawInterior(withFrame: frame, in: controlView)
    }
}

/// The status bar's «Фильтр: Тип, Размер · Сбросить» (hidden while nothing is filtered);
/// «Сбросить» is a link that unfilters every column.
final class FilterStatusView: NSStackView {
    var onReset: (() -> Void)?
    private let label = NSTextField(labelWithString: "")
    private let reset = NSButton(title: "", target: nil, action: nil)

    override init(frame: NSRect) {
        super.init(frame: frame)
        orientation = .horizontal
        spacing = 4
        let funnel = NSImageView()
        funnel.image = NSImage(systemSymbolName: "line.3.horizontal.decrease", accessibilityDescription: nil)
        funnel.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
        funnel.contentTintColor = .controlAccentColor
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let dot = NSTextField(labelWithString: "·")
        dot.font = .systemFont(ofSize: 12)
        dot.textColor = .secondaryLabelColor
        reset.isBordered = false
        reset.bezelStyle = .regularSquare
        reset.target = self
        reset.action = #selector(resetPressed)
        reset.attributedTitle = NSAttributedString(string: L("Сбросить"), attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.linkColor,
        ])
        reset.toolTip = L("Показать все элементы папки")
        [funnel, label, dot, reset].forEach(addArrangedSubview)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The filter's summary (`FileFilters.summary`); nil hides it.
    func show(_ summary: String?) {
        label.stringValue = summary ?? ""
        isHidden = summary == nil
    }

    @objc private func resetPressed() { onReset?() }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(convert(reset.bounds, from: reset), cursor: .pointingHand)
    }
}

private extension NSImage {
    /// Drawn at its own size in the middle of `box` (right side up in a flipped view).
    func draw(centeredIn box: NSRect) {
        let rect = NSRect(x: (box.midX - size.width / 2).rounded(), y: (box.midY - size.height / 2).rounded(),
                          width: size.width, height: size.height)
        draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

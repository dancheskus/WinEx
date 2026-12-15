import AppKit

/// Chrome-style tab strip: click to select, drag to reorder, drag far enough
/// out of the strip to tear the tab off into its own window.
final class TabBarView: NSView {
    private static let detachDistance: CGFloat = 30
    private static let maxTabWidth: CGFloat = 220
    private static let minTabWidth: CGFloat = 70
    /// Pill-shaped tabs, vertically centred in the title bar.
    private static let tabHeight: CGFloat = 30

    weak var controller: ExplorerWindowController?

    private var itemViews: [TabItemView] = []
    private let addButton = HoverCircleButton()
    /// While reordering: index of the dragged tab and its current x.
    private var dragState: (index: Int, x: CGFloat)?
    /// A tab dragged in from another window, shown in the strip before the drop (Chrome).
    private var incoming: (view: TabItemView, index: Int)?
    /// The window whose strip shows our dragged tab right now.
    private weak var mergePreview: ExplorerWindowController?
    private var slotCount: Int { itemViews.count + (incoming == nil ? 0 : 1) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: L("Новая вкладка"))
        addButton.isBordered = false
        addButton.bezelStyle = .accessoryBarAction
        addButton.target = self
        addButton.action = #selector(addTab(_:))
        addButton.toolTip = L("Новая вкладка (⌘T)")
        addSubview(addButton)
        registerForDraggedTypes(FileDrop.types + [FileDrop.sidebarLocation])
        insertionMark.wantsLayer = true
        insertionMark.layer?.cornerRadius = 1.5
        insertionMark.isHidden = true
        addSubview(insertionMark)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var screenFrame: NSRect {
        guard let window else { return .zero }
        return window.convertToScreen(convert(bounds, to: nil))
    }

    // MARK: - Model sync

    func reload() {
        guard let controller else { return }
        let existing = Dictionary(uniqueKeysWithValues: itemViews.map { ($0.tabID, $0) })
        var views: [TabItemView] = []
        for (i, tab) in controller.tabs.enumerated() {
            let view = existing[tab.id] ?? makeItemView(for: tab)
            view.title = tab.title
            view.icon = tab.location.icon
            view.isSelected = i == controller.selectedIndex
            views.append(view)
        }
        for view in itemViews where !views.contains(where: { $0 === view }) {
            view.removeFromSuperview()
        }
        itemViews = views
        needsLayout = true
    }

    private func makeItemView(for tab: ExplorerTab) -> TabItemView {
        let view = TabItemView(tabID: tab.id)
        view.onClose = { [weak self, weak view] in
            guard let self, let view, let i = self.itemViews.firstIndex(where: { $0 === view }) else { return }
            self.controller?.closeTab(at: i)
        }
        addSubview(view, positioned: .below, relativeTo: addButton)
        return view
    }

    // MARK: - Layout

    private var tabWidth: CGFloat {
        let available = bounds.width - 40
        let perTab = available / CGFloat(max(slotCount, 1))
        return min(Self.maxTabWidth, max(Self.minTabWidth, perTab))
    }

    private func frameForTab(at index: Int) -> NSRect {
        NSRect(x: CGFloat(index) * tabWidth, y: ((bounds.height - Self.tabHeight) / 2).rounded(),
               width: tabWidth, height: Self.tabHeight)
    }

    override func layout() {
        super.layout()
        layoutTabs(animated: false)
    }

    private func layoutTabs(animated: Bool) {
        if let incoming {
            let frame = frameForTab(at: incoming.index)
            if animated { incoming.view.animator().frame = frame } else { incoming.view.frame = frame }
        }
        for (i, view) in itemViews.enumerated() {
            // Tabs after an incoming one make room for it
            var frame = frameForTab(at: i + (incoming.map { i >= $0.index ? 1 : 0 } ?? 0))
            if let drag = dragState, drag.index == i {
                frame.origin.x = drag.x
                view.frame = frame
            } else if animated {
                view.animator().frame = frame
            } else {
                view.frame = frame
            }
        }
        let addX = CGFloat(slotCount) * tabWidth + 6
        addButton.frame = NSRect(x: addX, y: ((bounds.height - 24) / 2).rounded(), width: 24, height: 24)
    }

    /// While a tab from another window is over this strip: it snaps in here, the others move
    /// aside — so it's clear before the drop that the tab will join this window.
    func showIncoming(title: String, icon: NSImage?, atScreenPoint point: NSPoint) {
        let index = insertionIndex(forScreenPoint: point)
        if let incoming, incoming.index == index { return }
        let view: TabItemView
        if let current = incoming?.view {
            view = current
        } else {
            view = TabItemView(tabID: UUID())
            view.title = title
            view.icon = icon
            view.isSelected = true
            view.alphaValue = 0
            view.frame = frameForTab(at: index)
            addSubview(view, positioned: .below, relativeTo: addButton)
        }
        incoming = (view, index)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            view.animator().alphaValue = 1
            layoutTabs(animated: true)
        }
    }

    func clearIncoming() {
        guard let view = incoming?.view else { return }
        incoming = nil
        view.removeFromSuperview()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            layoutTabs(animated: true)
        }
    }

    func insertionIndex(forScreenPoint point: NSPoint) -> Int {
        guard let window else { return itemViews.count }
        let local = convert(window.convertPoint(fromScreen: point), from: nil)
        let index = Int((local.x / tabWidth).rounded())
        return min(max(index, 0), itemViews.count)
    }

    // MARK: - Files dropped on a tab

    /// The tab files are dragged over (lit up), and the timer that brings it forward if the
    /// drag stays on it — as Finder's tabs do.
    private weak var dropTab: TabItemView?
    private var springTimer: Timer?
    private static let springDelay: TimeInterval = 0.8

    /// The folder a tab shows, if files can go there: a folder, or the Trash.
    private func dropDestination(ofTabAt index: Int) -> Location? {
        guard let controller, controller.tabs.indices.contains(index) else { return nil }
        switch controller.tabs[index].location {
        case .folder(let url) where url.isFileURL && url.isBrowsableDirectory: return .folder(url)
        case .trash: return .trash
        default: return nil
        }
    }

    private func tabIndex(under info: NSDraggingInfo) -> Int? {
        let point = convert(info.draggingLocation, from: nil)
        return itemViews.firstIndex { $0.frame.contains(point) }
    }

    private func dropOperation(_ info: NSDraggingInfo, onTabAt index: Int) -> NSDragOperation {
        switch dropDestination(ofTabAt: index) {
        case .folder(let url)?:
            return FileDrop.operation(for: info, into: url)
        case .trash?:
            let urls = FileDrop.urls(info)
            guard !urls.isEmpty, info.draggingPasteboard.types?.contains(FileDrop.sidebarPlace) != true,
                  !urls.contains(where: { Places.isTrash($0.deletingLastPathComponent()) }) else { return [] }
            return .move
        default:
            return []
        }
    }

    // MARK: - Places dragged from the sidebar

    /// A place from the sidebar opens in a new tab when dropped between tabs (a bar marks where)
    /// or past them; a tab itself doesn't take it (it isn't lit up).
    private enum PlaceDrop: Equatable {
        case tab(Int)
        case newTab(at: Int)
    }

    private let insertionMark = NSView()

    private func sidebarLocation(_ info: NSDraggingInfo) -> URL? {
        info.draggingPasteboard.string(forType: FileDrop.sidebarLocation).flatMap(URL.init(string:))
    }

    /// Files dragged that are all folders (or disks): they can open in tabs.
    private func foldersToOpen(_ info: NSDraggingInfo) -> [URL]? {
        let urls = FileDrop.urls(info)
        return !urls.isEmpty && urls.allSatisfy(\.isBrowsableDirectory) ? urls : nil
    }

    private func placeDrop(at info: NSDraggingInfo) -> PlaceDrop {
        let point = convert(info.draggingLocation, from: nil)
        guard let index = itemViews.firstIndex(where: { $0.frame.minX <= point.x && point.x < $0.frame.maxX }) else {
            return point.x < 0 ? .newTab(at: 0) : .newTab(at: itemViews.count)
        }
        // Near a tab's sides: between it and its neighbour
        let frame = itemViews[index].frame
        let edge = min(14, frame.width * 0.2)
        if point.x < frame.minX + edge { return .newTab(at: index) }
        if point.x >= frame.maxX - edge { return .newTab(at: index + 1) }
        return .tab(index)
    }

    private func showPlaceDrop(_ drop: PlaceDrop?) {
        if case .tab(let index)? = drop {
            setDropTab(itemViews[index], springLoaded: false)
            itemViews[index].dropOperation = .move
        } else {
            setDropTab(nil)
        }
        guard case .newTab(let index)? = drop else { insertionMark.isHidden = true; return }
        let x = index < itemViews.count ? frameForTab(at: index).minX : frameForTab(at: max(itemViews.count - 1, 0)).maxX
        let tab = frameForTab(at: 0)
        insertionMark.frame = NSRect(x: max(0, x - 1.5), y: tab.minY + 3, width: 3, height: tab.height - 6)
        insertionMark.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        insertionMark.isHidden = false
    }

    private func openPlace(_ url: URL, _ drop: PlaceDrop) {
        guard let controller else { return }
        switch drop {
        case .tab(let index):
            controller.selectTab(at: index)
            controller.navigate(to: url)
        case .newTab(let index):
            controller.addTab(url: url)
            controller.moveTab(from: controller.selectedIndex, to: min(index, controller.tabs.count - 1))
        }
    }

    // MARK: - Dragging destination

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if sidebarLocation(sender) != nil {
            guard case .newTab = placeDrop(at: sender) else { showPlaceDrop(nil); return [] }
            showPlaceDrop(placeDrop(at: sender))
            return .move  // (all the sidebar offers in the app)
        }
        // Folders (from the file list, another window, Finder) between tabs or past them: opened in new tabs
        let drop = placeDrop(at: sender)
        if case .newTab = drop, foldersToOpen(sender) != nil, sender.draggingSourceOperationMask.contains(.generic) {
            showPlaceDrop(drop)
            return .generic
        }
        insertionMark.isHidden = true
        guard let index = tabIndex(under: sender) else { setDropTab(nil); return [] }
        let view = itemViews[index]
        if view !== dropTab { setDropTab(view) }
        let operation = dropOperation(sender, onTabAt: index)
        view.dropOperation = operation
        return operation
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { showPlaceDrop(nil) }
    override func draggingEnded(_ sender: NSDraggingInfo) { showPlaceDrop(nil) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { showPlaceDrop(nil) }
        if let url = sidebarLocation(sender) {
            guard case .newTab = placeDrop(at: sender) else { return false }
            openPlace(url, placeDrop(at: sender))
            return true
        }
        if case .newTab(let index) = placeDrop(at: sender), let folders = foldersToOpen(sender),
           sender.draggingSourceOperationMask.contains(.generic) {
            for (offset, folder) in folders.enumerated() { openPlace(folder, .newTab(at: index + offset)) }
            return true
        }
        guard let index = tabIndex(under: sender), dropOperation(sender, onTabAt: index) != [] else { return false }
        switch dropDestination(ofTabAt: index) {
        case .folder(let url)?: return FileDrop.perform(sender, into: url)
        case .trash?: FileOps.trash(FileDrop.urls(sender)); return true
        default: return false
        }
    }

    private func setDropTab(_ view: TabItemView?, springLoaded: Bool = true) {
        guard view !== dropTab else { return }
        dropTab?.dropOperation = nil
        dropTab = view
        springTimer?.invalidate()
        springTimer = nil
        guard let view else { return }
        view.dropOperation = []
        guard springLoaded else { return }
        // Held over a tab that isn't in front: it comes forward, to drop into its list
        let timer = Timer(timeInterval: Self.springDelay, repeats: false) { [weak self, weak view] _ in
            MainActor.assumeIsolated {
                guard let self, let view, view === self.dropTab,
                      let index = self.itemViews.firstIndex(where: { $0 === view }) else { return }
                self.controller?.selectTab(at: index)
            }
        }
        // (A drag runs the event-tracking mode: a timer of the default one would wait for the drop)
        RunLoop.main.add(timer, forMode: .common)
        springTimer = timer
    }

    // MARK: - Mouse

    @objc private func addTab(_ sender: Any?) {
        controller?.newTab(sender)
    }

    override func mouseDown(with event: NSEvent) {
        guard let window, let controller else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard let index = itemViews.firstIndex(where: { $0.frame.contains(point) }) else {
            // Empty strip behaves like a title bar
            WindowDragArea.handle(event, in: window)
            return
        }
        controller.selectTab(at: index)
        trackDrag(ofTabAt: index, startPoint: point, startMouse: Self.screenLocation(of: event))
    }

    override func otherMouseUp(with event: NSEvent) {
        // Middle click closes a tab
        let point = convert(event.locationInWindow, from: nil)
        if event.buttonNumber == 2, let index = itemViews.firstIndex(where: { $0.frame.contains(point) }) {
            controller?.closeTab(at: index)
        }
    }

    /// Mouse position of an event in screen coordinates.
    private static func screenLocation(of event: NSEvent) -> NSPoint {
        guard let window = event.window else { return event.locationInWindow }
        return window.convertPoint(toScreen: event.locationInWindow)
    }

    /// Runs a local event loop until mouse up. Handles reordering inside the strip,
    /// tearing a tab off into a new window, and moving that window around.
    private func trackDrag(ofTabAt startIndex: Int, startPoint: NSPoint, startMouse: NSPoint) {
        guard let window, let controller else { return }
        let grabOffsetX = startPoint.x - itemViews[startIndex].frame.minX
        var index = startIndex
        var dragging = false
        // Window that follows the mouse: either a torn-off tab's window, or our own
        // window when it has a single tab (dragging the only tab drags the window).
        var floatingWindow: NSWindow?
        var windowGrabOffset = NSPoint.zero
        var ownWindowGrab: WindowGrab?
        var lastMouse = startMouse

        while let event = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp],
                                          until: .distantFuture, inMode: .eventTracking, dequeue: true) {
            let mouse = Self.screenLocation(of: event)
            lastMouse = mouse
            if event.type == .leftMouseUp { break }

            if !dragging {
                guard hypot(mouse.x - startMouse.x, mouse.y - startMouse.y) >= 4 else { continue }
                dragging = true
                if controller.tabs.count == 1 {
                    floatingWindow = window
                    windowGrabOffset = NSPoint(x: mouse.x - window.frame.minX, y: mouse.y - window.frame.minY)
                    ownWindowGrab = WindowGrab(window: window, mouse: startMouse)
                }
            }

            if let floating = floatingWindow {
                // (The window's own: kept under the mouse from its top, its size may change on the way)
                floating.setFrameOrigin(ownWindowGrab.map { $0.origin(for: floating, mouse: mouse) }
                                        ?? NSPoint(x: mouse.x - windowGrabOffset.x, y: mouse.y - windowGrabOffset.y))
                // Over another window's tabs: the window fades out and its tab snaps into that
                // strip; away from it, the window comes back (Chrome)
                let target = AppDelegate.shared.mergeTarget(for: floating, at: mouse)
                if target !== mergePreview { mergePreview?.tabBar.clearIncoming() }
                if let target, let source = floating.windowController as? ExplorerWindowController {
                    if target !== mergePreview { target.window?.order(.below, relativeTo: floating.windowNumber) }
                    target.tabBar.showIncoming(title: source.selectedTab.title, icon: source.selectedTab.location.icon, atScreenPoint: mouse)
                    floating.alphaValue = 0
                } else {
                    floating.alphaValue = 1
                }
                mergePreview = target
                continue
            }

            let local = convert(window.convertPoint(fromScreen: mouse), from: nil)
            let outside = local.y < -Self.detachDistance || local.y > bounds.height + Self.detachDistance
            if outside {
                dragState = nil
                let newWindow = controller.detachTab(at: index)
                // Keep the grabbed point of the tab under the cursor
                let stripX = (newWindow.windowController as? ExplorerWindowController)?.tabBarOriginX ?? 0
                windowGrabOffset = NSPoint(x: stripX + grabOffsetX,
                                           y: newWindow.frame.height - startPoint.y)
                newWindow.setFrameOrigin(NSPoint(x: mouse.x - windowGrabOffset.x, y: mouse.y - windowGrabOffset.y))
                floatingWindow = newWindow
                needsLayout = true
                continue
            }

            // Reorder within the strip
            let maxX = CGFloat(itemViews.count - 1) * tabWidth
            let x = min(max(local.x - grabOffsetX, 0), maxX)
            let target = min(max(Int((x + tabWidth / 2) / tabWidth), 0), itemViews.count - 1)
            if target != index {
                controller.moveTab(from: index, to: target)
                index = target
            }
            // Keep the dragged tab on top
            addSubview(itemViews[index], positioned: .below, relativeTo: addButton)
            dragState = (index, x)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.15
                layoutTabs(animated: true)
            }
        }

        dragState = nil
        mergePreview?.tabBar.clearIncoming()
        mergePreview = nil
        if let floating = floatingWindow {
            AppDelegate.shared.windowDragEnded(floating, at: lastMouse)
            floating.alphaValue = 1
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            layoutTabs(animated: true)
        }
    }
}

/// A single tab in the strip. Mouse events on the body fall through to `TabBarView`.
final class TabItemView: NSView {
    let tabID: UUID
    var onClose: (() -> Void)?

    var title = "" {
        didSet { label.stringValue = title; toolTip = title }
    }
    var icon: NSImage? {
        didSet { iconView.image = icon }
    }
    var isSelected = false {
        didSet { needsDisplay = true; label.textColor = isSelected ? .labelColor : .secondaryLabelColor }
    }

    /// Files are dragged over this tab: nil when not; the operation a drop would do ([] when
    /// they can't go there).
    var dropOperation: NSDragOperation? {
        didSet { if dropOperation != oldValue { needsDisplay = true } }
    }

    private let label = NSTextField(labelWithString: "")
    private let iconView = PlainImageView()
    private let closeButton = HoverCircleButton()

    init(tabID: UUID) {
        self.tabID = tabID
        super.init(frame: .zero)
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.lineBreakMode = .byTruncatingTail
        label.textColor = .secondaryLabelColor
        iconView.imageScaling = .scaleProportionallyDown
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: L("Закрыть вкладку"))?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        closeButton.isBordered = false
        closeButton.target = self
        closeButton.action = #selector(close(_:))
        closeButton.toolTip = L("Закрыть вкладку (⌘W)")
        [iconView, label, closeButton].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// Tabs sit in the title bar area; non-opaque views there default to "drag the window",
    /// and the window server would move the window before we ever see the drag.
    override var mouseDownCanMoveWindow: Bool { false }

    @objc private func close(_ sender: Any?) { onClose?() }

    override func layout() {
        super.layout()
        let midY = bounds.midY
        iconView.frame = NSRect(x: 10, y: midY - 8, width: 16, height: 16)
        closeButton.frame = NSRect(x: bounds.width - 28, y: midY - 10, width: 20, height: 20)
        let labelHeight = label.intrinsicContentSize.height
        label.frame = NSRect(x: 32, y: midY - labelHeight / 2,
                             width: max(0, closeButton.frame.minX - 34), height: labelHeight)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard frame.contains(point) else { return nil }
        let local = convert(point, from: superview)
        return closeButton.frame.contains(local) ? closeButton : self
    }

    override func draw(_ dirtyRect: NSRect) {
        let pill = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 0), xRadius: 9, yRadius: 9)
        // Files dragged over it that can go there: lit up in the accent colour, ringed
        if let dropOperation, dropOperation != [] {
            NSColor.controlAccentColor.withAlphaComponent(0.28).setFill()
            pill.fill()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 3, dy: 1), xRadius: 8, yRadius: 8)
            ring.lineWidth = 2
            NSColor.controlAccentColor.setStroke()
            ring.stroke()
            return
        }
        // macOS 26 tabs: a soft pill for the selected one, a lighter one under the mouse
        guard isSelected || hovering else { return }
        (isSelected ? NSColor.labelColor.withAlphaComponent(0.12) : NSColor.labelColor.withAlphaComponent(0.05)).setFill()
        pill.fill()
    }

    private var hovering = false { didSet { if hovering != oldValue { needsDisplay = true } } }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    /// Picks the hover back up if an entered was missed
    override func mouseMoved(with event: NSEvent) { hovering = true }

    /// Tabs move under a still mouse (one opened, closed or dragged), and no entered or exited
    /// comes then: look where the mouse really is.
    private func refreshHover() {
        guard let window, window.isKeyWindow, !isHiddenOrHasHiddenAncestor else { hovering = false; return }
        hovering = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(newOrigin)
        refreshHover()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        refreshHover()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refreshHover()
    }
}

/// A tab's ✕ and the new-tab +: like Chrome's, a round patch shows up behind it while the mouse is over it,
/// a little darker while it's pressed.
final class HoverCircleButton: NSButton {
    private var hovering = false { didSet { if hovering != oldValue { needsDisplay = true } } }

    override var isHighlighted: Bool { didSet { needsDisplay = true } }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func mouseMoved(with event: NSEvent) { hovering = true }

    /// The button can move out from under a still mouse (the + after a new tab, a ✕ after its tab
    /// closes), and no mouseExited comes then: look where the mouse really is.
    private func refreshHover() {
        guard let window, window.isKeyWindow, !isHiddenOrHasHiddenAncestor else { hovering = false; return }
        hovering = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(newOrigin)
        refreshHover()
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)  // returns once the click is over and the action has run
        DispatchQueue.main.async { [weak self] in self?.refreshHover() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refreshHover()
    }

    override func draw(_ dirtyRect: NSRect) {
        if hovering || isHighlighted {
            NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.22 : 0.12).setFill()
            NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1)).fill()
        }
        // The symbol is drawn here, centred on the circle to the pixel: NSButton's own drawing
        // put it a little off the circle's middle.
        guard let image else { return }
        let size = image.size
        let rect = backingAlignedRect(NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                                             width: size.width, height: size.height),
                                      options: .alignAllEdgesNearest)
        let color: NSColor = hovering || isHighlighted ? .labelColor : .secondaryLabelColor
        let tinted = NSImage(size: size, flipped: false) { box in
            image.draw(in: box)
            color.set()
            box.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(in: rect)
    }
}

/// Where a window was grabbed, kept under the mouse while it's dragged: measured from its top
/// edge, and across as a share of its width — macOS gives a window taken off half of the screen
/// its own size back during the drag, and the grabbed point must stay under the mouse then too
/// (kept from the bottom-left corner, the top went far below the mouse).
struct WindowGrab {
    private let fromTop: CGFloat
    private let across: CGFloat

    init(window: NSWindow, mouse: NSPoint) {
        fromTop = window.frame.maxY - mouse.y
        across = window.frame.width > 0 ? (mouse.x - window.frame.minX) / window.frame.width : 0
    }

    func origin(for window: NSWindow, mouse: NSPoint) -> NSPoint {
        let size = window.frame.size
        return NSPoint(x: mouse.x - across * size.width, y: mouse.y + fromTop - size.height)
    }
}

/// Title bar behaviour for windows that aren't movable by the window server:
/// drag moves the window, double-click zooms (or minimizes, per System Settings).
final class WindowDragArea: NSView {
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        Self.handle(event, in: window)
    }

    static func handle(_ event: NSEvent, in window: NSWindow) {
        if event.clickCount == 2 {
            let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize"
            if action == "Minimize" { window.performMiniaturize(nil) } else if action != "None" { window.performZoom(nil) }
            return
        }
        let grab = WindowGrab(window: window, mouse: NSEvent.mouseLocation)
        while let next = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture,
                                         inMode: .eventTracking, dequeue: true) {
            if next.type == .leftMouseUp { break }
            var frame = window.frame
            frame.origin = grab.origin(for: window, mouse: NSEvent.mouseLocation)
            // Keep the title bar below the menu bar, like the system does
            if let screen = window.screen ?? NSScreen.main {
                frame.origin.y = min(frame.origin.y, screen.visibleFrame.maxY - frame.height)
            }
            window.setFrameOrigin(frame.origin)
        }
    }
}

import AppKit

/// Watches the startup disk's free space (once a minute while WinEx runs) and tells the
/// windows when it runs low; a dismissed warning comes back only when another 2 GB is gone.
@MainActor
final class LowSpaceMonitor {
    static let shared = LowSpaceMonitor()
    static let didChange = Notification.Name("WinExLowSpaceDidChange")

    /// The disk watched and its figures when low (nil: enough space, or dismissed).
    private(set) var warning: (disk: URL, free: Int64)?
    private var dismissedAt: Int64?
    private var timer: Timer?
    let disk = URL(fileURLWithPath: "/")

    /// Free space below which the disk counts as low: 10 GB, or a tenth of a small disk.
    nonisolated static func threshold(total: Int64) -> Int64 { min(10_000_000_000, total / 10) }

    /// Warn now? Low, and not dismissed — or 2 GB less free than when it was dismissed.
    nonisolated static func shouldWarn(free: Int64, total: Int64, dismissedAt: Int64?) -> Bool {
        guard total > 0, free < threshold(total: total) else { return false }
        guard let dismissedAt else { return true }
        return free <= dismissedAt - 2_000_000_000
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 60, repeats: true) { _ in MainActor.assumeIsolated { LowSpaceMonitor.shared.check() } }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        check()
    }

    func check() {
        let disk = disk
        DispatchQueue.global(qos: .utility).async {
            let figures = Self.debugFigures ?? DrivesView.readSize(disk)
            DispatchQueue.main.async { MainActor.assumeIsolated { LowSpaceMonitor.shared.update(free: figures.free, total: figures.total) } }
        }
    }

    private func update(free: Int64?, total: Int64?) {
        guard let free, let total else { return }
        // Space came back: a later shortage warns again
        if free >= Self.threshold(total: total) + 1_000_000_000 { dismissedAt = nil }
        let next: (disk: URL, free: Int64)? = Self.shouldWarn(free: free, total: total, dismissedAt: dismissedAt) ? (disk, free) : nil
        if dismissedAt != nil, next != nil { dismissedAt = nil }
        guard next?.free != warning?.free || (next == nil) != (warning == nil) else { return }
        warning = next
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    func dismiss() {
        guard let warning else { return }
        dismissedAt = warning.free
        self.warning = nil
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    #if DEBUG
    /// Scenarios: figures to use instead of the disk's.
    nonisolated(unsafe) static var debugFigures: (total: Int64?, free: Int64?)?
    #else
    nonisolated static var debugFigures: (total: Int64?, free: Int64?)? { nil }
    #endif
}

/// The card in the screen's bottom-right corner, over every app: «WinEx», «Мало места на диске»,
/// «Закрыть» and «Анализ места» (WinEx forward with the disk's analysis); only the buttons act.
@MainActor
final class LowSpacePopup: NSObject {
    static let shared = LowSpacePopup()
    private var panel: NSPanel?
    private let text = NSTextField(labelWithString: "")
    private var observer: NSObjectProtocol?

    /// Starts watching the disk; the card comes and goes with the monitor's warning.
    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: LowSpaceMonitor.didChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LowSpacePopup.shared.sync() }
        }
        LowSpaceMonitor.shared.start()
    }

    var isShown: Bool { panel?.isVisible == true }
    var debugText: String { isShown && LowSpaceMonitor.shared.warning != nil ? text.stringValue : "" }
    var debugPanel: NSPanel? { panel }

    private func sync() {
        guard let warning = LowSpaceMonitor.shared.warning else { return hide() }
        text.stringValue = L("Мало места на диске: свободно %@", SpaceSunburstView.bytes(warning.free))
        NoticeCard.show(panel ?? makePanel())
    }

    private func hide() { NoticeCard.hide(panel) }

    private func makePanel() -> NSPanel {
        let close = NSButton(title: L("Закрыть"), target: self, action: #selector(dismiss))
        let analyse = NSButton(title: L("Анализ места"), target: self, action: #selector(analyse))
        let panel = NoticeCard.makePanel(symbol: "exclamationmark.triangle.fill", tint: .systemYellow, text: text, buttons: [close, analyse])
        self.panel = panel
        return panel
    }

    @objc private func dismiss() { LowSpaceMonitor.shared.dismiss() }

    @objc private func analyse() { open() }

    /// WinEx forward, with the disk's «Анализ места»; the card goes until the disk gets fuller still.
    private func open() {
        NSApp.activate()
        SpaceAnalysisWindowController.show(for: LowSpaceMonitor.shared.disk)
        LowSpaceMonitor.shared.dismiss()
    }
}

/// The look of WinEx's corner cards (low space, updated): a panel over every app, like a system
/// notification — «WinEx» on top, a symbol and what happened, then the buttons (the last is the
/// default). Only the buttons act; a click elsewhere on the card neither opens nor closes it.
@MainActor
enum NoticeCard {
    /// The symbol beside the text (to change it on a card already made).
    static let symbolID = NSUserInterfaceItemIdentifier("noticeSymbol")

    static func makePanel(symbol: String, tint: NSColor, text: NSTextField, buttons: [NSButton]) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 90),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let card = Card()
        card.material = .hudWindow
        card.blendingMode = .behindWindow
        card.state = .active
        card.wantsLayer = true
        card.layer?.cornerRadius = 14
        card.layer?.masksToBounds = true
        card.layer?.borderWidth = 1
        card.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor

        let appIcon = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        appIcon.imageScaling = .scaleProportionallyUpOrDown
        let appName = NSTextField(labelWithString: "WinEx")
        appName.font = .systemFont(ofSize: 11, weight: .semibold)
        appName.textColor = .secondaryLabelColor
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = .init(pointSize: 15, weight: .regular)
        icon.contentTintColor = tint
        icon.identifier = symbolID
        text.font = .systemFont(ofSize: 13, weight: .semibold)
        buttons.last?.keyEquivalent = "\r"
        for button in buttons { button.bezelStyle = .rounded; button.controlSize = .regular }
        for view in [appIcon, appName, icon, text] + buttons as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(view)
        }
        var constraints = [
            appIcon.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            appIcon.topAnchor.constraint(equalTo: card.topAnchor, constant: 11),
            appIcon.widthAnchor.constraint(equalToConstant: 16),
            appIcon.heightAnchor.constraint(equalToConstant: 16),
            appName.leadingAnchor.constraint(equalTo: appIcon.trailingAnchor, constant: 6),
            appName.centerYAnchor.constraint(equalTo: appIcon.centerYAnchor),
            icon.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            icon.centerYAnchor.constraint(equalTo: text.centerYAnchor),
            text.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            text.topAnchor.constraint(equalTo: appIcon.bottomAnchor, constant: 10),
            text.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -16),
            card.widthAnchor.constraint(greaterThanOrEqualToConstant: 340),
        ]
        // The buttons in a row on the right, the default last
        var next = card.trailingAnchor, gap: CGFloat = -14
        for button in buttons.reversed() {
            constraints.append(button.trailingAnchor.constraint(equalTo: next, constant: gap))
            constraints.append(button.topAnchor.constraint(equalTo: text.bottomAnchor, constant: 12))
            constraints.append(button.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12))
            next = button.leadingAnchor
            gap = -8
        }
        if let first = buttons.first {
            constraints.append(first.leadingAnchor.constraint(greaterThanOrEqualTo: card.leadingAnchor, constant: 14))
        }
        NSLayoutConstraint.activate(constraints)
        panel.contentView = card
        return panel
    }

    /// Fades the panel in at the screen's bottom-right corner, `above` points up from the bottom.
    static func show(_ panel: NSPanel, above: CGFloat = 0) {
        panel.contentView?.layoutSubtreeIfNeeded()
        let size = panel.contentView?.fittingSize ?? NSSize(width: 360, height: 90)
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let area = screen.visibleFrame
        panel.setFrame(NSRect(x: area.maxX - size.width - 16, y: area.minY + 16 + above, width: size.width, height: size.height), display: true)
        guard !panel.isVisible else { return }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            panel.animator().alphaValue = 1
        }
    }

    static func hide(_ panel: NSPanel?) {
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            panel.animator().alphaValue = 0
        }, completionHandler: { MainActor.assumeIsolated { panel.orderOut(nil) } })
    }
}

/// The card: only its buttons do something (a click elsewhere on it neither opens nor closes it).
private final class Card: NSVisualEffectView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

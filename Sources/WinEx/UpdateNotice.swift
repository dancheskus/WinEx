import AppKit

/// After an update: the corner card «WinEx обновлён до версии …» (or that it didn't install), with
/// «Закрыть» and «Посмотреть изменения» (the details: what's new, a link to the releases; «Подробнее»
/// when it didn't install). A bar along its top
/// runs out from right to left in 5 seconds, and then the card goes by itself. While the mouse is
/// over the card, the time and the bar stand still; they go on when it leaves.
@MainActor
final class UpdatePopup: NSObject {
    static let shared = UpdatePopup()
    static let duration: TimeInterval = 5

    private var panel: NSPanel?
    private let text = NSTextField(labelWithString: "")
    private let bar = NSView()
    private let openButton = NSButton(title: "", target: nil, action: nil)
    private var details: (() -> Void)?
    private var closing: DispatchWorkItem?
    /// Time left before the card goes, and when that is (nil while paused under the mouse).
    private var remaining: TimeInterval = 0
    private var deadline: Date?
    private var hovered = false

    var isShown: Bool { panel?.isVisible == true && details != nil }
    var debugText: String { isShown ? text.stringValue : "" }
    var debugPanel: NSPanel? { panel }
    var debugBar: CALayer? { bar.layer }

    /// Shows the card; `open` is what its second button does (after the card has gone).
    func show(_ message: String, failed: Bool, open: @escaping () -> Void) {
        text.stringValue = message
        details = open
        openButton.title = failed ? L("Подробнее") : L("Посмотреть изменения")
        let panel = panel ?? makePanel()
        panel.contentView?.needsLayout = true
        if let icon = panel.contentView?.subviews.first(where: { $0.identifier == NoticeCard.symbolID }) as? NSImageView {
            icon.image = NSImage(systemSymbolName: failed ? "exclamationmark.triangle.fill" : "arrow.down.circle.fill", accessibilityDescription: nil)
            icon.contentTintColor = failed ? .systemYellow : .systemGreen
        }
        // Over the low-space card when that one is up
        let below = LowSpacePopup.shared.isShown ? (LowSpacePopup.shared.debugPanel?.frame.height ?? 0) + 10 : 0
        NoticeCard.show(panel, above: below)
        runBar()
        remaining = Self.duration
        hovered = false
        scheduleClosing()
        // Shown under the mouse: stands still until it leaves
        if panel.frame.contains(NSEvent.mouseLocation) { mouseEntered(with: nil) }
    }

    private func scheduleClosing() {
        closing?.cancel()
        let closing = DispatchWorkItem { [weak self] in self?.dismiss() }
        self.closing = closing
        deadline = Date().addingTimeInterval(remaining)
        DispatchQueue.main.asyncAfter(deadline: .now() + remaining, execute: closing)
    }

    /// The mouse over the card: the time stops, the bar too.
    // (Named as AppKit sends them to a tracking area's owner: not an NSResponder, Swift would
    // call them «mouseEnteredWith:», and the card never heard the mouse)
    @objc(mouseEntered:) func mouseEntered(with event: NSEvent?) {
        guard !hovered, details != nil, let deadline else { return }
        hovered = true
        closing?.cancel()
        closing = nil
        remaining = max(0, deadline.timeIntervalSinceNow)
        self.deadline = nil
        guard let fill = bar.layer?.sublayers?.first else { return }
        let now = fill.convertTime(CACurrentMediaTime(), from: nil)
        fill.speed = 0
        fill.timeOffset = now
    }

    /// The mouse gone: the rest of the time runs on, the bar from where it stood.
    @objc(mouseExited:) func mouseExited(with event: NSEvent?) {
        guard hovered else { return }
        hovered = false
        guard details != nil else { return }
        if let fill = bar.layer?.sublayers?.first {
            let pausedAt = fill.timeOffset
            fill.speed = 1
            fill.timeOffset = 0
            fill.beginTime = 0
            fill.beginTime = fill.convertTime(CACurrentMediaTime(), from: nil) - pausedAt
        }
        scheduleClosing()
    }

    private func makePanel() -> NSPanel {
        let close = NSButton(title: L("Закрыть"), target: self, action: #selector(dismiss))
        openButton.target = self
        openButton.action = #selector(openDetails)
        let panel = NoticeCard.makePanel(symbol: "arrow.down.circle.fill", tint: .systemGreen, text: text, buttons: [close, openButton])
        if let card = panel.contentView {
            card.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
            // The time left: a thin bar along the top edge (the card's rounded corners clip it)
            bar.wantsLayer = true
            bar.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(bar)
            NSLayoutConstraint.activate([
                bar.leadingAnchor.constraint(equalTo: card.leadingAnchor),
                bar.trailingAnchor.constraint(equalTo: card.trailingAnchor),
                bar.topAnchor.constraint(equalTo: card.topAnchor),
                bar.heightAnchor.constraint(equalToConstant: 3),
            ])
        }
        self.panel = panel
        return panel
    }

    /// The bar from full width down to nothing, its right end moving left, over `duration`.
    private func runBar() {
        bar.superview?.layoutSubtreeIfNeeded()
        guard let host = bar.layer else { return }
        host.sublayers?.forEach { $0.removeFromSuperlayer() }
        let fill = CALayer()
        fill.backgroundColor = NSColor.controlAccentColor.cgColor
        fill.anchorPoint = CGPoint(x: 0, y: 0.5)
        fill.bounds = CGRect(x: 0, y: 0, width: bar.bounds.width, height: bar.bounds.height)
        fill.position = CGPoint(x: 0, y: bar.bounds.height / 2)
        fill.transform = CATransform3DMakeScale(0, 1, 1)
        host.addSublayer(fill)
        let shrink = CABasicAnimation(keyPath: "transform.scale.x")
        shrink.fromValue = 1
        shrink.toValue = 0
        shrink.duration = Self.duration
        shrink.timingFunction = CAMediaTimingFunction(name: .linear)
        fill.add(shrink, forKey: "shrink")
    }

    @objc func dismiss() {
        closing?.cancel()
        closing = nil
        deadline = nil
        hovered = false
        details = nil
        NoticeCard.hide(panel)
    }

    @objc private func openDetails() {
        let open = details
        dismiss()
        open?()
    }
}

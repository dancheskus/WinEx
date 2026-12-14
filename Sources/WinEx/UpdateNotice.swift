import AppKit

/// After an update: the corner card «WinEx обновлён до версии …» (or that it didn't install), with
/// «Закрыть» and «Посмотреть изменения» (the details: what's new, a link to the releases; «Подробнее»
/// when it didn't install). A bar along its top
/// runs out from right to left in 5 seconds, and then the card goes by itself.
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
        closing?.cancel()
        let closing = DispatchWorkItem { [weak self] in self?.dismiss() }
        self.closing = closing
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.duration, execute: closing)
    }

    private func makePanel() -> NSPanel {
        let close = NSButton(title: L("Закрыть"), target: self, action: #selector(dismiss))
        openButton.target = self
        openButton.action = #selector(openDetails)
        let panel = NoticeCard.makePanel(symbol: "arrow.down.circle.fill", tint: .systemGreen, text: text, buttons: [close, openButton])
        if let card = panel.contentView {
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
        details = nil
        NoticeCard.hide(panel)
    }

    @objc private func openDetails() {
        let open = details
        dismiss()
        open?()
    }
}

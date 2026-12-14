import AppKit

/// «Пора очистить Корзину»: after something is put in the Trash from WinEx, the Trash is measured;
/// bigger than the limit set in Settings (2 GB by default), the corner card says so, with
/// «Игнорировать» and «Очистить Корзину» (the usual question first). Ignored, it comes back only
/// when the Trash has grown by another limit's worth; emptied below the limit, it starts over.
@MainActor
final class TrashReminder {
    static let shared = TrashReminder()
    static let didChange = Notification.Name("WinExTrashReminderDidChange")

    /// The Trash's size when it's over the limit and the card is up (nil: no card).
    private(set) var warning: Int64?
    private var measuring = false
    private var again = false

    /// The limits offered in Settings, in GB.
    nonisolated static let limitChoices = [1, 2, 5, 10, 20, 50]
    nonisolated static let gb: Int64 = 1_000_000_000

    /// Remind now? Over the limit, and not ignored — or a limit's worth more than when it was.
    nonisolated static func shouldRemind(size: Int64, limit: Int64, ignoredAt: Int64?) -> Bool {
        guard limit > 0, size > limit else { return false }
        guard let ignoredAt else { return true }
        return size >= ignoredAt + limit
    }

    /// What's in `folder`, on disk (allocated sizes, packages and hidden files included); nil when
    /// it can't be read (the Trash without Full Disk Access).
    nonisolated static func size(of folder: URL) -> Int64? {
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) != nil,
              let items = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true })
        else { return nil }
        var total: Int64 = 0
        for case let url as URL in items {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        return total
    }

    /// When WinEx is done putting things in the Trash (or taking them out of it): measures it.
    func trashChanged() {
        guard Settings.trashReminder || warning != nil else { return }
        TrashReminderPopup.shared.start()
        guard !measuring else { again = true; return }
        measuring = true
        let trash = Places.trashURL
        DispatchQueue.global(qos: .utility).async {
            let size = Self.debugSize ?? Self.size(of: trash)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let shared = TrashReminder.shared
                    shared.measuring = false
                    if let size { shared.update(size: size) }
                    if shared.again { shared.again = false; shared.trashChanged() }
                }
            }
        }
    }

    private static let ignoredKey = "trashReminderIgnoredAt"
    private var ignoredAt: Int64? {
        get { (AppDefaults.store.object(forKey: Self.ignoredKey) as? NSNumber)?.int64Value }
        set { if let newValue { AppDefaults.store.set(NSNumber(value: newValue), forKey: Self.ignoredKey) } else { AppDefaults.store.removeObject(forKey: Self.ignoredKey) } }
    }

    private func update(size: Int64) {
        let limit = Settings.trashReminderLimit
        // Emptied (below the limit again): a later overflow reminds again
        if size <= limit { ignoredAt = nil }
        let next: Int64? = Settings.trashReminder && Self.shouldRemind(size: size, limit: limit, ignoredAt: ignoredAt) ? size : nil
        if next != nil { ignoredAt = nil }
        guard next != warning else { return }
        warning = next
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// «Игнорировать»: gone until the Trash grows by another limit's worth.
    func ignore() {
        guard let warning else { return }
        ignoredAt = warning
        self.warning = nil
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// The card goes without anything remembered (switched off, or «Очистить Корзину» pressed).
    func withdraw() {
        guard warning != nil else { return }
        warning = nil
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    #if DEBUG
    /// Scenarios: the Trash's size to use instead of measuring it.
    nonisolated(unsafe) static var debugSize: Int64?
    /// Scenarios: what «Очистить Корзину» does instead of asking and emptying.
    static var debugEmpty: (() -> Void)?
    #else
    nonisolated static var debugSize: Int64? { nil }
    #endif
}

/// The card in the screen's bottom-right corner (the look of «Мало места на диске»): «Пора
/// очистить Корзину», how much the files in it take up, «Игнорировать» and «Очистить Корзину».
@MainActor
final class TrashReminderPopup: NSObject {
    static let shared = TrashReminderPopup()
    private var panel: NSPanel?
    private let text = NSTextField(labelWithString: "")
    private var observer: NSObjectProtocol?

    var isShown: Bool { panel?.isVisible == true && TrashReminder.shared.warning != nil }
    var debugText: String { isShown ? text.stringValue : "" }
    var debugPanel: NSPanel? { panel }

    /// The card comes and goes with the reminder (made on first use: nothing runs until then).
    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: TrashReminder.didChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { TrashReminderPopup.shared.sync() }
        }
    }

    private func sync() {
        guard let size = TrashReminder.shared.warning else { return NoticeCard.hide(panel) }
        let title = L("Пора очистить Корзину")
        let detail = L("Файлы в Корзине занимают %@.", SpaceSunburstView.bytes(size))
        let shown = NSMutableAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.labelColor])
        shown.append(NSAttributedString(string: "\n" + detail, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor]))
        text.attributedStringValue = shown
        let panel = panel ?? makePanel()
        panel.contentView?.needsLayout = true
        // Over the other corner cards when they're up
        var above: CGFloat = 0
        for other in [LowSpacePopup.shared.isShown ? LowSpacePopup.shared.debugPanel : nil,
                      UpdatePopup.shared.isShown ? UpdatePopup.shared.debugPanel : nil] {
            if let other, other.isVisible { above += other.frame.height + 10 }
        }
        NoticeCard.show(panel, above: above)
    }

    private func makePanel() -> NSPanel {
        let ignore = NSButton(title: L("Игнорировать"), target: self, action: #selector(ignore))
        let empty = NSButton(title: L("Очистить Корзину"), target: self, action: #selector(empty))
        text.maximumNumberOfLines = 2
        let panel = NoticeCard.makePanel(symbol: "trash.fill", tint: .systemOrange, text: text, buttons: [ignore, empty])
        self.panel = panel
        return panel
    }

    @objc private func ignore() { TrashReminder.shared.ignore() }

    /// WinEx forward and the usual «Очистить Корзину?»; the card goes either way (emptied, the
    /// Trash is measured again; cancelled, it comes back with the next thing put in the Trash).
    @objc private func empty() {
        TrashReminder.shared.withdraw()
        #if DEBUG
        if let debugEmpty = TrashReminder.debugEmpty { return debugEmpty() }
        #endif
        NSApp.activate()
        Places.emptyTrash()
    }

    #if DEBUG
    func debugPress(_ title: String) {
        guard let button = panel?.contentView?.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == title }) else { return }
        button.performClick(nil)
    }
    #endif
}

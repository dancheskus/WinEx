import AppKit

/// «Просмотреть и удалить…» of the space analysis: a sheet listing the marked items (path, size,
/// a checkbox each), then all of them into the Trash at once (one ⌘Z), then what came of it —
/// with «Удалить их из Корзины навсегда», which deletes only those items, after asking.
@MainActor
final class SpaceRemoval: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    struct Item {
        let url: URL
        let size: Int64
        let items: Int
        var checked = true
    }

    private static var running: [SpaceRemoval] = []

    private let parent: NSWindow
    private var items: [Item]
    private let onRemoved: ([URL]) -> Void
    private var sheet: NSPanel?
    private let table = NSTableView()
    private let summary = NSTextField(labelWithString: "")
    private let removeButton = NSButton(title: L("Переместить в Корзину"), target: nil, action: nil)

    /// Marked items: those inside another marked one go with it.
    static func items(from marked: [URL: (size: Int64, items: Int)]) -> [Item] {
        SpaceTree.outermost(Array(marked.keys)).map { Item(url: $0, size: marked[$0]?.size ?? 0, items: marked[$0]?.items ?? 0) }
            .sorted { $0.size > $1.size }
    }

    /// The figures at the bottom: checked items, their files and folders, their size.
    static func total(_ items: [Item]) -> (count: Int, objects: Int, size: Int64) {
        let checked = items.filter(\.checked)
        return (checked.count, checked.reduce(0) { $0 + $1.items + 1 }, checked.reduce(0) { $0 + $1.size })
    }

    /// `onRemoved`: the original URLs that went to the Trash.
    static func review(_ marked: [URL: (size: Int64, items: Int)], on window: NSWindow, onRemoved: @escaping ([URL]) -> Void) {
        let removal = SpaceRemoval(parent: window, items: items(from: marked), onRemoved: onRemoved)
        running.append(removal)
        #if DEBUG
        debugLast = removal
        #endif
        removal.showReview()
    }

    private init(parent: NSWindow, items: [Item], onRemoved: @escaping ([URL]) -> Void) {
        self.parent = parent
        self.items = items
        self.onRemoved = onRemoved
    }

    private func finish() {
        if let sheet { parent.endSheet(sheet) }
        sheet = nil
        Self.running.removeAll { $0 === self }
    }

    // MARK: Review

    private func makeSheet(width: CGFloat, height: CGFloat) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
        let background = NSVisualEffectView()
        background.material = .windowBackground
        background.blendingMode = .behindWindow
        panel.contentView = background
        return panel
    }

    private func showReview() {
        let panel = makeSheet(width: 620, height: 440)
        let content = panel.contentView!
        let title = NSTextField(labelWithString: L("Проверьте перед удалением"))
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        let note = NSTextField(wrappingLabelWithString: L("Отмеченное будет перемещено в Корзину. Вернуть всё можно одной командой «Отменить» (⌘Z)."))
        note.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize: 12)

        let column = NSTableColumn(identifier: .init("item"))
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 44
        table.style = .inset
        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = false
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        table.backgroundColor = .clear

        summary.font = .systemFont(ofSize: 13, weight: .medium)
        let cancel = NSButton(title: L("Отмена"), target: self, action: #selector(cancelReview))
        cancel.keyEquivalent = "\u{1b}"
        removeButton.target = self
        removeButton.action = #selector(moveToTrash)
        removeButton.keyEquivalent = "\r"
        removeButton.hasDestructiveAction = true

        for view in [title, note, scroll, summary, cancel, removeButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            title.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            note.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 6),
            note.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            note.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            scroll.topAnchor.constraint(equalTo: note.bottomAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            scroll.bottomAnchor.constraint(equalTo: removeButton.topAnchor, constant: -14),
            removeButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            removeButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -18),
            cancel.trailingAnchor.constraint(equalTo: removeButton.leadingAnchor, constant: -8),
            cancel.centerYAnchor.constraint(equalTo: removeButton.centerYAnchor),
            summary.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            summary.centerYAnchor.constraint(equalTo: removeButton.centerYAnchor),
            summary.trailingAnchor.constraint(lessThanOrEqualTo: cancel.leadingAnchor, constant: -12),
        ])
        updateSummary()
        sheet = panel
        parent.beginSheet(panel)
    }

    private func updateSummary() {
        let total = Self.total(items)
        summary.stringValue = L("Выбрано: %@ · %@ объектов · %@", "\(total.count)", SpaceSunburstView.count(total.objects),
                                SpaceSunburstView.bytes(total.size))
        removeButton.isEnabled = total.count > 0
    }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = items[row]
        let cell = NSView()
        let check = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggle(_:)))
        check.state = item.checked ? .on : .off
        check.tag = row
        let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: item.url.path))
        icon.imageScaling = .scaleProportionallyUpOrDown
        let name = NSTextField(labelWithString: FileManager.default.displayName(atPath: item.url.path))
        name.font = .systemFont(ofSize: 13, weight: .medium)
        name.lineBreakMode = .byTruncatingMiddle
        let path = NSTextField(labelWithString: (item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
        path.font = .systemFont(ofSize: 11)
        path.textColor = .secondaryLabelColor
        path.lineBreakMode = .byTruncatingHead
        let size = NSTextField(labelWithString: SpaceSunburstView.bytes(item.size))
        size.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        size.alignment = .right
        for view in [check, icon, name, path, size] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(view)
        }
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            check.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            check.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.leadingAnchor.constraint(equalTo: check.trailingAnchor, constant: 6),
            icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 32),
            icon.heightAnchor.constraint(equalToConstant: 32),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            name.topAnchor.constraint(equalTo: cell.topAnchor, constant: 5),
            name.trailingAnchor.constraint(lessThanOrEqualTo: size.leadingAnchor, constant: -10),
            path.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            path.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 1),
            path.trailingAnchor.constraint(lessThanOrEqualTo: size.leadingAnchor, constant: -10),
            size.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
            size.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            size.widthAnchor.constraint(equalToConstant: 90),
        ])
        return cell
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

    @objc private func toggle(_ sender: NSButton) {
        guard items.indices.contains(sender.tag) else { return }
        items[sender.tag].checked = sender.state == .on
        updateSummary()
    }

    @objc private func cancelReview() { finish() }

    // MARK: Trash

    @objc private func moveToTrash() {
        let checked = items.filter(\.checked)
        if let sheet { parent.endSheet(sheet) }
        sheet = nil
        let urls = checked.map(\.url)
        guard !urls.isEmpty else { return finish() }
        // An app among them: what it left in the Libraries is offered too, as when trashed elsewhere
        let apps = urls.compactMap(AppUninstall.app(at:))
        FileOperations.start(.trash, urls) { [weak self] result in
            if !apps.isEmpty {
                UninstallWindowController.offerLeftovers(of: apps, trashed: Dictionary(result.done.map { ($0.from, $0.to) }, uniquingKeysWith: { a, _ in a }))
            }
            guard let self else { return }
            let moved = result.done.map(\.from)
            let gone = moved + result.deleted
            self.onRemoved(gone)
            let failed = urls.filter { url in !gone.contains(url) }
            self.showResult(trashed: result.done, deleted: result.deleted, failed: failed, stopped: result.cancelled,
                            sizes: Dictionary(checked.map { ($0.url, $0) }, uniquingKeysWith: { a, _ in a }))
        }
        // Nothing reachable any more (gone meanwhile): no operation ran
        if urls.allSatisfy({ (try? $0.checkResourceIsReachable()) != true }) {
            onRemoved(urls)
            finish()
        }
    }

    // MARK: Result

    private var trashed: [(from: URL, to: URL)] = []
    private var trashedSize = ""
    private let resultTitle = NSTextField(labelWithString: "")
    private let resultDetail = NSTextField(wrappingLabelWithString: "")
    private let deleteForever = NSButton(title: "", target: nil, action: nil)

    private func showResult(trashed: [(from: URL, to: URL)], deleted: [URL], failed: [URL], stopped: Bool, sizes: [URL: Item]) {
        self.trashed = trashed
        let panel = makeSheet(width: 520, height: failed.isEmpty ? 230 : 330)
        let content = panel.contentView!
        let icon = NSImageView(image: NSImage(systemSymbolName: failed.isEmpty && !stopped ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                                              accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = .init(pointSize: 34, weight: .regular)
        icon.contentTintColor = failed.isEmpty && !stopped ? .systemGreen : .systemYellow
        let size = trashed.reduce(Int64(0)) { $0 + (sizes[$1.from]?.size ?? 0) } + deleted.reduce(Int64(0)) { $0 + (sizes[$1]?.size ?? 0) }
        let objects = trashed.reduce(0) { $0 + (sizes[$1.from]?.items ?? 0) + 1 }
        resultTitle.stringValue = trashed.isEmpty && deleted.isEmpty ? L("Ничего не удалено")
            : L("В Корзине: %@", SpaceSunburstView.bytes(size))
        resultTitle.font = .systemFont(ofSize: 20, weight: .semibold)
        var lines: [String] = []
        if !trashed.isEmpty { lines.append(L("В Корзину перемещено: %@ (%@ объектов). Вернуть — «Отменить» (⌘Z).", "\(trashed.count)", SpaceSunburstView.count(objects))) }
        if !deleted.isEmpty { lines.append(L("Удалено сразу, без Корзины: %@.", "\(deleted.count)")) }
        if stopped { lines.append(L("Удаление остановлено.")) }
        if !failed.isEmpty {
            lines.append(L("Не удалось убрать (возможно, файлы заняты другой программой или нужны права администратора):"))
            lines.append(contentsOf: failed.prefix(8).map { "• " + ($0.path as NSString).abbreviatingWithTildeInPath })
            if failed.count > 8 { lines.append(L("…и ещё %@", "\(failed.count - 8)")) }
        }
        resultDetail.stringValue = lines.joined(separator: "\n")
        resultDetail.textColor = .secondaryLabelColor
        resultDetail.font = .systemFont(ofSize: 12)
        let done = NSButton(title: L("Готово"), target: self, action: #selector(closeResult))
        done.keyEquivalent = "\r"
        trashedSize = SpaceSunburstView.bytes(trashed.reduce(Int64(0)) { $0 + (sizes[$1.from]?.size ?? 0) })
        deleteForever.title = L("Удалить их из Корзины навсегда (%@)", trashedSize)
        deleteForever.target = self
        deleteForever.action = #selector(confirmDeleteForever)
        deleteForever.hasDestructiveAction = true
        deleteForever.isHidden = trashed.isEmpty
        for view in [icon, resultTitle, resultDetail, done, deleteForever] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            icon.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
            resultTitle.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 14),
            resultTitle.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
            resultTitle.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -20),
            resultDetail.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 14),
            resultDetail.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
            resultDetail.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
            resultDetail.bottomAnchor.constraint(lessThanOrEqualTo: done.topAnchor, constant: -14),
            done.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            done.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -18),
            deleteForever.trailingAnchor.constraint(equalTo: done.leadingAnchor, constant: -8),
            deleteForever.centerYAnchor.constraint(equalTo: done.centerYAnchor),
            deleteForever.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: 20),
        ])
        sheet = panel
        parent.beginSheet(panel)
    }

    @objc private func closeResult() { finish() }

    @objc private func confirmDeleteForever() {
        guard let sheet else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Удалить эти объекты из Корзины навсегда?")
        alert.informativeText = L("%@ объектов будут удалены безвозвратно, вернуть их будет нельзя. Остальное содержимое Корзины не изменится.", "\(trashed.count)")
        let delete = alert.addButton(withTitle: L("Удалить навсегда"))
        delete.hasDestructiveAction = true
        alert.addButton(withTitle: L("Отмена"))
        alert.beginSheetModal(for: sheet) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            self.deleteForever.isEnabled = false
            let targets = self.trashed.map(\.to)
            DispatchQueue.global(qos: .userInitiated).async {
                let failed = Self.deletePermanently(targets)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.resultDetail.stringValue = failed.isEmpty
                            ? L("Удалено из Корзины навсегда: %@.", "\(targets.count)")
                            : L("Удалено из Корзины навсегда: %@. Не удалось: %@.", "\(targets.count - failed.count)",
                                failed.map(\.lastPathComponent).joined(separator: ", "))
                        self.deleteForever.isHidden = true
                        if failed.isEmpty { self.resultTitle.stringValue = L("Освобождено %@", self.trashedSize) }
                        FileSounds.play(.delete)
                    }
                }
            }
        }
    }

    /// Deletes the items (where they are in the Trash); returns those that stayed.
    nonisolated static func deletePermanently(_ urls: [URL]) -> [URL] {
        urls.filter { url in
            guard FileManager.default.fileExists(atPath: url.path) || (try? url.checkResourceIsReachable()) == true
                    || (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil else { return false }
            do { try FileManager.default.removeItem(at: url); return false } catch { return true }
        }
    }

    #if DEBUG
    nonisolated(unsafe) static weak var debugLast: SpaceRemoval?
    var debugItems: [Item] { items }
    func debugConfirm() { moveToTrash() }
    #endif
}

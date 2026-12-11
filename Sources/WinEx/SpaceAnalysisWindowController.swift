import AppKit
import Quartz

/// «Анализ места»: what takes the space in a folder or on a disk. The list on the left (biggest
/// first, a checkbox each), on the right bubbles (one per item, area by size) or rings (three
/// levels, colour by branch), switched at the top right; a click on a folder goes in, the empty
/// space (or the rings' middle) goes up, Back/Forward and the path above. Marked items
/// go to the Trash together after a review (`SpaceRemoval`). The scan runs in the background,
/// stays in memory while WinEx runs and follows the disk (`SpaceScan`).
@MainActor
final class SpaceAnalysisWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate,
                                            QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private static var open: [SpaceAnalysisWindowController] = []

    /// Opens the analysis of `url` (a folder or a volume), or brings forward the window showing it.
    static func show(for url: URL) {
        let url = url.standardizedFileURL
        if let existing = open.first(where: { $0.rootURL.path == url.path }) {
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        let scan = SpaceScans.existing(for: url) ?? SpaceScans.start(url)
        let controller = SpaceAnalysisWindowController(root: url, scan: scan)
        open.append(controller)
        #if DEBUG
        debugLast = controller
        #endif
        if let window = controller.window {
            let screen = NSApp.keyWindow?.screen ?? NSScreen.main
            if let visible = screen?.visibleFrame {
                let shift = CGFloat(open.count - 1) * 24
                window.setFrameOrigin(NSPoint(x: visible.midX - window.frame.width / 2 + shift,
                                              y: visible.midY - window.frame.height / 2 - shift))
            }
        }
        controller.showWindow(nil)
    }

    /// «Анализ места…» for one folder, package or disk (nil for anything else).
    static func menuItem(for urls: [URL]) -> NSMenuItem? {
        guard urls.count == 1, let url = urls.first, canAnalyse(url) else { return nil }
        let item = NSMenuItem(title: L("Анализ места…"), action: #selector(MenuTarget.analyse(_:)), keyEquivalent: "")
        item.target = menuTarget
        item.representedObject = url
        item.image = MenuStyle.symbol("chart.pie")
        return item
    }

    /// Whom «Анализ места…» in a file's menu is sent to (not the menu's own target).
    static let menuTarget: NSObject = MenuTarget()

    @MainActor private final class MenuTarget: NSObject {
        @objc func analyse(_ sender: NSMenuItem) {
            if let url = sender.representedObject as? URL { SpaceAnalysisWindowController.show(for: url) }
        }
    }

    /// Analysis can be offered for this place: a folder, package or volume on a disk Mac can read.
    static func canAnalyse(_ url: URL) -> Bool {
        guard url.isFileURL, !Places.isTrash(url) else { return false }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private struct Row {
        let entry: SpaceEntry
        /// One of the small items shown under an opened «Прочее».
        let inOther: Bool
        /// Its colour: the ring's branch (nil: grey).
        let branch: Int?
    }

    let rootURL: URL
    private var scan: SpaceScan
    private var currentURL: URL
    private var back: [URL] = []
    private var forward: [URL] = []
    private var rows: [Row] = []
    private var current: SpaceEntry?
    private var otherExpanded = false
    /// Marked for removal: path → size and items.
    private var marked: [String: (url: URL, size: Int64, items: Int)] = [:]
    private var icons: [String: NSImage] = [:]
    private let observers = Observers()
    private var clock: Timer?

    private let backButton = NSButton()
    private let forwardButton = NSButton()
    private let pathBar = NSStackView()
    private let headerIcon = NSImageView()
    private let headerName = NSTextField(labelWithString: "")
    private let headerInfo = NSTextField(labelWithString: "")
    /// ⓘ after the figures: some folders here are closed by macOS itself (nothing to do about it).
    private let deniedInfo = NSButton()
    private let table = SpaceTableView()
    private let emptyLabel = NSTextField(labelWithString: L("Папка пуста"))
    private let rings = SpaceSunburstView()
    private let bubbles = SpaceBubbleView()
    /// Bubbles or rings (remembered; bubbles at first).
    private let chartSwitch = NSSegmentedControl()
    static let chartKey = "SpaceAnalysisChart"
    private var showsRings: Bool { AppDefaults.store.string(forKey: Self.chartKey) == "rings" }
    private let banner = NSView()
    private let bannerText = NSTextField(wrappingLabelWithString: "")
    private let bannerButton = NSButton(title: "", target: nil, action: nil)
    private let statusSpinner = NSProgressIndicator()
    private let statusLabel = NSTextField(labelWithString: "")
    private let scanButton = NSButton(title: "", target: nil, action: nil)
    private let selectionLabel = NSTextField(labelWithString: "")
    private let reviewButton = NSButton(title: L("Просмотреть и удалить…"), target: nil, action: nil)
    private let failure = NSStackView()
    private let failureLabel = NSTextField(wrappingLabelWithString: "")
    /// The rings move down while the Full Disk Access banner is shown.
    private var ringsAtTop: NSLayoutConstraint?
    private var ringsUnderBanner: NSLayoutConstraint?

    private init(root: URL, scan: SpaceScan) {
        rootURL = root
        currentURL = root
        self.scan = scan
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1060, height: 680),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.minSize = NSSize(width: 780, height: 500)
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        super.init(window: window)
        window.delegate = self
        window.title = L("Анализ места — %@", Self.displayName(root))
        build()
        observers.add(SpaceScan.didChange) { [weak self] in self?.reload() }
        let clock = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStatus() }
        }
        RunLoop.main.add(clock, forMode: .common)
        self.clock = clock
        reload()
    }

    required init?(coder: NSCoder) { fatalError() }

    static func displayName(_ url: URL) -> String {
        FileManager.default.displayName(atPath: url.path)
    }

    // MARK: Layout

    private func build() {
        guard let window else { return }
        let content = SpaceContentView()
        content.onKey = { [weak self] key in self?.handleKey(key) ?? false }
        content.material = .underWindowBackground
        content.blendingMode = .behindWindow
        window.contentView = content

        // Top: Back / Forward and the path
        for (button, symbol, tip, action) in [(backButton, "chevron.left", L("Назад (⌘[)"), #selector(goBack)),
                                              (forwardButton, "chevron.right", L("Вперёд (⌘])"), #selector(goForward))] {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
            button.bezelStyle = .texturedRounded
            button.isBordered = true
            button.toolTip = tip
            button.target = self
            button.action = action
        }
        pathBar.orientation = .horizontal
        pathBar.spacing = 2
        let top = NSStackView(views: [backButton, forwardButton, pathBar])
        top.spacing = 6

        // Left: header and list
        headerIcon.imageScaling = .scaleProportionallyUpOrDown
        headerName.font = .systemFont(ofSize: 18, weight: .semibold)
        headerName.lineBreakMode = .byTruncatingMiddle
        headerInfo.font = .systemFont(ofSize: 12)
        headerInfo.textColor = .secondaryLabelColor
        deniedInfo.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: L("Какие папки…"))
        deniedInfo.isBordered = false
        deniedInfo.contentTintColor = .tertiaryLabelColor
        deniedInfo.symbolConfiguration = .init(pointSize: 11, weight: .regular)
        deniedInfo.target = self
        deniedInfo.action = #selector(showDenied)
        deniedInfo.isHidden = true
        let info = NSStackView(views: [headerInfo, deniedInfo])
        info.spacing = 5
        let names = NSStackView(views: [headerName, info])
        names.orientation = .vertical
        names.alignment = .leading
        names.spacing = 2
        let header = NSStackView(views: [headerIcon, names])
        header.spacing = 10

        table.addTableColumn(NSTableColumn(identifier: .init("item")))
        table.headerView = nil
        table.rowHeight = 34
        table.style = .inset
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)
        table.doubleAction = #selector(rowDoubleClicked)
        table.setDraggingSourceOperationMask(.copy, forLocal: false)
        table.menuProvider = { [weak self] row in self?.menu(forRow: row) }
        table.onKey = { [weak self] event in self?.tableKey(event) ?? false }
        table.onHoverRow = { [weak self] row in
            guard let self else { return }
            self.rings.highlighted = self.rows.indices.contains(row) && !self.rows[row].entry.isOther ? self.rows[row].entry.id : nil
            self.bubbles.highlighted = self.rings.highlighted
        }
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.isHidden = true

        let listPanel = NSVisualEffectView()
        listPanel.material = .contentBackground
        listPanel.blendingMode = .withinWindow
        listPanel.wantsLayer = true
        listPanel.layer?.cornerRadius = 12
        listPanel.layer?.masksToBounds = true

        // Right: rings, banner, failure
        rings.onOpen = { [weak self] entry in self?.enter(entry.url) }
        rings.onUp = { [weak self] in self?.goUp() }
        rings.onSelect = { [weak self] entry in self?.selectRow(for: entry) }
        rings.onMenu = { [weak self] entry in self?.menu(for: entry) }
        rings.onHover = { [weak self] entry in self?.table.hoveredID = entry?.id }
        bubbles.onOpen = { [weak self] entry in self?.enter(entry.url) }
        bubbles.onUp = { [weak self] in self?.goUp() }
        bubbles.onSelect = { [weak self] entry in self?.selectRow(for: entry) }
        bubbles.onMenu = { [weak self] entry in self?.menu(for: entry) }
        bubbles.onHover = { [weak self] entry in self?.table.hoveredID = entry?.id }
        bubbles.markState = { [weak self] entry in
            guard let self, !entry.isOther else { return nil }
            let path = entry.url.path
            let inherited = ancestorMarked(path)
            return (marked[path] != nil || inherited, !inherited)
        }
        bubbles.onMark = { [weak self] entry, on in self?.setMark(entry, on) }
        bubbles.iconFor = { [weak self] entry in self?.icon(for: entry.url) }

        chartSwitch.segmentCount = 2
        chartSwitch.trackingMode = .selectOne
        for (i, (symbol, tip)) in [("circle.hexagongrid", L("Пузыри")), ("chart.pie", L("Кольца"))].enumerated() {
            chartSwitch.setImage(NSImage(systemSymbolName: symbol, accessibilityDescription: tip), forSegment: i)
            chartSwitch.setToolTip(tip, forSegment: i)
            chartSwitch.setWidth(34, forSegment: i)
        }
        chartSwitch.selectedSegment = showsRings ? 1 : 0
        chartSwitch.target = self
        chartSwitch.action = #selector(switchChart)

        banner.wantsLayer = true
        banner.layer?.cornerRadius = 8
        banner.layer?.backgroundColor = NSColor.systemYellow.withAlphaComponent(0.16).cgColor
        bannerText.font = .systemFont(ofSize: 12)
        let bannerIcon = NSImageView(image: NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil) ?? NSImage())
        bannerIcon.contentTintColor = .systemOrange
        bannerButton.title = L("Открыть настройки")
        bannerButton.target = self
        bannerButton.action = #selector(openFullDiskAccess)
        bannerButton.controlSize = .small
        for view in [bannerIcon, bannerText, bannerButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            banner.addSubview(view)
        }
        bannerText.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            bannerIcon.leadingAnchor.constraint(equalTo: banner.leadingAnchor, constant: 10),
            bannerIcon.centerYAnchor.constraint(equalTo: banner.centerYAnchor),
            bannerText.leadingAnchor.constraint(equalTo: bannerIcon.trailingAnchor, constant: 8),
            bannerText.topAnchor.constraint(equalTo: banner.topAnchor, constant: 8),
            bannerText.bottomAnchor.constraint(equalTo: banner.bottomAnchor, constant: -8),
            bannerButton.leadingAnchor.constraint(equalTo: bannerText.trailingAnchor, constant: 10),
            bannerButton.trailingAnchor.constraint(equalTo: banner.trailingAnchor, constant: -10),
            bannerButton.centerYAnchor.constraint(equalTo: banner.centerYAnchor),
        ])
        banner.isHidden = true

        failure.orientation = .vertical
        failure.alignment = .centerX
        failureLabel.alignment = .center
        failureLabel.font = .systemFont(ofSize: 15, weight: .medium)
        failureLabel.textColor = .secondaryLabelColor
        failure.addArrangedSubview(failureLabel)
        failure.addArrangedSubview(NSButton(title: L("Повторить"), target: self, action: #selector(rescan)))
        failure.isHidden = true

        // Bottom: status, selection
        statusSpinner.style = .spinning
        statusSpinner.controlSize = .small
        statusSpinner.isDisplayedWhenStopped = false
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        scanButton.bezelStyle = .rounded
        scanButton.controlSize = .small
        scanButton.target = self
        scanButton.action = #selector(scanButtonPressed)
        selectionLabel.font = .systemFont(ofSize: 13, weight: .medium)
        reviewButton.bezelStyle = .rounded
        reviewButton.target = self
        reviewButton.action = #selector(review)
        reviewButton.bezelColor = nil
        reviewButton.isEnabled = false
        reviewButton.keyEquivalent = ""

        for view in [top, listPanel, rings, bubbles, chartSwitch, banner, failure, statusSpinner, statusLabel, scanButton, selectionLabel, reviewButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        for view in [scroll, emptyLabel] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            listPanel.addSubview(view)
        }
        header.translatesAutoresizingMaskIntoConstraints = false
        listPanel.addSubview(header)
        pathBar.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: content.topAnchor, constant: 34),
            top.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            top.trailingAnchor.constraint(lessThanOrEqualTo: chartSwitch.leadingAnchor, constant: -12),

            listPanel.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 12),
            listPanel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            listPanel.widthAnchor.constraint(equalTo: content.widthAnchor, multiplier: 0.42),
            listPanel.bottomAnchor.constraint(equalTo: reviewButton.topAnchor, constant: -12),

            header.topAnchor.constraint(equalTo: listPanel.topAnchor, constant: 14),
            header.leadingAnchor.constraint(equalTo: listPanel.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(lessThanOrEqualTo: listPanel.trailingAnchor, constant: -16),
            headerIcon.widthAnchor.constraint(equalToConstant: 42),
            headerIcon.heightAnchor.constraint(equalToConstant: 42),

            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: listPanel.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: listPanel.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: listPanel.bottomAnchor),
            emptyLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),

            banner.topAnchor.constraint(equalTo: listPanel.topAnchor),
            banner.leadingAnchor.constraint(equalTo: listPanel.trailingAnchor, constant: 16),
            banner.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),

            rings.leadingAnchor.constraint(equalTo: listPanel.trailingAnchor, constant: 8),
            rings.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -8),
            rings.bottomAnchor.constraint(equalTo: listPanel.bottomAnchor),
            bubbles.leadingAnchor.constraint(equalTo: rings.leadingAnchor),
            bubbles.trailingAnchor.constraint(equalTo: rings.trailingAnchor),
            bubbles.topAnchor.constraint(equalTo: rings.topAnchor),
            bubbles.bottomAnchor.constraint(equalTo: rings.bottomAnchor),
            chartSwitch.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            chartSwitch.centerYAnchor.constraint(equalTo: top.centerYAnchor),

            failure.centerXAnchor.constraint(equalTo: rings.centerXAnchor),
            failure.centerYAnchor.constraint(equalTo: rings.centerYAnchor),
            failure.widthAnchor.constraint(lessThanOrEqualTo: rings.widthAnchor, constant: -40),

            statusSpinner.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            statusSpinner.centerYAnchor.constraint(equalTo: reviewButton.centerYAnchor),
            statusLabel.leadingAnchor.constraint(equalTo: statusSpinner.trailingAnchor, constant: 6),
            statusLabel.centerYAnchor.constraint(equalTo: reviewButton.centerYAnchor),
            scanButton.leadingAnchor.constraint(equalTo: statusLabel.trailingAnchor, constant: 10),
            scanButton.centerYAnchor.constraint(equalTo: reviewButton.centerYAnchor),
            scanButton.trailingAnchor.constraint(lessThanOrEqualTo: selectionLabel.leadingAnchor, constant: -16),

            reviewButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            reviewButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
            selectionLabel.trailingAnchor.constraint(equalTo: reviewButton.leadingAnchor, constant: -12),
            selectionLabel.centerYAnchor.constraint(equalTo: reviewButton.centerYAnchor),
        ])
        ringsUnderBanner = rings.topAnchor.constraint(equalTo: banner.bottomAnchor, constant: 8)
        ringsAtTop = rings.topAnchor.constraint(equalTo: listPanel.topAnchor)
        ringsAtTop?.isActive = true
    }

    // MARK: Showing

    /// The scan moved on (or the disk changed): list, rings and status again.
    private func reload(transition: Int = 0) {
        guard window != nil else { return }
        let progress = scan.progress
        if case .failed(let message) = progress.state {
            failureLabel.stringValue = message
            failure.isHidden = false
            rings.isHidden = true
            bubbles.isHidden = true
            updateStatus()
            return
        }
        failure.isHidden = true
        rings.isHidden = !showsRings
        bubbles.isHidden = showsRings
        // The folder shown went away: the nearest one above that's still there
        var node = scan.node(at: currentURL)
        while node == nil || node?.isContainer != true, currentURL.path != rootURL.path, currentURL.path != "/" {
            currentURL = currentURL.deletingLastPathComponent()
            node = scan.node(at: currentURL)
        }
        guard let node else { updateStatus(); return }
        let list = scan.snapshot(of: node, depth: 1)
        current = list
        let atVolumeRoot = scan.isVolumeRoot && currentURL.path == scan.url.path
        var system: Int64 = 0, free: Int64?
        if atVolumeRoot {
            let size = DrivesView.readSize(scan.url)
            if let total = size.total, let available = size.free {
                free = available
                if progress.state != .scanning { system = max(0, total - available - list.size) }
            }
        }
        let total = list.size + system
        let ringsEntry = scan.snapshot(of: node, depth: SpaceSunburstLayout.levels, minSize: max(1, total / 200))
        rings.canGoUp = currentURL.path != rootURL.path
        if showsRings {
            rings.show(ringsEntry, system: system, free: free, transition: transition)
        } else {
            bubbles.canGoUp = rings.canGoUp
            bubbles.show(ringsEntry, system: system, transition: transition)
        }

        // Branch colours as on the first ring
        var branches: [ObjectIdentifier: Int] = [:]
        for (i, child) in ringsEntry.children.enumerated() where !child.isOther { branches[child.id] = i }
        let grouped = SpaceTree.groupSmall(list.children, total: total)
        var newRows = grouped.kept.map { Row(entry: $0, inOther: false, branch: branches[$0.id]) }
        if !grouped.others.isEmpty {
            let size = grouped.others.reduce(Int64(0)) { $0 + $1.size }
            let items = grouped.others.reduce(0) { $0 + $1.items + 1 }
            newRows.append(Row(entry: .other(of: node, size: size, count: grouped.others.count, items: items), inOther: false, branch: nil))
            if otherExpanded { newRows += grouped.others.map { Row(entry: $0, inOther: true, branch: nil) } }
        }
        let selected = table.selectedRow >= 0 && table.selectedRow < rows.count ? rows[table.selectedRow].entry.id : nil
        rows = newRows
        table.reloadData()
        if let selected, let index = rows.firstIndex(where: { $0.entry.id == selected && !$0.entry.isOther }) {
            table.selectRowIndexes([index], byExtendingSelection: false)
        }
        emptyLabel.isHidden = !rows.isEmpty || progress.state == .scanning

        headerIcon.image = icon(for: currentURL)
        headerName.stringValue = currentURL.path == "/" ? Self.displayName(currentURL) : list.name
        headerInfo.stringValue = L("%@  |  %@ объектов", SpaceSunburstView.bytes(list.size), SpaceSunburstView.count(list.items))
        window?.title = L("Анализ места — %@", Self.displayName(currentURL))
        dropVanishedMarks()
        updatePath()
        updateNavigation()
        updateStatus()
        updateSelection()
        // Without Full Disk Access: a banner (giving it is the cure). With it, the folders left
        // are closed by macOS itself: only a quiet ⓘ by the figures, with the list behind it
        let denied = progress.denied > 0 && scan.isLocal ? scan.deniedPaths(under: currentURL) : []
        let fullAccess = denied.isEmpty || Places.hasFullDiskAccess
        if !denied.isEmpty, !fullAccess {
            bannerText.stringValue = L("Не удалось прочитать папок: %@. Дайте WinEx «Полный доступ к диску», чтобы учесть их.", SpaceSunburstView.count(denied.count))
            banner.isHidden = false
        } else {
            banner.isHidden = true
        }
        deniedInfo.isHidden = denied.isEmpty || !fullAccess
        deniedInfo.toolTip = denied.isEmpty ? nil
            : L("Не учтено папок: %@ — macOS не даёт их читать (данные других программ и других пользователей). Нажмите, чтобы увидеть список.", SpaceSunburstView.count(denied.count))
        ringsAtTop?.isActive = banner.isHidden
        ringsUnderBanner?.isActive = !banner.isHidden
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { QuickLook.selectionChanged(in: self) }
    }

    private func icon(for url: URL) -> NSImage {
        if let cached = icons[url.path] { return cached }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        icons[url.path] = image
        return image
    }

    private func updatePath() {
        pathBar.arrangedSubviews.forEach { $0.removeFromSuperview() }
        var urls: [URL] = []
        var url = currentURL
        while true {
            urls.insert(url, at: 0)
            if url.path == rootURL.path || url.path == "/" { break }
            url = url.deletingLastPathComponent()
        }
        for (i, url) in urls.enumerated() {
            if i > 0 {
                let separator = NSTextField(labelWithString: "›")
                separator.textColor = .tertiaryLabelColor
                pathBar.addArrangedSubview(separator)
            }
            let button = NSButton(title: Self.displayName(url), image: icon(for: url), target: self, action: #selector(pathClicked(_:)))
            button.image?.size = NSSize(width: 16, height: 16)
            button.imagePosition = .imageLeading
            button.isBordered = false
            button.font = .systemFont(ofSize: 13, weight: i == urls.count - 1 ? .semibold : .regular)
            button.identifier = NSUserInterfaceItemIdentifier(url.path)
            button.lineBreakMode = .byTruncatingMiddle
            button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            pathBar.addArrangedSubview(button)
        }
    }

    private func updateNavigation() {
        backButton.isEnabled = !back.isEmpty
        forwardButton.isEnabled = !forward.isEmpty
    }

    private func updateStatus() {
        let progress = scan.progress
        switch progress.state {
        case .scanning:
            statusSpinner.startAnimation(nil)
            statusLabel.stringValue = L("Сканирование… %@ файлов, %@", SpaceSunburstView.count(progress.files), SpaceSunburstView.bytes(progress.bytes))
                + (scan.isLocal ? "" : " · " + L("по сети сканирование может быть долгим"))
            scanButton.title = L("Остановить")
        case .done, .stopped, .failed:
            statusSpinner.stopAnimation(nil)
            var text: String
            if case .failed = progress.state {
                text = L("Не удалось просканировать")
            } else {
                let ago = progress.finished.map { Date().timeIntervalSince($0) < 60 ? L("только что") : RelativeDateTimeFormatter().localizedString(for: $0, relativeTo: Date()) } ?? ""
                text = progress.state == .stopped ? L("Сканирование остановлено (результат неполный), %@", ago) : L("Сканировано %@", ago)
            }
            if !scan.isLocal, progress.state == .done { text += " · " + L("изменения по сети не отслеживаются") }
            statusLabel.stringValue = text
            scanButton.title = L("Сканировать заново")
        }
    }

    // MARK: Navigation

    private func enter(_ url: URL) {
        guard url.path != currentURL.path else { return }
        back.append(currentURL)
        forward = []
        let deeper = url.path.hasPrefix(currentURL.path == "/" ? "/" : currentURL.path + "/")
        currentURL = url
        otherExpanded = false
        reload(transition: deeper ? 1 : -1)
    }

    private func goUp() {
        guard currentURL.path != rootURL.path, currentURL.path != "/" else { return }
        enter(currentURL.deletingLastPathComponent())
    }

    @objc private func goBack() {
        guard let previous = back.popLast() else { return }
        forward.append(currentURL)
        let deeper = previous.path.hasPrefix(currentURL.path + "/")
        currentURL = previous
        otherExpanded = false
        reload(transition: deeper ? 1 : -1)
    }

    @objc private func goForward() {
        guard let next = forward.popLast() else { return }
        back.append(currentURL)
        let deeper = next.path.hasPrefix(currentURL.path + "/")
        currentURL = next
        otherExpanded = false
        reload(transition: deeper ? 1 : -1)
    }

    @objc private func pathClicked(_ sender: NSButton) {
        guard let path = sender.identifier?.rawValue else { return }
        enter(URL(fileURLWithPath: path, isDirectory: true))
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags == .command else { return false }
        switch event.charactersIgnoringModifiers {
        case "[": goBack(); return true
        case "]": goForward(); return true
        case "r", "к": rescan(); return true
        default: break
        }
        if event.keyCode == 126 { goUp(); return true }      // ↑
        if event.keyCode == 125, let entry = selectedEntry, entry.kind != .file { open(entry); return true }  // ↓
        return false
    }

    // MARK: List

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = rows[row]
        let cell = tableView.makeView(withIdentifier: SpaceRowView.identifier, owner: nil) as? SpaceRowView ?? SpaceRowView()
        let total = max(current?.size ?? 1, 1)
        let path = item.entry.url.path
        let inheritedMark = !item.entry.isOther && ancestorMarked(path)
        let checked: NSControl.StateValue = item.entry.isOther ? .off : (marked[path] != nil || inheritedMark ? .on : .off)
        var color = item.branch.map { SpaceSunburstLayout.palette[$0 % SpaceSunburstLayout.palette.count] } ?? .systemGray
        if item.entry.kind == .file, item.branch != nil { color = color.blended(withFraction: 0.45, of: .systemGray) ?? color }
        cell.configure(entry: item.entry, icon: item.entry.isOther ? nil : icon(for: item.entry.url), indented: item.inOther,
                       expanded: otherExpanded, fraction: Double(item.entry.size) / Double(total), color: color,
                       checked: checked, checkEnabled: !item.entry.isOther && !inheritedMark)
        cell.onCheck = { [weak self] on in self?.setMark(item.entry, on) }
        return cell
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard rows.indices.contains(row), !rows[row].entry.isOther else { return nil }
        return rows[row].entry.url as NSURL
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        QuickLook.selectionChanged(in: self)
    }

    private var selectedEntry: SpaceEntry? {
        let row = table.selectedRow
        guard rows.indices.contains(row), !rows[row].entry.isOther else { return nil }
        return rows[row].entry
    }

    /// A click on a folder's row goes in; on «Прочее», opens or closes it.
    @objc private func rowClicked() {
        let row = table.clickedRow
        guard rows.indices.contains(row) else { return }
        let entry = rows[row].entry
        if entry.isOther {
            otherExpanded.toggle()
            reload()
        } else if entry.kind == .folder {
            enter(entry.url)
        }
    }

    @objc private func rowDoubleClicked() {
        let row = table.clickedRow
        guard rows.indices.contains(row), !rows[row].entry.isOther else { return }
        let entry = rows[row].entry
        if entry.kind == .file { NSWorkspace.shared.open(entry.url) }
    }

    private func selectRow(for entry: SpaceEntry) {
        if entry.isOther, !otherExpanded {
            otherExpanded = true
            reload()
        }
        guard let index = rows.firstIndex(where: { $0.entry.id == entry.id && $0.entry.isOther == entry.isOther }) else { return }
        table.selectRowIndexes([index], byExtendingSelection: false)
        table.scrollRowToVisible(index)
        window?.makeFirstResponder(table)
    }

    private func tableKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch event.keyCode {
        case 49 where flags.isEmpty:                     // Space
            if selectedEntry != nil { QuickLook.toggle(for: self) }
            return true
        case 36, 76:                                      // Return
            if let entry = selectedEntry { open(entry) } else if table.selectedRow >= 0 { otherExpanded.toggle(); reload() }
            return true
        case 51 where flags == .command:                  // ⌘⌫
            if let entry = selectedEntry { trash([entry]) }
            return true
        case 123 where flags.isEmpty:                     // ←
            goUp()
            return true
        default:
            return false
        }
    }

    // MARK: Item actions

    private func open(_ entry: SpaceEntry) {
        if entry.kind == .folder { enter(entry.url) } else { AppDelegate.shared.open(entry.url) }
    }

    private func menu(forRow row: Int) -> NSMenu? {
        guard rows.indices.contains(row), !rows[row].entry.isOther else { return nil }
        table.selectRowIndexes([row], byExtendingSelection: false)
        return menu(for: rows[row].entry)
    }

    private func menu(for entry: SpaceEntry) -> NSMenu? {
        guard !entry.isOther else { return nil }
        let menu = NSMenu()
        func add(_ title: String, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = [], _ action: @escaping () -> Void) {
            let item = menu.addItem(withTitle: title, action: #selector(MenuAction.run), keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            let handler = MenuAction(action)
            item.target = handler
            item.representedObject = handler
        }
        add(L("Открыть")) { AppDelegate.shared.open(entry.url) }
        add(L("Показать в WinEx")) { AppDelegate.shared.reveal(entry.url) }
        if entry.kind == .package { add(L("Показать содержимое")) { [weak self] in self?.enter(entry.url) } }
        if entry.kind == .folder { add(L("Анализировать отдельно")) { SpaceAnalysisWindowController.show(for: entry.url) } }
        menu.addItem(.separator())
        func copy(_ text: String) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
        add(L("Копировать имя")) { copy(entry.url.lastPathComponent) }
        add(L("Копировать путь")) { copy(entry.url.path) }
        menu.addItem(.separator())
        let path = entry.url.path
        if !ancestorMarked(path) {
            add(marked[path] == nil ? L("Отметить для удаления") : L("Снять отметку")) { [weak self] in
                self?.setMark(entry, self?.marked[path] == nil)
            }
        }
        add(L("Переместить в Корзину"), "\u{8}", .command) { [weak self] in self?.trash([entry]) }
        return menu
    }

    private func trash(_ entries: [SpaceEntry]) {
        let urls = entries.map(\.url)
        let apps = urls.compactMap(AppUninstall.app(at:))
        FileOperations.start(.trash, urls) { [weak self] result in
            if !apps.isEmpty {
                UninstallWindowController.offerLeftovers(of: apps, trashed: Dictionary(result.done.map { ($0.from, $0.to) }, uniquingKeysWith: { a, _ in a }))
            }
            self?.scan.remove(result.done.map(\.from) + result.deleted)
        }
    }

    // MARK: Marks

    private func ancestorMarked(_ path: String) -> Bool {
        var parent = (path as NSString).deletingLastPathComponent
        while parent != "/" && !parent.isEmpty {
            if marked[parent] != nil { return true }
            parent = (parent as NSString).deletingLastPathComponent
        }
        return marked["/"] != nil && path != "/"
    }

    private func setMark(_ entry: SpaceEntry, _ on: Bool) {
        let path = entry.url.path
        if on { marked[path] = (entry.url, entry.size, entry.items) } else { marked[path] = nil }
        table.reloadData()
        bubbles.needsDisplay = true
        updateSelection()
    }

    /// Marks of items no longer on the disk are dropped; the others take their current size.
    private func dropVanishedMarks() {
        guard !marked.isEmpty, scan.progress.state != .scanning else { return }
        for (path, mark) in marked {
            if let node = scan.node(at: mark.url) {
                let figures = scan.lock.withLock { (node.size, node.items) }
                marked[path] = (mark.url, figures.0, figures.1)
            } else {
                marked[path] = nil
            }
        }
    }

    private var markedForRemoval: [URL: (size: Int64, items: Int)] {
        Dictionary(marked.values.map { ($0.url, (size: $0.size, items: $0.items)) }, uniquingKeysWith: { a, _ in a })
    }

    private func updateSelection() {
        let items = SpaceRemoval.items(from: markedForRemoval)
        let total = SpaceRemoval.total(items)
        selectionLabel.stringValue = total.count == 0 ? L("Ничего не выбрано")
            : L("Выбрано: %@ · %@", "\(total.count)", SpaceSunburstView.bytes(total.size))
        selectionLabel.textColor = total.count == 0 ? .secondaryLabelColor : .labelColor
        reviewButton.isEnabled = total.count > 0
        // A disabled button keeps its bezel colour but dims its title, which then vanishes on
        // pink: it stays a plain grey button until something is marked.
        reviewButton.bezelColor = total.count > 0 ? .systemPink : nil
    }

    @objc private func review() {
        guard let window, !marked.isEmpty else { return }
        SpaceRemoval.review(markedForRemoval, on: window) { [weak self] removed in
            guard let self else { return }
            for url in removed { self.marked[url.standardizedFileURL.path] = nil }
            self.scan.remove(removed)
            self.updateSelection()
        }
    }

    // MARK: Scanning

    @objc private func scanButtonPressed() {
        if scan.progress.state == .scanning { scan.stop() } else { rescan() }
    }

    @objc private func rescan() {
        scan = SpaceScans.start(rootURL)
        if scan.node(at: currentURL) == nil { currentURL = rootURL }
        reload()
    }

    @objc private func switchChart() {
        AppDefaults.store.set(chartSwitch.selectedSegment == 1 ? "rings" : "bubbles", forKey: Self.chartKey)
        reload(transition: 1)
    }

    @objc private func openFullDiskAccess() { Places.openFullDiskAccessSettings() }

    /// The folders that couldn't be read here, as a list to look through.
    @objc private func showDenied() {
        guard let window else { return }
        let paths = scan.deniedPaths(under: currentURL)
        let base = currentURL.standardizedFileURL.path
        let shown = paths.prefix(200).map { path -> String in
            path.hasPrefix(base + "/") ? String(path.dropFirst(base == "/" ? 1 : base.count + 1)) : path
        }
        let alert = NSAlert()
        alert.messageText = L("Папки, которые не удалось прочитать")
        alert.informativeText = L("Их размер не вошёл в подсчёт. Обычно это контейнеры программ из App Store и папки других пользователей.")
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 460, height: 260))
        text.isEditable = false
        text.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        text.string = shown.joined(separator: "\n") + (paths.count > shown.count ? "\n" + L("…и ещё %@", SpaceSunburstView.count(paths.count - shown.count)) : "")
        let scroll = NSScrollView(frame: text.frame)
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.documentView = text
        text.autoresizingMask = [.width]
        alert.accessoryView = scroll
        alert.addButton(withTitle: L("Готово"))
        alert.beginSheetModal(for: window)
    }

    /// ⌘Z here is the file history shared by all windows.
    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { FileUndo.manager(for: window) }

    func windowWillClose(_ notification: Notification) {
        clock?.invalidate()
        observers.removeAll()
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().dataSource === self { QLPreviewPanel.shared().orderOut(nil) }
        Self.open.removeAll { $0 === self }
        // A scan nobody looks at any more isn't finished in the background
        if scan.progress.state == .scanning, !Self.open.contains(where: { $0.scan === scan }) { SpaceScans.discard(scan) }
    }

    // MARK: Quick Look

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { QuickLook.accepts(self) }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = self; panel.delegate = self }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { QuickLook.detach(panel, from: self) }
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { selectedEntry == nil ? 0 : 1 }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! { selectedEntry?.url as NSURL? }
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool { QuickLook.forward(event, to: table, panel: panel) }

    #if DEBUG
    nonisolated(unsafe) static weak var debugLast: SpaceAnalysisWindowController?
    var debugScan: SpaceScan { scan }
    var debugRows: [String] { rows.map { ($0.inOther ? "  " : "") + $0.entry.name + " " + SpaceSunburstView.bytes($0.entry.size) } }
    var debugCurrent: URL { currentURL }
    var debugStatus: String { statusLabel.stringValue + " | " + selectionLabel.stringValue }
    func debugEnter(_ url: URL) { enter(url) }
    func debugMark(_ url: URL) {
        guard let node = scan.node(at: url) else { return }
        let entry = scan.snapshot(of: node, depth: 0)
        setMark(entry, true)
    }
    func debugReview() { review() }
    var debugRings: SpaceSunburstView { rings }
    var debugBubbles: SpaceBubbleView { bubbles }
    func debugShowRings(_ on: Bool) {
        chartSwitch.selectedSegment = on ? 1 : 0
        switchChart()
    }
    #endif
}

/// The window's background; ⌘[ ⌘] ⌘↑ ⌘R go to the controller.
private final class SpaceContentView: NSVisualEffectView {
    var onKey: ((NSEvent) -> Bool)?
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if onKey?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

/// The list: keys to the controller, a menu per row, the hovered row lit (and reported).
final class SpaceTableView: NSTableView {
    var onKey: ((NSEvent) -> Bool)?
    var menuProvider: ((Int) -> NSMenu?)?
    var onHoverRow: ((Int) -> Void)?
    /// Lit from the rings.
    var hoveredID: ObjectIdentifier? { didSet { if oldValue != hoveredID { refreshHover() } } }
    private var hoveredRow = -1

    override func keyDown(with event: NSEvent) {
        if onKey?(event) == true { return }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        return row >= 0 ? menuProvider?(row) : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        if row != hoveredRow {
            hoveredRow = row
            onHoverRow?(row)
            refreshHover()
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hoveredRow = -1
        onHoverRow?(-1)
        refreshHover()
    }

    private func refreshHover() {
        enumerateAvailableRowViews { rowView, row in
            let cell = rowView.view(atColumn: 0) as? SpaceRowView
            cell?.isHovered = row == self.hoveredRow || (cell?.entryID != nil && cell?.entryID == self.hoveredID)
        }
    }
}

/// A row: checkbox, icon, name, a bar of its share in the ring's colour, size.
final class SpaceRowView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("spaceRow")

    var onCheck: ((Bool) -> Void)?
    private(set) var entryID: ObjectIdentifier?
    var isHovered = false { didSet { if oldValue != isHovered { needsDisplay = true } } }

    private let check = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let iconView = NSImageView()
    private let disclosure = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let size = NSTextField(labelWithString: "")
    private let bar = SpaceShareBar()
    private var leading: NSLayoutConstraint?

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        check.target = self
        check.action = #selector(checked)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        disclosure.contentTintColor = .secondaryLabelColor
        name.lineBreakMode = .byTruncatingMiddle
        name.font = .systemFont(ofSize: 13)
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        size.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        size.alignment = .right
        size.textColor = .secondaryLabelColor
        for view in [check, iconView, disclosure, name, size, bar] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let leading = check.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6)
        self.leading = leading
        NSLayoutConstraint.activate([
            leading,
            check.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.leadingAnchor.constraint(equalTo: check.trailingAnchor, constant: 6),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 24),
            iconView.heightAnchor.constraint(equalToConstant: 24),
            disclosure.centerXAnchor.constraint(equalTo: iconView.centerXAnchor),
            disclosure.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),
            name.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            name.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -3),
            name.trailingAnchor.constraint(lessThanOrEqualTo: size.leadingAnchor, constant: -8),
            bar.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: size.leadingAnchor, constant: -8),
            bar.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 2),
            bar.heightAnchor.constraint(equalToConstant: 3),
            size.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            size.centerYAnchor.constraint(equalTo: centerYAnchor),
            size.widthAnchor.constraint(equalToConstant: 76),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(entry: SpaceEntry, icon: NSImage?, indented: Bool, expanded: Bool, fraction: Double, color: NSColor,
                   checked: NSControl.StateValue, checkEnabled: Bool) {
        entryID = entry.isOther ? nil : entry.id
        leading?.constant = indented ? 26 : 6
        check.isHidden = entry.isOther
        check.state = checked
        check.isEnabled = checkEnabled
        iconView.image = icon
        iconView.isHidden = icon == nil
        disclosure.isHidden = !entry.isOther
        disclosure.image = NSImage(systemSymbolName: expanded ? "chevron.down" : "chevron.right", accessibilityDescription: nil)
        name.stringValue = entry.isOther ? L("Прочее (%@)", "\(entry.otherCount)") : entry.name
        name.textColor = entry.isOther ? .secondaryLabelColor : .labelColor
        name.font = .systemFont(ofSize: 13, weight: entry.kind == .folder && !entry.isOther ? .medium : .regular)
        size.stringValue = SpaceSunburstView.bytes(entry.size)
        bar.fraction = fraction
        bar.color = color
        toolTip = entry.isOther ? L("Мелкие объекты, вместе %@", SpaceSunburstView.bytes(entry.size))
            : (entry.denied ? L("Нет доступа к содержимому") : nil)
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            NSColor.labelColor.withAlphaComponent(0.06).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6).fill()
        }
    }

    @objc private func checked() { onCheck?(check.state == .on) }
}

/// A thin bar: the item's share of the folder.
final class SpaceShareBar: NSView {
    var fraction = 0.0 { didSet { needsDisplay = true } }
    var color = NSColor.systemBlue { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.quaternaryLabelColor.withAlphaComponent(0.4).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 1.5, yRadius: 1.5).fill()
        let width = max(fraction > 0 ? 2 : 0, bounds.width * CGFloat(min(1, max(0, fraction))))
        color.setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: width, height: bounds.height), xRadius: 1.5, yRadius: 1.5).fill()
    }
}

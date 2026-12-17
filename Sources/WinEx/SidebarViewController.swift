import AppKit

/// Navigation pane: «Недавние» and «Общий доступ» on top, then favourites, places and tags, as in Finder. Files dropped on an entry go
/// there (into a folder or disk, to the Trash, get the tag); folders dropped between the
/// favourites are pinned; favourites are reordered by dragging.
final class SidebarViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate, NSTextFieldDelegate {
    final class Section {
        enum Kind { case favorites, places, tags }
        let kind: Kind
        let title: String
        let items: [Item]
        init(_ kind: Kind, title: String, items: [Item]) { self.kind = kind; self.title = title; self.items = items }
    }

    final class Item {
        let title: String
        let url: URL
        let symbol: String
        /// Tag entries show a colored dot instead of a symbol.
        let tagColor: Int?
        /// Removable disks and servers get an eject button.
        var ejectable = false
        /// Entries that do something instead of navigating (AirDrop, a favourite on a share that
        /// isn't mounted).
        var action: (() -> Void)?
        /// A favourite on a share or disk not connected now: shown dimmed.
        var unavailable = false
        var toolTip: String?
        var place: SidebarConfig.Place?
        /// A server's icon of the user's (an emoji, or a symbol) instead of `symbol`, and its colour.
        var image: NSImage?
        var tint: NSColor?
        init(title: String, url: URL, symbol: String, tagColor: Int? = nil) {
            self.title = title; self.url = url; self.symbol = symbol; self.tagColor = tagColor
        }

        /// A server, as the user named it and with the icon they chose.
        static func server(_ url: URL, title: String? = nil) -> Item {
            let item = Item(title: title ?? ServerLook.name(of: url), url: url, symbol: ServerLook.symbol(of: url))
            item.image = ServerLook.image(of: url, pointSize: 17)
            item.tint = ServerLook.tint(of: url)
            return item
        }

        /// Renamed and given an icon from the sidebar: a server's entry.
        var isServer: Bool { Places.isServer(url) && (place == .servers || place == .bonjour) }
    }

    var onSelect: ((URL) -> Void)?
    /// Room at the top for the window buttons (the sidebar runs under the title bar).
    var topInset: CGFloat = 0

    private let outlineView = SidebarOutlineView()
    private var sections: [Section] = []
    /// Above the sections, without a heading (Finder's Recents and Shared).
    private var topItems: [Item] = []
    private var currentURL: URL?
    private var suppressSelection = false
    /// Favourites whose share is being connected now (clicked while not mounted), by path: their
    /// rows spin until it's mounted or the error is shown.
    private var connecting: Set<String> = []

    override func loadView() {
        let column = NSTableColumn(identifier: .init("main"))
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.headerView = nil
        outlineView.style = .sourceList
        outlineView.backgroundColor = .clear
        outlineView.floatsGroupRows = false
        // Finder's macOS 26 sidebar: roomy rows, larger symbols
        outlineView.rowSizeStyle = .custom
        outlineView.rowHeight = 30
        outlineView.dataSource = self
        outlineView.delegate = self
        // (Files and files promised by their source — an archive's items, a browser's picture)
        outlineView.registerForDraggedTypes(FileDrop.types + [Self.favoriteType])
        outlineView.setDraggingSourceOperationMask(.move, forLocal: true)
        // Out of WinEx (into the Dock, onto a Finder window): the place itself, never moved or
        // trashed — the Dock keeps it, Finder makes an alias
        outlineView.setDraggingSourceOperationMask([.copy, .link, .generic], forLocal: false)
        outlineView.draggingDestinationFeedbackStyle = .sourceList
        outlineView.onDragExit = { [weak self] in self?.outlineView.pinZone = nil }
        let menu = NSMenu()
        menu.delegate = self
        outlineView.menu = menu

        let scrollView = NSScrollView()
        scrollView.documentView = outlineView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true

        let background = NSVisualEffectView()
        background.material = .sidebar
        background.blendingMode = .behindWindow
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: background.topAnchor, constant: topInset),
            scrollView.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: background.trailingAnchor),
        ])
        view = background

        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            observers.add(name, center: NSWorkspace.shared.notificationCenter) { [weak self] in self?.rebuild() }
        }
        observers.add(SidebarConfig.didChange) { [weak self] in self?.rebuild() }
        observers.add(TagLibrary.didChange) { [weak self] in self?.rebuild() }
        observers.add(ServerShares.connectionsChanged) { [weak self] in self?.rebuild() }
        observers.add(MobileDevices.didChange) { [weak self] in self?.rebuild() }
        observers.add(ServerReachability.didChange) { [weak self] in self?.rebuild() }
        observers.add(NetworkBrowser.didChange) { [weak self] in self?.rebuild() }
        observers.add(ServerLook.didChange) { [weak self] in self?.rebuild() }
        ServerReachability.start()
        rebuild()
    }

    private let observers = Observers()
    private static let favoriteType = NSPasteboard.PasteboardType("dev.winex.sidebar-favorite")

    private func rebuild() {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        // Favourites: the user's folders in the user's order (gone ones are skipped, not forgotten)
        // (Folders on network shares: their share's address noted while it's mounted)
        let networkMounts = MountTable.networkMounts()
        SidebarConfig.noteShares(networkMounts)
        let networkRoots = networkMounts.map { $0.volume.standardizedFileURL.path }
        let favorites: [Item] = SidebarConfig.favoritePaths.compactMap { path in
            let url = SidebarConfig.url(forKey: path)
            let look = SidebarConfig.look(ofFavorite: url)
            let onShare = networkRoots.contains { path == $0 || path.hasPrefix($0 + "/") }
            let title = onShare ? SidebarConfig.titleWithoutDisk(of: url) : SidebarConfig.title(of: url)
            let item = Item(title: title, url: url, symbol: look.symbol ?? SidebarConfig.symbol(for: url))
            item.image = look.emoji.map { ServerLook.emojiImage($0, size: 17 * 1.3) }
            item.tint = look.color.flatMap(FileTags.color(forIndex:))
            // On a mounted network share: not asked — with its server out of reach (another
            // network, a VPN off) that waits, and would hide it; shown as it is
            if onShare { return item }
            guard url.isFileURL, !fm.fileExists(atPath: path) else { return item }
            // Not there now: still shown (a favourite never leaves by itself), dimmed. On a share or
            // disk not connected now a click connects it; a folder gone from a disk that's there
            // says so
            item.unavailable = true
            guard SidebarConfig.isOnMissingVolume(url) else {
                item.action = { [weak self] in
                    self?.unavailableAlert(L("Папка «%@» сейчас недоступна.", SidebarConfig.title(of: url)),
                                           L("Возможно, её переименовали, переместили или удалили."))
                }
                item.toolTip = L("Папка недоступна")
                return item
            }
            item.action = { [weak self] in self?.openUnavailable(url) }
            if let remount = SidebarConfig.remount(of: url) {
                item.toolTip = L("Не подключено — нажмите, чтобы подключиться к «%@»", Places.serverName(of: remount.server) ?? remount.server.absoluteString)
            } else {
                item.toolTip = L("Диск не подключён")
            }
            return item
        }
        // "Места", like Finder: iCloud Drive, disks and shares, AirDrop, the network, the Trash
        var places: [Item] = []
        func add(_ place: SidebarConfig.Place, _ item: Item) {
            guard SidebarConfig.shows(place) else { return }
            item.place = place
            places.append(item)
        }
        topItems = [(SidebarConfig.Place.recents, Places.recentsURL), (.shared, Places.sharedURL)].compactMap { place, url in
            guard SidebarConfig.shows(place) else { return nil }
            let item = Item(title: place.title, url: url, symbol: place.symbol)
            item.place = place
            return item
        }
        add(.computer, Item(title: L("Этот Mac"), url: Places.computerURL, symbol: "desktopcomputer"))
        let iCloud = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        if fm.fileExists(atPath: iCloud.path) {
            add(.iCloud, Item(title: "iCloud Drive", url: iCloud, symbol: "icloud"))
        }
        let keys: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeIsInternalKey, .volumeIsLocalKey,
                                      .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsRootFileSystemKey]
        var servers: [Item] = []
        // Network shares are known from the mount table: asking a share goes to its server, and
        // one that's gone (another network) would hold the whole window for seconds
        let shares = Dictionary(MountTable.networkMounts().map { ($0.volume.standardizedFileURL.path, $0) }) { first, _ in first }
        for url in fm.mountedVolumeURLs(includingResourceValuesForKeys: [], options: [.skipHiddenVolumes]) ?? [] {
            let share = shares[url.standardizedFileURL.path]
            let values = share == nil ? try? url.resourceValues(forKeys: Set(keys)) : nil
            let shareName = share?.remount.map { SSHAddress(url: $0)?.folderTitle ?? Places.shareName(of: $0) }.flatMap { $0.isEmpty ? nil : $0 }
            let name = values?.volumeLocalizedName ?? shareName ?? url.lastPathComponent
            let item: Item
            let place: SidebarConfig.Place
            if share != nil || values?.volumeIsLocal == false {
                // Shares go under their server, one entry each, as in Finder: it lists all the
                // server's shares, and ⏏ disconnects them all
                guard let server = share?.remount.flatMap(Places.serverRoot) else {
                    item = Item(title: name, url: url, symbol: "externaldrive.connected.to.line.below")
                    item.ejectable = true
                    add(.servers, item)
                    continue
                }
                if let known = servers.first(where: { Places.sameServer($0.url, server) }) {
                    known.toolTip = (known.toolTip ?? "") + ", " + name
                } else {
                    let entry = Item.server(server)
                    entry.toolTip = L("Подключено: %@", name)
                    entry.ejectable = true
                    servers.append(entry)
                    add(.servers, entry)
                }
                continue
            } else {
                // (A disk image doesn't say: it's taken as external when it can be ejected, like a USB disk)
                let isInternal = values?.volumeIsInternal ?? !(values?.volumeIsEjectable == true || values?.volumeIsRemovable == true)
                item = Item(title: name, url: url, symbol: isInternal ? "internaldrive" : "externaldrive")
                place = isInternal ? .internalDisks : .externalDisks
            }
            item.ejectable = !(values?.volumeIsRootFileSystem ?? false)
                && (values?.volumeIsEjectable == true || values?.volumeIsRemovable == true)
            add(place, item)
        }
        // iPhones and iPads (cable or Wi‑Fi), after the disks as in Finder
        if SidebarConfig.shows(.devices) {
            MobileDevices.shared.start()
            for device in MobileDevices.shared.devices {
                let item = Item(title: device.name, url: Places.deviceURL(device.udid), symbol: device.symbol)
                item.toolTip = device.modelName + (device.away ? " — " + L("не на связи") : device.wifi ? " — Wi‑Fi" : "")
                add(.devices, item)
            }
        }
        // Servers logged in to with nothing mounted yet: still there, as in Finder
        // (Not when it doesn't answer from here: the NAS at home, the Mac elsewhere)
        // (SSH computers only while SSH folders are switched on in Settings)
        for server in ServerShares.connected where !servers.contains(where: { Places.sameServer($0.url, server) })
            && (Settings.sshFolders || !Places.isSSH(server)) && ServerReachability.isReachable(server) {
            let entry = Item.server(server)
            entry.ejectable = true
            servers.append(entry)
            add(.servers, entry)
        }
        if let link = URL(string: "x-winex-airdrop://airdrop") {
            let airDrop = Item(title: "AirDrop", url: link, symbol: "airplayaudio")
            airDrop.action = { Places.openAirDrop() }
            add(.airDrop, airDrop)
        }
        // File servers found on the network the Mac is on (Finder's "Bonjour computers"): they come
        // and go with the network; one already shown as connected isn't repeated
        if SidebarConfig.shows(.bonjour) {
            NetworkBrowser.shared.start()
            for server in NetworkBrowser.shared.servers where !servers.contains(where: { Places.sameServer($0.url, server.url) }) {
                add(.bonjour, Item.server(server.url, title: ServerLook.look(of: server.url).name ?? server.name))
            }
        }
        add(.network, Item(title: L("Сеть"), url: Places.networkURL, symbol: "network"))
        add(.trash, Item(title: L("Корзина"), url: Places.trashURL, symbol: "trash"))

        sections = [Section(.favorites, title: L("Избранное"), items: favorites)]
        if !places.isEmpty { sections.append(Section(.places, title: L("Места"), items: places)) }
        // The tags chosen in Settings ▸ Теги; clicking one lists every file with it
        let tags = TagLibrary.entries.filter(\.inSidebar)
        if SidebarConfig.showsTags, !tags.isEmpty {
            sections.append(Section(.tags, title: L("Теги"), items: tags.map {
                Item(title: $0.name, url: Location.tagURL($0.name), symbol: "tag", tagColor: $0.color)
            }))
        }
        outlineView.reloadData()
        outlineView.expandItem(nil, expandChildren: true)
        if let currentURL { highlight(currentURL) }
        updateTints()
    }

    /// Selects the sidebar entry matching `url` (without navigating), or clears the selection.
    func highlight(_ url: URL) {
        currentURL = url
        suppressSelection = true
        defer { suppressSelection = false }
        for items in [topItems] + sections.map(\.items) {
            if let item = items.first(where: {
                $0.url.isFileURL == url.isFileURL && ($0.url.isFileURL ? $0.url.standardizedFileURL.path == url.path : Location($0.url) == Location(url))
            }) {
                let row = outlineView.row(forItem: item)
                if row >= 0 { outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
                return
            }
        }
        // The top folder of a server's share (an SSH folder): its server, as iCloud Drive for its folder
        if url.isFileURL, let share = Places.mountedShares().first(where: { $0.volume.standardizedFileURL.path == url.standardizedFileURL.path }),
           let server = Places.serverRoot(share.remount),
           let item = sections.flatMap(\.items).first(where: { !$0.url.isFileURL && Location($0.url) == .server(server) }) {
            let row = outlineView.row(forItem: item)
            if row >= 0 { outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false); return }
        }
        outlineView.deselectAll(nil)
    }

    // MARK: - NSOutlineViewDataSource

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if item == nil { return topItems.count + sections.count }
        return (item as? Section)?.items.count ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if item == nil { return index < topItems.count ? topItems[index] : sections[index - topItems.count] }
        return (item as! Section).items[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        item is Section
    }

    // MARK: - NSOutlineViewDelegate

    /// A section opened again: the place shown is highlighted again (collapsing it dropped the selection).
    func outlineViewItemDidExpand(_ notification: Notification) {
        if let currentURL { highlight(currentURL) }
    }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
        item is Section
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        item is Item
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        if let section = item as? Section {
            let cell = NSTableCellView()
            let label = NSTextField(labelWithString: section.title)
            label.font = .systemFont(ofSize: 11, weight: .semibold)
            label.textColor = .secondaryLabelColor
            label.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(label)
            cell.textField = label
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            return cell
        }
        guard let item = item as? Item else { return nil }
        let cell = NSTableCellView()
        let image = PlainImageView(image: item.tagColor.map { FileTags.dotImage(color: $0, size: 14) }
            ?? item.image ?? SidebarConfig.icon(item.symbol, pointSize: 17) ?? NSImage())
        if item.tagColor == nil { image.contentTintColor = tint(for: item) }
        let label = NSTextField(labelWithString: item.title)
        label.font = .systemFont(ofSize: 13)
        if item.unavailable { label.textColor = .secondaryLabelColor }
        label.lineBreakMode = .byTruncatingTail
        cell.toolTip = item.toolTip
        for view in [image, label] {
            view.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(view)
        }
        // Eject button for removable disks and servers, like Finder
        var trailing = cell.trailingAnchor
        if item.ejectable {
            let eject = SidebarEjectButton(volume: item.url)
            eject.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(eject)
            NSLayoutConstraint.activate([
                eject.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                eject.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            trailing = eject.leadingAnchor
        }
        // A favourite whose share is being connected: a spinner meanwhile (seconds, when the
        // server is slow or not on this network)
        if item.unavailable, connecting.contains(item.url.standardizedFileURL.path) {
            let spinner = NSProgressIndicator()
            spinner.style = .spinning
            spinner.controlSize = .small
            spinner.isIndeterminate = true
            spinner.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(spinner)
            NSLayoutConstraint.activate([
                spinner.trailingAnchor.constraint(equalTo: trailing, constant: -6),
                spinner.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                spinner.widthAnchor.constraint(equalToConstant: 16),
                spinner.heightAnchor.constraint(equalToConstant: 16),
            ])
            spinner.startAnimation(nil)
            trailing = spinner.leadingAnchor
            if let remount = SidebarConfig.remount(of: item.url) {
                cell.toolTip = L("Подключение к «%@»…", Places.serverName(of: remount.server) ?? remount.server.absoluteString)
            }
        }
        // iCloud Drive: a circle while files upload or download, like Finder
        if item.place == .iCloud {
            let pie = CloudProgressPie()
            pie.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(pie)
            NSLayoutConstraint.activate([
                pie.trailingAnchor.constraint(equalTo: trailing, constant: -6),
                pie.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            trailing = pie.leadingAnchor
        }
        cell.imageView = image
        cell.textField = label
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 24),
            label.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 8),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailing, constant: -2),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    /// Like Finder: the favourites in the accent colour, places in grey; everything grey while the
    /// window isn't the active one.
    private func tint(for item: Item) -> NSColor {
        if let tint = item.tint { return tint }
        if item.unavailable { return .tertiaryLabelColor }
        let active = view.window?.isKeyWindow ?? true
        let favourite = topItems.contains { $0 === item } || sections.first { $0.kind == .favorites }?.items.contains { $0 === item } == true
        return active && favourite ? .controlAccentColor : .secondaryLabelColor
    }

    private func updateTints() {
        for row in 0..<outlineView.numberOfRows {
            guard let item = outlineView.item(atRow: row) as? Item, item.tagColor == nil,
                  let cell = outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? NSTableCellView else { continue }
            cell.imageView?.contentTintColor = tint(for: item)
        }
    }

    private let windowObservers = Observers()

    override func viewDidAppear() {
        super.viewDidAppear()
        windowObservers.removeAll()
        guard let window = view.window else { return }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            windowObservers.add(name, object: window) { [weak self] in self?.updateTints() }
        }
        updateTints()
    }


    // MARK: - Drag and drop

    private var favoritesSection: Section? { sections.first { $0.kind == .favorites } }

    private func section(of item: Item) -> Section? {
        sections.first { $0.items.contains { $0 === item } }
    }

    /// Favourites are dragged to reorder them; any place with a folder can be dragged out (into
    /// the Dock, as from Finder's sidebar).
    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        guard let item = item as? Item else { return nil }
        let isFavorite = section(of: item)?.kind == .favorites
        let isFolder = item.url.isFileURL && FileManager.default.fileExists(atPath: item.url.path)
        // Opened in a tab when dropped on the tab strip
        let opensInTab = item.action == nil && Location(item.url).isBrowsable
        guard isFavorite || isFolder || opensInTab else { return nil }
        let pasteboardItem = NSPasteboardItem()
        if opensInTab { pasteboardItem.setString(item.url.absoluteString, forType: FileDrop.sidebarLocation) }
        if isFavorite { pasteboardItem.setString(SidebarConfig.key(item.url), forType: Self.favoriteType) }
        if isFolder {
            pasteboardItem.setString(item.url.absoluteString, forType: .fileURL)
            pasteboardItem.setString("", forType: FileDrop.sidebarPlace)
        }
        return pasteboardItem
    }

    func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        DockStacks.dragEnded(session, at: screenPoint, operation: operation)
    }

    func outlineView(_ outlineView: NSOutlineView, validateDrop info: any NSDraggingInfo,
                     proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        let operation = dropOperation(info, proposedItem: item, proposedChildIndex: index)
        showPinZone(for: info, proposedItem: item, proposedChildIndex: index)
        return operation
    }

    /// Folders dragged over the sidebar but not between the favourites (over a place, a folder
    /// they'd go into): the favourites, where they'd be pinned, are lit up lightly.
    private func showPinZone(for info: any NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) {
        guard let favorites = favoritesSection else { return outlineView.pinZone = nil }
        let reordering = info.draggingPasteboard.string(forType: Self.favoriteType) != nil
        let urls = reordering ? [] : FileDrop.urls(info)
        let pinnable = reordering || (!urls.isEmpty && urls.allSatisfy(\.isBrowsableDirectory))
        // (Over the gap between favourites — or, reordering, over one of them — it's shown where they go)
        let onZone = (item as? Section === favorites && index >= 0)
            || (reordering && (item as? Item).map { target in favorites.items.contains { $0 === target } } == true)
        guard pinnable, !onZone else { return outlineView.pinZone = nil }
        let header = outlineView.row(forItem: favorites)
        guard header >= 0 else { return outlineView.pinZone = nil }
        let last = favorites.items.last.map { outlineView.row(forItem: $0) } ?? -1
        outlineView.pinZone = outlineView.rect(ofRow: header).union(last >= 0 ? outlineView.rect(ofRow: last) : .zero)
    }

    private func dropOperation(_ info: any NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        guard let favorites = favoritesSection else { return [] }
        // Reordering the favourites: only between them
        if info.draggingPasteboard.string(forType: Self.favoriteType) != nil {
            if item as? Section === favorites, index >= 0 { return .move }
            if let target = item as? Item, let position = favorites.items.firstIndex(where: { $0 === target }) {
                outlineView.setDropItem(favorites, dropChildIndex: position)
                return .move
            }
            return []
        }
        let urls = FileDrop.urls(info)
        guard !urls.isEmpty else {
            // Promised files (an archive's items, a picture from a browser): written into a folder
            guard let target = promiseFolder(item, index) else { return [] }
            return FileDrop.operation(for: info, into: target)
        }
        // Between the favourites: pin the folders there
        if item as? Section === favorites, index >= 0 {
            return urls.allSatisfy(\.isBrowsableDirectory) ? .link : []
        }
        guard let target = item as? Item, index == NSOutlineViewDropOnItemIndex else { return [] }
        return operation(dropping: info, urls: urls, on: target)
    }

    /// The folder promised files dropped on `item` go into: a place that's a folder — not a tag,
    /// the Trash, a command, or the gap between favourites.
    private func promiseFolder(_ item: Any?, _ index: Int) -> URL? {
        guard let target = item as? Item, index == NSOutlineViewDropOnItemIndex, target.tagColor == nil,
              target.action == nil, !Places.isTrash(target.url), target.url.isFileURL, target.url.isBrowsableDirectory else { return nil }
        return target.url
    }

    private func operation(dropping info: any NSDraggingInfo, urls: [URL], on target: Item) -> NSDragOperation {
        if target.tagColor != nil { return .copy }  // gets the tag
        // A place of the sidebar itself is never thrown away by a drag
        if Places.isTrash(target.url), info.draggingPasteboard.types?.contains(FileDrop.sidebarPlace) == true { return [] }
        if Places.isTrash(target.url) {
            return urls.contains(where: { Places.isTrash($0.deletingLastPathComponent()) }) ? [] : .move
        }
        guard target.action == nil, target.url.isFileURL, target.url.isBrowsableDirectory else { return [] }
        return FileDrop.operation(for: info, into: target.url)
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        self.outlineView.pinZone = nil
        guard let favorites = favoritesSection else { return false }
        if let path = info.draggingPasteboard.string(forType: Self.favoriteType) {
            SidebarConfig.pin(SidebarConfig.url(forKey: path), at: favoritesIndex(forChild: index, of: favorites))
            return true
        }
        let urls = FileDrop.urls(info)
        if urls.isEmpty {
            guard let target = promiseFolder(item, index) else { return false }
            return FileDrop.perform(info, into: target)
        }
        if item as? Section === favorites, index >= 0 {
            var position = favoritesIndex(forChild: index, of: favorites)
            for url in urls {
                let wasBefore = SidebarConfig.favoritePaths.firstIndex(of: SidebarConfig.key(url)).map { $0 < position } ?? false
                SidebarConfig.pin(url, at: position)
                if !wasBefore { position += 1 }
            }
            return true
        }
        guard let target = item as? Item, operation(dropping: info, urls: urls, on: target) != [] else { return false }
        if case .tag(let name) = Location(target.url) {
            FileTags.toggle(FileTags.tag(named: name, knownTags: []), on: urls, add: true)
            NotificationCenter.default.post(name: .fileTagsChanged, object: nil)
            return true
        }
        if Places.isTrash(target.url) {
            FileOps.trash(urls)
            return true
        }
        return FileDrop.perform(info, into: target.url)
    }

    /// A row position among the shown favourites → a position in the stored list (which also
    /// keeps folders that are missing right now).
    private func favoritesIndex(forChild index: Int, of favorites: Section) -> Int {
        let paths = SidebarConfig.favoritePaths
        guard index < favorites.items.count else { return paths.count }
        return paths.firstIndex(of: SidebarConfig.key(favorites.items[index].url)) ?? paths.count
    }

    // MARK: - Context menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let item = outlineView.item(atRow: outlineView.clickedRow) as? Item else { return }
        clickedItem = item
        func add(_ title: String, _ action: Selector) {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        // A folder or disk: open it with another app, like in the file list
        if item.url.isFileURL, item.action == nil, !Places.isTrash(item.url), item.url.isBrowsableDirectory {
            if let openWith = OpenWithMenu.item(for: [item.url]) { menu.addItem(openWith) }
            OpenWithMenu.mainMenuItems(for: [item.url]).forEach(menu.addItem)
            if let terminal = TerminalLauncher.menuItem(for: [item.url]) { menu.addItem(terminal) }
            if let analysis = SpaceAnalysisWindowController.menuItem(for: [item.url]) { menu.addItem(analysis) }
            if menu.items.count > 0 { menu.addItem(.separator()) }
        }
        switch section(of: item)?.kind {
        case .favorites:
            // Only the entry is renamed, not the folder
            add(L("Переименовать"), #selector(renameItem(_:)))
            add(L("Изменить иконку…"), #selector(changeIcon(_:)))
            if SidebarConfig.favoriteNames[SidebarConfig.key(item.url)] != nil {
                add(L("Вернуть имя «%@»", menuName(SidebarConfig.originalTitle(of: item.url))), #selector(restoreName(_:)))
            }
            if SidebarConfig.look(ofFavorite: item.url).hasIcon { add(L("Вернуть стандартную иконку"), #selector(restoreIcon(_:))) }
            menu.addItem(.separator())
            add(L("Убрать из боковой панели"), #selector(removeClicked(_:)))
        case .tags:
            add(L("Убрать из боковой панели"), #selector(removeClicked(_:)))
        case .places, nil:
            if item.place == .trash { add(L("Очистить Корзину…"), #selector(emptyTrash(_:))) }
            if item.isServer {
                add(L("Переименовать"), #selector(renameItem(_:)))
                add(L("Изменить иконку…"), #selector(changeIcon(_:)))
                if ServerLook.look(of: item.url).name != nil {
                    add(L("Вернуть имя «%@»", menuName(ServerLook.originalName(of: item.url))), #selector(restoreName(_:)))
                }
                if ServerLook.look(of: item.url).hasIcon { add(L("Вернуть стандартную иконку"), #selector(restoreIcon(_:))) }
                menu.addItem(.separator())
            }
            if let place = item.place {
                add(place == .internalDisks || place == .externalDisks || place == .servers || place == .devices
                    ? L("Скрыть «%@»", menuName(place.title)) : L("Убрать из боковой панели"), #selector(removeClicked(_:)))
            }
        }
        menu.addItem(.separator())
        add(L("Настроить боковую панель…"), #selector(customize(_:)))
        MenuStyle.decorate(menu)
    }

    private var clickedItem: Item?

    @objc private func removeClicked(_ sender: Any?) {
        guard let item = clickedItem else { return }
        switch section(of: item)?.kind {
        case .favorites: SidebarConfig.unpin(item.url)
        case .tags:
            TagLibrary.entries = TagLibrary.entries.map { entry in
                var entry = entry
                if entry.name == item.title { entry.inSidebar = false }
                return entry
            }
        case .places, nil: if let place = item.place { SidebarConfig.setShows(place, false) }
        }
    }

    @objc private func emptyTrash(_ sender: Any?) { Places.emptyTrash() }

    // MARK: - A favourite on a share that isn't mounted

    /// Connects the share the favourite is on and opens the folder; says so when it can't
    /// (the server's own error comes from the mounting; a disk that isn't there, a folder gone).
    private func openUnavailable(_ url: URL) {
        guard let remount = SidebarConfig.remount(of: url) else {
            return unavailableAlert(L("«%@» на диске, который сейчас не подключён.", SidebarConfig.title(of: url)),
                                    L("Подключите диск, и папка откроется."))
        }
        let path = url.standardizedFileURL.path
        // (Clicked again meanwhile: the same connection goes on)
        guard !connecting.contains(path) else { return }
        connecting.insert(path)
        rebuild()
        NetworkMounter.mount(remount.server) { [weak self] volume in
            self?.connecting.remove(path)
            self?.rebuild()
            guard let volume else { return }  // (the error, if any, was shown)
            let folder = remount.path.isEmpty ? volume : volume.appendingPathComponent(remount.path, isDirectory: true)
            guard FileManager.default.fileExists(atPath: folder.path) else {
                self?.unavailableAlert(L("Папка «%@» не найдена на сервере.", SidebarConfig.title(of: url)),
                                       L("Возможно, её переименовали или удалили."))
                return
            }
            self?.onSelect?(folder)
        }
    }

    private func unavailableAlert(_ message: String, _ info: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = info
        if let window = view.window { alert.beginSheetModal(for: window) } else { alert.runModal() }
    }

    // MARK: - A favourite's or a server's name, a server's icon

    /// The favourite or server being renamed in its row.
    private var renaming: Item?

    /// The entry's own name (a favourite's folder, a server's), which an empty name brings back.
    private func originalName(of item: Item) -> String {
        section(of: item)?.kind == .favorites ? SidebarConfig.originalTitle(of: item.url) : ServerLook.originalName(of: item.url)
    }

    /// «Переименовать»: the name edited right in the row (Return keeps it, Esc leaves it; empty
    /// brings back the entry's own).
    @objc private func renameItem(_ sender: Any?) {
        guard let item = clickedItem else { return }
        let row = outlineView.row(forItem: item)
        guard row >= 0, let cell = outlineView.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView,
              let field = cell.textField else { return }
        renaming = item
        field.isEditable = true
        field.isSelectable = true
        field.delegate = self
        field.placeholderString = originalName(of: item)
        view.window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard renaming != nil, selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        renaming = nil
        rebuild()
        view.window?.makeFirstResponder(outlineView)
        return true
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let item = renaming, let field = obj.object as? NSTextField else { return }
        renaming = nil
        field.isEditable = false
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if section(of: item)?.kind == .favorites {
            SidebarConfig.renameFavorite(item.url, to: name)
        } else {
            ServerLook.rename(item.url, to: name == originalName(of: item) ? nil : name)
        }
        rebuild()
    }

    @objc private func changeIcon(_ sender: Any?) {
        guard let item = clickedItem else { return }
        let row = outlineView.row(forItem: item)
        guard row >= 0 else { return }
        let subject: ServerLookController.Subject = section(of: item)?.kind == .favorites ? .favorite(item.url) : .server(item.url)
        ServerLookController.show(subject, relativeTo: outlineView.rect(ofRow: row), of: outlineView)
    }

    @objc private func restoreIcon(_ sender: Any?) {
        guard let item = clickedItem else { return }
        if section(of: item)?.kind == .favorites {
            SidebarConfig.setLook(ServerLook.Look(), ofFavorite: item.url)
        } else {
            var look = ServerLook.look(of: item.url)
            look.symbol = nil
            look.emoji = nil
            look.color = nil
            ServerLook.set(look, for: item.url)
        }
    }

    @objc private func restoreName(_ sender: Any?) {
        guard let item = clickedItem else { return }
        if section(of: item)?.kind == .favorites { SidebarConfig.renameFavorite(item.url, to: nil) } else { ServerLook.rename(item.url, to: nil) }
    }

    @objc private func customize(_ sender: Any?) {
        AppDelegate.shared.showSettings(tab: .sidebar)
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !suppressSelection, let item = outlineView.item(atRow: outlineView.selectedRow) as? Item else { return }
        if let action = item.action {
            action()
            if let currentURL { highlight(currentURL) }
            return
        }
        onSelect?(item.url)
    }
}

/// The sidebar's list; it lights up the favourites lightly while folders that could be pinned
/// there are dragged elsewhere over it (`pinZone`, set by the controller).
final class SidebarOutlineView: NSOutlineView {
    var pinZone: NSRect? {
        didSet { if oldValue != pinZone { needsDisplay = true } }
    }
    var onDragExit: (() -> Void)?

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        super.draggingExited(sender)
        onDragExit?()
    }

    override func drawBackground(inClipRect clipRect: NSRect) {
        super.drawBackground(inClipRect: clipRect)
        guard let zone = pinZone?.insetBy(dx: 4, dy: 1) else { return }
        let path = NSBezierPath(roundedRect: zone, xRadius: 8, yRadius: 8)
        NSColor.controlAccentColor.withAlphaComponent(0.07).setFill()
        path.fill()
        NSColor.controlAccentColor.withAlphaComponent(0.35).setStroke()
        path.lineWidth = 1
        path.setLineDash([4, 3], count: 2, phase: 0)
        path.stroke()
    }
}

/// "⏏" next to a removable disk or a server (all its shares).
private final class SidebarEjectButton: NSButton {
    private let volume: URL

    init(volume: URL) {
        self.volume = volume
        super.init(frame: .zero)
        image = NSImage(systemSymbolName: "eject.fill", accessibilityDescription: L("Извлечь"))?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .regular))
        isBordered = false
        contentTintColor = .secondaryLabelColor
        toolTip = L("Извлечь")
        target = self
        action = #selector(eject(_:))
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func eject(_ sender: Any?) {
        if Places.isServer(volume) { Places.disconnect(volume) } else { Places.unmount(volume) }
    }
}

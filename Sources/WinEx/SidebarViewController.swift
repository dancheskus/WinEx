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
        /// Entries that do something instead of navigating (AirDrop).
        var action: (() -> Void)?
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

    private let outlineView = NSOutlineView()
    private var sections: [Section] = []
    /// Above the sections, without a heading (Finder's Recents and Shared).
    private var topItems: [Item] = []
    private var currentURL: URL?
    private var suppressSelection = false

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
        let standard = SidebarConfig.standardFavorites
        let favorites: [Item] = SidebarConfig.favoritePaths.compactMap { path in
            let url = SidebarConfig.url(forKey: path)
            guard !url.isFileURL || fm.fileExists(atPath: path) else { return nil }
            let title = standard.first { SidebarConfig.key($0.url) == path }?.title ?? url.displayName
            return Item(title: title, url: url, symbol: SidebarConfig.symbol(for: url))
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
        guard isFavorite || isFolder else { return nil }
        let pasteboardItem = NSPasteboardItem()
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
            if menu.items.count > 0 { menu.addItem(.separator()) }
        }
        switch section(of: item)?.kind {
        case .favorites:
            add(L("Убрать из боковой панели"), #selector(removeClicked(_:)))
        case .tags:
            add(L("Убрать из боковой панели"), #selector(removeClicked(_:)))
        case .places, nil:
            if item.place == .trash { add(L("Очистить Корзину…"), #selector(emptyTrash(_:))) }
            if item.isServer {
                add(L("Переименовать"), #selector(renameServer(_:)))
                add(L("Изменить иконку…"), #selector(changeServerIcon(_:)))
                if ServerLook.look(of: item.url).name != nil {
                    add(L("Вернуть имя «%@»", menuName(ServerLook.originalName(of: item.url))), #selector(restoreServerName(_:)))
                }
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

    // MARK: - A server's name and icon

    /// The server being renamed in its row.
    private var renaming: Item?

    /// «Переименовать»: the name edited right in the row (Return keeps it, Esc leaves it; empty
    /// brings back the server's own).
    @objc private func renameServer(_ sender: Any?) {
        guard let item = clickedItem else { return }
        let row = outlineView.row(forItem: item)
        guard row >= 0, let cell = outlineView.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView,
              let field = cell.textField else { return }
        renaming = item
        field.isEditable = true
        field.isSelectable = true
        field.delegate = self
        field.placeholderString = ServerLook.originalName(of: item.url)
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
        ServerLook.rename(item.url, to: name == ServerLook.originalName(of: item.url) ? nil : name)
        rebuild()
    }

    @objc private func changeServerIcon(_ sender: Any?) {
        guard let item = clickedItem else { return }
        let row = outlineView.row(forItem: item)
        guard row >= 0 else { return }
        ServerLookController.show(for: item.url, relativeTo: outlineView.rect(ofRow: row), of: outlineView)
    }

    @objc private func restoreServerName(_ sender: Any?) {
        guard let item = clickedItem else { return }
        ServerLook.rename(item.url, to: nil)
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

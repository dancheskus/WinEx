import AppKit
import UniformTypeIdentifiers

/// The address bar's normal face, like Windows 11 Explorer: the location's icon, then each step of
/// the path as a button, with "›" between them.
///  - a step opens that folder;
///  - "›" after a step lists its subfolders (the root's lists the drives) to jump sideways;
///  - when the path doesn't fit, the first steps fold into "…", which lists them;
///  - a click on the empty part switches to typing a path (`onEdit`);
///  - a step that's a folder can be dragged out: onto the sidebar's favourites to pin it, into
///    the Dock, into a folder (an alias there, never moved).
final class BreadcrumbBar: NSView {
    struct Crumb {
        var title: String
        /// Where a click goes.
        var url: URL
        /// Folder whose subfolders "›" after this step lists (nil: nothing to list).
        var folder: URL?
        /// A folder of an opened archive: "›" lists its folders (from the archive's listing).
        var archive: ArchivePlace? = nil
        /// "Сеть" or a server: "›" lists the servers, or the server's shares.
        var network: NetworkList? = nil
    }

    enum NetworkList {
        case servers
        case shares(of: URL)
    }

    var onNavigate: ((URL) -> Void)?
    var onEdit: (() -> Void)?
    /// The right-click menu (on a step as well: the steps pass right clicks up).
    var contextMenu: (() -> NSMenu?)?

    private var rootIcon: NSImage?
    private var rootURL = Places.computerURL
    private(set) var crumbs: [Crumb] = []
    private var buttons: [CrumbButton] = []

    // MARK: Content

    /// Shows the path of `location`.
    func show(_ location: Location) {
        (rootIcon, rootURL, crumbs) = Self.path(for: location)
        rebuild()
    }

    static func path(for location: Location) -> (icon: NSImage?, root: URL, crumbs: [Crumb]) {
        func symbol(_ name: String) -> NSImage? {
            NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 15, weight: .regular))
        }
        switch location {
        case .computer:
            return (symbol("desktopcomputer"), Places.computerURL, [Crumb(title: L("Этот Mac"), url: Places.computerURL, folder: nil)])
        case .network:
            return (symbol("network"), Places.networkURL, [Crumb(title: L("Сеть"), url: Places.networkURL, folder: nil, network: .servers)])
        case .server(let url):
            return (symbol("network"), Places.networkURL, [Crumb(title: L("Сеть"), url: Places.networkURL, folder: nil, network: .servers),
                                                          Crumb(title: location.title, url: url, folder: nil, network: .shares(of: url))])
        case .recents:
            return (symbol("clock"), Places.recentsURL, [Crumb(title: L("Недавние"), url: Places.recentsURL, folder: nil)])
        case .shared:
            return (symbol("person.2"), Places.sharedURL, [Crumb(title: L("Общий доступ"), url: Places.sharedURL, folder: nil)])
        case .device(let udid, let path):
            // «iPhone › VLC › folder › …»
            let device = MainActor.assumeIsolated { MobileDevices.shared.device(udid) }
            var crumbs = [Crumb(title: device?.name ?? "iPhone", url: Places.deviceURL(udid), folder: nil)]
            var sub = ""
            for part in path.split(separator: "/").map(String.init) {
                sub += "/" + part
                crumbs.append(Crumb(title: Location.device(udid, path: sub).title, url: Places.deviceURL(udid, path: sub), folder: nil))
            }
            return (symbol(device?.symbol ?? "iphone"), Places.deviceURL(udid), crumbs)
        case .trash:
            return (symbol("trash"), Places.trashURL, [Crumb(title: L("Корзина"), url: Places.trashURL, folder: nil)])
        case .tag(let name):
            return (symbol("tag"), location.url, [Crumb(title: name, url: location.url, folder: nil)])
        case .search(let request):
            return (symbol("magnifyingglass"), location.url, [Crumb(title: L("Результаты поиска «%@»", request.text), url: location.url, folder: nil)])
        case .folder(let url):
            return folderPath(url)
        case .archive(let archive, let path):
            // «… › Загрузки › file.zip › folder»: the archive's folder, then the archive as a folder
            var (icon, root, crumbs) = folderPath(archive.deletingLastPathComponent())
            var place = ArchivePlace(archive: archive)
            crumbs.append(Crumb(title: place.name, url: place.url, folder: nil, archive: place))
            for part in path.split(separator: "/").map(String.init) {
                place = place.child(part)
                crumbs.append(Crumb(title: part, url: place.url, folder: nil, archive: place))
            }
            return (icon, root, crumbs)
        }
    }

    /// "Этот Mac › Macintosh HD › Пользователи › …", or "Сеть › сервер › том › …" on a network volume.
    private static func folderPath(_ url: URL) -> (icon: NSImage?, root: URL, crumbs: [Crumb]) {
        let fm = FileManager.default
        let values = try? url.resourceValues(forKeys: [.volumeURLKey, .volumeLocalizedNameKey, .volumeIsLocalKey])
        let volume = values?.volume ?? URL(fileURLWithPath: "/")
        var result: [Crumb] = []
        let network = values?.volumeIsLocal == false
        if network {
            result.append(Crumb(title: L("Сеть"), url: Places.networkURL, folder: nil, network: .servers))
            if let server = Places.serverURL(ofVolume: volume) {
                if Places.isSSH(server), SSHFolders.onlyFolder(on: server) != nil {
                    // An SSH server's only folder goes by the server's name: "Сеть › Home Assistant › …"
                    let crumbs = Self.folderCrumbs(url, volume: volume, volumeTitle: ServerLook.name(of: server))
                    let icon = NSImage(systemSymbolName: "network", accessibilityDescription: nil)?
                        .withSymbolConfiguration(.init(pointSize: 15, weight: .regular))
                    return (icon, Places.networkURL, result + crumbs)
                }
                result.append(Crumb(title: ServerLook.name(of: server), url: server, folder: nil, network: .shares(of: server)))
            }
        }
        // (An SSH folder: its own name, not its mount folder's)
        var volumeName = SSHFolders.displayName(ofMountPoint: volume.standardizedFileURL.path)
            ?? values?.volumeLocalizedName ?? fm.displayName(atPath: volume.path)
        // (Its home or "/" goes by the server's name: not "NAS › NAS", but "NAS › Домашняя папка")
        if result.last?.title == volumeName,
           let address = SSHFolders.registeredAddress(atMountPoint: volume.standardizedFileURL.path).flatMap(SSHAddress.init(url:)) {
            volumeName = address.folderTitle
        }
        result += folderCrumbs(url, volume: volume, volumeTitle: volumeName)
        let icon = NSImage(systemSymbolName: network ? "network" : "desktopcomputer", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .regular))
        return (icon, network ? Places.networkURL : Places.computerURL, result)
    }

    /// The volume, then each folder below it with its localized name ("Пользователи", "Рабочий стол").
    private static func folderCrumbs(_ url: URL, volume: URL, volumeTitle: String) -> [Crumb] {
        var result = [Crumb(title: volumeTitle, url: volume, folder: volume)]
        let volumeParts = volume.standardizedFileURL.pathComponents
        var current = volume
        for part in url.standardizedFileURL.pathComponents.dropFirst(volumeParts.count) {
            current = current.appendingPathComponent(part)
            result.append(Crumb(title: FileManager.default.displayName(atPath: current.path), url: current, folder: current))
        }
        return result
    }

    // MARK: Layout

    private func rebuild() {
        buttons.forEach { $0.removeFromSuperview() }
        buttons = []
        needsLayout = true
    }

    override func layout() {
        super.layout()
        // The steps are rebuilt on every layout: placed, never animated in (inside an animation of
        // the toolbar they flew in from below)
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        NSAnimationContext.current.allowsImplicitAnimation = false
        defer { NSAnimationContext.endGrouping() }
        buttons.forEach { $0.removeFromSuperview() }
        buttons = []
        let height = bounds.height - 8
        let y = (bounds.height - height) / 2
        let font = NSFont.systemFont(ofSize: 14)
        func textWidth(_ text: String) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) + 16 }
        let iconWidth: CGFloat = 32, chevronWidth: CGFloat = 22, ellipsisWidth: CGFloat = 30

        // Fold the first steps into "…" until the rest fits; the last step is always shown
        var folded = 0
        func width(folding n: Int) -> CGFloat {
            var total = iconWidth + chevronWidth
            if n > 0 { total += ellipsisWidth + chevronWidth }
            for crumb in crumbs.dropFirst(n) { total += textWidth(crumb.title) + chevronWidth }
            return total
        }
        // Always leave an empty strip on the right: a click there switches to typing a path
        let typingStrip: CGFloat = 40
        while folded < crumbs.count - 1 && width(folding: folded) > bounds.width - 8 - typingStrip { folded += 1 }

        var x: CGFloat = 4
        func place(_ button: CrumbButton, width: CGFloat) {
            button.frame = NSRect(x: x, y: y, width: width, height: height)
            addSubview(button)
            buttons.append(button)
            x += width
        }
        // The location's icon: "Этот Mac" (or "Сеть"); its "›" lists the drives
        place(CrumbButton(icon: rootIcon, tip: L("Этот Mac")) { [weak self] _ in
            guard let self else { return }
            onNavigate?(rootURL)
        }, width: iconWidth)
        place(chevron { Self.drivesMenu(current: $0) }, width: chevronWidth)
        if folded > 0 {
            let hidden = Array(crumbs.prefix(folded))
            place(CrumbButton(text: "…", font: font, tip: L("Предыдущие папки")) { [weak self] button in
                self?.popUp(self?.menu(for: hidden.reversed()), under: button)
            }, width: ellipsisWidth)
            place(chevron(after: crumbs[folded - 1], current: crumbs[safe: folded]?.url), width: chevronWidth)
        }
        for (n, crumb) in crumbs.enumerated().dropFirst(folded) {
            let isLast = n == crumbs.count - 1
            let available = bounds.width - 4 - x - (isLast ? chevronWidth + typingStrip : 0)
            let button = CrumbButton(text: crumb.title, font: font, tip: crumb.url.isFileURL ? crumb.url.path : crumb.title) { [weak self] _ in
                self?.onNavigate?(crumb.url)
            }
            if crumb.url.isFileURL, crumb.url.isBrowsableDirectory { button.dragURL = crumb.url }
            place(button, width: max(40, min(textWidth(crumb.title), available)))
            if crumb.folder != nil || crumb.archive != nil || crumb.network != nil { place(chevron(after: crumb, current: crumbs[safe: n + 1]?.url), width: chevronWidth) }
        }
    }

    // MARK: Menus

    private func chevron(listing folder: URL?, current: URL? = nil) -> CrumbButton {
        chevron { _ in folder.map { Self.subfolderMenu(of: $0, current: current) } ?? NSMenu() }
    }

    /// The "›" after a step: its subfolders (on disk, or in the archive).
    private func chevron(after crumb: Crumb, current: URL?) -> CrumbButton {
        switch crumb.network {
        case .servers: return chevron { Self.serversMenu(current: $0) }
        case .shares(let server): return chevron { Self.sharesMenu(of: server, current: $0) }
        case nil: break
        }
        guard let place = crumb.archive else { return chevron(listing: crumb.folder, current: current) }
        return chevron { _ in Self.archiveFolderMenu(of: place, current: current) }
    }

    /// The folders of a folder of an opened archive (as far as its listing is read), the current one ticked.
    private static func archiveFolderMenu(of place: ArchivePlace, current: URL?) -> NSMenu {
        let menu = NSMenu()
        let folders = ArchiveBrowser.existing(for: place.archive)?.index?.items(in: place.path).filter(\.isFolder) ?? []
        let currentPath = current.flatMap(ArchivePlace.init(url:))?.path
        for folder in folders.prefix(300) {
            let item = NSMenuItem(title: folder.name, action: nil, keyEquivalent: "")
            item.representedObject = place.child(folder.name).url
            let icon = NSWorkspace.shared.icon(for: .folder)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            if folder.path == currentPath { item.state = .on }
            menu.addItem(item)
        }
        if folders.isEmpty { menu.addItem(withTitle: L("Нет вложенных папок"), action: nil, keyEquivalent: "").isEnabled = false }
        return menu
    }

    private func chevron(_ makeMenu: @escaping (URL?) -> NSMenu) -> CrumbButton {
        let crumbs = crumbs
        return CrumbButton(chevron: true, tip: L("Другие папки")) { [weak self] button in
            guard let self else { return }
            // The step after this chevron is the one to mark in the list
            let index = self.buttons.firstIndex { $0 === button }
            let next = index.flatMap { i in self.buttons.indices.contains(i + 1) ? self.buttons[i + 1].toolTip : nil }
            let current = crumbs.first { ($0.url.isFileURL ? $0.url.path : $0.title) == next }?.url
            button.isOpen = true
            self.popUp(self.wired(makeMenu(current)), under: button)
            button.isOpen = false
        }
    }

    /// Subfolders of `folder` (not hidden, not packages), the current one ticked.
    private static func subfolderMenu(of folder: URL, current: URL?) -> NSMenu {
        let menu = NSMenu()
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        let children = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? [])
            .filter { url in
                let values = try? url.resourceValues(forKeys: Set(keys))
                return values?.isDirectory == true && values?.isPackage != true
            }
            .sorted { FileManager.default.displayName(atPath: $0.path).localizedStandardCompare(FileManager.default.displayName(atPath: $1.path)) == .orderedAscending }
        for child in children.prefix(300) {
            let item = NSMenuItem(title: FileManager.default.displayName(atPath: child.path), action: nil, keyEquivalent: "")
            item.representedObject = child
            item.image = smallIcon(child)
            if child.standardizedFileURL.path == current?.standardizedFileURL.path { item.state = .on }
            menu.addItem(item)
        }
        if children.isEmpty { menu.addItem(withTitle: L("Нет вложенных папок"), action: nil, keyEquivalent: "").isEnabled = false }
        return menu
    }

    /// The drives (and "Этот Mac"), for the root's "›".
    private static func drivesMenu(current: URL?) -> NSMenu {
        let menu = NSMenu()
        let this = NSMenuItem(title: L("Этот Mac"), action: nil, keyEquivalent: "")
        this.representedObject = Places.computerURL
        this.image = NSImage(systemSymbolName: "desktopcomputer", accessibilityDescription: nil)
        menu.addItem(this)
        menu.addItem(.separator())
        for volume in FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? [] {
            let item = NSMenuItem(title: FileManager.default.displayName(atPath: volume.path), action: nil, keyEquivalent: "")
            item.representedObject = volume
            item.image = smallIcon(volume)
            if volume.standardizedFileURL.path == current?.standardizedFileURL.path { item.state = .on }
            menu.addItem(item)
        }
        return menu
    }

    /// The servers of "Сеть" (found on the network, connected to), for its "›"; the current one ticked.
    private static func serversMenu(current: URL?) -> NSMenu {
        let menu = NSMenu()
        var servers = NetworkBrowser.shared.serversWithConnected.map(\.url)
        for server in ServerShares.connected where !servers.contains(where: { Places.sameServer($0, server) })
            && (Settings.sshFolders || !Places.isSSH(server)) {
            servers.append(server)
        }
        servers.sort { ServerLook.name(of: $0).localizedStandardCompare(ServerLook.name(of: $1)) == .orderedAscending }
        for server in servers {
            let item = NSMenuItem(title: ServerLook.name(of: server), action: nil, keyEquivalent: "")
            item.representedObject = server
            item.image = ServerLook.image(of: server, pointSize: 13)
            if let current, Places.isServer(current), Places.sameServer(current, server) { item.state = .on }
            menu.addItem(item)
        }
        if servers.isEmpty { menu.addItem(withTitle: L("Серверы не найдены"), action: nil, keyEquivalent: "").isEnabled = false }
        return menu
    }

    /// A server's shares, for its "›": as last listed and those mounted now — the server isn't
    /// asked (it may be slow or out of reach). A mounted one opens its folder, another is connected.
    private static func sharesMenu(of server: URL, current: URL?) -> NSMenu {
        var shares: [ServerShares.Share] = []
        if Places.isSSH(server) {
            // (An SSH computer's folders are known here: listed at once)
            ServerShares.list(server, login: .silent) { shares = $0?.shares ?? [] }
        } else {
            shares = ServerShares.cached(server)?.shares ?? []
        }
        for mounted in Places.mountedShares(on: server) {
            let name = Places.shareName(of: mounted.remount)
            guard !shares.contains(where: { $0.volume?.standardizedFileURL == mounted.volume.standardizedFileURL
                || $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { continue }
            shares.append(ServerShares.Share(name: name, volume: mounted.volume, url: mounted.remount))
        }
        shares.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let menu = NSMenu()
        let icon = NSWorkspace.shared.icon(for: UTType("public.file-sharepoint") ?? .folder)
        icon.size = NSSize(width: 16, height: 16)
        for share in shares.prefix(300) {
            let item = NSMenuItem(title: share.name, action: nil, keyEquivalent: "")
            item.representedObject = share.volume ?? share.url
            item.image = icon
            if let volume = share.volume, volume.standardizedFileURL.path == current?.standardizedFileURL.path { item.state = .on }
            menu.addItem(item)
        }
        if shares.isEmpty { menu.addItem(withTitle: L("Нет известных общих папок"), action: nil, keyEquivalent: "").isEnabled = false }
        menu.addItem(.separator())
        let all = NSMenuItem(title: L("Все общие папки…"), action: nil, keyEquivalent: "")
        all.representedObject = server
        menu.addItem(all)
        return menu
    }

    /// The steps folded into "…", nearest first.
    private func menu(for hidden: [Crumb]) -> NSMenu {
        let menu = NSMenu()
        for crumb in hidden {
            let item = NSMenuItem(title: crumb.title, action: nil, keyEquivalent: "")
            item.representedObject = crumb.url
            item.image = crumb.url.isFileURL ? Self.smallIcon(crumb.url) : nil
            menu.addItem(item)
        }
        return wired(menu)
    }

    private static func smallIcon(_ url: URL) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }

    /// Every item with a URL navigates there.
    private func wired(_ menu: NSMenu) -> NSMenu {
        for item in menu.items {
            guard let url = item.representedObject as? URL else { continue }
            item.target = self
            item.action = #selector(menuNavigate(_:))
            item.representedObject = url
        }
        return menu
    }

    @objc private func menuNavigate(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { onNavigate?(url) }
    }

    private func popUp(_ menu: NSMenu?, under button: NSView) {
        guard let menu else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: button)
    }

    // MARK: Mouse

    /// A click beside the steps: type a path instead.
    override func mouseDown(with event: NSEvent) {
        onEdit?()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        contextMenu?() ?? super.menu(for: event)
    }
}

/// One step, "›" or "…" of the breadcrumb bar: text or an icon, highlighted under the mouse.
final class CrumbButton: NSView, NSDraggingSource {
    private let text: String?
    private let icon: NSImage?
    private let font: NSFont
    private let isChevron: Bool
    private let action: (CrumbButton) -> Void
    private var hovering = false { didSet { needsDisplay = true } }
    var isOpen = false { didSet { needsDisplay = true } }

    init(text: String? = nil, icon: NSImage? = nil, font: NSFont = .systemFont(ofSize: 14), chevron: Bool = false,
         tip: String?, action: @escaping (CrumbButton) -> Void) {
        self.text = text
        self.icon = icon
        self.font = font
        self.isChevron = chevron
        self.action = action
        super.init(frame: .zero)
        toolTip = tip
    }

    convenience init(icon: NSImage?, tip: String, action: @escaping (CrumbButton) -> Void) {
        self.init(text: nil, icon: icon, tip: tip, action: action)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func mouseDown(with event: NSEvent) {
        // (A folder's step acts on release: pressed and moved, it's dragged instead)
        guard dragURL != nil else { return action(self) }
        pressEvent = event
    }

    // MARK: Dragging a folder's step

    /// The folder this step stands for, when it can be dragged out.
    var dragURL: URL?
    /// The press a click or a drag starts from.
    private var pressEvent: NSEvent?

    override func mouseDragged(with event: NSEvent) {
        guard let press = pressEvent, let url = dragURL else { return }
        let start = press.locationInWindow, now = event.locationInWindow
        guard hypot(now.x - start.x, now.y - start.y) > 4 else { return }
        pressEvent = nil
        hovering = false
        // As a place of the sidebar is dragged: dropped into a folder it's an alias, never moved
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        item.setString("", forType: FileDrop.sidebarPlace)
        let dragging = NSDraggingItem(pasteboardWriter: item)
        dragging.setDraggingFrame(bounds, contents: snapshot())
        beginDraggingSession(with: [dragging], event: press, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        guard pressEvent != nil else { return }
        pressEvent = nil
        if bounds.contains(convert(event.locationInWindow, from: nil)) { action(self) }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // Pinned in the sidebar, an alias in a folder; out of WinEx (the Dock, Finder) as from its sidebar
        context == .withinApplication ? [.link, .generic] : [.copy, .link, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        DockStacks.dragEnded(session, at: screenPoint, operation: operation)
    }

    /// The step as it looks, highlighted, under the mouse while dragged.
    private func snapshot() -> NSImage {
        isOpen = true
        defer { isOpen = false }
        guard let bitmap = bitmapImageRepForCachingDisplay(in: bounds) else { return NSImage() }
        cacheDisplay(in: bounds, to: bitmap)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(bitmap)
        return image
    }

    override func draw(_ dirtyRect: NSRect) {
        if hovering || isOpen {
            NSColor.labelColor.withAlphaComponent(isOpen ? 0.14 : 0.08).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        if isChevron {
            let symbol = NSImage(systemSymbolName: isOpen ? "chevron.down" : "chevron.right", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
                    .applying(.init(hierarchicalColor: .secondaryLabelColor)))
            symbol.map { draw($0) }
        } else if let icon {
            let tinted = icon.withSymbolConfiguration(.init(hierarchicalColor: .secondaryLabelColor)) ?? icon
            draw(tinted)
        } else if let text {
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
            let size = (text as NSString).size(withAttributes: attributes)
            let rect = NSRect(x: 8, y: (bounds.height - size.height) / 2, width: bounds.width - 16, height: size.height)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingMiddle
            (text as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                    attributes: attributes.merging([.paragraphStyle: paragraph]) { $1 })
        }
    }

    private func draw(_ image: NSImage) {
        let size = image.size
        image.draw(in: NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height))
    }
}

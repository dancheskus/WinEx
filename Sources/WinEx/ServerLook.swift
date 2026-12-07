import AppKit

/// A connected server's name and icon in WinEx — the user's own («Переименовать», «Изменить
/// иконку…» on it in the sidebar): kept here by its address, nothing is written to the server.
/// Shown in the sidebar, «Этот Mac», «Сеть», on tabs and in the path.
enum ServerLook {
    struct Look: Codable, Equatable {
        var name: String?
        var symbol: String?
        var emoji: String?
        /// A tag colour's number (FileTags), for the symbol.
        var color: Int?

        var hasIcon: Bool { symbol != nil || emoji != nil || color != nil }
    }

    static let didChange = Notification.Name("WinExServerLookChanged")
    private static let storeKey = "serverLooks"

    /// One server however it's reached ("nas" for NAS._smb._tcp.local and NAS.local); its SSH
    /// folders are a place of their own ("ssh://nas:22").
    static func key(_ server: URL) -> String? {
        guard let name = Places.serverName(of: server)?.lowercased() else { return nil }
        return Places.isSSH(server) ? "ssh://\(name):\(server.port ?? 22)" : name
    }

    private static var all: [String: Look] {
        get {
            guard let data = AppDefaults.store.data(forKey: storeKey) else { return [:] }
            return (try? JSONDecoder().decode([String: Look].self, from: data)) ?? [:]
        }
        set { AppDefaults.store.set(try? JSONEncoder().encode(newValue), forKey: storeKey) }
    }

    static func look(of server: URL) -> Look {
        key(server).flatMap { all[$0] } ?? Look()
    }

    static func set(_ look: Look, for server: URL) {
        guard let key = key(server) else { return }
        var looks = all
        var look = look
        if look.name?.trimmingCharacters(in: .whitespaces).isEmpty == true { look.name = nil }
        looks[key] = look == Look() ? nil : look
        all = looks
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    static func rename(_ server: URL, to name: String?) {
        var look = look(of: server)
        look.name = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        set(look, for: server)
    }

    /// The name shown: the user's, else the server's own ("NAS").
    static func name(of server: URL) -> String {
        look(of: server).name ?? Places.serverName(of: server) ?? server.absoluteString
    }

    /// The server's own name, as it calls itself.
    static func originalName(of server: URL) -> String {
        Places.serverName(of: server) ?? server.absoluteString
    }

    static func defaultSymbol(for server: URL) -> String {
        Places.isSSH(server) ? "apple.terminal" : "server.rack"
    }

    static func symbol(of server: URL) -> String {
        look(of: server).symbol ?? defaultSymbol(for: server)
    }

    static func tint(of server: URL) -> NSColor? {
        look(of: server).color.flatMap(FileTags.color(forIndex:))
    }

    /// The sidebar's small picture: the emoji, else the symbol (a template, tinted by the caller).
    static func image(of server: URL, pointSize: CGFloat) -> NSImage? {
        if let emoji = look(of: server).emoji { return emojiImage(emoji, size: pointSize * 1.3) }
        return SidebarConfig.icon(symbol(of: server), pointSize: pointSize)
    }

    /// A large picture (the popover, «Этот Mac»): the symbol in its colour on a rounded tile, or
    /// the emoji. Nil when the server has no icon of the user's (the system's picture stays).
    static func largeImage(of server: URL, size: CGFloat, always: Bool = false) -> NSImage? {
        largeImage(look(of: server), defaultSymbol: defaultSymbol(for: server), size: size, always: always)
    }

    /// The same for any look (a favourite's too); `defaultSymbol` may be one of Finder's glyphs
    /// (see `SidebarConfig.icon`).
    static func largeImage(_ look: Look, defaultSymbol: String, size: CGFloat, always: Bool = false) -> NSImage? {
        guard always || look.hasIcon else { return nil }
        if let emoji = look.emoji { return emojiImage(emoji, size: size) }
        let color = look.color.flatMap(FileTags.color(forIndex:)) ?? .secondaryLabelColor
        let symbol = SidebarConfig.icon(look.symbol ?? defaultSymbol, pointSize: size * 0.5)
        return NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let tile = NSBezierPath(roundedRect: rect.insetBy(dx: size * 0.06, dy: size * 0.06), xRadius: size * 0.2, yRadius: size * 0.2)
            color.withAlphaComponent(0.16).setFill()
            tile.fill()
            if let symbol {
                let tinted = NSImage(size: symbol.size, flipped: false) { r in
                    symbol.draw(in: r)
                    color.setFill()
                    r.fill(using: .sourceIn)
                    return true
                }
                tinted.draw(in: DesktopView.aspectFit(tinted.size, in: rect.insetBy(dx: size * 0.22, dy: size * 0.22)))
            }
            return true
        }
    }

    static func emojiImage(_ emoji: String, size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let font = NSFont.systemFont(ofSize: size * 0.8)
            let text = NSAttributedString(string: emoji, attributes: [.font: font])
            let bounds = text.size()
            text.draw(at: NSPoint(x: rect.midX - bounds.width / 2, y: rect.midY - bounds.height / 2))
            return true
        }
    }
}

/// «Изменить иконку…» of a server or a favourite of the sidebar, like Finder's «Настроить
/// папку…»: the icon and name on top (the name can be changed there too), a row of colours, the
/// grid of symbols (servers' first, for a server), «Очистить» and «Эмодзи». Every change shows at once.
final class ServerLookController: NSViewController, NSTextFieldDelegate {
    /// What's being changed, and where its look is kept.
    struct Subject {
        let address: String
        let originalName: String
        let defaultSymbol: String
        let isServer: Bool
        let customName: () -> String?
        let rename: (String) -> Void
        let look: () -> ServerLook.Look
        let setLook: (ServerLook.Look) -> Void

        static func server(_ server: URL) -> Subject {
            Subject(address: server.absoluteString, originalName: ServerLook.originalName(of: server),
                    defaultSymbol: ServerLook.defaultSymbol(for: server), isServer: true,
                    customName: { ServerLook.look(of: server).name },
                    rename: { ServerLook.rename(server, to: $0) },
                    look: { ServerLook.look(of: server) },
                    setLook: { ServerLook.set($0, for: server) })
        }

        static func favorite(_ folder: URL) -> Subject {
            Subject(address: folder.isFileURL ? folder.path : folder.absoluteString, originalName: SidebarConfig.originalTitle(of: folder),
                    defaultSymbol: SidebarConfig.symbol(for: folder), isServer: false,
                    customName: { SidebarConfig.favoriteNames[SidebarConfig.key(folder)] },
                    rename: { SidebarConfig.renameFavorite(folder, to: $0) },
                    look: { SidebarConfig.look(ofFavorite: folder) },
                    setLook: { SidebarConfig.setLook($0, ofFavorite: folder) })
        }
    }

    static func show(for server: URL, relativeTo rect: NSRect, of view: NSView) {
        show(.server(server), relativeTo: rect, of: view)
    }

    static func show(_ subject: Subject, relativeTo rect: NSRect, of view: NSView) {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = ServerLookController(subject: subject)
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxX)
    }

    private let subject: Subject
    private let preview = PlainImageView()
    private let nameField = NSTextField()
    private let colorRow = NSStackView()
    private let emojiCatcher = NSTextField()
    private var clearButton: NSButton?
    private var grid: NSView?

    /// Symbols that say "a server" first, then Finder's sections.
    private static let sections: [(String, [String])] = [
        (L("Серверы и компьютеры"), [
            "server.rack", "xserve", "externaldrive.connected.to.line.below.fill", "externaldrive.fill", "internaldrive.fill", "opticaldiscdrive.fill",
            "apple.terminal", "terminal.fill", "chevron.left.forwardslash.chevron.right", "desktopcomputer", "laptopcomputer", "macmini.fill",
            "macpro.gen3.fill", "macstudio.fill", "pc", "display", "tv.fill", "appletv.fill",
            "cpu.fill", "memorychip.fill", "network", "globe", "icloud.fill", "cloud.fill",
            "wifi.router.fill", "antenna.radiowaves.left.and.right", "point.3.connected.trianglepath.dotted", "lock.shield.fill", "key.fill", "house.fill",
            "building.2.fill", "briefcase.fill", "film.fill", "photo.stack.fill", "music.note.house.fill", "gamecontroller.fill",
        ]),
    ] + FolderCustomizationController.symbolSections

    init(subject: Subject) {
        self.subject = subject
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.widthAnchor.constraint(equalToConstant: 72).isActive = true
        preview.heightAnchor.constraint(equalToConstant: 72).isActive = true

        // The name, edited right here (empty: the server's own again)
        nameField.stringValue = subject.customName() ?? ""
        nameField.placeholderString = subject.originalName
        nameField.alignment = .center
        nameField.font = .systemFont(ofSize: 13, weight: .medium)
        nameField.bezelStyle = .roundedBezel
        nameField.delegate = self
        nameField.toolTip = subject.isServer ? L("Имя в WinEx — на сервере ничего не меняется") : L("Имя в боковой панели — сама папка не переименовывается")
        nameField.widthAnchor.constraint(equalToConstant: 220).isActive = true
        let address = NSTextField(labelWithString: subject.address)
        address.font = .systemFont(ofSize: 11)
        address.textColor = .secondaryLabelColor
        address.lineBreakMode = .byTruncatingMiddle

        colorRow.spacing = 8
        colorRow.setHuggingPriority(.required, for: .horizontal)
        colorRow.alignment = .centerY

        let grid = FolderCustomizationController.symbolGrid(subject.isServer ? Self.sections : FolderCustomizationController.symbolSections,
                                                            target: self, action: #selector(pickSymbol(_:)))
        self.grid = grid
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.heightAnchor.constraint(equalToConstant: 380).isActive = true
        scroll.widthAnchor.constraint(equalToConstant: 320).isActive = true
        let clip = FlippedClipView()
        clip.drawsBackground = false
        scroll.contentView = clip
        grid.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = grid
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: clip.topAnchor),
            grid.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            grid.trailingAnchor.constraint(lessThanOrEqualTo: clip.trailingAnchor),
        ])

        let clear = NSButton(title: L("Очистить"), target: self, action: #selector(clearIcon(_:)))
        clear.toolTip = L("Вернуть обычную иконку")
        let emoji = NSButton(title: L("Эмодзи"), image: NSImage(systemSymbolName: "face.smiling", accessibilityDescription: nil) ?? NSImage(),
                             target: self, action: #selector(pickEmoji(_:)))
        emoji.imagePosition = .imageLeading
        let buttons = NSStackView(views: [clear, emoji])
        buttons.distribution = .fillEqually
        buttons.spacing = 11
        clearButton = clear

        emojiCatcher.delegate = self
        emojiCatcher.isBordered = false
        emojiCatcher.drawsBackground = false
        emojiCatcher.textColor = .clear
        emojiCatcher.widthAnchor.constraint(equalToConstant: 1).isActive = true
        emojiCatcher.heightAnchor.constraint(equalToConstant: 1).isActive = true
        emojiCatcher.alphaValue = 0

        let separator = NSBox()
        separator.boxType = .separator
        let stack = NSStackView(views: [preview, nameField, address, colorRow, separator, scroll, buttons, emojiCatcher])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 0
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 0, bottom: 7, right: 0)
        stack.setCustomSpacing(10, after: preview)
        stack.setCustomSpacing(4, after: nameField)
        stack.setCustomSpacing(14, after: address)
        stack.setCustomSpacing(18, after: colorRow)
        stack.setCustomSpacing(10, after: scroll)
        separator.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        address.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor, constant: -32).isActive = true
        buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -13).isActive = true
        view = stack
        refresh()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        // Not straight into the name: a click in the grid is what's usually wanted
        view.window?.makeFirstResponder(nil)
    }

    // MARK: Changes

    private var look: ServerLook.Look {
        get { subject.look() }
        set { subject.setLook(newValue); refresh() }
    }

    @objc private func pickSymbol(_ sender: NSButton) {
        guard let name = sender.identifier?.rawValue else { return }
        var look = look
        look.symbol = look.symbol == name ? nil : name
        look.emoji = nil
        self.look = look
    }

    @objc private func pickEmoji(_ sender: Any?) {
        emojiCatcher.stringValue = ""
        view.window?.makeFirstResponder(emojiCatcher)
        NSApp.orderFrontCharacterPalette(nil)
    }

    @objc private func pickColor(_ sender: NSButton) {
        var look = look
        look.color = sender.tag == 0 ? nil : sender.tag
        look.emoji = nil
        self.look = look
    }

    @objc private func clearIcon(_ sender: Any?) {
        var look = look
        look.symbol = nil
        look.emoji = nil
        look.color = nil
        self.look = look
    }

    func controlTextDidChange(_ obj: Notification) {
        guard (obj.object as? NSTextField) === emojiCatcher, let last = emojiCatcher.stringValue.last else { return }
        emojiCatcher.stringValue = ""
        var look = look
        look.emoji = String(last)
        self.look = look
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard (obj.object as? NSTextField) === nameField else { return }
        subject.rename(nameField.stringValue)
        refresh()
    }

    // MARK: Showing

    private func refresh() {
        let look = look
        preview.image = ServerLook.largeImage(look, defaultSymbol: subject.defaultSymbol, size: 72, always: true)
        clearButton?.isEnabled = look.hasIcon
        for case let button as NSButton in grid?.subviews ?? [] {
            button.contentTintColor = look.symbol == button.identifier?.rawValue ? .controlAccentColor : .secondaryLabelColor
        }
        colorRow.views.forEach { colorRow.removeView($0) }
        // «No colour», then Finder's tag colours in its order
        for index in [0, 6, 7, 5, 2, 4, 3, 1] {
            let chosen = (look.color ?? 0) == index && look.emoji == nil
            let button = NSButton(image: Self.colorCircle(index, chosen: chosen), target: self, action: #selector(pickColor(_:)))
            button.isBordered = false
            button.tag = index
            button.toolTip = index == 0 ? L("Без цвета") : nil
            button.widthAnchor.constraint(equalToConstant: 26).isActive = true
            button.heightAnchor.constraint(equalToConstant: 26).isActive = true
            colorRow.addView(button, in: .center)
        }
    }

    private static func colorCircle(_ index: Int, chosen: Bool) -> NSImage {
        NSImage(size: NSSize(width: 26, height: 26), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
            if let fill = FileTags.color(forIndex: index) {
                fill.setFill()
                circle.fill()
            } else {
                NSColor.labelColor.withAlphaComponent(0.22).setFill()
                circle.fill()
                if !chosen, let slash = NSImage(systemSymbolName: "circle.slash", accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold)) {
                    let white = NSImage(size: slash.size, flipped: false) { r in
                        slash.draw(in: r); NSColor.white.setFill(); r.fill(using: .sourceIn); return true
                    }
                    white.draw(in: DesktopView.aspectFit(white.size, in: rect.insetBy(dx: 6, dy: 6)))
                }
            }
            if chosen, let check = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 12, weight: .bold)) {
                let white = NSImage(size: check.size, flipped: false) { r in
                    check.draw(in: r); NSColor.white.setFill(); r.fill(using: .sourceIn); return true
                }
                white.draw(in: DesktopView.aspectFit(white.size, in: rect.insetBy(dx: 7, dy: 7)))
            }
            return true
        }
    }
}

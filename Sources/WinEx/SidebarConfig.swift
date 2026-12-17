import AppKit

/// What the sidebar shows (Settings ▸ Боковое меню): the favourites in the user's order —
/// standard folders plus pinned ones — and which places are listed.
enum SidebarConfig {
    static let didChange = Notification.Name("WinExSidebarChanged")

    private static var defaults: UserDefaults { AppDefaults.store }

    // MARK: Favourites

    struct Standard {
        let title: String
        let url: URL
        let symbol: String
    }

    /// The folders Finder offers for its favourites, in WinEx's default order.
    static var standardFavorites: [Standard] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        func folder(_ directory: FileManager.SearchPathDirectory, _ symbol: String) -> Standard? {
            guard let url = fm.urls(for: directory, in: .userDomainMask).first else { return nil }
            return Standard(title: url.displayName, url: url, symbol: symbol)
        }
        return [
            Standard(title: home.displayName, url: home, symbol: "house"),
            folder(.desktopDirectory, "menubar.dock.rectangle"),
            folder(.documentDirectory, "doc"),
            folder(.downloadsDirectory, "arrow.down.circle"),
            folder(.picturesDirectory, "photo"),
            folder(.musicDirectory, "music.note"),
            folder(.moviesDirectory, "film"),
            Standard(title: L("Программы"), url: URL(fileURLWithPath: "/Applications"), symbol: "finder:SidebarApplicationsFolder"),
        ].compactMap { $0 }
    }

    /// How a favourite is stored: a folder's path, or a place's address («Недавние»).
    static func key(_ url: URL) -> String {
        url.isFileURL ? url.standardizedFileURL.path : url.absoluteString
    }

    static func url(forKey key: String) -> URL {
        key.hasPrefix("/") ? URL(fileURLWithPath: key) : URL(string: key) ?? URL(fileURLWithPath: key)
    }

    /// Keys of the favourites (see `key(_:)`), in order.
    static var favoritePaths: [String] {
        get {
            // (Only folders: «Недавние» was a favourite for a while; it's on top of the sidebar now)
            defaults.stringArray(forKey: "sidebarFavorites")?.filter { $0.hasPrefix("/") } ?? standardFavorites.map { key($0.url) }
        }
        set {
            var seen = Set<String>()
            defaults.set(newValue.filter { seen.insert($0).inserted }, forKey: "sidebarFavorites")
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static func isFavorite(_ url: URL) -> Bool {
        favoritePaths.contains(key(url))
    }

    /// Pins a folder at `index` (the end when nil), or moves it there if it's already a favourite.
    static func pin(_ url: URL, at index: Int? = nil) {
        let path = key(url)
        var paths = favoritePaths
        var target = index ?? paths.count
        if let current = paths.firstIndex(of: path) {
            paths.remove(at: current)
            if current < target { target -= 1 }
        }
        paths.insert(path, at: min(max(target, 0), paths.count))
        favoritePaths = paths
        // (On a network share: its address, for when the share isn't mounted)
        noteShares(MountTable.networkMounts())
    }

    static func unpin(_ url: URL) {
        let path = key(url)
        // (Pinned again later, it comes back under its own name)
        var names = favoriteNames
        if names.removeValue(forKey: path) != nil { favoriteNames = names }
        var stored = remounts
        if stored.removeValue(forKey: path) != nil { remounts = stored }
        var looks = favoriteLooks
        if looks.removeValue(forKey: path) != nil { favoriteLooks = looks }
        favoritePaths = favoritePaths.filter { $0 != path }
    }

    // MARK: Favourites on network shares

    /// Where a favourite on a network share came from: the share's address and the folder's path
    /// inside it, so it stays in the sidebar while the share isn't mounted and a click mounts it.
    struct Remount: Equatable {
        let server: URL
        let path: String
    }

    private static var remounts: [String: [String: String]] {
        get { defaults.dictionary(forKey: "sidebarFavoriteServers") as? [String: [String: String]] ?? [:] }
        set { defaults.set(newValue, forKey: "sidebarFavoriteServers") }
    }

    static func remount(of url: URL) -> Remount? {
        guard let entry = remounts[key(url)], let server = entry["server"].flatMap(URL.init(string:)) else { return nil }
        return Remount(server: server, path: entry["path"] ?? "")
    }

    /// Notes the shares the favourites are on, as they're mounted now (`mounts`: the mount table's
    /// network shares). Quiet: only the stored addresses change, nothing is shown differently.
    static func noteShares(_ mounts: [MountTable.Mount]) {
        var stored = remounts
        for path in favoritePaths where path.hasPrefix("/") {
            guard let mount = mounts.first(where: { path == $0.volume.standardizedFileURL.path || path.hasPrefix($0.volume.standardizedFileURL.path + "/") }),
                  let server = mount.remount else { continue }
            let inside = String(path.dropFirst(mount.volume.standardizedFileURL.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let entry = ["server": server.absoluteString, "path": inside]
            if stored[path] != entry { stored[path] = entry }
        }
        if stored != remounts { remounts = stored }
    }

    /// A favourite that isn't there because the disk or share it's on isn't connected (its
    /// `/Volumes/<name>` is gone), not because the folder was deleted.
    static func isOnMissingVolume(_ url: URL) -> Bool {
        let parts = url.standardizedFileURL.pathComponents
        guard parts.count >= 3, parts[1] == "Volumes" else { return false }
        return !FileManager.default.fileExists(atPath: "/Volumes/" + parts[2])
    }

    /// Names given to favourites in the sidebar («Переименовать»), by key: only the sidebar entry
    /// is renamed, never the folder.
    static var favoriteNames: [String: String] {
        get { defaults.dictionary(forKey: "sidebarFavoriteNames") as? [String: String] ?? [:] }
        set {
            defaults.set(newValue, forKey: "sidebarFavoriteNames")
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    /// Icons given to favourites in the sidebar («Изменить иконку…»), by key — a symbol, an emoji,
    /// a colour, as for servers (`ServerLook.Look`, its name unused: see `favoriteNames`).
    private static var favoriteLooks: [String: ServerLook.Look] {
        get {
            guard let data = defaults.data(forKey: "sidebarFavoriteLooks") else { return [:] }
            return (try? JSONDecoder().decode([String: ServerLook.Look].self, from: data)) ?? [:]
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: "sidebarFavoriteLooks")
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static func look(ofFavorite url: URL) -> ServerLook.Look {
        favoriteLooks[key(url)] ?? ServerLook.Look()
    }

    /// Nil parts, or a look with none: the favourite's usual icon again.
    static func setLook(_ look: ServerLook.Look, ofFavorite url: URL) {
        var look = look
        look.name = nil
        var looks = favoriteLooks
        looks[key(url)] = look.hasIcon ? look : nil
        favoriteLooks = looks
    }

    /// A favourite's own name: a standard folder's as Finder shows it, otherwise the folder's.
    static func originalTitle(of url: URL) -> String {
        standardFavorites.first { key($0.url) == key(url) }?.title ?? url.displayName
    }

    /// The name a favourite is shown under: the user's, or its own.
    static func title(of url: URL) -> String {
        favoriteNames[key(url)] ?? originalTitle(of: url)
    }

    /// The same, without asking the disk (a folder on a network share: its server may be out of reach).
    static func titleWithoutDisk(of url: URL) -> String {
        favoriteNames[key(url)] ?? standardFavorites.first { key($0.url) == key(url) }?.title ?? url.lastPathComponent
    }

    /// Renames a favourite's entry; nil, empty or its own name brings the own name back.
    static func renameFavorite(_ url: URL, to name: String?) {
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var names = favoriteNames
        names[key(url)] = name.isEmpty || name == originalTitle(of: url) ? nil : name
        favoriteNames = names
    }

    /// Settings: a standard folder switched back on returns to its usual place among the others.
    static func restore(_ standard: Standard) {
        let order = standardFavorites.map { key($0.url) }
        let paths = favoritePaths
        guard let rank = order.firstIndex(of: key(standard.url)) else { return pin(standard.url) }
        let after = order[..<rank]
        let index = (paths.lastIndex { after.contains($0) }).map { $0 + 1 } ?? 0
        pin(standard.url, at: index)
    }

    /// A sidebar icon: an SF Symbol, or (`finder:<name>`) one of Finder's own sidebar glyphs where
    /// no symbol matches (Applications' «A») — as a template, tinted like the symbols.
    static func icon(_ symbol: String, pointSize: CGFloat) -> NSImage? {
        guard symbol.hasPrefix("finder:") else {
            return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: pointSize, weight: .regular))
        }
        let path = "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/\(symbol.dropFirst(7)).icns"
        guard let glyph = NSImage(contentsOfFile: path) else { return NSImage(systemSymbolName: "folder", accessibilityDescription: nil) }
        let side = (pointSize * 1.15).rounded()
        glyph.size = NSSize(width: side, height: side)
        glyph.isTemplate = true
        return glyph
    }

    static func symbol(for url: URL) -> String {
        standardFavorites.first { key($0.url) == key(url) }?.symbol ?? "folder"
    }

    // MARK: Places

    enum Place: String, CaseIterable {
        case recents, shared, computer, iCloud, internalDisks, externalDisks, devices, servers, airDrop, bonjour, network, trash

        var title: String {
            switch self {
            case .recents: L("Недавние")
            case .computer: L("Этот Mac")
            case .iCloud: "iCloud Drive"
            case .shared: L("Общий доступ")
            case .internalDisks: L("Внутренние диски")
            case .externalDisks: L("Внешние диски")
            case .devices: L("iPhone и iPad")
            case .servers: L("Подключённые серверы")
            case .airDrop: "AirDrop"
            case .bonjour: L("Компьютеры Bonjour")
            case .network: L("Сеть")
            case .trash: L("Корзина")
            }
        }

        var symbol: String {
            switch self {
            case .recents: "clock"
            case .computer: "desktopcomputer"
            case .iCloud: "icloud"
            case .shared: "person.2"
            case .internalDisks: "internaldrive"
            case .externalDisks: "externaldrive"
            case .devices: "iphone"
            case .servers: "externaldrive.connected.to.line.below"
            case .airDrop: "airplayaudio"
            case .bonjour: "server.rack"
            case .network: "network"
            case .trash: "trash"
            }
        }
    }

    static func shows(_ place: Place) -> Bool {
        !(defaults.stringArray(forKey: "sidebarHiddenPlaces") ?? []).contains(place.rawValue)
    }

    static func setShows(_ place: Place, _ shown: Bool) {
        var hidden = Set(defaults.stringArray(forKey: "sidebarHiddenPlaces") ?? [])
        if shown { hidden.remove(place.rawValue) } else { hidden.insert(place.rawValue) }
        defaults.set(hidden.sorted(), forKey: "sidebarHiddenPlaces")
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    // MARK: Tags

    static var showsTags: Bool {
        get { defaults.object(forKey: "sidebarShowsTags") as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: "sidebarShowsTags")
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }
}

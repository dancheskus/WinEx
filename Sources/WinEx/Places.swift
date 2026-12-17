import AppKit
import DiskArbitration
import Network
import NetFS
import SystemConfiguration

/// Sidebar "Места" that aren't plain folders: the network, the Trash, AirDrop.
enum Places {
    // MARK: Network location

    static let networkURL = URL(string: "x-winex-network://network")!
    /// "Этот Mac": every drive with its free space, like "This PC".
    static let computerURL = URL(string: "x-winex-computer://computer")!
    /// «Недавние»: files opened lately, newest first, like Finder's Recents.
    static let recentsURL = URL(string: "x-winex-recents://recents")!
    /// «Общий доступ»: iCloud Drive items shared with others or with you, like Finder's Shared.
    static let sharedURL = URL(string: "x-winex-shared://shared")!
    /// An iPhone or iPad: its page (`x-winex-device://<UDID>`).
    static let deviceScheme = "x-winex-device"

    static func deviceURL(_ udid: String, path: String = "") -> URL {
        var components = URLComponents()
        components.scheme = deviceScheme
        components.host = udid
        components.path = path
        return components.url ?? computerURL
    }

    /// smb:// / afp:// server addresses (items of the "Сеть" location), and ssh:// computers.
    static func isServer(_ url: URL) -> Bool { ["smb", "afp", "nfs", "ftp", "ssh", "sftp"].contains(url.scheme ?? "") }

    /// A computer reached over SSH (its folders are mounted by WinEx's rclone, over NFS).
    static func isSSH(_ url: URL) -> Bool { url.scheme == "ssh" || url.scheme == "sftp" }

    // MARK: Trash

    static var trashURL: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash") }

    static func isTrash(_ url: URL?) -> Bool {
        guard let url else { return false }
        return url.standardizedFileURL.path == trashURL.standardizedFileURL.path
    }

    /// Original locations of trashed items, from the Trash's .DS_Store (`ptbL` folder + `ptbN` name).
    static func putBackLocations() -> [String: URL] {
        guard let data = try? Data(contentsOf: trashURL.appendingPathComponent(".DS_Store")) else { return [:] }
        var folders: [String: String] = [:], names: [String: String] = [:]
        try? FinderDesktopLayout.DSStore(bytes: [UInt8](data)).forEachRecord({ _, _, _ in }, strings: { name, structure, value in
            if structure == "ptbL" { folders[name] = value }
            if structure == "ptbN" { names[name] = value }
        })
        var result: [String: URL] = [:]
        for (item, folder) in folders {
            // ptbL is relative to the volume root ("Users/me/Desktop/")
            result[item] = URL(fileURLWithPath: "/" + folder).appendingPathComponent(names[item] ?? item)
        }
        return result
    }

    /// Where WinEx's own trashed items came from (path in the Trash → original path): the Trash
    /// keeps that only for what Finder put there, not for `FileManager.trashItem`.
    private static let trashedFromKey = "TrashedFrom"

    static func rememberTrashed(_ pairs: [(from: URL, to: URL)]) {
        guard !pairs.isEmpty else { return }
        var known = AppDefaults.store.dictionary(forKey: trashedFromKey) as? [String: String] ?? [:]
        // What's no longer in the Trash is forgotten
        known = known.filter { FileManager.default.fileExists(atPath: $0.key) }
        for pair in pairs { known[pair.to.standardizedFileURL.path] = pair.from.standardizedFileURL.path }
        AppDefaults.store.set(known, forKey: trashedFromKey)
    }

    /// An app's files put in the Trash with it (app's path in the Trash → theirs): «Вернуть» on the
    /// app brings them back too.
    private static let trashedTogetherKey = "TrashedTogether"

    static func rememberTogether(app: URL, files: [URL]) {
        guard !files.isEmpty else { return }
        var groups = AppDefaults.store.dictionary(forKey: trashedTogetherKey) as? [String: [String]] ?? [:]
        groups = groups.filter { FileManager.default.fileExists(atPath: $0.key) }
        let key = app.standardizedFileURL.path
        groups[key] = (groups[key] ?? []) + files.map(\.standardizedFileURL.path)
        AppDefaults.store.set(groups, forKey: trashedTogetherKey)
    }

    /// The files trashed with `url` that are still in the Trash.
    static func trashedTogether(with url: URL) -> [URL] {
        let groups = AppDefaults.store.dictionary(forKey: trashedTogetherKey) as? [String: [String]] ?? [:]
        return (groups[url.standardizedFileURL.path] ?? []).filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    static func trashedFrom(_ url: URL) -> URL? {
        (AppDefaults.store.dictionary(forKey: trashedFromKey) as? [String: String])?[url.standardizedFileURL.path]
            .map { URL(fileURLWithPath: $0) }
    }

    /// Moves items back to where they were deleted from. Returns the ones that couldn't be restored:
    /// `unknown` — where from isn't known; `failed` — it couldn't move (no password given…).
    @discardableResult
    static func putBack(_ urls: [URL]) -> (unknown: [URL], failed: [URL]) {
        // An app comes back with its files
        var urls = urls
        for url in urls { urls += trashedTogether(with: url).filter { !urls.contains($0) } }
        let finder = putBackLocations()
        var failed: [URL] = []
        var moved: [(from: URL, to: URL)] = []
        var forbidden: [(from: URL, to: URL)] = []
        var unknown: [URL] = []
        defer {
            MainActor.assumeIsolated {
                FileUndo.recordMove(moved)
                // Put back: the Trash may be under the limit again — the reminder goes
                if !moved.isEmpty { TrashReminder.shared.trashChanged() }
            }
        }
        for url in urls {
            guard let original = trashedFrom(url) ?? finder[url.lastPathComponent] else { unknown.append(url); continue }
            let folder = original.deletingLastPathComponent()
            let destination = FileManager.default.fileExists(atPath: original.path)
                ? FileOps.uniqueDestination(for: original.lastPathComponent, in: folder) : original
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: url, to: destination)
                moved.append((url, destination))
            } catch {
                if Administrator.isPermissionError(error) { forbidden.append((url, destination)) } else { failed.append(url) }
            }
        }
        // Root's items (an App Store app): with the administrator's password
        if Administrator.move(forbidden) {
            moved += forbidden
        } else {
            failed += forbidden.map(\.from)
        }
        return (unknown, failed)
    }

    /// "Очистить корзину" / "Удалить навсегда", after confirmation.
    static func deleteForever(_ urls: [URL], emptying: Bool) {
        guard !urls.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = emptying ? L("Очистить Корзину?") : L("Удалить %@ навсегда?", urls.count == 1 ? "«\(urls[0].lastPathComponent)»" : L("%@ объектов", urls.count))
        alert.informativeText = L("Это действие нельзя отменить.")
        alert.alertStyle = .warning
        alert.addButton(withTitle: emptying ? L("Очистить Корзину") : L("Удалить"))
        alert.addButton(withTitle: L("Отменить"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        MainActor.assumeIsolated { FileOperations.start(.delete, urls) }
    }

    /// "Очистить Корзину": everything in the Trash, after the usual question.
    static func emptyTrash() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: trashURL, includingPropertiesForKeys: nil))?
            .filter { $0.lastPathComponent != ".DS_Store" } ?? []
        guard !urls.isEmpty else {
            NSSound.beep()
            return
        }
        deleteForever(urls, emptying: true)
    }

    /// Full Disk Access can't be asked for, only checked: the Trash is readable with it.
    static var hasFullDiskAccess: Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: trashURL.path)) != nil
    }

    /// Reading ~/.Trash needs Full Disk Access; this opens that pane of System Settings.
    static func openFullDiskAccessSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }

    // MARK: AirDrop

    /// The system AirDrop window (it lives inside Finder).
    static func openAirDrop() {
        NSWorkspace.shared.openApplication(
            at: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app"),
            configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: Network volumes

    /// For a mounted network share: the server it comes from ("NAS" for smb://user@NAS._smb._tcp.local/Daniel).
    static func serverName(ofVolume url: URL) -> String? {
        remountURL(of: url).flatMap(serverName(of:))
    }

    /// A server's name as Finder shows it: "NAS" for NAS._smb._tcp.local and for NAS.local
    /// (the same server reached by its Bonjour name or its host name); an address stays as it is.
    static func serverName(of url: URL) -> String? {
        guard let host = url.host(percentEncoded: false), !host.isEmpty else { return nil }
        for suffix in ["._smb._tcp.local", "._afpovertcp._tcp.local", ".local"] where host.lowercased().hasSuffix(suffix) {
            return String(host.dropLast(suffix.count))
        }
        // The address a Bonjour-named file server is connected at: still that server ("NAS")
        if !isSSH(url), let name = ServerAddresses.name(ofAddress: host) { return name }
        return host
    }

    /// The server of a mounted share, as a location (smb://NAS._smb._tcp.local).
    static func serverURL(ofVolume url: URL) -> URL? {
        remountURL(of: url).flatMap(serverRoot)
    }

    /// `url` without its user and share: the server itself.
    static func serverRoot(_ url: URL) -> URL? {
        guard let scheme = url.scheme, let host = url.host(percentEncoded: true), !host.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = scheme
        components.percentEncodedHost = host
        components.port = url.port
        return components.url
    }

    /// A server's address with no share: shown as a list of its shares.
    static func isServerRoot(_ url: URL) -> Bool {
        // (For SSH "/" is a folder — the server's root — and only no path at all is the server)
        isServer(url) && url.host != nil && (url.path.isEmpty || url.path == "/" && !isSSH(url))
    }

    /// A whole SMB or AFP server: shown as the list of its shares (other kinds mount as given).
    /// An SSH computer is shown as the list of the folders connected on it.
    static func listsShares(_ url: URL) -> Bool {
        ["smb", "afp", "ssh"].contains(url.scheme ?? "") && isServerRoot(url)
    }

    /// The same server, however it's spelled (by name, Bonjour name, case). A computer's SSH
    /// folders are a place of their own, apart from its file sharing (and SSH on another port
    /// is another place).
    static func sameServer(_ a: URL, _ b: URL) -> Bool {
        guard let x = serverName(of: a), let y = serverName(of: b), isSSH(a) == isSSH(b) else { return false }
        if isSSH(a), (a.port ?? 22) != (b.port ?? 22) { return false }
        return x.caseInsensitiveCompare(y) == .orderedSame
    }

    /// The network shares mounted now (Finder's or WinEx's), with the address each was mounted from.
    /// (From the mount table: a share whose server is gone doesn't hold anything up.)
    static func mountedShares() -> [(volume: URL, remount: URL)] {
        MountTable.networkMounts().compactMap { mount in
            // (WinEx's SSH folders are hidden from Finder, not from WinEx)
            guard let remount = mount.remount, !mount.isHidden || isSSH(remount) else { return nil }
            return (mount.volume, remount)
        }
    }

    /// The server of each mounted share, remembered: once ejected, a share can't say where it was from.
    @MainActor private static var serverOfShare: [String: URL] = [:]

    /// Notes the servers of the shares mounted now (at launch and after each mount).
    @MainActor
    static func rememberShareServers() {
        for share in mountedShares() {
            if let server = serverRoot(share.remount) { serverOfShare[share.volume.standardizedFileURL.path] = server }
        }
    }

    /// The server an ejected share came from.
    @MainActor
    static func server(ofEjected volume: URL) -> URL? {
        serverOfShare.removeValue(forKey: volume.standardizedFileURL.path)
    }

    /// Volumes WinEx was asked to eject (by path): told from a share macOS gave up on itself
    /// (its server out of reach), which isn't the user leaving it.
    @MainActor private static var ejecting: Set<String> = []

    @MainActor
    static func noteEjecting(_ volume: URL) {
        ejecting.insert(volume.standardizedFileURL.path)
    }

    /// Whether WinEx ejected `volume` (asked once, as it goes).
    @MainActor
    static func wasEjected(_ volume: URL) -> Bool {
        ejecting.remove(volume.standardizedFileURL.path) != nil
    }

    /// The shares of `server` that are mounted now.
    static func mountedShares(on server: URL) -> [(volume: URL, remount: URL)] {
        mountedShares().filter { sameServer($0.remount, server) }
    }

    /// "Daniel" for smb://user@NAS/Daniel.
    static func shareName(of url: URL) -> String {
        url.path(percentEncoded: false).trimmingCharacters(in: ["/"])
    }

    private static func remountURL(of volume: URL) -> URL? {
        MountTable.networkMount(at: volume)?.remount
    }

    static func unmount(_ volume: URL) {
        if let share = MountTable.networkMount(at: volume), let remount = share.remount, isSSH(remount) {
            DispatchQueue.global(qos: .userInitiated).async {
                let done = SSHMounter.unmount(volume)
                DispatchQueue.main.async {
                    // (A hidden volume: the system says nothing of it going)
                    NotificationCenter.default.post(name: ServerShares.connectionsChanged, object: nil)
                    if !done { NSSound.beep() }
                }
            }
            return
        }
        MainActor.assumeIsolated { noteEjecting(volume) }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: volume)
            } catch {
                DispatchQueue.main.async { NSAlert(error: error).runModal() }
            }
        }
    }

    /// "⏏" on a server, «Отключить», «Извлечь «NAS»»: every share of it ejected, the login
    /// forgotten, and windows showing it go to "Сеть" — as Finder does.
    @MainActor
    static func disconnect(_ server: URL) {
        let shares = mountedShares(on: server)
        // (Other apps with its files open lose them: the user is asked first)
        if isSSH(server) {
            guard SSHMounter.mayLeave(shares.map(\.volume), quitting: false) else { return }
            SSHMounter.stopWaiting(on: server)
        }
        // Tabs leave first: one showing a share's folder would hold it, and it wouldn't eject
        for controller in AppDelegate.shared.windowControllers { controller.leaveServer(server, volumes: shares.map(\.volume)) }
        for share in shares { unmount(share.volume) }
        if isSSH(server) { SSHFolders.remove(on: server) }
        ServerShares.setConnected(server, false)
    }
}

/// The mounted volumes as the kernel lists them, read without waiting for any of them: which are
/// network shares and where each came from. Asking a share itself (its name, whether it's local,
/// its address) goes to its server, and when the server is gone — another network, the NAS off —
/// every such question waits seconds for it; the mount table answers at once.
enum MountTable {
    struct Mount {
        let volume: URL
        /// Not shown in Finder (mounted "nobrowse").
        let isHidden: Bool
        /// smb://user@NAS._smb._tcp.local/Daniel: the address it was mounted from.
        let remount: URL?
    }

    private static let networkTypes: Set<String> = ["smbfs", "afpfs", "nfs", "webdav", "ftp"]

    /// The network shares mounted now.
    static func networkMounts() -> [Mount] {
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 else { return [] }
        // (Room for a few more, mounted meanwhile; getfsstat fills what fits)
        let capacity = Int(count) + 8
        let table = UnsafeMutablePointer<statfs>.allocate(capacity: capacity)
        defer { table.deallocate() }
        let filled = getfsstat(table, Int32(capacity * MemoryLayout<statfs>.stride), MNT_NOWAIT)
        guard filled > 0 else { return [] }
        return (0..<Int(min(filled, Int32(capacity)))).compactMap { index in
            var entry = table[index]
            let type = string(&entry.f_fstypename)
            let source = string(&entry.f_mntfromname)
            let volume = string(&entry.f_mntonname)
            let remount: URL?
            if let ssh = sshAddress(source: source, volume: volume) {
                // An SSH folder (WinEx's rclone, over NFS from 127.0.0.1): its address, as WinEx noted it
                remount = ssh
            } else if networkTypes.contains(type) {
                remount = remountURL(type: type, from: source)
            } else {
                return nil
            }
            return Mount(volume: URL(fileURLWithPath: volume, isDirectory: true),
                         isHidden: entry.f_flags & UInt32(MNT_DONTBROWSE) != 0,
                         remount: remount)
        }
    }

    /// An SSH folder's address: what WinEx noted when it mounted it there (or a source given as
    /// `ssh://…`).
    static func sshAddress(source: String, volume: String) -> URL? {
        if source.lowercased().hasPrefix("ssh://"), let url = URL(string: source) { return url }
        return SSHFolders.registeredAddress(atMountPoint: volume)
    }

    /// Something is mounted right at `url` (asked of the mount table: never waits for a server).
    static func isMountPoint(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 else { return false }
        let capacity = Int(count) + 8
        let table = UnsafeMutablePointer<statfs>.allocate(capacity: capacity)
        defer { table.deallocate() }
        let filled = getfsstat(table, Int32(capacity * MemoryLayout<statfs>.stride), MNT_NOWAIT)
        guard filled > 0 else { return false }
        return (0..<Int(min(filled, Int32(capacity)))).contains { index in
            var entry = table[index]
            return URL(fileURLWithPath: string(&entry.f_mntonname)).standardizedFileURL.path == path
        }
    }

    /// The network share mounted at `volume`, if it is one.
    static func networkMount(at volume: URL) -> Mount? {
        let path = volume.standardizedFileURL.path
        return networkMounts().first { $0.volume.standardizedFileURL.path == path }
    }

    /// What the mount table says a share was mounted from ("//user@NAS._smb._tcp.local/Daniel"),
    /// as an address (smb://user@NAS._smb._tcp.local/Daniel).
    static func remountURL(type: String, from source: String) -> URL? {
        // (The login method, "user;AUTH=…@host", isn't part of the address)
        let source = source.replacingOccurrences(of: ";AUTH=[^@]*", with: "", options: [.regularExpression, .caseInsensitive])
        let address: String
        switch type {
        case "smbfs": address = "smb:" + source
        case "afpfs": address = "afp:" + source
        case "nfs":
            // host:/path
            guard let colon = source.firstIndex(of: ":") else { return nil }
            address = "nfs://" + source[..<colon] + source[source.index(after: colon)...]
        default: address = source   // webdav, ftp: the address itself
        }
        guard address.contains("://") else { return nil }
        return URL(string: address)
            ?? address.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init(string:))
    }

    private static func string<T>(_ field: inout T) -> String {
        withUnsafeBytes(of: &field) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}

/// The shares a server offers, mounted or not (Finder's server window). Read as Finder reads them:
/// macOS's NetAuth logs in to the server (with the password saved in the keychain, else its own
/// login window) and lists the shares, mounting nothing.
enum ServerShares {
    struct Share: Equatable {
        let name: String
        /// Where it is mounted, if it is.
        let volume: URL?
        /// smb://user@server/share, to mount it.
        let url: URL
    }

    struct Listing {
        let shares: [Share]
        /// Who the server let in ("dancheskus"); nil for a guest.
        let user: String?
    }

    /// How to log in: only with a saved password (refreshing a shown list), with the system login
    /// window when there's none (opening the server, as Finder does), or always asking
    /// («Подключиться как…»).
    enum Login: String {
        case silent = "NoUI", allowed = "AllowUI", ask = "ForceUI"
    }

    /// Servers logged in to (their shares listed), as Finder's "connected" ones: shown in the
    /// sidebar even with nothing mounted, until disconnected — after WinEx restarts too.
    @MainActor private(set) static var connected: [URL] =
        (AppDefaults.store.stringArray(forKey: connectedKey) ?? []).compactMap(URL.init(string:))
    private static let connectedKey = "connectedServers"
    static let connectionsChanged = Notification.Name("WinExServerConnectionsChanged")

    @MainActor
    static func setConnected(_ server: URL, _ isConnected: Bool) {
        let known = connected.contains { Places.sameServer($0, server) }
        guard known != isConnected else { return }
        if isConnected { connected.append(server) } else { connected.removeAll { Places.sameServer($0, server) } }
        AppDefaults.store.set(connected.map(\.absoluteString), forKey: connectedKey)
        NotificationCenter.default.post(name: connectionsChanged, object: nil)
    }

    /// Runs `handler` on the main thread whenever a server is connected or disconnected.
    static func observeConnections(_ handler: @escaping @MainActor () -> Void) {
        NotificationCenter.default.addObserver(forName: connectionsChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { handler() }
        }
    }

    /// Last lists read, by server name: shown at once while a fresh one is read.
    @MainActor private static var known: [String: (names: [String], user: String?)] = [:]

    @MainActor
    static func cached(_ server: URL) -> Listing? {
        guard let key = Places.serverName(of: server)?.lowercased(), let entry = known[key] else { return nil }
        return listing(entry.names, user: entry.user, on: server)
    }

    /// Reads the list in the background; `nil` when the server didn't let us in (or the login was cancelled).
    @MainActor
    static func list(_ server: URL, login: Login, completion: @escaping @MainActor (Listing?) -> Void) {
        if Places.isSSH(server) { return sshListing(server, login: login, completion: completion) }
        guard let key = Places.serverName(of: server)?.lowercased() else { return completion(nil) }
        // The user it's mounted as, so the same account is used
        let mountedUser = Places.mountedShares(on: server).lazy.compactMap { $0.remount.user(percentEncoded: true) }.first
        var components = URLComponents()
        components.scheme = server.scheme
        components.percentEncodedUser = mountedUser
        components.percentEncodedHost = server.host(percentEncoded: true)
        components.port = server.port
        let address = ServerReachability.route(components.url ?? server)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = NetAuth.shares(of: address, login: login)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let result else { return completion(nil) }
                    setConnected(server, true)
                    ServerReachability.reached(server)
                    let user = result.user ?? mountedUser?.removingPercentEncoding
                    known[key] = (result.names, user)
                    completion(listing(result.names, user: user, on: server))
                }
            }
        }
    }

    @MainActor
    private static func listing(_ names: [String], user: String?, on server: URL) -> Listing {
        let mounted = Places.mountedShares(on: server)
        let shares = names.map { name in
            let volume = mounted.first { Places.shareName(of: $0.remount).caseInsensitiveCompare(name) == .orderedSame }?.volume
            var components = URLComponents()
            components.scheme = server.scheme
            components.user = user
            components.percentEncodedHost = server.host(percentEncoded: true)
            components.port = server.port
            components.path = "/" + name
            return Share(name: name, volume: volume, url: components.url ?? server)
        }
        return Listing(shares: shares, user: user)
    }

    /// An SSH computer's "shares": the folders connected on it (mounted now or remembered), read
    /// here — nothing to ask the server. «Подключиться как…» opens ⌘K with its address.
    @MainActor
    private static func sshListing(_ server: URL, login: Login, completion: @escaping @MainActor (Listing?) -> Void) {
        if login == .ask {
            completion(nil)
            ExplorerWindowController.connectToServer(prefilled: server.absoluteString)
            return
        }
        var folders = SSHFolders.folders(on: server)
        let mounted = Places.mountedShares(on: server)
        for share in mounted {
            if let address = SSHAddress(url: share.remount), !folders.contains(where: { $0.isSameFolder(as: address) }) {
                folders.append(address)
            }
        }
        guard !folders.isEmpty else { return completion(nil) }
        let shares = folders.map { folder in
            Share(name: folder.folderTitle,
                  volume: mounted.first { SSHAddress(url: $0.remount)?.isSameFolder(as: folder) == true }?.volume,
                  url: folder.url)
        }
        completion(Listing(shares: shares, user: folders.compactMap(\.user).first))
    }

    /// NetAuth's share list → the names of the disk shares (not IPC$ and other hidden ones).
    static func diskShares(_ list: [String: Any]) -> [String] {
        list.compactMap { name, info in
            let type = (info as? [String: Any])?["NetShareTypeStr"] as? String
            return name.isEmpty || name.hasSuffix("$") || (type != nil && type != "Disk") ? nil : name
        }
    }
}

/// The few calls of macOS's NetAuth (a private framework: it's what Finder uses to log in to a
/// server and list its shares). Looked up at run time: if a macOS release drops them, servers
/// show no list instead of WinEx failing to start.
private enum NetAuth {
    private typealias Connection = UnsafeMutableRawPointer
    private typealias OpenSession = @convention(c) (CFURL, CFDictionary?, UnsafeMutablePointer<Unmanaged<CFDictionary>?>?,
                                                    UnsafeMutablePointer<Connection?>) -> Int32
    private typealias EnumerateShares = @convention(c) (Connection?, CFDictionary?, UnsafeMutablePointer<Unmanaged<CFDictionary>?>) -> Int32
    private typealias CloseSession = @convention(c) (Connection?) -> Int32

    private static let library = dlopen("/System/Library/PrivateFrameworks/NetAuth.framework/NetAuth", RTLD_NOW)

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        guard let library, let symbol = dlsym(library, name) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }

    /// Logs in (blocking: run it off the main thread), lists the shares, logs out.
    static func shares(of server: URL, login: ServerShares.Login) -> (names: [String], user: String?)? {
        guard let open = function("NAOpenSessionSync", as: OpenSession.self),
              let enumerate = function("NAEnumerateSharesSync", as: EnumerateShares.self),
              let close = function("NACloseSessionSync", as: CloseSession.self) else { return nil }
        var connection: Connection?
        var sessionInfo: Unmanaged<CFDictionary>?
        // (SuggestedIcon: the login window shows a server, as Finder's does, not a network disk)
        let options = ["UIOption": login.rawValue, "SuggestedIcon": "com.apple.xserve"] as CFDictionary
        guard open(server as CFURL, options, &sessionInfo, &connection) == 0, connection != nil else { return nil }
        defer { _ = close(connection) }
        let session = sessionInfo?.takeRetainedValue() as? [String: Any]
        var list: Unmanaged<CFDictionary>?
        guard enumerate(connection, nil, &list) == 0, let shares = list?.takeRetainedValue() as? [String: Any] else { return nil }
        return (ServerShares.diskShares(shares), session?["MountedByUser"] as? String)
    }
}

/// Whether the servers logged in to with nothing mounted answer from here. Away from home the NAS
/// leaves the sidebar — still remembered, it comes back once it answers again. Checked at launch
/// and when the network changes (Wi‑Fi, VPN, waking elsewhere): one short connection attempt per
/// server, nothing in between.
@MainActor
enum ServerReachability {
    static let didChange = Notification.Name("WinExServerReachabilityChanged")

    /// Server names (lowercased) that didn't answer at the last check.
    private static var unreachable: Set<String> = []
    /// Bonjour-named servers (NAS._smb._tcp.local) reached at the address they last answered at,
    /// by name (lowercased): connected there, a share keeps working when the network changes
    /// (home Wi‑Fi → a VPN to home), where Bonjour isn't heard.
    private static var viaAddress: Set<String> = []
    private static var monitor: NWPathMonitor?
    private static var pendingCheck: DispatchWorkItem?
    private static var generation = 0

    static func start() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        // (Called once at the start too: the first check)
        monitor.pathUpdateHandler = { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { scheduleCheck() } }
        }
        monitor.start(queue: .global(qos: .utility))
        self.monitor = monitor
        ServerShares.observeConnections { scheduleCheck() }
    }

    /// `url` as it is connected from here: a Bonjour-named server that answers at its remembered
    /// address, at that address; anything else as it is.
    static func route(_ url: URL) -> URL {
        guard isBonjourName(url), let name = Places.serverName(of: url), viaAddress.contains(name.lowercased()),
              let address = ServerAddresses.address(ofName: name) else { return url }
        return replacingHost(of: url, with: address)
    }

    private static func isBonjourName(_ url: URL) -> Bool {
        url.host(percentEncoded: false)?.lowercased().hasSuffix(".local") == true
    }

    private static func replacingHost(of url: URL, with address: String) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.percentEncodedHost = address
        return components.url ?? url
    }

    /// Whether the server answers from here. A Bonjour-named one is asked at its remembered
    /// address first (that's where it's connected), then by its name — on a network where its
    /// address changed, the new one is remembered.
    static func reach(_ server: URL, completion: @escaping @MainActor (Bool) -> Void) {
        guard isBonjourName(server), let name = Places.serverName(of: server),
              let address = ServerAddresses.address(ofName: name) else { return probe(server, completion: completion) }
        let key = name.lowercased()
        probe(replacingHost(of: server, with: address)) { answered in
            if answered {
                viaAddress.insert(key)
                return completion(true)
            }
            viaAddress.remove(key)
            probe(server, completion: completion)
        }
    }

    static func isReachable(_ server: URL) -> Bool {
        guard let key = Places.serverName(of: server)?.lowercased() else { return true }
        return !unreachable.contains(key)
    }

    /// The server just let us in: it's here.
    static func reached(_ server: URL) {
        guard let key = Places.serverName(of: server)?.lowercased(), unreachable.remove(key) != nil else { return }
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    /// A network changing comes in several steps (Wi‑Fi joins, the address comes, the VPN follows):
    /// checked once it has settled.
    private static func scheduleCheck() {
        pendingCheck?.cancel()
        let work = DispatchWorkItem { MainActor.assumeIsolated { check() } }
        pendingCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private static func check() {
        generation += 1
        let token = generation
        // (One per server name: the same server reached two ways is asked once)
        var servers: [String: URL] = [:]
        for server in ServerShares.connected {
            if let key = Places.serverName(of: server)?.lowercased(), servers[key] == nil { servers[key] = server }
        }
        var answers: [String: Bool] = [:]
        func apply() {
            guard token == generation else { return }
            let now = Set(answers.filter { !$0.value }.keys)
            guard now != unreachable else { return }
            unreachable = now
            NotificationCenter.default.post(name: didChange, object: nil)
        }
        guard !servers.isEmpty else { return apply() }
        for (key, server) in servers {
            reach(server) { answered in
                answers[key] = answered
                if answers.count == servers.count { apply() }
            }
        }
    }

    /// The server just didn't answer (a connection tried from here): it's out of reach.
    static func missed(_ server: URL) {
        guard let key = Places.serverName(of: server)?.lowercased(), unreachable.insert(key).inserted else { return }
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    /// One TCP connection to the server's file-sharing port, given up after a few seconds.
    static func probe(_ server: URL, completion: @escaping @MainActor (Bool) -> Void) {
        guard let host = server.host(percentEncoded: false), !host.isEmpty else { return completion(true) }
        let endpoint: NWEndpoint
        let lowered = host.lowercased()
        if let type = ["._smb._tcp.local": "_smb._tcp", "._afpovertcp._tcp.local": "_afpovertcp._tcp"]
            .first(where: { lowered.hasSuffix($0.key) }) {
            // A Bonjour name: found the way Finder finds it, on the network the Mac is on
            endpoint = .service(name: String(host.dropLast(type.key.count)), type: type.value, domain: "local.", interface: nil)
        } else {
            let standard: Int = server.scheme == "afp" ? 548 : server.scheme == "nfs" ? 2049 : Places.isSSH(server) ? 22 : 445
            endpoint = .hostPort(host: .init(host), port: NWEndpoint.Port(rawValue: UInt16(server.port ?? standard)) ?? 445)
        }
        let connection = NWConnection(to: endpoint, using: .tcp)
        var finished = false
        func finish(_ answered: Bool) {
            guard !finished else { return }
            finished = true
            connection.cancel()
            completion(answered)
        }
        connection.stateUpdateHandler = { state in
            MainActor.assumeIsolated {
                switch state {
                case .ready:
                    // A Bonjour name answering: the address it has, kept for when Bonjour isn't heard
                    if isBonjourName(server), case let .hostPort(host, _)? = connection.currentPath?.remoteEndpoint,
                       case let .ipv4(ip) = host, !ip.isLinkLocal, !ip.isLoopback {
                        if let name = Places.serverName(of: server) {
                            ServerAddresses.remember("\(ip)".components(separatedBy: "%")[0], name: name)
                        }
                    }
                    finish(true)
                // (Local network access not allowed: whether it's there can't be told — not hidden)
                case .failed(let error), .waiting(let error): finish(error == .dns(DNSServiceErrorType(kDNSServiceErr_PolicyDenied)))
                default: break
                }
            }
        }
        connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { MainActor.assumeIsolated { finish(false) } }
    }
}

/// The IPv4 address each Bonjour-named file server last answered at ("192.168.10.105" → "NAS").
/// Read from any thread (server names are worked out everywhere).
enum ServerAddresses {
    private static let key = "bonjourServerAddresses"
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: String]?

    private static var all: [String: String] {
        lock.lock(); defer { lock.unlock() }
        if let cache { return cache }
        let stored = AppDefaults.store.dictionary(forKey: key) as? [String: String] ?? [:]
        cache = stored
        return stored
    }

    private static func store(_ addresses: [String: String]) {
        lock.lock()
        cache = addresses
        lock.unlock()
        AppDefaults.store.set(addresses, forKey: key)
    }

    static func name(ofAddress host: String) -> String? { all[host] }

    static func address(ofName name: String) -> String? {
        all.first { $0.value.caseInsensitiveCompare(name) == .orderedSame }?.key
    }

    /// The server answered at `address`: its address from now on (an old one forgotten).
    static func remember(_ address: String, name: String) {
        var addresses = all
        guard addresses[address] != name else { return }
        addresses = addresses.filter { $0.value.caseInsensitiveCompare(name) != .orderedSame }
        addresses[address] = name
        store(addresses)
    }
}

/// Finds file servers on the local network (Bonjour), like Finder's "Сеть".
@MainActor
final class NetworkBrowser {
    static let shared = NetworkBrowser()
    static let didChange = Notification.Name("WinExNetworkServersChanged")

    struct Server: Hashable {
        let name: String
        let url: URL
    }

    private(set) var servers: [Server] = []

    /// The servers found, and those connected to by address (shown in "Сеть" too, like Finder).
    var serversWithConnected: [Server] {
        var result = servers
        for share in Places.mountedShares() {
            guard let root = Places.serverRoot(share.remount), Places.serverName(of: root) != nil,
                  !result.contains(where: { Places.sameServer($0.url, root) }) else { continue }
            result.append(Server(name: ServerLook.name(of: root), url: root))
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    private var browsers: [NWBrowser] = []
    private var found: [String: Set<String>] = [:]  // type → names

    func start() {
        guard browsers.isEmpty else { return }
        for type in ["_smb._tcp", "_afpovertcp._tcp"] {
            let browser = NWBrowser(for: .bonjour(type: type, domain: nil), using: .tcp)
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                // This Mac advertises itself when File Sharing is on; Finder leaves it out
                let ownName = SCDynamicStoreCopyComputerName(nil, nil) as String?
                let names = Set(results.compactMap { result -> String? in
                    if case let .service(name, _, _, _) = result.endpoint, name != ownName { return name }
                    return nil
                })
                DispatchQueue.main.async { self?.update(type: type, names: names) }
            }
            browser.start(queue: .main)
            browsers.append(browser)
        }
    }

    private func update(type: String, names: Set<String>) {
        found[type] = names
        // One entry per server; prefer SMB, like Finder
        var byName: [String: Server] = [:]
        for name in found["_afpovertcp._tcp"] ?? [] { byName[name] = Self.server("afp", name) }
        for name in found["_smb._tcp"] ?? [] { byName[name] = Self.server("smb", name) }
        servers = byName.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// A server found, under the name the user gave it in WinEx.
    private static func server(_ scheme: String, _ name: String) -> Server {
        let url = url(scheme, name)
        return Server(name: ServerLook.look(of: url).name ?? name, url: url)
    }

    private static func url(_ scheme: String, _ name: String) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        // The Bonjour name, as Finder connects: the same server then shows once in Finder's sidebar
        components.percentEncodedHost = (name.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed) ?? name)
            + (scheme == "smb" ? "._smb._tcp.local" : "._afpovertcp._tcp.local")
        return components.url ?? Places.networkURL
    }
}

/// Mounts a server with the system UI (login and, for a bare server, the share picker).
enum NetworkMounter {
    static func mount(_ url: URL, completion: @escaping @MainActor (URL?) -> Void) {
        if Places.isSSH(url) {
            guard MainActor.assumeIsolated({ SSHMounter.allowed() }),
                  let address = SSHAddress(url: url) else { return MainActor.assumeIsolated { completion(nil) } }
            return MainActor.assumeIsolated { SSHMounter.mount(address, completion: completion) }
        }
        MainActor.assumeIsolated { mountShare(url, completion: completion) }
    }

    @MainActor
    private static func mountShare(_ url: URL, completion: @escaping @MainActor (URL?) -> Void) {
        // The same share asked for again while it's being connected (clicked again, as
        // nothing seemed to happen): one connection, every caller told when it's done
        let key = url.absoluteString
        if let waiting = pending[key] {
            pending[key] = waiting + [completion]
            return
        }
        pending[key] = [completion]
        func finish(_ volume: URL?) {
            for waiting in pending.removeValue(forKey: key) ?? [] { waiting(volume) }
        }
        // Away from the network the server is on (the NAS at home, the Mac elsewhere): said
        // once, at once — not macOS's «problem connecting» after half a minute, for each try
        // (FTP: no file-sharing port to knock on — tried as it is)
        guard url.scheme != "ftp" else { return netFSMount(url, completion: finish) }
        ServerReachability.reach(url) { answered in
            guard answered else {
                ServerReachability.missed(url)
                unreachableAlert(url)
                return finish(nil)
            }
            netFSMount(ServerReachability.route(url), completion: finish)
        }
    }

    /// Shares being connected, by address: who waits for each.
    @MainActor private static var pending: [String: [@MainActor (URL?) -> Void]] = [:]

    @MainActor
    private static func unreachableAlert(_ url: URL) {
        let alert = NSAlert()
        alert.messageText = L("«%@» сейчас недоступен.", Places.serverName(of: url) ?? url.host ?? url.absoluteString)
        alert.informativeText = L("Сервер не отвечает из этой сети. Подключитесь, когда Mac будет в одной сети с ним.")
        if let window = NSApp.keyWindow ?? NSApp.mainWindow { alert.beginSheetModal(for: window) } else { alert.runModal() }
    }

    /// Network errors macOS's own window has already shown (with the system login UI allowed).
    private static let shownBySystem: Set<Int32> = [EHOSTUNREACH, EHOSTDOWN, ENETUNREACH, ETIMEDOUT, ECONNREFUSED]

    @MainActor
    private static func netFSMount(_ url: URL, completion: @escaping @MainActor (URL?) -> Void) {
        let openOptions = NSMutableDictionary()
        openOptions[kNAUIOptionKey] = kNAUIOptionAllowUI
        openOptions["SuggestedIcon"] = "com.apple.xserve"
        var request: AsyncRequestID?
        let status = NetFSMountURLAsync(url as CFURL, nil, nil, nil, openOptions, nil, &request, .main) { status, _, mountPoints in
            let path = (mountPoints as? [String])?.first
            MainActor.assumeIsolated {
                if status != 0, status != Int32(ECANCELED), status != Int32(EEXIST), !shownBySystem.contains(status) {
                    NSAlert(error: NSError(domain: NSPOSIXErrorDomain, code: Int(status),
                                           userInfo: [NSLocalizedDescriptionKey: L("Не удалось подключиться к «%@».", Places.serverName(of: url) ?? url.absoluteString)])).runModal()
                }
                completion(path.map { URL(fileURLWithPath: $0) } ?? existingMount(for: url))
            }
        }
        if status != 0 { completion(nil) }
    }

    /// Where a share is mounted, if it is (NetFS answers EEXIST): that share of that server,
    /// however it was reached.
    static func existingMount(for url: URL) -> URL? {
        if Places.isSSH(url) {
            guard let address = SSHAddress(url: url) else { return nil }
            return Places.mountedShares().first { SSHAddress(url: $0.remount)?.isSameFolder(as: address) == true }?.volume
        }
        let share = Places.shareName(of: url)
        return Places.mountedShares(on: url).first { mounted in
            share.isEmpty || Places.shareName(of: mounted.remount).caseInsensitiveCompare(share) == .orderedSame
        }?.volume
    }

    /// "Подключиться к серверу…" (⌘K): the share mounted, or a whole server to show.
    @MainActor
    static func askAndMount(prefilled: String? = nil, completion: @escaping @MainActor (URL?) -> Void) {
        ConnectToServerWindow.show(prefilled: prefilled) { text in connect(to: text, completion: completion) }
    }

    @MainActor
    private static func connect(to text: String, completion: @escaping @MainActor (URL?) -> Void) {
        guard let url = URL(string: text), url.host != nil else { NSSound.beep(); return }
        ConnectToServerWindow.remember(text)
        // A whole server: its shares are listed (and mounted when opened). An SSH address is
        // mounted as it is: with no path, the home folder
        if !Places.isSSH(url), Places.listsShares(url), Places.serverRoot(url) != nil {
            return completion(url)
        }
        mount(url, completion: completion)
    }
}


/// Mounted disk images (.dmg, .iso…): macOS's disk list says which disks are images.
enum DiskImageVolumes {
    nonisolated(unsafe) private static var known: [String: Bool] = [:]
    private static let lock = NSLock()

    /// `url` is the top folder of a mounted disk image.
    static func isRoot(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        guard path.hasPrefix("/Volumes/") || path.hasPrefix("/private/var/folders/") || path.hasPrefix("/private/tmp/"),
              (try? url.resourceValues(forKeys: [.isVolumeKey]))?.isVolume == true else { return false }
        lock.lock()
        if let cached = known[path] { lock.unlock(); return cached }
        lock.unlock()
        var image = false
        if let session = DASessionCreate(kCFAllocatorDefault),
           let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL),
           let description = DADiskCopyDescription(disk) as? [String: Any] {
            image = (description[kDADiskDescriptionDeviceModelKey as String] as? String)?.trimmingCharacters(in: .whitespaces) == "Disk Image"
        }
        lock.lock()
        known[path] = image
        lock.unlock()
        return image
    }
}

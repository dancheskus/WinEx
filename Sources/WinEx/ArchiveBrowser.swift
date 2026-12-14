import AppKit
import UniformTypeIdentifiers

// MARK: - The place

/// A place inside an archive opened as a folder: the archive file and a folder in it ("" is its
/// top level). Tabs, history and the saved session keep it as
/// `x-winex-archive://archive/<inner path>?file=<archive's path>` (see `Location.archive`):
/// the URL's last component is the item's own name, and it is never a file URL, so nothing that
/// acts on files on disk takes it for one.
struct ArchivePlace: Equatable, Hashable, Sendable {
    static let scheme = "x-winex-archive"

    /// The archive file (standardized).
    let archive: URL
    /// The folder (or, for an item's URL, the file) inside it: "dir/sub", "" for the top level.
    let path: String

    init(archive: URL, path: String = "") {
        self.archive = archive.standardizedFileURL
        self.path = Self.clean(path)
    }

    init?(url: URL) {
        guard url.scheme == Self.scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let file = components.queryItems?.first(where: { $0.name == "file" })?.value,
              file.hasPrefix("/") else { return nil }
        self.init(archive: URL(fileURLWithPath: file), path: components.path)
    }

    var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = "archive"
        components.path = "/" + path
        components.percentEncodedQuery = "file=" + Self.encode(archive.path)
        return components.url ?? archive
    }

    /// "dir//sub/" → "dir/sub".
    static func clean(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: true).filter { $0 != "." }.joined(separator: "/")
    }

    /// Everything but plain ASCII letters, digits and "-._~/" percent-encoded (a query may not
    /// hold "&", "=", "#", "+" or non-ASCII letters as they are).
    private static let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~/")
    private static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text
    }

    /// The item's name: the archive's at its top level.
    var name: String { path.isEmpty ? archive.lastPathComponent : (path as NSString).lastPathComponent }

    /// The folder above inside the archive (nil at the top: above it is the archive's folder).
    var parent: ArchivePlace? {
        guard !path.isEmpty else { return nil }
        return ArchivePlace(archive: archive, path: (path as NSString).deletingLastPathComponent)
    }

    func child(_ name: String) -> ArchivePlace {
        ArchivePlace(archive: archive, path: path.isEmpty ? name : path + "/" + name)
    }

    /// Where Up from here goes, and what to select there: the folder above in the archive, or —
    /// from its top — the archive's own folder with the archive selected.
    var up: (url: URL, select: URL) {
        if let parent { return (parent.url, url) }
        return (archive.deletingLastPathComponent(), archive)
    }

    /// The address bar's path: through the archive, as if it were a folder.
    var addressText: String { path.isEmpty ? archive.path : archive.path + "/" + path }

    /// A path typed in the address bar that goes into an archive ("/…/a.zip/dir"): the first
    /// part of it that is an archive file WinEx browses, and the rest. nil when no such part.
    static func typed(_ path: String, isArchive: (String) -> Bool = { ArchiveBrowser.canBrowse(URL(fileURLWithPath: $0)) }) -> ArchivePlace? {
        let parts = path.split(separator: "/").map(String.init)
        var prefix = ""
        for (index, part) in parts.enumerated() {
            prefix += "/" + part
            if isArchive(prefix) {
                return ArchivePlace(archive: URL(fileURLWithPath: prefix), path: parts.dropFirst(index + 1).joined(separator: "/"))
            }
        }
        return nil
    }
}

// MARK: - The setting

/// Settings ▸ Основные ▸ «Двойной щелчок по архиву»: open it as a folder (the default) or
/// extract it next to itself.
enum ArchiveDoubleClick: String, CaseIterable, Sendable {
    case openAsFolder = "open"
    case extract

    var title: String {
        switch self {
        case .openAsFolder: L("открыть как папку")
        case .extract: L("распаковать")
        }
    }

    static let key = "archiveDoubleClick"

    static func stored(in defaults: UserDefaults) -> ArchiveDoubleClick {
        defaults.string(forKey: key).flatMap(ArchiveDoubleClick.init(rawValue:)) ?? .openAsFolder
    }
}

extension Settings {
    static var archiveDoubleClick: ArchiveDoubleClick {
        get { ArchiveDoubleClick.stored(in: AppDefaults.store) }
        set { AppDefaults.store.set(newValue.rawValue, forKey: ArchiveDoubleClick.key) }
    }
}

// MARK: - The browser

/// An archive shown as a folder: its listing (read in the background) and the password that
/// opened it — kept in memory only, as long as some tab shows the archive (`keepOnly`).
/// One per archive file, shared by the tabs and windows showing it.
///
/// For extracting out of it (task 08): `index`, `password`, `withPassword(in:_:)`.
@MainActor
final class ArchiveBrowser {
    let archive: URL
    let format: ArchiveFormat
    /// The listing as folders (nil until read, or after the archive changed).
    private(set) var index: ArchiveIndex?
    /// The password given for it (nil: none asked yet). Never written anywhere.
    private(set) var password: String?
    /// The archive's size and date when `index` was read: a changed file is read again.
    private var stamp: Stamp?
    private var waiting: [(Outcome) -> Void] = []
    private var task: Task<Void, Never>?
    /// Files being extracted into the cache (open, Quick Look, the preview pane ask for the same one).
    fileprivate var extracting: [String: Task<URL?, Error>] = [:]
    /// The last extraction out of it (copy, drag): the next waits for it, so a password is asked once.
    fileprivate var lastExtraction: Task<Void, Never>?

    var engine = ArchiveEngine.shared

    enum Outcome {
        case loaded(ArchiveIndex)
        /// The password question was cancelled.
        case cancelled
        case failed(Error)
    }

    struct Stamp: Equatable {
        var size: Int?
        var modified: Date?
    }

    private init(archive: URL, format: ArchiveFormat) {
        self.archive = archive
        self.format = format
    }

    // MARK: Open archives

    private static var browsers: [String: ArchiveBrowser] = [:]

    /// The browser of `archive` (made on first use); nil for a file WinEx doesn't browse.
    static func browser(for archive: URL) -> ArchiveBrowser? {
        let archive = archive.standardizedFileURL
        if let open = browsers[archive.path] { return open }
        guard let format = ArchiveFormat.detect(archive), format.isBrowsable else { return nil }
        let browser = ArchiveBrowser(archive: archive, format: format)
        browsers[archive.path] = browser
        return browser
    }

    /// The browser of `archive` if it is open (its listing and password known).
    static func existing(for archive: URL) -> ArchiveBrowser? {
        browsers[archive.standardizedFileURL.path]
    }

    /// Forgets every archive (listing and password) not among `archives` (paths) — called with
    /// the archives the tabs of all windows show.
    static func keepOnly(_ archives: Set<String>) {
        for (path, browser) in browsers where !archives.contains(path) {
            browser.task?.cancel()
            browsers[path] = nil
        }
    }

    /// The archives shown by `urls` (tabs' URLs), as `keepOnly` takes them.
    nonisolated static func archives(shownBy urls: [URL]) -> Set<String> {
        Set(urls.compactMap { ArchivePlace(url: $0)?.archive.path })
    }

    #if DEBUG
    static var debugOpenArchives: [String] { browsers.keys.sorted() }
    #endif

    // MARK: Which files

    /// A file WinEx can show as a folder: zip, 7z, rar, tar and tar.gz/bz2/xz (not a single
    /// compressed file, not a zip-based document such as .docx, not a folder named "x.zip").
    nonisolated static func canBrowse(_ url: URL) -> Bool {
        guard url.isFileURL, ArchiveFormat.detect(url)?.isBrowsable == true else { return false }
        return (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true
    }

    /// Double-click (or «Открыть») on `url` goes into it, as the setting says.
    nonisolated static func opensAsFolder(_ url: URL, setting: ArchiveDoubleClick) -> Bool {
        setting == .openAsFolder && canBrowse(url)
    }

    static func opensAsFolder(_ url: URL) -> Bool {
        opensAsFolder(url, setting: Settings.archiveDoubleClick)
    }

    // MARK: Reading

    nonisolated static func stamp(of archive: URL) -> Stamp? {
        guard let values = try? archive.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
              FileManager.default.fileExists(atPath: archive.path) else { return nil }
        return Stamp(size: values.fileSize, modified: values.contentModificationDate)
    }

    /// The listing: at once when it's read and the archive hasn't changed since; otherwise read
    /// in the background, asking for the password (a sheet on `window`) when the names are
    /// encrypted, and again while it's wrong.
    func load(in window: NSWindow?, completion: @escaping (Outcome) -> Void) {
        if let index, stamp != nil, stamp == Self.stamp(of: archive) {
            return completion(.loaded(index))
        }
        waiting.append(completion)
        guard task == nil else { return }
        let archive = archive, format = format, engine = engine
        task = Task { [weak self] in
            let stamp = Self.stamp(of: archive)
            let outcome: Outcome
            do {
                guard stamp != nil else { throw ArchiveError.failed(L("Файл «%@» не найден", archive.lastPathComponent)) }
                let result = try await ArchivePassword.retrying(self?.password, ask: { wrong in
                    await ArchivePassword.ask(for: archive, wrong: wrong, in: window)
                }) { password in
                    try await engine.index(archive, format: format, password: password)
                }
                if let result {
                    self?.index = result.value
                    self?.password = result.password
                    self?.stamp = stamp
                    outcome = .loaded(result.value)
                } else {
                    outcome = .cancelled
                }
            } catch {
                self?.index = nil
                self?.stamp = nil
                outcome = .failed(error)
            }
            self?.finish(outcome)
        }
    }

    private func finish(_ outcome: Outcome) {
        task = nil
        let waiting = waiting
        self.waiting = []
        waiting.forEach { $0(outcome) }
    }

    /// Runs `operation` (extracting) with the password given before; asks for one while it's
    /// needed or wrong, and keeps the one that worked. nil when the question was cancelled.
    func withPassword<T>(in window: NSWindow?, _ operation: (String?) async throws -> T) async throws -> T? {
        let archive = archive
        guard let result = try await ArchivePassword.retrying(password, ask: { wrong in
            await ArchivePassword.ask(for: archive, wrong: wrong, in: window)
        }, operation) else { return nil }
        password = result.password
        return result.value
    }

    /// The items of a folder of the archive, as the file list shows them.
    func items(in path: String) -> [FileItem]? {
        index.flatMap { Self.items(in: path, of: $0, archive: archive) }
    }

    /// The items of a folder of `index` (nil when `path` isn't a folder of it).
    static func items(in path: String, of index: ArchiveIndex, archive: URL) -> [FileItem]? {
        guard index.isFolder(path), path.isEmpty || index.entry(at: path) != nil else { return nil }
        return index.items(in: path).map { item(for: $0, in: archive) }
    }

    // MARK: Items

    /// An entry as an item of the list: its name, the icon and kind of its type (no previews:
    /// nothing is extracted to show it), size and date. Its URL is its `ArchivePlace`.
    static func item(for entry: ArchiveEntry, in archive: URL) -> FileItem {
        let type = entry.isFolder ? UTType.folder : (UTType(filenameExtension: (entry.name as NSString).pathExtension) ?? .data)
        return FileItem(virtual: entry.name, url: ArchivePlace(archive: archive, path: entry.path).url,
                        icon: icon(for: type), kind: kind(of: type), isFolder: entry.isFolder,
                        modified: entry.modified, size: entry.isFolder ? nil : Int(clamping: entry.size))
    }

    /// The type's name as Finder gives it («Папка», «Документ PDF»).
    nonisolated static func kind(of type: UTType) -> String {
        type.localizedDescription ?? type.preferredFilenameExtension?.uppercased() ?? ""
    }

    /// One image per type (the views remember an icon's measured shape per image).
    private static var icons: [String: NSImage] = [:]
    private static func icon(for type: UTType) -> NSImage {
        if let known = icons[type.identifier] { return known }
        let icon = NSWorkspace.shared.icon(for: type)
        icons[type.identifier] = icon
        return icon
    }

    // MARK: Commands

    /// The text shown when something would change an opened archive.
    static var readOnlyMessage: String { L("Архив открыт только для чтения — распакуйте его, чтобы изменить") }

    /// Says that an archive can't be changed (a sheet on `window`).
    static func explainReadOnly(in window: NSWindow?) {
        let alert = NSAlert()
        alert.messageText = readOnlyMessage
        if let window, window.isVisible { alert.beginSheetModal(for: window) } else { alert.runModal() }
    }

    /// A file inside the archive was opened (double-click, «Открыть»): extracted into the cache
    /// (read-only: changes wouldn't go back into the archive) and opened in its app; an archive
    /// in the archive opens as a folder in the same tab (from its extracted copy).
    func openFile(at path: String, in window: NSWindow?) {
        Task { @MainActor in
            guard let url = await self.extractToCacheShowingProgress(path, in: window) else { return }
            // (Whatever the double-click setting: extracting into the hidden cache would help nobody)
            if Self.canBrowse(url), let controller = window?.windowController as? ExplorerWindowController {
                controller.navigate(to: ArchivePlace(archive: url).url)
            } else {
                NSWorkspace.shared.open(url)
            }
        }
    }

    /// «Открыть в другой программе…» (a broken or unsupported archive): an app chosen by the user.
    static func openInOtherApp(_ archive: URL) {
        let panel = NSOpenPanel()
        panel.title = L("Выберите программу")
        panel.prompt = L("Открыть")
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let app = panel.url else { return }
        NSWorkspace.shared.open([archive], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }
}

// MARK: - Watching the archive file

/// Calls `onChange` when the archive file is written, replaced, renamed or deleted (a moment
/// later, once a burst of changes has settled).
@MainActor
final class ArchiveFileWatcher {
    let url: URL
    private let onChange: @MainActor () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var scheduled = false

    init(url: URL, onChange: @escaping @MainActor () -> Void) {
        self.url = url
        self.onChange = onChange
        watch()
    }

    private func watch() {
        source?.cancel()
        source = nil
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename, .attrib], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.changed() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
    }

    private func changed() {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.scheduled = false
                // (Saved by replacing it: the new file is the one to watch)
                self.watch()
                self.onChange()
            }
        }
    }

    deinit { source?.cancel() }
}

// MARK: - The cache of this WinEx

extension ArchiveCache {
    /// This WinEx's own part of the cache (`root`/session-<pid>): another WinEx running at the
    /// same time (a scenario's copy) keeps its files while this one quits.
    static let sessionName = "session-\(getpid())"
    static var session: URL { root.appendingPathComponent(sessionName, isDirectory: true) }

    /// Where `path` of `archive` goes in the cache ("" is the archive's folder there; created).
    static func url(of path: String, in archive: URL, root: URL = session) throws -> URL {
        let folder = try folder(for: archive, in: root)
        return path.isEmpty ? folder : folder.appendingPathComponent(path)
    }

    /// An empty folder standing for a folder of the archive (Quick Look shows a folder; nothing
    /// is extracted for it).
    static func folderStandIn(for path: String, in archive: URL, root: URL = session) throws -> URL {
        let url = try folder(for: archive, in: root).appendingPathComponent(".folders", isDirectory: true)
            .appendingPathComponent(path.isEmpty ? archive.lastPathComponent : path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Quitting: everything this WinEx extracted.
    static func removeSession(_ session: URL = session) {
        try? FileManager.default.removeItem(at: session)
    }

    /// At launch: what WinExes no longer running left (a crash, a forced quit), and anything not
    /// in a session's folder (older versions). This WinEx's own folder and those of the WinExes
    /// running now stay.
    static func removeStale(in root: URL = root, own: String = sessionName,
                            isRunning: (pid_t) -> Bool = { kill($0, 0) == 0 || errno == EPERM }) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: root.path) else { return }
        for name in names where name != own {
            if name.hasPrefix("session-"), let pid = pid_t(name.dropFirst("session-".count)), pid > 0, isRunning(pid) { continue }
            try? fm.removeItem(at: root.appendingPathComponent(name))
        }
    }
}

// MARK: - Extracting out of the archive

extension ArchiveBrowser {
    /// `path` (a file) as already extracted into the cache; nil while it isn't.
    func cached(_ path: String) -> URL? {
        guard !path.isEmpty, let url = try? ArchiveCache.url(of: path, in: archive),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// Whether extracting `path` needs a password nobody gave yet.
    func needsPassword(for path: String) -> Bool {
        guard password == nil, let index else { return false }
        return index.entry(at: path)?.isEncrypted == true || index.files(under: path).contains { $0.isEncrypted }
    }

    /// A file of the archive extracted into the cache (at once when it was before). `asking`:
    /// the password is asked when needed (a sheet on `window`); otherwise an encrypted file with
    /// no password known gives nil. nil also when the question was cancelled.
    func extractToCache(_ path: String, in window: NSWindow?, asking: Bool = true) async throws -> URL? {
        if let done = cached(path) { return done }
        if !asking && needsPassword(for: path) { return nil }
        if let running = extracting[path] { return try await running.value }
        let archive = archive, format = format, engine = engine
        let task = Task<URL?, Error> { @MainActor in
            let folder = try ArchiveCache.url(of: "", in: archive)
            let run: (String?) async throws -> URL = { password in
                try await Self.extract(path, of: archive, format: format, intoCache: folder, password: password, engine: engine)
            }
            if asking { return try await self.withPassword(in: window, run) }
            do { return try await run(self.password) } catch ArchiveError.needsPassword { return nil }
        }
        extracting[path] = task
        defer { extracting[path] = nil }
        return try await task.value
    }

    /// Opening a file: extracted into the cache, with the progress window when it's slow; an
    /// error is shown. nil when cancelled or failed.
    func extractToCacheShowingProgress(_ path: String, in window: NSWindow?) async -> URL? {
        if let done = cached(path) { return done }
        let archive = archive, format = format, engine = engine
        let name = (path as NSString).lastPathComponent
        let made = await extractShowingProgress(headline: [(L("Извлечение «%@» из архива", name), nil)], in: window,
                                                failure: L("Не удалось открыть «%@»", name)) { password, progress in
            let folder = try ArchiveCache.url(of: "", in: archive)
            return [try await Self.extract(path, of: archive, format: format, intoCache: folder, password: password, engine: engine, progress: progress)]
        }
        return made?.first
    }

    /// Runs `job` (an extraction, given the password and a progress handler) one at a time per
    /// archive, with the usual progress window when it takes more than a moment (✕ stops it,
    /// leaving nothing); asks for the password while it's needed or wrong. Errors are shown
    /// (`failure` is the alert's title). The items made; nil when cancelled or failed.
    func extractShowingProgress(headline: [(text: String, link: URL?)], in window: NSWindow?, failure: String,
                                _ job: @escaping @Sendable (String?, @escaping @Sendable (ArchiveExtractionProgress) -> Void) async throws -> [URL]) async -> [URL]? {
        let previous = lastExtraction
        let work = Task<[URL]?, Never> { @MainActor in
            await previous?.value
            do {
                let made = try await self.withPassword(in: window) { password -> [URL]? in
                    let relay = ArchiveProgressRelay()
                    let running = Task { try await job(password) { relay.send($0) } }
                    let panel = ArchiveProgress(headline: headline, total: 0) { running.cancel() }
                    relay.panel = panel
                    defer { panel.close() }
                    do {
                        return try await running.value
                    } catch {
                        // ✕ in the progress window: stopped, nothing left, nothing to say
                        if panel.cancelled || error is CancellationError { return nil }
                        throw error
                    }
                }
                return made ?? nil
            } catch {
                Self.showFailure(failure, error, in: window)
                return nil
            }
        }
        lastExtraction = Task { _ = await work.value }
        return await work.value
    }

    private static func showFailure(_ title: String, _ error: Error, in window: NSWindow?) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        if let window, window.isVisible { alert.beginSheetModal(for: window) } else { alert.runModal() }
    }

    // MARK: The extraction itself (no windows)

    /// Extracts `path` (a file or a whole folder) into `folder` (the archive's folder in the
    /// cache), at its path inside the archive; a file is made read-only. Where it is.
    nonisolated static func extract(_ path: String, of archive: URL, format: ArchiveFormat, intoCache folder: URL, password: String?,
                                    engine: ArchiveEngine, progress: (@Sendable (ArchiveExtractionProgress) -> Void)? = nil) async throws -> URL {
        let made = try await engine.extract(archive, format: format, paths: [path], to: folder, password: password, progress: progress)
        let url = made.first ?? folder.appendingPathComponent(path)
        // Opened for reading: changes wouldn't go back into the archive
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true {
            try? FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: url.path)
        }
        return url
    }

    /// Extracts `paths` (files and folders, folders with everything in them) into `folder`, each
    /// under its own name — a free one when it's taken («a (2).txt»). Works in a hidden folder in
    /// `folder` first: failing or cancelled, nothing is left. What was made, in `paths`' order.
    nonisolated static func extractItems(_ paths: [String], of archive: URL, format: ArchiveFormat, into folder: URL, password: String?,
                                         engine: ArchiveEngine, progress: (@Sendable (ArchiveExtractionProgress) -> Void)? = nil) async throws -> [URL] {
        let fm = FileManager.default
        let staging = folder.appendingPathComponent(".winex-extract-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: staging) }
        let extracted = try await engine.extract(archive, format: format, paths: paths, to: staging, password: password, progress: progress)
        try Task.checkCancellation()
        var placed: [URL] = []
        for item in extracted {
            let target = FileOps.newItemURL(named: item.lastPathComponent, in: folder)
            try fm.moveItem(at: item, to: target)
            placed.append(target)
        }
        return placed
    }

    /// Extracts `path` to exactly `target` (a dropped file promise), or to a free name next to it
    /// when something is there already. Nothing is left on failure.
    nonisolated static func extractItem(_ path: String, of archive: URL, format: ArchiveFormat, to target: URL, password: String?,
                                        engine: ArchiveEngine, progress: (@Sendable (ArchiveExtractionProgress) -> Void)? = nil) async throws -> URL {
        let fm = FileManager.default
        let folder = target.deletingLastPathComponent()
        let staging = folder.appendingPathComponent(".winex-extract-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: staging) }
        let extracted = try await engine.extract(archive, format: format, paths: [path], to: staging, password: password, progress: progress)
        try Task.checkCancellation()
        guard let item = extracted.first else { throw ArchiveError.failed(L("В архиве нет «%@»", path)) }
        let place = fm.fileExists(atPath: target.path) ? FileOps.newItemURL(named: target.lastPathComponent, in: folder) : target
        try fm.moveItem(at: item, to: place)
        return place
    }

    // MARK: Copy and paste, drag out

    /// ⌘V of items copied in an archive: extracted into `folder` (progress window, password,
    /// ✕ leaves nothing); ⌘Z removes them.
    static func paste(_ items: ArchiveClipboardItems, into folder: URL, window: NSWindow?) {
        guard let browser = browser(for: items.archive), !items.paths.isEmpty else { return NSSound.beep() }
        let archive = browser.archive, format = browser.format, engine = browser.engine, paths = items.paths
        let headline: [(text: String, link: URL?)] = [(L("Копирование из «%@» в ", archive.lastPathComponent), nil), (folder.displayName, folder)]
        Task { @MainActor in
            let made = await browser.extractShowingProgress(headline: headline, in: window,
                                                            failure: L("Не удалось скопировать из «%@»", archive.lastPathComponent)) { password, progress in
                try await extractItems(paths, of: archive, format: format, into: folder, password: password, engine: engine, progress: progress)
            }
            made?.forEach(FileUndo.recordCreate)
        }
    }

    /// A dropped promise: extracted to `target`. The error for the receiver (nil: done).
    static func fulfil(_ promise: ArchivePromise.Item, to target: URL) async -> Error? {
        guard let browser = browser(for: promise.archive) else { return CocoaError(.fileNoSuchFile) }
        let archive = browser.archive, format = browser.format, engine = browser.engine, path = promise.path
        let folder = target.deletingLastPathComponent()
        let headline: [(text: String, link: URL?)] = [(L("Копирование из «%@» в ", archive.lastPathComponent), nil), (folder.displayName, folder)]
        let made = await browser.extractShowingProgress(headline: headline, in: promise.window,
                                                        failure: L("Не удалось скопировать из «%@»", archive.lastPathComponent)) { password, progress in
            [try await extractItem(path, of: archive, format: format, to: target, password: password, engine: engine, progress: progress)]
        }
        return made == nil ? CocoaError(.userCancelled) : nil
    }

    /// The pasteboard writer of an item of the archive dragged out: a file promise, extracted
    /// where it's dropped (Finder, a WinEx window, the desktop, another app).
    static func dragWriter(for item: FileItem, window: NSWindow?) -> NSPasteboardWriting? {
        guard let place = ArchivePlace(url: item.url), !place.path.isEmpty else { return nil }
        return ArchivePromise.provider(for: place, name: item.name, isFolder: item.isFolder, window: window)
    }
}

/// Hands an extraction's progress (from the tools' threads) to its window.
private final class ArchiveProgressRelay: @unchecked Sendable {
    @MainActor weak var panel: ArchiveProgress?

    func send(_ progress: ArchiveExtractionProgress) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.panel?.update(done: progress.done, total: progress.total, name: (progress.item as NSString).lastPathComponent)
            }
        }
    }
}

// MARK: - Dragging out: file promises

/// Items of an archive dragged out are promised files: extracted only where they're dropped.
final class ArchivePromise: NSObject, NSFilePromiseProviderDelegate {
    static let shared = ArchivePromise()

    /// What a promise stands for.
    final class Item: @unchecked Sendable {
        let archive: URL
        let path: String
        let name: String
        weak var window: NSWindow?

        init(archive: URL, path: String, name: String, window: NSWindow?) {
            self.archive = archive
            self.path = path
            self.name = name
            self.window = window
        }
    }

    @MainActor
    static func provider(for place: ArchivePlace, name: String, isFolder: Bool, window: NSWindow?) -> NSFilePromiseProvider {
        let type = isFolder ? UTType.folder : UTType(filenameExtension: (name as NSString).pathExtension) ?? .data
        let provider = NSFilePromiseProvider(fileType: type.identifier, delegate: shared)
        provider.userInfo = Item(archive: place.archive, path: place.path, name: name, window: window)
        return provider
    }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        (filePromiseProvider.userInfo as? Item)?.name ?? "file"
    }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL,
                             completionHandler: @escaping ((any Error)?) -> Void) {
        guard let item = filePromiseProvider.userInfo as? Item else { return completionHandler(CocoaError(.fileNoSuchFile)) }
        // (Asked on the promise queue; extracting, the password and the progress window are the main thread's)
        let done = UncheckedSendable(completionHandler)
        DispatchQueue.main.async {
            Task { @MainActor in
                done.value(await ArchiveBrowser.fulfil(item, to: url))
            }
        }
    }

    func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue {
        Self.queue
    }

    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        return queue
    }()
}

private struct UncheckedSendable<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

// MARK: - Copy and paste

/// Items copied (⌘C) inside an archive, as the pasteboard keeps them: WinEx's own type (the
/// archive and the items' inner paths), pasted by extracting them; other apps (Finder) get file
/// URLs, extracted into the cache when they ask for them (`ArchiveClipboardFiles`).
struct ArchiveClipboardItems: Equatable, Codable {
    static let type = NSPasteboard.PasteboardType("dev.winex.archive-items")

    var archivePath: String
    var paths: [String]

    var archive: URL { URL(fileURLWithPath: archivePath) }

    init(archive: URL, paths: [String]) {
        archivePath = archive.standardizedFileURL.path
        self.paths = paths
    }

    /// The items of one archive among `urls` (items' URLs: `ArchivePlace`s); nil when there are none.
    init?(urls: [URL]) {
        let places = urls.compactMap(ArchivePlace.init(url:)).filter { !$0.path.isEmpty }
        guard let first = places.first else { return nil }
        self.init(archive: first.archive, paths: places.filter { $0.archive == first.archive }.map(\.path))
    }

    /// Puts them on `pasteboard`: one pasteboard item per item, the first carrying WinEx's type;
    /// each gets its file URL from `provider` when someone asks (nil: no file URLs).
    @MainActor
    func write(to pasteboard: NSPasteboard, provider: ArchiveClipboardFiles?) {
        pasteboard.clearContents()
        let data = (try? JSONEncoder().encode(self)) ?? Data()
        // (Without file URLs, only the first item carries anything)
        let items = (provider == nil ? paths.indices.prefix(1) : paths.indices[...]).map { index -> NSPasteboardItem in
            let item = NSPasteboardItem()
            if index == 0 { item.setData(data, forType: Self.type) }
            if let provider { item.setDataProvider(provider, forTypes: [.fileURL]) }
            return item
        }
        provider?.items = items
        pasteboard.writeObjects(items)
    }

    static func read(from pasteboard: NSPasteboard) -> ArchiveClipboardItems? {
        guard let data = pasteboard.data(forType: type) else { return nil }
        return try? JSONDecoder().decode(ArchiveClipboardItems.self, from: data)
    }

    static func isOn(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.availableType(from: [type]) != nil
    }

    /// The most other apps get as files (extracted when anything asks — not only a paste).
    static let otherAppsLimit: Int64 = 100 * 1024 * 1024

    /// Whether other apps may get them as files: the archive's listing is known, and their
    /// files add up to no more than `otherAppsLimit` (none needing a password not given).
    @MainActor
    var isSmallEnoughForOtherApps: Bool {
        guard let browser = ArchiveBrowser.existing(for: archive), let index = browser.index else { return false }
        return Self.fit(paths, in: index, passwordKnown: browser.password != nil)
    }

    static func fit(_ paths: [String], in index: ArchiveIndex, passwordKnown: Bool, limit: Int64 = otherAppsLimit) -> Bool {
        var total: Int64 = 0
        for path in paths {
            guard index.entry(at: path) != nil else { return false }
            for file in index.files(under: path) {
                if file.isEncrypted, !passwordKnown { return false }
                total += file.size
                if total > limit { return false }
            }
        }
        return true
    }
}

/// Gives other apps (Finder pasting) the copied items as files: all of them extracted the first
/// time one is asked for, into a folder of the cache of their own.
final class ArchiveClipboardFiles: NSObject, NSPasteboardItemDataProvider {
    let copied: ArchiveClipboardItems
    var items: [NSPasteboardItem] = []
    private var extracted: [URL]?
    /// Called when the pasteboard no longer needs it.
    var onFinished: (() -> Void)?

    init(_ copied: ArchiveClipboardItems) {
        self.copied = copied
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        guard type == .fileURL, let index = items.firstIndex(where: { $0 === item }) else { return }
        if extracted == nil { extracted = MainActor.assumeIsolated { extractNow() } }
        guard let extracted, extracted.indices.contains(index) else { return }
        item.setString(extracted[index].absoluteString, forType: .fileURL)
    }

    func pasteboardFinishedWithDataProvider(_ pasteboard: NSPasteboard) {
        onFinished?()
    }

    /// Extracts every copied item (the app pasting waits for it; nothing when a password is
    /// needed and wasn't given in this WinEx).
    @MainActor
    private func extractNow() -> [URL] {
        let archive = copied.archive, paths = copied.paths
        guard let format = ArchiveFormat.detect(archive) else { return [] }
        let browser = ArchiveBrowser.existing(for: archive)
        let password = browser?.password, engine = browser?.engine ?? ArchiveEngine.shared
        guard let folder = try? ArchiveCache.url(of: "", in: archive).appendingPathComponent("clipboard-\(UUID().uuidString)") else { return [] }
        return Self.extractBlocking(paths, of: archive, format: format, into: folder, password: password, engine: engine)
    }

    /// `paths` extracted into `folder` at their inner paths, waiting for it (the pasteboard asks
    /// synchronously). [] on failure.
    static func extractBlocking(_ paths: [String], of archive: URL, format: ArchiveFormat, into folder: URL,
                                password: String?, engine: ArchiveEngine) -> [URL] {
        let result = ResultBox()
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            result.urls = (try? await engine.extract(archive, format: format, paths: paths, to: folder, password: password)) ?? []
            done.signal()
        }
        done.wait()
        return result.urls
    }

    private final class ResultBox: @unchecked Sendable {
        var urls: [URL] = []
    }
}

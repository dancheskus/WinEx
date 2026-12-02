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

    /// A file inside the archive was opened (double-click, «Открыть»). Extracting it to open it
    /// is task 08's: until then nothing happens.
    func openFile(at path: String, in window: NSWindow?) {
        NSSound.beep()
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

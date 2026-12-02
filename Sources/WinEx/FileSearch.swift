import AppKit
import UniformTypeIdentifiers

/// What to look for: words in the name (all of them), optionally in the contents too, in a folder
/// (with its subfolders or not) or on the whole Mac. Stored in a tab as an `x-winex-search://` URL.
/// The text may hold filters (`kind:`, `ext:`, `size:`, `date:`, `created:`, see `SearchSyntax`),
/// kept in it as typed.
struct SearchRequest: Equatable {
    var text: String
    /// The folder the search started in (results are shown for it unless `wholeMac`).
    var folder: URL?
    var wholeMac = false
    var contents = true
    /// In the folder's subfolders too, not only the folder itself (ignored for the whole Mac).
    var subfolders = true

    static let scheme = "x-winex-search"

    var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = "search"
        components.queryItems = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "in", value: folder?.path),
            URLQueryItem(name: "all", value: wholeMac ? "1" : "0"),
            URLQueryItem(name: "content", value: contents ? "1" : "0"),
            URLQueryItem(name: "sub", value: subfolders ? "1" : "0"),
        ]
        return components.url ?? URL(fileURLWithPath: "/")
    }

    init(text: String, folder: URL?, wholeMac: Bool = false, contents: Bool = true, subfolders: Bool = true) {
        self.text = text
        self.folder = folder
        self.wholeMac = wholeMac
        self.contents = contents
        self.subfolders = subfolders
    }

    init?(url: URL) {
        guard url.scheme == Self.scheme, let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        text = value("q") ?? ""
        folder = value("in").map { URL(fileURLWithPath: $0) }
        wholeMac = value("all") == "1"
        contents = value("content") != "0"
        subfolders = value("sub") != "0"
    }

    /// The words and filters of the text (dates relative to now).
    var query: SearchQuery { SearchSyntax.parse(text) }

    /// The words looked for in names (the text without its filters).
    var words: [String] { query.words }

    /// Where Spotlight looks: the folder (with subfolders) or every indexed volume.
    var scope: URL? { wholeMac ? nil : folder }

    /// Only the folder's own items are wanted, not those of its subfolders.
    var folderOnly: URL? { wholeMac || subfolders ? nil : folder }

    /// Very short words on the whole Mac would match most of the disk. Filters alone are a search.
    var isTooShort: Bool {
        let query = query
        return query.filters.isEmpty && query.words.joined(separator: " ").count < (wholeMac ? 2 : 1)
    }

    /// Spotlight: every word in the file name, or (with `contents`) the text inside the file —
    /// and the filters.
    var predicate: NSPredicate { predicate(query) }

    func predicate(_ query: SearchQuery) -> NSPredicate {
        let names = query.words.map { word -> NSPredicate in
            let escaped = word.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "*", with: "\\*").replacingOccurrences(of: "?", with: "\\?")
            return NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemFSNameKey, "*\(escaped)*")
        }
        var parts: [NSPredicate] = []
        if !names.isEmpty {
            let name = SearchSyntax.all(names)
            if contents {
                let content = NSPredicate(format: "kMDItemTextContent CONTAINS[cd] %@", query.words.joined(separator: " "))
                parts.append(NSCompoundPredicate(orPredicateWithSubpredicates: [name, content]))
            } else {
                parts.append(name)
            }
        }
        if let filters = query.filters.predicate { parts.append(filters) }
        // Neither (an empty text): nothing — the caller doesn't search (`isTooShort`)
        return parts.isEmpty ? NSPredicate(format: "%K == %@", NSMetadataItemFSNameKey, "") : SearchSyntax.all(parts)
    }

    /// The same name test for folders Spotlight doesn't index (filters aside).
    func nameMatches(_ name: String) -> Bool { !words.isEmpty && Self.nameMatches(name, words: words) }

    private static func nameMatches(_ name: String, words: [String]) -> Bool {
        words.allSatisfy { name.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// The whole test for a file found by walking a folder Spotlight doesn't index: the name's
    /// words and the filters (`query` parsed once for the whole walk).
    static func matches(_ url: URL, query: SearchQuery) -> Bool {
        guard !query.words.isEmpty || !query.filters.isEmpty else { return false }
        return nameMatches(url.lastPathComponent, words: query.words) && query.filters.matches(url)
    }
}

/// Runs a search and reports results as they come.
///
/// Spotlight does the work: the system keeps its index up to date anyway, so a search costs
/// WinEx nothing while it isn't running — no index of our own, no rescans. Results update live
/// (batched), are capped, and the query stops as soon as nobody shows it. Folders Spotlight
/// doesn't cover (network and some external volumes, excluded folders) get a one-off walk by
/// name at background priority, bounded in size; ⌘R runs it again.
@MainActor
final class FileSearch {
    struct State {
        var results: [URL] = []
        /// Spotlight is still collecting (first results may already be in).
        var gathering = true
        /// Folders are being walked because Spotlight doesn't index them.
        var walking = false
        /// More matches exist than `resultLimit`; the most relevant are shown.
        var truncated = false
    }

    static let resultLimit = 2000
    /// Most entries a fallback walk looks at.
    static let walkLimit = 300_000

    private(set) var state = State()
    var onChange: ((State) -> Void)?

    private let query = NSMetadataQuery()
    private let observers = Observers()
    private let walkScope: URL?
    private let nameMatch: (@Sendable (URL) -> Bool)?
    private var spotlight: [URL] = []
    private var walked: [URL] = []
    private var walk: CancelFlag?
    private var walkedOnce = false
    /// Results only directly in this folder: Spotlight's are filtered, the walk is one level.
    private let folderOnly: URL?
    /// Spotlight isn't asked at all (names in one folder: listing it is quicker and complete).
    private let skipsSpotlight: Bool

    /// Items inside another result are dropped (a shared folder stands for what's in it).
    private let topLevelOnly: Bool
    /// Shown along with what Spotlight finds.
    private let extra: [URL]

    /// `nameMatch` enables the fallback walk of `scope` (name and filter searches only; it's
    /// given each item found). `newestFirst`: the
    /// attribute (a date) to keep the latest matches by when there are too many.
    init(predicate: NSPredicate, scope: URL?, nameMatch: (@Sendable (URL) -> Bool)? = nil,
         newestFirst: String? = nil, topLevelOnly: Bool = false, extra: [URL] = [],
         folderOnly: URL? = nil, skipsSpotlight: Bool = false) {
        query.predicate = predicate
        query.searchScopes = [scope ?? NSMetadataQueryLocalComputerScope]
        // Keep the most relevant (or the latest) matches when there are too many
        query.sortDescriptors = [NSSortDescriptor(key: newestFirst ?? NSMetadataQueryResultContentRelevanceAttribute, ascending: false)]
        self.topLevelOnly = topLevelOnly
        self.extra = extra
        // Live updates at most twice a second (a download or a build can change thousands of files)
        query.notificationBatchingInterval = 0.5
        walkScope = scope
        self.nameMatch = nameMatch
        self.folderOnly = folderOnly?.standardizedFileURL
        self.skipsSpotlight = skipsSpotlight
    }

    convenience init(_ request: SearchRequest) {
        let query = request.query
        let match: @Sendable (URL) -> Bool = { url in SearchRequest.matches(url, query: query) }
        self.init(predicate: request.predicate(query), scope: request.scope, nameMatch: request.scope == nil ? nil : match,
                  folderOnly: request.folderOnly, skipsSpotlight: request.folderOnly != nil && !request.contents)
    }

    /// «Недавние», like Finder's Recents: files in the home folder (iCloud Drive included) opened
    /// in the last 30 days — not folders or apps — newest first.
    static func recents(now: Date = Date()) -> FileSearch {
        let since = now.addingTimeInterval(-30 * 24 * 3600)
        let predicate = NSPredicate(format: "kMDItemLastUsedDate >= %@ AND NOT (kMDItemContentTypeTree == %@) AND NOT (kMDItemContentTypeTree == %@)",
                                    since as NSDate, UTType.folder.identifier, UTType.application.identifier)
        return FileSearch(predicate: predicate, scope: FileManager.default.homeDirectoryForCurrentUser, newestFirst: "kMDItemLastUsedDate")
    }

    /// «Общий доступ», like Finder's Shared: iCloud Drive items shared by you or with you (a shared
    /// folder once, not each file in it) — and, as in Explorer, the folders shared on the network.
    static func shared() -> FileSearch {
        FileSearch(predicate: NSPredicate(format: "%K == 1", "_kMDItemIsShared"),
                   scope: FileManager.default.homeDirectoryForCurrentUser, topLevelOnly: true,
                   extra: FolderSharing.ownShares(FolderSharing.shares()).map { URL(fileURLWithPath: $0.path) })
    }

    func start() {
        for name in [Notification.Name.NSMetadataQueryGatheringProgress, .NSMetadataQueryDidUpdate] {
            observers.add(name, object: query) { [weak self] in self?.collect(finished: false) }
        }
        observers.add(.NSMetadataQueryDidFinishGathering, object: query) { [weak self] in self?.collect(finished: true) }
        if skipsSpotlight {
            state.gathering = false
            startWalk()
            return
        }
        query.start()
        // Volumes Spotlight surely doesn't index (or one folder's names): walk right away, don't wait for an empty answer
        if let walkScope, folderOnly != nil || !Self.isIndexedVolume(walkScope) { startWalk() }
    }

    func stop() {
        query.stop()
        observers.removeAll()
        walk?.cancel()
        walk = nil
    }

    private func collect(finished: Bool) {
        query.disableUpdates()
        let count = min(query.resultCount, Self.resultLimit)
        spotlight = (0..<count).compactMap { index in
            (query.result(at: index) as? NSMetadataItem)?.value(forAttribute: NSMetadataItemPathKey) as? String
        }.map { URL(fileURLWithPath: $0) }
        if let folderOnly {
            spotlight = spotlight.filter { $0.standardizedFileURL.deletingLastPathComponent().path == folderOnly.path }
        }
        state.truncated = query.resultCount > Self.resultLimit
        query.enableUpdates()
        if finished {
            state.gathering = false
            // Nothing from Spotlight in a folder: maybe it isn't indexed — look by name
            if spotlight.isEmpty, walkScope != nil, !walkedOnce { startWalk() }
        }
        publish()
    }

    private func publish() {
        var seen = Set<String>()
        state.results = (extra + spotlight + walked).filter { seen.insert($0.path).inserted }
        if topLevelOnly { state.results = Self.topLevel(state.results) }
        if state.results.count > Self.resultLimit {
            state.results.removeLast(state.results.count - Self.resultLimit)
            state.truncated = true
        }
        onChange?(state)
    }

    /// `urls` without those inside another of them.
    nonisolated static func topLevel(_ urls: [URL]) -> [URL] {
        let folders = Set(urls.map { $0.standardizedFileURL.path })
        return urls.filter { url in
            var parent = url.standardizedFileURL.deletingLastPathComponent()
            while parent.path != "/" {
                if folders.contains(parent.path) { return false }
                parent = parent.deletingLastPathComponent()
            }
            return true
        }
    }

    // MARK: Fallback walk

    private func startWalk() {
        guard let scope = walkScope, let nameMatch, walk == nil else { return }
        walkedOnce = true
        let flag = CancelFlag()
        walk = flag
        state.walking = true
        let showHidden = Settings.showHidden
        let limit = Self.resultLimit, walkLimit = Self.walkLimit, oneLevel = folderOnly != nil
        // Lowest useful priority: the Mac stays responsive, the battery calm
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
            if !showHidden { options.insert(.skipsHiddenFiles) }
            if oneLevel { options.insert(.skipsSubdirectoryDescendants) }
            let enumerator = FileManager.default.enumerator(at: scope, includingPropertiesForKeys: SearchSyntax.Filters.resourceKeys, options: options,
                                                            errorHandler: { _, _ in true })
            var found: [URL] = []
            var looked = 0
            var lastReport = Date()
            func report(done: Bool) {
                let batch = found
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, !flag.isCancelled else { return }
                        self.walked = batch
                        if done {
                            self.state.walking = false
                            self.walk = nil
                        }
                        self.publish()
                    }
                }
            }
            while let url = enumerator?.nextObject() as? URL {
                if flag.isCancelled { return }
                looked += 1
                if nameMatch(url) {
                    found.append(url)
                    if found.count >= limit { break }
                }
                if looked >= walkLimit { break }
                if Date().timeIntervalSince(lastReport) > 0.5 {
                    lastReport = Date()
                    report(done: false)
                }
            }
            report(done: true)
        }
    }

    /// Local, internal volumes are indexed by default; network and removable ones usually aren't.
    private static func isIndexedVolume(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.volumeIsLocalKey, .volumeIsInternalKey])
        return values?.volumeIsLocal != false && values?.volumeIsInternal != false
    }
}

/// A cancellation flag shared with background work.
final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    var isCancelled: Bool { lock.withLock { cancelled } }
    func cancel() { lock.withLock { cancelled = true } }
}

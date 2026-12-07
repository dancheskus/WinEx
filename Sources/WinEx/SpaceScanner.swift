import AppKit
import CoreServices
import UniformTypeIdentifiers

/// One entry of a folder as read by `SpaceListing`.
struct SpaceListingEntry {
    let name: String
    let kind: SpaceNode.Kind
    let isSymlink: Bool
    /// Another volume is mounted here: not entered.
    let isMountPoint: Bool
    let allocated: Int64
    let modified: Double
    let inode: UInt64
    let linkCount: UInt32
}

/// Reads a folder fast with getattrlistbulk: name, type, allocated size, date, inode, link count
/// and whether a volume is mounted on it — one call returns many entries.
enum SpaceListing {
    enum Failure: Error { case denied, gone, other }

    private static let packageLock = NSLock()
    nonisolated(unsafe) private static var packageExtensions: [String: Bool] = ["app": true]

    /// A folder with this extension is a package (an app, a photo library…).
    static func isPackage(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        guard !ext.isEmpty else { return false }
        if let known = packageLock.withLock({ packageExtensions[ext] }) { return known }
        let package = UTType(filenameExtension: ext).map { $0.conforms(to: .package) } ?? false
        packageLock.withLock { packageExtensions[ext] = package }
        return package
    }

    static func list(_ path: String) -> Result<[SpaceListingEntry], Failure> {
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else {
            switch errno {
            case EACCES, EPERM: return .failure(.denied)
            case ENOENT, ENOTDIR: return .failure(.gone)
            default: return .failure(.other)
            }
        }
        defer { close(fd) }
        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | attrgroup_t(ATTR_CMN_NAME) | attrgroup_t(ATTR_CMN_ERROR)
            | attrgroup_t(ATTR_CMN_OBJTYPE) | attrgroup_t(ATTR_CMN_MODTIME) | attrgroup_t(ATTR_CMN_FILEID)
        request.dirattr = attrgroup_t(ATTR_DIR_MOUNTSTATUS)
        request.fileattr = attrgroup_t(ATTR_FILE_LINKCOUNT) | attrgroup_t(ATTR_FILE_ALLOCSIZE)
        let bufferSize = 256 * 1024
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 16)
        defer { buffer.deallocate() }
        var entries: [SpaceListingEntry] = []
        while true {
            let count = getattrlistbulk(fd, &request, buffer, bufferSize, 0)
            if count < 0 {
                if errno == EINTR { continue }
                return entries.isEmpty ? .failure(errno == EACCES || errno == EPERM ? .denied : .other) : .success(entries)
            }
            if count == 0 { break }
            var entryStart = buffer
            for _ in 0..<count {
                let length = Int(entryStart.loadUnaligned(as: UInt32.self))
                defer { entryStart += length }
                var field = entryStart + 4
                let returned = field.loadUnaligned(as: attribute_set_t.self)
                field += MemoryLayout<attribute_set_t>.size
                if returned.commonattr & attrgroup_t(ATTR_CMN_ERROR) != 0 {
                    let error = field.loadUnaligned(as: UInt32.self)
                    field += 4
                    if error != 0 { continue }
                }
                var name = ""
                if returned.commonattr & attrgroup_t(ATTR_CMN_NAME) != 0 {
                    let offset = Int(field.loadUnaligned(as: Int32.self))
                    let chars = (field + offset).assumingMemoryBound(to: CChar.self)
                    name = String(cString: chars)
                    field += MemoryLayout<attrreference_t>.size
                }
                var type: UInt32 = 0
                if returned.commonattr & attrgroup_t(ATTR_CMN_OBJTYPE) != 0 {
                    type = field.loadUnaligned(as: UInt32.self)
                    field += 4
                }
                var modified = 0.0
                if returned.commonattr & attrgroup_t(ATTR_CMN_MODTIME) != 0 {
                    let time = field.loadUnaligned(as: timespec.self)
                    modified = Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
                    field += MemoryLayout<timespec>.size
                }
                var inode: UInt64 = 0
                if returned.commonattr & attrgroup_t(ATTR_CMN_FILEID) != 0 {
                    inode = field.loadUnaligned(as: UInt64.self)
                    field += 8
                }
                var mountPoint = false
                if returned.dirattr & attrgroup_t(ATTR_DIR_MOUNTSTATUS) != 0 {
                    mountPoint = field.loadUnaligned(as: UInt32.self) & UInt32(DIR_MNTSTATUS_MNTPOINT) != 0
                    field += 4
                }
                var links: UInt32 = 1, allocated: Int64 = 0
                if returned.fileattr & attrgroup_t(ATTR_FILE_LINKCOUNT) != 0 {
                    links = field.loadUnaligned(as: UInt32.self)
                    field += 4
                }
                if returned.fileattr & attrgroup_t(ATTR_FILE_ALLOCSIZE) != 0 {
                    allocated = field.loadUnaligned(as: Int64.self)
                    field += 8
                }
                guard !name.isEmpty, name != ".", name != ".." else { continue }
                let isDirectory = type == UInt32(VDIR.rawValue)
                let kind: SpaceNode.Kind = isDirectory ? (isPackage(name) ? .package : .folder) : .file
                entries.append(SpaceListingEntry(name: name, kind: kind, isSymlink: type == UInt32(VLNK.rawValue),
                                                 isMountPoint: mountPoint, allocated: isDirectory ? 0 : allocated,
                                                 modified: modified, inode: inode, linkCount: links))
            }
        }
        return .success(entries)
    }
}

/// A scan of one folder or volume: the tree, how far along it is, and — once done — the folders
/// that change on the disk scanned again (FSEvents), so the picture follows the disk.
/// Kept in memory while WinEx runs (`SpaceScans`); windows listen to `didChange`.
final class SpaceScan: @unchecked Sendable {
    static let didChange = Notification.Name("WinExSpaceScanChanged")

    enum State: Equatable { case scanning, done, stopped, failed(String) }

    let url: URL
    let root: SpaceNode
    /// Guards every node of the tree and the fields below.
    let lock = NSLock()
    private(set) var state: State = .scanning
    private(set) var finished: Date?
    /// Folders that couldn't be read (their paths), kept up to date when a folder is read again.
    private(set) var deniedPaths = Set<String>()
    private(set) var filesSeen = 0
    /// A local volume (watched for changes); network folders are scanned once.
    let isLocal: Bool
    /// The analysed folder is a volume's root: its capacity is shown with the folders.
    let isVolumeRoot: Bool

    private var countedInodes = Set<UInt64>()
    private let queue = OperationQueue()
    private let maintenance = DispatchQueue(label: "winex.space.refresh", qos: .utility)
    private var cancelled = false
    private var pending = 0
    private var stream: FSEventStreamRef?
    private var startEvent = FSEventStreamEventId(kFSEventStreamEventIdSinceNow)
    private var notifyScheduled = false
    /// The root with every symlink resolved, as FSEvents reports it.
    private lazy var realRoot: String = {
        guard let resolved = realpath(url.path, nil) else { return url.path }
        defer { free(resolved) }
        return String(cString: resolved)
    }()

    init(url: URL) {
        let url = url.standardizedFileURL
        self.url = url
        root = SpaceNode(name: url.path, kind: .folder, parent: nil)
        let values = try? url.resourceValues(forKeys: [.volumeIsLocalKey, .isVolumeKey, .contentModificationDateKey])
        isLocal = values?.volumeIsLocal ?? true
        isVolumeRoot = values?.isVolume ?? false
        root.modified = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
        queue.maxConcurrentOperationCount = isLocal ? max(4, ProcessInfo.processInfo.activeProcessorCount) : 4
        queue.qualityOfService = .userInitiated
    }

    deinit { stopWatching() }

    // MARK: Scanning

    func start() {
        startEvent = FSEventsGetCurrentEventId()
        lock.withLock {
            state = .scanning
            pending = 1
        }
        let path = url.path
        if case .failure(let failure) = SpaceListing.list(path), failure != .denied {
            lock.withLock { state = .failed(failure == .gone ? L("Папка не найдена.") : L("Не удалось прочитать папку.")) }
            notify(now: true)
            return
        }
        enqueue(root, path: path)
        notify(now: true)
    }

    func stop() {
        lock.withLock {
            guard state == .scanning else { return }
            cancelled = true
            state = .stopped
            finished = Date()
        }
        queue.cancelAllOperations()
        notify(now: true)
    }

    var isCancelled: Bool { lock.withLock { cancelled } }

    private func enqueue(_ node: SpaceNode, path: String) {
        queue.addOperation { [weak self] in
            guard let self else { return }
            if !self.isCancelled { self.scanFolder(node, path: path) }
            self.folderDone()
        }
    }

    private func folderDone() {
        let last: Bool = lock.withLock {
            pending -= 1
            guard pending == 0, state == .scanning else { return false }
            state = .done
            finished = Date()
            return true
        }
        if last {
            startWatching()
            notify(now: true)
        } else {
            notify(now: false)
        }
    }

    /// Lists one folder, adds its files and subfolders, queues the subfolders.
    private func scanFolder(_ node: SpaceNode, path: String) {
        switch SpaceListing.list(path) {
        case .failure(let failure):
            lock.withLock {
                node.denied = failure == .denied
                if failure == .denied { deniedPaths.insert(path) }
            }
        case .success(let entries):
            var folders: [(SpaceNode, String)] = []
            lock.withLock {
                var size: Int64 = 0, items = 0
                for entry in entries where !entry.isMountPoint {
                    let child = makeNode(entry, parent: node)
                    size += child.size
                    items += 1
                    if child.isContainer, !entry.isSymlink {
                        folders.append((child, path == "/" ? "/" + entry.name : path + "/" + entry.name))
                    } else {
                        filesSeen += 1
                    }
                }
                node.addUpward(size: size, items: items)
                pending += folders.count
            }
            for (folder, folderPath) in folders { enqueue(folder, path: folderPath) }
        }
    }

    /// A node for a listing entry, attached to `parent`. Under the lock.
    private func makeNode(_ entry: SpaceListingEntry, parent: SpaceNode) -> SpaceNode {
        let child = SpaceNode(name: entry.name, kind: entry.isSymlink ? .file : entry.kind, parent: nil)
        child.modified = entry.modified
        if child.kind == .file {
            if entry.linkCount > 1 {
                child.linkedInode = entry.inode
                child.size = countedInodes.insert(entry.inode).inserted ? entry.allocated : 0
            } else {
                child.size = entry.allocated
            }
        }
        parent.adopt(child)
        return child
    }

    /// Scans a folder and everything in it now, on this thread, into a node not yet in the tree.
    private func scanDetached(_ node: SpaceNode, path: String) {
        switch SpaceListing.list(path) {
        case .failure(let failure):
            lock.withLock {
                node.denied = failure == .denied
                if failure == .denied { deniedPaths.insert(path) }
            }
        case .success(let entries):
            for entry in entries where !entry.isMountPoint {
                let child: SpaceNode = lock.withLock { makeNode(entry, parent: node) }
                if child.isContainer, !entry.isSymlink {
                    scanDetached(child, path: path == "/" ? "/" + entry.name : path + "/" + entry.name)
                }
                lock.withLock {
                    node.size += child.size
                    node.items += child.items + 1
                }
            }
        }
    }

    // MARK: Changes

    /// Reads a folder again: its files anew, new subfolders scanned, gone ones dropped; with
    /// `recursive`, every subfolder too. The totals above follow.
    func refresh(path: String, recursive: Bool) {
        let node: SpaceNode? = lock.withLock {
            var path = path
            while true {
                if let node = root.descendant(atPath: path), node.isContainer { return node }
                if path == root.name || path == "/" || path.isEmpty { return nil }
                path = (path as NSString).deletingLastPathComponent
            }
        }
        guard let node else { return }
        let nodePath = lock.withLock { node.path }
        if case .failure(.gone) = SpaceListing.list(nodePath), node !== root {
            lock.withLock { node.detach() }
            return
        }
        // Built aside, then swapped in: the window never sees a half-read folder
        let fresh = SpaceNode(name: node.name, kind: node.kind, parent: nil)
        let old: [String: SpaceNode] = lock.withLock {
            // Read again below: what is still closed comes back into the list
            deniedPaths.remove(nodePath)
            if recursive { deniedPaths = deniedPaths.filter { !$0.hasPrefix(nodePath == "/" ? "/" : nodePath + "/") } }
            for child in node.children where child.linkedInode != 0 && child.size > 0 { countedInodes.remove(child.linkedInode) }
            return Dictionary(node.children.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        }
        switch SpaceListing.list(nodePath) {
        case .failure(let failure):
            lock.withLock {
                fresh.denied = failure == .denied
                if failure == .denied { deniedPaths.insert(nodePath) }
            }
        case .success(let entries):
            for entry in entries where !entry.isMountPoint {
                if !recursive, entry.kind != .file, !entry.isSymlink, let kept = old[entry.name], kept.isContainer {
                    lock.withLock {
                        kept.modified = entry.modified
                        fresh.adopt(kept)
                        fresh.size += kept.size
                        fresh.items += kept.items + 1
                    }
                    continue
                }
                let child: SpaceNode = lock.withLock { makeNode(entry, parent: fresh) }
                if child.isContainer, !entry.isSymlink {
                    scanDetached(child, path: nodePath == "/" ? "/" + entry.name : nodePath + "/" + entry.name)
                }
                lock.withLock {
                    fresh.size += child.size
                    fresh.items += child.items + 1
                }
            }
        }
        lock.withLock {
            let sizeDelta = fresh.size - node.size, itemsDelta = fresh.items - node.items
            for child in fresh.children { child.parent = node }
            node.children = fresh.children
            node.denied = fresh.denied
            node.addUpward(size: sizeDelta, items: itemsDelta)
        }
    }

    /// Items gone from the disk (put in the Trash from the window): out of the tree at once.
    func remove(_ urls: [URL]) {
        lock.withLock {
            for url in urls {
                guard let node = root.descendant(atPath: url.standardizedFileURL.path), node !== root else { continue }
                node.detach()
            }
        }
        notify(now: true)
    }

    // MARK: Watching

    private func startWatching() {
        guard isLocal, stream == nil else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let scan = Unmanaged<SpaceScan>.fromOpaque(info).takeUnretainedValue()
            let list = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            var changes: [(String, Bool)] = []
            for i in 0..<count {
                let flag = Int(flags[i])
                changes.append((list[safe: i] ?? "", flag & kFSEventStreamEventFlagMustScanSubDirs != 0))
            }
            scan.handle(changes)
        }
        guard let stream = FSEventStreamCreate(nil, callback, &context, [url.path] as CFArray, startEvent, 2.0,
                                               FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes)) else { return }
        FSEventStreamSetDispatchQueue(stream, maintenance)
        FSEventStreamStart(stream)
        self.stream = stream
    }

    func stopWatching() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    /// Changed folders from FSEvents (on the maintenance queue): each read again once.
    private func handle(_ changes: [(path: String, recursive: Bool)]) {
        var merged: [String: Bool] = [:]
        for change in changes {
            var path = change.path.hasSuffix("/") && change.path.count > 1 ? String(change.path.dropLast()) : change.path
            // The data volume's own paths, under the root's firmlinks
            if url.path == "/", path.hasPrefix("/System/Volumes/Data/") { path = String(path.dropFirst("/System/Volumes/Data".count)) }
            // Reported by the real path (/private/var/… for /var/…): back under the analysed one
            if realRoot != url.path, path == realRoot || path.hasPrefix(realRoot + "/") { path = url.path + path.dropFirst(realRoot.count) }
            guard path == url.path || path.hasPrefix(url.path == "/" ? "/" : url.path + "/") else { continue }
            merged[path] = (merged[path] ?? false) || change.recursive
        }
        // A folder read recursively covers those inside it
        let deep = merged.filter(\.value).map(\.key)
        for (path, recursive) in merged.sorted(by: { $0.key.count < $1.key.count }) {
            if deep.contains(where: { $0 != path && path.hasPrefix($0 == "/" ? "/" : $0 + "/") }) { continue }
            refresh(path: path, recursive: recursive)
        }
        if !merged.isEmpty { notify(now: true) }
    }

    // MARK: Reading

    /// Tells the windows, at most a few times a second (`now`: at once).
    private func notify(now: Bool) {
        let post = { NotificationCenter.default.post(name: Self.didChange, object: self) }
        if now {
            DispatchQueue.main.async(execute: post)
            return
        }
        let schedule: Bool = lock.withLock {
            guard !notifyScheduled else { return false }
            notifyScheduled = true
            return true
        }
        guard schedule else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            self.lock.withLock { self.notifyScheduled = false }
            post()
        }
    }

    func snapshot(of node: SpaceNode, depth: Int, minSize: Int64 = 0) -> SpaceEntry {
        lock.withLock { SpaceTree.snapshot(node, depth: depth, minSize: minSize) }
    }

    func node(at url: URL) -> SpaceNode? {
        lock.withLock { root.descendant(atPath: url.standardizedFileURL.path) }
    }

    /// The node is still in the tree (not removed since).
    func contains(_ node: SpaceNode) -> Bool { lock.withLock { root.contains(node) } }

    func parent(of node: SpaceNode) -> SpaceNode? { lock.withLock { node.parent } }

    var progress: (state: State, files: Int, bytes: Int64, denied: Int, finished: Date?) {
        lock.withLock { (state, filesSeen, root.size, deniedPaths.count, finished) }
    }

    /// The folders that couldn't be read inside `url` (or `url` itself), sorted.
    func deniedPaths(under url: URL) -> [String] {
        let path = url.standardizedFileURL.path
        let prefix = path == "/" ? "/" : path + "/"
        return lock.withLock { deniedPaths.filter { $0 == path || $0.hasPrefix(prefix) } }.sorted()
    }
}

/// Scans kept while WinEx runs: analysing a folder again — or one inside a scanned folder —
/// shows the result at once.
@MainActor
enum SpaceScans {
    private(set) static var all: [SpaceScan] = []

    /// The scan with `url` (its own, or a finished/running one of a folder it's in).
    static func existing(for url: URL) -> SpaceScan? {
        let path = url.standardizedFileURL.path
        if let own = all.first(where: { $0.url.path == path }) { return own }
        return all.first { scan in
            let base = scan.url.path == "/" ? "/" : scan.url.path + "/"
            guard path.hasPrefix(base), scan.progress.state != .stopped else { return false }
            return scan.node(at: url).map { $0.isContainer } ?? false
        }
    }

    /// A new scan of `url`, replacing an earlier one of the same folder.
    static func start(_ url: URL) -> SpaceScan {
        let path = url.standardizedFileURL.path
        all.removeAll { scan in
            guard scan.url.path == path else { return false }
            scan.stop()
            scan.stopWatching()
            return true
        }
        let scan = SpaceScan(url: url)
        all.append(scan)
        // A whole disk's tree takes memory: only the last few are kept
        while all.count > 4 { discard(all[0]) }
        DispatchQueue.global(qos: .userInitiated).async { scan.start() }
        return scan
    }

    /// Stops a scan and forgets it.
    static func discard(_ scan: SpaceScan) {
        scan.stop()
        scan.stopWatching()
        all.removeAll { $0 === scan }
    }
}

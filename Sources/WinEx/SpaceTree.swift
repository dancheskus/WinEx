import Foundation

/// One item in a space analysis: a folder, a package (an app, a photo library — one piece in the
/// rings, its contents kept for «Показать содержимое») or a file. Sizes are what the item takes
/// on the disk (allocated), with everything inside it.
///
/// Nodes are changed by the scanner's threads and read by the window, always under the owning
/// `SpaceScan`'s lock; `name` and `kind` never change.
final class SpaceNode: @unchecked Sendable {
    enum Kind: UInt8, Sendable { case folder, package, file }

    /// The root's name is its full path.
    let name: String
    let kind: Kind
    weak var parent: SpaceNode?
    /// Bytes on the disk, everything inside included.
    var size: Int64 = 0
    /// Files and folders inside (all levels); 0 for a file.
    var items: Int = 0
    /// Seconds since 1970.
    var modified: Double = 0
    /// A file with more than one hard link: its inode, so it's counted once.
    var linkedInode: UInt64 = 0
    var children: [SpaceNode] = []
    /// The folder couldn't be read (no permission).
    var denied = false

    init(name: String, kind: Kind, parent: SpaceNode?) {
        self.name = name
        self.kind = kind
        self.parent = parent
    }

    var isContainer: Bool { kind != .file }

    /// Full path (walks up: call under the scan's lock, or on a node nobody else changes).
    var path: String {
        guard let parent else { return name }
        let base = parent.path
        return base == "/" ? "/" + name : base + "/" + name
    }

    var url: URL { URL(fileURLWithPath: path, isDirectory: isContainer) }

    /// `node` is this node or inside it.
    func contains(_ node: SpaceNode) -> Bool {
        var current: SpaceNode? = node
        while let c = current {
            if c === self { return true }
            current = c.parent
        }
        return false
    }

    /// Attaches `child` (the caller adds the totals).
    func adopt(_ child: SpaceNode) {
        child.parent = self
        children.append(child)
    }

    /// Takes the node out of its parent, its size and items off every folder above.
    func detach() {
        guard let parent else { return }
        parent.children.removeAll { $0 === self }
        var up: SpaceNode? = parent
        while let a = up {
            a.size -= size
            a.items -= items + 1
            up = a.parent
        }
        self.parent = nil
    }

    /// Adds to this node and every folder above it.
    func addUpward(size: Int64, items: Int) {
        var up: SpaceNode? = self
        while let a = up {
            a.size += size
            a.items += items
            up = a.parent
        }
    }

    /// The node at `path` inside this one (this node is the root: its name is its path).
    func descendant(atPath path: String) -> SpaceNode? {
        let base = name == "/" ? "" : name
        if path == name { return self }
        guard path.hasPrefix(base + "/") else { return nil }
        var node = self
        for component in path.dropFirst(base.count + 1).split(separator: "/") {
            guard let next = node.children.first(where: { $0.name == component }) else { return nil }
            node = next
        }
        return node
    }
}

/// What the window shows of a node at one moment: a copy, safe to keep on the main thread.
struct SpaceEntry {
    /// For «Прочее»: the folder whose small items it gathers.
    let node: SpaceNode
    let name: String
    let kind: SpaceNode.Kind
    let size: Int64
    let items: Int
    let modified: Date
    let denied: Bool
    /// Several small items shown as one («Прочее»).
    let isOther: Bool
    var otherCount = 0
    /// Biggest first.
    var children: [SpaceEntry] = []

    var url: URL { node.url }
    var id: ObjectIdentifier { ObjectIdentifier(node) }

    static func other(of node: SpaceNode, size: Int64, count: Int, items: Int) -> SpaceEntry {
        SpaceEntry(node: node, name: L("Прочее"), kind: .folder, size: size, items: items,
                   modified: .distantPast, denied: false, isOther: true, otherCount: count)
    }
}

enum SpaceTree {
    /// A copy of `node` and `depth` levels below it, biggest first. Items smaller than `minSize`
    /// are gathered into one «Прочее» per folder (the rings can't show them anyway). Call under
    /// the scan's lock.
    static func snapshot(_ node: SpaceNode, depth: Int, minSize: Int64 = 0) -> SpaceEntry {
        let entry0 = SpaceEntry(node: node, name: node.parent == nil ? FileManager.default.displayName(atPath: node.name) : node.name,
                               kind: node.kind, size: node.size, items: node.items,
                               modified: Date(timeIntervalSince1970: node.modified), denied: node.denied, isOther: false)
        var entry = entry0
        guard depth > 0 else { return entry }
        let sorted = node.children.sorted { $0.size > $1.size }
        var small: Int64 = 0, smallCount = 0, smallItems = 0
        for child in sorted {
            if minSize > 0, child.size < minSize {
                small += child.size; smallCount += 1; smallItems += child.items + 1
                continue
            }
            entry.children.append(snapshot(child, depth: depth - 1, minSize: minSize))
        }
        if smallCount > 0 { entry.children.append(.other(of: node, size: small, count: smallCount, items: smallItems)) }
        return entry
    }

    /// The list's rows: the biggest items, then the small ones gathered in «Прочее» (an item under
    /// `fraction` of the total, when there are more than `keepAll` and at least two such).
    static func groupSmall(_ entries: [SpaceEntry], total: Int64, fraction: Double = 0.01, keepAll: Int = 12,
                           atLeast: Int = 8) -> (kept: [SpaceEntry], others: [SpaceEntry]) {
        guard entries.count > keepAll else { return (entries, []) }
        let limit = Int64(Double(max(total, 1)) * fraction)
        var kept: [SpaceEntry] = [], others: [SpaceEntry] = []
        for (i, entry) in entries.enumerated() {
            if i < atLeast || entry.size >= limit { kept.append(entry) } else { others.append(entry) }
        }
        if others.count < 2 { return (kept + others, []) }
        return (kept, others)
    }

    /// Marked items without those inside another marked one (the folder takes them along).
    static func outermost(_ urls: [URL]) -> [URL] {
        let paths = Set(urls.map { $0.standardizedFileURL.path })
        var seen = Set<String>()
        return urls.filter { url in
            let path = url.standardizedFileURL.path
            guard seen.insert(path).inserted else { return false }
            var parent = path
            while parent != "/" && !parent.isEmpty {
                parent = (parent as NSString).deletingLastPathComponent
                if paths.contains(parent) { return false }
            }
            return true
        }
    }
}

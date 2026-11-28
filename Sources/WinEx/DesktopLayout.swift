import AppKit

/// Desktop "View ▸" icon sizes, as in Explorer.
enum DesktopIconSize: Int, CaseIterable {
    case large, medium, small

    var title: String {
        switch self {
        case .large: L("Крупные значки")
        case .medium: L("Обычные значки")
        case .small: L("Мелкие значки")
        }
    }

    var iconSide: CGFloat {
        switch self {
        case .large: 96
        case .medium: 64
        case .small: 40
        }
    }

    /// Grid cell: icon plus a two-line label; the label is as wide as Finder's (116 pt for the
    /// usual 64 pt icons: "TorrServerMacInst" fits on the first line).
    var cellSize: NSSize {
        switch self {
        case .large: NSSize(width: 148, height: 148)
        case .medium: NSSize(width: 120, height: 114)
        case .small: NSSize(width: 100, height: 88)
        }
    }
}

/// Desktop "Sort by ▸" keys.
enum DesktopSortKey: String, CaseIterable {
    case name, size, type, date

    var title: String {
        switch self {
        case .name: L("Имя")
        case .size: L("Размер")
        case .type: L("Тип элемента")
        case .date: L("Дата изменения")
        }
    }
}

/// Icon positions and view options of the WinEx desktop, persisted in user defaults.
/// A position is the icon center as fractions of its monitor (y from the top), so it survives
/// resolution changes — the same convention Finder uses — plus the monitor it's on.
@MainActor
final class DesktopLayout {
    private struct Stored: Codable {
        var positions: [String: [Double]] = [:]
        var iconSize = DesktopIconSize.medium.rawValue
        var autoArrange = false
        var alignToGrid = true
        var showIcons = true
        var sortKey = DesktopSortKey.name.rawValue
        var importedFromFinder = false
        /// File name → display UUID of the monitor it's on (none: the main monitor).
        var screens: [String: String]?
        /// Fences (areas grouping icons), on all monitors.
        var fences: [DesktopFence]?
        /// Display UUID → the monitor's size (points) when it was last connected: what its icons'
        /// and fences' places were set on.
        var screenSizes: [String: [Double]]?
    }

    /// Where an icon is: center as fractions of the monitor, and the monitor (nil: the main one).
    struct Place: Equatable {
        var point: CGPoint
        var screenID: String?
    }

    /// A connected monitor, main first: its display UUID and size.
    struct Screen {
        var id: String
        var size: CGSize
    }

    private static let defaultsKey = "desktopLayout"
    private var stored: Stored

    init(desktop: URL, screens: [Screen]) {
        if let data = AppDefaults.store.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode(Stored.self, from: data) {
            stored = decoded
        } else {
            stored = Stored()
        }
        // (An arrangement saved before icons followed their fences: put right)
        keepMembersWithTheirFences()
        if !stored.importedFromFinder {
            // First run (or after a reset): take the arrangement and view options the user has in Finder
            var screenIDs: [String: String] = [:]
            for (name, place) in FinderDesktopLayout.iconPlaces(in: desktop, screenSizes: screens.map(\.size)) {
                stored.positions[name] = [place.point.x, place.point.y]
                // Finder numbers monitors in the system's order, main first
                if place.screen > 0, screens.indices.contains(place.screen) { screenIDs[name] = screens[place.screen].id }
            }
            stored.screens = screenIDs
            let options = FinderDesktopLayout.viewOptions(
                UserDefaults(suiteName: "com.apple.finder")?.dictionary(forKey: "DesktopViewSettings"))
            stored.iconSize = options.iconSize.rawValue
            stored.alignToGrid = options.alignToGrid
            stored.autoArrange = options.autoArrange
            stored.sortKey = options.sortKey.rawValue
            stored.importedFromFinder = true
            save()
        }
    }

    // MARK: Monitors

    /// An icon in a fence lives on the fence's monitor: when a fence moved to another monitor (by
    /// hand, or with the arrangement it was shown in), its icons go along — otherwise they'd show up
    /// loose on their old monitor, away from their fence.
    private func keepMembersWithTheirFences() {
        for fence in stored.fences ?? [] {
            let size = size(ofScreen: fence.screenID)
            for name in fence.members where stored.positions[name] != nil && stored.screens?[name] != fence.screenID {
                stored.screens = stored.screens ?? [:]
                stored.screens?[name] = fence.screenID
                if let size, size.width > 0, size.height > 0 {
                    stored.positions[name] = [fence.frame.midX / size.width, fence.frame.midY / size.height]
                }
            }
        }
    }

    /// The size of a monitor when it was last connected; one WinEx never saw (a laptop's screen
    /// while it's closed): what macOS remembers of it. Nil: nobody knows.
    func size(ofScreen id: String) -> CGSize? {
        guard let value = stored.screenSizes?[id], value.count == 2 else { return id.isEmpty ? nil : SystemDisplays.size(of: id) }
        return CGSize(width: value[0], height: value[1])
    }

    /// The connected monitors (`main` first): a monitor now of another size (another resolution)
    /// gets its icons and fences moved the way they were set up (see `ScreenAnchoring`); every
    /// size is remembered, so the places of a monitor that goes away can be shown elsewhere.
    func noteScreens(_ screens: [Screen]) {
        guard let main = screens.first else { return }
        var changed = false
        if stored.screenSizes == nil {
            // First time: icons still "on the main monitor" (Finder's) belong to the main one now
            stored.screenSizes = [:]
            var ids = stored.screens ?? [:]
            for name in stored.positions.keys where ids[name] == nil { ids[name] = main.id }
            stored.screens = ids
            changed = true
        }
        // A monitor seen for the first time: the size its places are measured on. One at another
        // size than that (another resolution — even for a moment, as while waking up) keeps its
        // stored places: they're shown adapted (see `DesktopView`), and taken as they're shown only
        // when something is changed there
        for screen in screens where !screen.id.isEmpty && recordedSize(ofScreen: screen.id) == nil {
            stored.screenSizes?[screen.id] = [screen.size.width, screen.size.height]
            changed = true
        }
        if changed { save() }
    }

    /// The size a monitor's stored places are measured on (nil: none recorded).
    func recordedSize(ofScreen id: String) -> CGSize? {
        guard let value = stored.screenSizes?[id], value.count == 2 else { return nil }
        return CGSize(width: value[0], height: value[1])
    }

    /// The monitor's places are measured on `size` from now on (they were all just stored so).
    func setRecordedSize(_ size: CGSize, ofScreen id: String) {
        stored.screenSizes = stored.screenSizes ?? [:]
        stored.screenSizes?[id] = [size.width, size.height]
    }

    #if DEBUG
    func debugSetSize(ofScreen id: String, _ size: CGSize?) {
        stored.screenSizes = stored.screenSizes ?? [:]
        stored.screenSizes?[id] = size.map { [$0.width, $0.height] }
    }
    #endif

    /// An icon's room (its cell) around its centre, for grouping.
    static func cell(around center: CGPoint) -> CGRect {
        CGRect(x: center.x - 50, y: center.y - 50, width: 100, height: 100)
    }

    /// Forgets everything WinEx changed on the desktop; the next `DesktopLayout` takes Finder's again.
    static func forget() {
        AppDefaults.store.removeObject(forKey: defaultsKey)
    }

    var iconSize: DesktopIconSize {
        get { DesktopIconSize(rawValue: stored.iconSize) ?? .medium }
        set { stored.iconSize = newValue.rawValue; save() }
    }

    var autoArrange: Bool {
        get { stored.autoArrange }
        set { stored.autoArrange = newValue; save() }
    }

    var alignToGrid: Bool {
        get { stored.alignToGrid }
        set { stored.alignToGrid = newValue; save() }
    }

    var showIcons: Bool {
        get { stored.showIcons }
        set { stored.showIcons = newValue; save() }
    }

    var sortKey: DesktopSortKey {
        get { DesktopSortKey(rawValue: stored.sortKey) ?? .name }
        set { stored.sortKey = newValue.rawValue; save() }
    }

    var fences: [DesktopFence] {
        get { stored.fences ?? [] }
        set { stored.fences = newValue; save() }
    }

    /// Updates (or adds) one fence; `save: false` while it's being dragged.
    func setFence(_ fence: DesktopFence, save shouldSave: Bool = true) {
        var list = stored.fences ?? []
        if let index = list.firstIndex(where: { $0.id == fence.id }) { list[index] = fence } else { list.append(fence) }
        stored.fences = list
        if shouldSave { save() }
    }

    func place(for name: String) -> Place? {
        guard let value = stored.positions[name], value.count == 2 else { return nil }
        return Place(point: CGPoint(x: value[0], y: value[1]), screenID: stored.screens?[name])
    }

    /// Call `save()` after a batch of updates.
    func setPlace(_ place: Place, for name: String) {
        stored.positions[name] = [place.point.x, place.point.y]
        stored.screens = stored.screens ?? [:]
        stored.screens?[name] = place.screenID
    }

    #if DEBUG
    /// As if the file were new (never placed).
    func debugForgetPlace(of name: String) {
        stored.positions[name] = nil
        stored.screens?[name] = nil
    }
    #endif

    func renamePosition(from oldName: String, to newName: String) {
        renamePositions([oldName: newName])
    }

    /// Several renamed at once (old name → new): all moved together, so swapped names keep theirs.
    func renamePositions(_ renames: [String: String]) {
        guard !renames.isEmpty else { return }
        stored.fences = stored.fences?.map { fence in
            var fence = fence
            fence.members = fence.members.map { renames[$0] ?? $0 }
            return fence
        }
        stored.positions = Dictionary(stored.positions.map { (renames[$0.key] ?? $0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
        stored.screens = stored.screens.map { screens in
            Dictionary(screens.map { (renames[$0.key] ?? $0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
        }
        save()
    }

    /// Forgets positions of files that are gone.
    /// Files on their way to the desktop (dropped from another folder: copied or moved by a file
    /// operation that takes a moment): their places and fences are kept though they aren't there
    /// yet — until they arrive, for five minutes at most (a copy cancelled).
    private var expected: [String: Date] = [:]

    func expect(_ names: [String]) {
        let until = Date().addingTimeInterval(300)
        for name in names { expected[name] = until }
    }

    /// Files that left the desktop (moved into a folder, to the Trash…): where they were and in
    /// which fence, at which place in it — so one coming back (⌘Z, «Вернуть») takes its place
    /// again, in its fence, as in Finder. Kept while WinEx runs, as the undo history is.
    private struct Departed {
        var position: [Double]?
        var screen: String?
        var fence: String?
        var index: Int
        var left: Date
    }
    private var departed: [String: Departed] = [:]

    func prune(keeping present: Set<String>) {
        let now = Date()
        expected = expected.filter { $0.value > now && !present.contains($0.key) }
        let names = present.union(expected.keys)
        let before = stored.positions.count
        let fencesBefore = stored.fences
        // Back again: its place and fence as they were (the fence still there, the place not taken
        // by something stored meanwhile)
        for name in present where stored.positions[name] == nil {
            guard let was = departed.removeValue(forKey: name) else { continue }
            stored.positions[name] = was.position
            if let screen = was.screen { stored.screens = stored.screens ?? [:]; stored.screens?[name] = screen }
            if let id = was.fence, let n = stored.fences?.firstIndex(where: { $0.id == id }), stored.fences?[n].members.contains(name) == false {
                let members = stored.fences?[n].members ?? []
                stored.fences?[n].members.insert(name, at: min(was.index, members.count))
            }
        }
        // Gone: remembered before being forgotten
        for name in Set(stored.positions.keys).union((stored.fences ?? []).flatMap(\.members)) where !names.contains(name) {
            let fence = stored.fences?.first { $0.members.contains(name) }
            departed[name] = Departed(position: stored.positions[name], screen: stored.screens?[name], fence: fence?.id,
                                      index: fence?.members.firstIndex(of: name) ?? 0, left: now)
        }
        if departed.count > 500 {
            for (name, _) in departed.sorted(by: { $0.value.left < $1.value.left }).prefix(departed.count - 500) { departed[name] = nil }
        }
        stored.positions = stored.positions.filter { names.contains($0.key) }
        stored.screens = stored.screens?.filter { names.contains($0.key) }
        stored.fences = stored.fences?.map { fence in
            var fence = fence
            fence.members = fence.members.filter(names.contains)
            return fence
        }
        if stored.positions.count != before || stored.fences != fencesBefore { save() }
    }

    func save() {
        keepMembersWithTheirFences()
        if let data = try? JSONEncoder().encode(stored) {
            AppDefaults.store.set(data, forKey: Self.defaultsKey)
        }
    }
}

/// Reads Finder's desktop icon positions from `~/Desktop/.DS_Store`.
///
/// The file is a B-tree of records (name, 4-char structure id, typed value). Desktop positions
/// live in `dilc` blobs (32 bytes, big-endian) describing the icon center:
///  - bytes 0…3: the monitor (0 main, 1 the next one…);
///  - bytes 4…5: anchor — 0 screen center, 1 top-right, 2 bottom-right, 3 bottom-left, 4 top-left;
///  - bytes 8…15: Int32 x, y offset in points from the anchor (y grows downwards);
///  - bytes 16…23: the same point as fractions of the screen × 100 000 (can be stale, used as a fallback).
enum FinderDesktopLayout {
    struct ViewOptions: Equatable {
        var iconSize = DesktopIconSize.medium
        var alignToGrid = true
        var autoArrange = false
        var sortKey = DesktopSortKey.name
    }

    /// Finder's desktop "Show View Options" (`com.apple.finder` → `DesktopViewSettings`):
    /// icon size in points and "Sort by" (none / snap to grid / name / kind / date / size).
    static func viewOptions(_ settings: [String: Any]?) -> ViewOptions {
        var options = ViewOptions()
        guard let icon = settings?["IconViewSettings"] as? [String: Any] else { return options }
        if let size = (icon["iconSize"] as? NSNumber)?.doubleValue {
            options.iconSize = DesktopIconSize.allCases.min { abs($0.iconSide - size) < abs($1.iconSide - size) } ?? .medium
        }
        switch icon["arrangeBy"] as? String {
        case "none": options.alignToGrid = false
        case "name": options.autoArrange = true; options.sortKey = .name
        case "kind": options.autoArrange = true; options.sortKey = .type
        case "dateModified", "dateCreated", "dateAdded", "dateLastOpened": options.autoArrange = true; options.sortKey = .date
        case "size": options.autoArrange = true; options.sortKey = .size
        default: break  // "grid", tags: kept where they are, snapped to the grid
        }
        return options
    }


    /// Icon centers as fractions of their monitor (y from the top) and the monitor's number
    /// (0 is the main one). `screenSizes` are the connected monitors in the system's order.
    static func iconPlaces(in desktop: URL, screenSizes: [CGSize]) -> [String: (screen: Int, point: CGPoint)] {
        guard let data = try? Data(contentsOf: desktop.appendingPathComponent(".DS_Store")),
              let main = screenSizes.first, main.width > 0, main.height > 0 else { return [:] }
        var result: [String: (screen: Int, point: CGPoint)] = [:]
        try? DSStore(bytes: [UInt8](data)).forEachRecord { name, structure, value in
            guard structure == "dilc", value.count >= 24 else { return }
            let screen = Int(DSStore.u32(value, 0))
            let anchor = Int(DSStore.u32(value, 4) >> 16)
            let dx = Double(Int32(bitPattern: DSStore.u32(value, 8)))
            let dy = Double(Int32(bitPattern: DSStore.u32(value, 12)))
            // Offsets are measured on the icon's own monitor; one that isn't connected: fractions only
            let size = screenSizes.indices.contains(screen) ? screenSizes[screen] : nil
            let (w, h) = (Double(size?.width ?? 0), Double(size?.height ?? 0))
            var origin: (Double, Double)? = switch anchor {
            case 0: (w / 2, h / 2)
            case 1: (w, 0)
            case 2: (w, h)
            case 3: (0, h)
            case 4: (0, 0)
            default: nil
            }
            if w <= 0 || h <= 0 { origin = nil }
            var point: CGPoint
            if let origin {
                point = CGPoint(x: (origin.0 + dx) / w, y: (origin.1 + dy) / h)
            } else {
                point = CGPoint(x: Double(Int32(bitPattern: DSStore.u32(value, 16))) / 100_000,
                                y: Double(Int32(bitPattern: DSStore.u32(value, 20))) / 100_000)
            }
            guard (0...1).contains(point.x), (0...1).contains(point.y) else { return }
            result[name] = (screen, point)
        }
        return result
    }

    struct DSStore {
        struct Malformed: Error {}
        let bytes: [UInt8]

        static func u32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
            (UInt32(bytes[offset]) << 24) | (UInt32(bytes[offset + 1]) << 16) | (UInt32(bytes[offset + 2]) << 8) | UInt32(bytes[offset + 3])
        }

        private func u32(_ offset: Int) throws -> Int {
            guard offset >= 0, offset + 4 <= bytes.count else { throw Malformed() }
            return Int(Self.u32(bytes, offset))
        }

        private func slice(_ offset: Int, _ length: Int) throws -> [UInt8] {
            guard offset >= 0, length >= 0, offset + length <= bytes.count else { throw Malformed() }
            return Array(bytes[offset..<offset + length])
        }

        /// Calls `body` for blob records and `strings` for Unicode string records (name, structure id, value).
        func forEachRecord(_ body: (String, String, [UInt8]) -> Void,
                           strings: ((String, String, String) -> Void)? = nil) throws {
            // Header: 00 00 00 01 'Bud1' rootOffset rootSize …  (offsets are relative to byte 4)
            guard bytes.count > 36, try slice(4, 4) == Array("Bud1".utf8) else { throw Malformed() }
            var cursor = try u32(8) + 4
            let blockCount = try u32(cursor)
            cursor += 8
            var addresses: [Int] = []
            for i in 0..<blockCount { addresses.append(try u32(cursor + 4 * i)) }
            cursor += 4 * ((blockCount + 255) / 256 * 256)

            // Table of contents: name → block id; "DSDB" is the tree header
            var toc: [String: Int] = [:]
            let tocCount = try u32(cursor)
            cursor += 4
            for _ in 0..<tocCount {
                let length = Int(try slice(cursor, 1)[0])
                let name = String(decoding: try slice(cursor + 1, length), as: UTF8.self)
                toc[name] = try u32(cursor + 1 + length)
                cursor += 1 + length + 4
            }

            func blockOffset(_ id: Int) throws -> Int {
                guard addresses.indices.contains(id) else { throw Malformed() }
                return (addresses[id] & ~0x1f) + 4
            }

            guard let master = toc["DSDB"] else { throw Malformed() }
            let root = try u32(try blockOffset(master))

            func readRecord(_ start: Int) throws -> Int {
                var offset = start
                let nameLength = try u32(offset)
                let raw = try slice(offset + 4, nameLength * 2)
                let name = String(decoding: stride(from: 0, to: raw.count, by: 2).map {
                    UInt16(raw[$0]) << 8 | UInt16(raw[$0 + 1])
                }, as: UTF16.self)
                offset += 4 + nameLength * 2
                let structure = String(decoding: try slice(offset, 4), as: UTF8.self)
                let type = String(decoding: try slice(offset + 4, 4), as: UTF8.self)
                offset += 8
                switch type {
                case "long", "shor", "type": offset += 4
                case "bool": offset += 1
                case "comp", "dutc": offset += 8
                case "blob":
                    let length = try u32(offset)
                    body(name, structure, try slice(offset + 4, length))
                    offset += 4 + length
                case "ustr":
                    let length = try u32(offset)
                    if let strings {
                        let raw = try slice(offset + 4, length * 2)
                        strings(name, structure, String(decoding: stride(from: 0, to: raw.count, by: 2).map {
                            UInt16(raw[$0]) << 8 | UInt16(raw[$0 + 1])
                        }, as: UTF16.self))
                    }
                    offset += 4 + length * 2
                default: throw Malformed()
                }
                return offset
            }

            func readNode(_ id: Int, depth: Int) throws {
                guard depth < 32 else { throw Malformed() }
                var offset = try blockOffset(id)
                let rightmost = try u32(offset)
                let count = try u32(offset + 4)
                offset += 8
                for _ in 0..<count {
                    if rightmost != 0 {
                        try readNode(try u32(offset), depth: depth + 1)
                        offset += 4
                    }
                    offset = try readRecord(offset)
                }
                if rightmost != 0 { try readNode(rightmost, depth: depth + 1) }
            }

            try readNode(root, depth: 0)
        }
    }
}

/// Desktop icon labels the way Finder draws them: at most two lines; the first breaks after a word
/// (inside a word if one doesn't fit), the second is shortened in the middle so the end of the
/// name — the extension — stays visible: "Снимок экрана —" / "2026-0…9.44.png".
enum DesktopLabel {
    static func lines(_ text: NSAttributedString, width: CGFloat) -> [NSAttributedString] {
        guard text.length > 0, text.size().width > width else { return [text] }
        let typesetter = CTTypesetterCreateWithAttributedString(text)
        var count = CTTypesetterSuggestLineBreak(typesetter, 0, Double(width))
        if count <= 0 { count = CTTypesetterSuggestClusterBreak(typesetter, 0, Double(width)) }
        count = min(max(count, 1), text.length)
        let first = trimmed(text.attributedSubstring(from: NSRange(location: 0, length: count)))
        let rest = trimmed(text.attributedSubstring(from: NSRange(location: count, length: text.length - count)))
        return rest.length > 0 ? [first, middleTruncating(rest)] : [first]
    }

    /// Drawn in a one-line rect, the text loses its middle instead of spilling over.
    private static func middleTruncating(_ text: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: text)
        let paragraph = ((text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?
            .mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        result.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: result.length))
        return result
    }

    private static func trimmed(_ text: NSAttributedString) -> NSAttributedString {
        let string = text.string as NSString
        var start = 0, end = string.length
        while start < end, CharacterSet.whitespaces.contains(UnicodeScalar(string.character(at: start)) ?? " ") { start += 1 }
        while end > start, CharacterSet.whitespaces.contains(UnicodeScalar(string.character(at: end - 1)) ?? " ") { end -= 1 }
        return text.attributedSubstring(from: NSRange(location: start, length: end - start))
    }
}

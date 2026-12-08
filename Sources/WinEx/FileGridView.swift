import AppKit

/// Folder view styles, in the same order as Explorer's "View" menu.
enum ViewMode: Int, CaseIterable {
    case extraLargeIcons, largeIcons, mediumIcons, smallIcons, list, details, tiles

    var title: String {
        switch self {
        case .extraLargeIcons: L("Огромные значки")
        case .largeIcons: L("Крупные значки")
        case .mediumIcons: L("Обычные значки")
        case .smallIcons: L("Мелкие значки")
        case .list: L("Список")
        case .details: L("Таблица")
        case .tiles: L("Плитка")
        }
    }

    var symbol: String {
        switch self {
        case .extraLargeIcons: "square.grid.2x2.fill"
        case .largeIcons: "square.grid.2x2"
        case .mediumIcons: "square.grid.3x3"
        case .smallIcons: "square.grid.4x3.fill"
        case .list: "list.bullet"
        case .details: "list.bullet.rectangle"
        case .tiles: "rectangle.grid.1x2"
        }
    }

    /// Ctrl+wheel order in Explorer: from the densest view to the biggest icons.
    static let zoomOrder: [ViewMode] = [.details, .list, .smallIcons, .mediumIcons, .largeIcons, .extraLargeIcons]

    /// View for folders that have none of their own ("Apply to all folders" sets it).
    static var saved: ViewMode {
        get {
            // Once: "Обычные значки" became the default everywhere (earlier choices were "Крупные")
            if AppDefaults.store.object(forKey: "viewModeDefaults2") == nil {
                AppDefaults.store.set(true, forKey: "viewModeDefaults2")
                AppDefaults.store.set(ViewMode.mediumIcons.rawValue, forKey: "viewMode")
                AppDefaults.store.removeObject(forKey: folderModesKey)
            }
            return ViewMode(rawValue: AppDefaults.store.object(forKey: "viewMode") as? Int ?? -1) ?? .mediumIcons
        }
        set { AppDefaults.store.set(newValue.rawValue, forKey: "viewMode") }
    }

    private static let folderModesKey = "folderViewModes"
    static let maxRememberedFolders = 1000

    /// The view remembered for `folder`, like Explorer does per folder.
    static func forFolder(_ folder: URL) -> ViewMode {
        let modes = AppDefaults.store.dictionary(forKey: folderModesKey) as? [String: Int] ?? [:]
        if let own = modes[folder.standardizedFileURL.path].flatMap(ViewMode.init(rawValue:)) { return own }
        // A mounted disk image (an installer's window) opens with icons, whatever the default — as in Finder
        return DiskImageVolumes.isRoot(folder) ? .largeIcons : saved
    }


    static func remember(_ mode: ViewMode, forFolder folder: URL) {
        var modes = AppDefaults.store.dictionary(forKey: folderModesKey) as? [String: Int] ?? [:]
        modes[folder.standardizedFileURL.path] = mode == saved && !DiskImageVolumes.isRoot(folder) ? nil : mode.rawValue
        if modes.count > maxRememberedFolders {
            // Forget folders that are gone first, then any others
            modes = modes.filter { FileManager.default.fileExists(atPath: $0.key) }
            while modes.count > maxRememberedFolders, let key = modes.keys.first(where: { $0 != folder.standardizedFileURL.path }) {
                modes[key] = nil
            }
        }
        AppDefaults.store.set(modes, forKey: folderModesKey)
    }

    /// "Apply to all folders": `mode` becomes the default and per-folder choices are forgotten.
    /// The view (and, from a folder's «Применить ко всем папкам», its item info) for every folder.
    static func applyToAllFolders(_ mode: ViewMode, itemInfo: Bool? = nil) {
        saved = mode
        AppDefaults.store.removeObject(forKey: folderModesKey)
        if let itemInfo {
            AppDefaults.store.removeObject(forKey: itemInfoKey)
            Settings.showItemInfo = itemInfo
        }
        NotificationCenter.default.post(name: .folderViewDefaultsChanged, object: nil)
    }

    // MARK: Sorting — each folder's own, as in Finder

    private static let sortKey = "folderSortOrders"

    /// How `folder` is sorted: its own choice, else by name, A to Z, folders among the files.
    static func sortOrder(for folder: URL) -> FileItem.SortOrder {
        let orders = AppDefaults.store.dictionary(forKey: sortKey) as? [String: String] ?? [:]
        guard let saved = orders[folder.standardizedFileURL.path] else { return FileItem.SortOrder(key: "name", ascending: true) }
        // "key|ascending", "key|ascending|foldersOnTop" or "key|ascending|foldersOnTop|group"
        let parts = saved.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        return FileItem.SortOrder(key: parts.first ?? "name", ascending: parts.count < 2 || parts[1] != "0",
                                  foldersOnTop: parts.count > 2 && parts[2] == "1", group: parts.count > 3 ? parts[3] : "")
    }

    static func rememberSortOrder(_ order: FileItem.SortOrder, for folder: URL) {
        var orders = AppDefaults.store.dictionary(forKey: sortKey) as? [String: String] ?? [:]
        orders[folder.standardizedFileURL.path] = order == FileItem.SortOrder(key: "name", ascending: true) ? nil
            : "\(order.key)|\(order.ascending ? 1 : 0)|\(order.foldersOnTop ? 1 : 0)|\(order.group)"
        if orders.count > maxRememberedFolders {
            orders = orders.filter { FileManager.default.fileExists(atPath: $0.key) }
            while orders.count > maxRememberedFolders, let other = orders.keys.first(where: { $0 != folder.standardizedFileURL.path }) {
                orders[other] = nil
            }
        }
        AppDefaults.store.set(orders, forKey: sortKey)
    }

    // MARK: «Показывать свойства» — Finder's «Show item info», a folder's own view option

    private static let itemInfoKey = "folderItemInfo"

    /// Whether `folder` shows item info under its names (its own choice, else the default).
    static func showsItemInfo(in folder: URL) -> Bool {
        let choices = AppDefaults.store.dictionary(forKey: itemInfoKey) as? [String: Bool] ?? [:]
        return choices[folder.standardizedFileURL.path] ?? Settings.showItemInfo
    }

    static func setShowsItemInfo(_ on: Bool, in folder: URL) {
        var choices = AppDefaults.store.dictionary(forKey: itemInfoKey) as? [String: Bool] ?? [:]
        choices[folder.standardizedFileURL.path] = on == Settings.showItemInfo ? nil : on
        AppDefaults.store.set(choices, forKey: itemInfoKey)
        NotificationCenter.default.post(name: .itemInfoChanged, object: nil)
    }

    var iconSize: CGFloat {
        switch self {
        case .extraLargeIcons: 192
        case .largeIcons: 96
        case .mediumIcons: 64   // Finder's default icon size
        case .tiles: 48
        case .smallIcons, .list, .details: 16
        }
    }

    var itemSize: NSSize {
        switch self {
        // Finder's grid: 112 pt apart both ways for 64 pt icons (the spacing between items is 0)
        case .extraLargeIcons: NSSize(width: 234, height: 264)
        case .largeIcons: NSSize(width: 142, height: 160)
        case .mediumIcons: NSSize(width: 112, height: 112)
        case .smallIcons: NSSize(width: 220, height: 22)
        case .list: NSSize(width: 240, height: 22)
        case .tiles: NSSize(width: 280, height: 64)
        case .details: .zero
        }
    }

    /// Icon to the left of the text rather than above it.
    var isHorizontalItem: Bool { self == .smallIcons || self == .list || self == .tiles }

    /// "List" fills columns top to bottom and scrolls sideways, like in Explorer.
    var scrollsHorizontally: Bool { self == .list }

    /// Previews from "Обычные значки" up, like Explorer (tiny list/detail icons stay icons).
    var usesThumbnails: Bool { iconSize >= 32 }
}

/// Turns ⌘+scroll and pinch into zoom steps (Explorer uses Ctrl+wheel).
struct ZoomGesture {
    private var accumulated: CGFloat = 0

    mutating func step(forScroll event: NSEvent) -> Int? {
        accumulated += event.scrollingDeltaY
        return take(threshold: event.hasPreciseScrollingDeltas ? 24 : 1)
    }

    mutating func step(forMagnify event: NSEvent) -> Int? {
        accumulated += event.magnification
        return take(threshold: 0.15)
    }

    private mutating func take(threshold: CGFloat) -> Int? {
        guard abs(accumulated) >= threshold else { return nil }
        defer { accumulated = 0 }
        return accumulated > 0 ? 1 : -1
    }
}

/// Flow layout that packs rows to the left with fixed spacing, like Explorer
/// (the stock layout spreads leftover width between the items).
final class LeftAlignedFlowLayout: NSCollectionViewFlowLayout {
    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        super.layoutAttributesForElements(in: rect).map(leftAligned)
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        super.layoutAttributesForItem(at: indexPath).map(leftAligned)
    }

    private func leftAligned(_ attributes: NSCollectionViewLayoutAttributes) -> NSCollectionViewLayoutAttributes {
        guard scrollDirection == .vertical, attributes.representedElementCategory == .item,
              let indexPath = attributes.indexPath, let width = collectionView?.bounds.width else { return attributes }
        // All items have the same size, so the column follows from the index
        let pitch = itemSize.width + minimumInteritemSpacing
        let available = width - sectionInset.left - sectionInset.right + minimumInteritemSpacing
        let perRow = max(1, Int(available / pitch))
        let copy = attributes.copy() as! NSCollectionViewLayoutAttributes
        copy.frame.origin.x = sectionInset.left + CGFloat(indexPath.item % perRow) * pitch
        return copy
    }
}

// MARK: - Item

final class FileGridItem: NSCollectionViewItem, NSTextFieldDelegate {
    static let identifier = NSUserInterfaceItemIdentifier("FileGridItem")

    private let iconView = PlainImageView()
    /// Files dragged over this folder: its picture opening (see `OpenFolderView`).
    private var opening: OpenFolderView?
    private let nameField: NSTextField = {
        let field = NSTextField(labelWithString: "")
        let cell = InlineRenameCell(textCell: "")
        cell.isEditable = false
        cell.isSelectable = false
        cell.isBordered = false
        cell.isBezeled = false
        cell.drawsBackground = false
        field.cell = cell
        return field
    }()
    private let detailField = NSTextField(labelWithString: "")
    /// iCloud's upload / download of the file (or a browser's download), on its icon
    private let cloudBar = CloudProgressBar()
    private var mode: ViewMode = .mediumIcons
    private var isFolder = false
    private var originalName = ""
    private var plainName = ""
    private var onRename: ((String) -> Void)?
    private var renameCancelled = false
    /// A video's file (icon views): hover shows `playButton`, a click on it plays in `playing`.
    private var videoURL: URL?
    private let playButton = VideoPlayButton()
    private var playing: InlineVideoView?
    /// A file kept only in iCloud: the cloud after its name (its width) downloads it on a click;
    /// plain while the file comes down, gone once it's here.
    private var cloudURL: URL?
    private var cloudState = CloudProgress.CloudState.none
    private var cloudBadgeWidth: CGFloat = 0
    /// The name without the cloud.
    private var plainLabel = NSAttributedString()
    private var cloudObserver: NSObjectProtocol?
    /// The file the item info line is for (it arrives later; the item may show another file by then).
    private var infoURL: URL?
    /// A Finder-styled folder (a disk image's window): its icon size and a text colour for its background.
    var customIconSide: CGFloat?
    var labelTextColor: NSColor?
    /// The folder shows item info under its names (set before `configure`).
    var showsItemInfo = true
    private var isHovered = false

    private var itemView: GridItemView { view as! GridItemView }

    override func loadView() {
        view = GridItemView()
        iconView.imageScaling = .scaleProportionallyUpOrDown
        detailField.textColor = .secondaryLabelColor
        detailField.font = .systemFont(ofSize: 11)
        detailField.maximumNumberOfLines = 2
        [iconView, nameField, detailField, playButton, cloudBar].forEach(view.addSubview)
        playButton.isHidden = true
        imageView = iconView
        textField = nameField
        itemView.onDropTarget = { [weak self] over in self?.showOpen(over) }
        view.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                            owner: self, userInfo: nil))
        cloudObserver = NotificationCenter.default.addObserver(forName: CloudProgress.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateCloudBadge() }
        }
    }

    deinit { cloudObserver.map(NotificationCenter.default.removeObserver) }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updatePlayButton()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updatePlayButton()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        opening?.remove()
        opening = nil
        stopVideo()
        videoURL = nil
        isHovered = false
        updatePlayButton()
    }

    private func showOpen(_ open: Bool) {
        guard open else {
            opening?.close()
            opening = nil
            return
        }
        guard isFolder, opening == nil, let image = iconView.image, !iconView.isHidden else { return }
        opening = OpenFolderView(image: image, picture: pictureRect, in: view)
    }

    /// Where the preview is drawn (the picture itself, not the icon's square).
    private var pictureRect: NSRect {
        iconView.image.map { DesktopView.aspectFit($0.size, in: iconView.frame) } ?? iconView.frame
    }

    private func updatePlayButton() {
        let shown = videoURL != nil && !mode.isHorizontalItem && !itemView.isRenaming && (isHovered || playing != nil)
        // Playing, the mouse away: a video shows itself; a sound keeps a faint button (its ring turning)
        let faint = playing?.isAudio == true && !isHovered
        playButton.isHidden = !shown || (playing != nil && !isHovered && !faint)
        playButton.alphaValue = faint ? 0.5 : 1
        let side = min(36, max(20, (mode.iconSize * 0.42).rounded()))
        let picture = pictureRect
        playButton.frame = NSRect(x: (picture.midX - side / 2).rounded(), y: (picture.midY - side / 2).rounded(), width: side, height: side)
        playButton.isPlaying = playing?.player.rate ?? 0 > 0
        if playing == nil { playButton.progress = nil }
        // Over what the preview really shows (not its transparent margins)
        playing?.frame = (iconView.image.map { DesktopView.visibleRect(of: $0, in: picture, flipped: false) } ?? picture)
            .insetBy(dx: 1.5, dy: 1.5)   // (inside the preview's thin border)
    }

    /// A click in the item at `point` (its coordinates): true when it was on the play button.
    func handlePlayClick(at point: NSPoint) -> Bool {
        guard !playButton.isHidden, playButton.frame.insetBy(dx: -4, dy: -4).contains(point), let videoURL else { return false }
        if let playing {
            if playing.player.rate > 0 { playing.player.pause() } else { playing.play() }
        } else {
            let video = InlineVideoView(url: videoURL, onProgress: { [weak self] in self?.playButton.progress = $0 },
                                        onEnd: { [weak self] in self?.stopVideo() })
            view.addSubview(video, positioned: .above, relativeTo: iconView)
            playing = video
            video.play()
        }
        updatePlayButton()
        return true
    }

    /// A click in the item at `point` (its coordinates): true when it was on the cloud after the
    /// name — the file starts downloading (the cloud loses its arrow, the bar on the icon moves).
    func handleCloudClick(at point: NSPoint) -> Bool {
        guard let cloudURL, cloudState != .none, let badge = cloudBadgeRect(), badge.insetBy(dx: -4, dy: -3).contains(point) else { return false }
        if cloudState == .inCloud {
            CloudProgress.shared.download(cloudURL)
            updateCloudBadge()
        }
        return true
    }

    /// The name with the cloud as the file is now (only when it changed, unless `force`).
    private func updateCloudBadge(force: Bool = false) {
        let state = cloudURL.map { CloudProgress.shared.cloudState(for: $0, cloudOnly: true) } ?? .none
        guard force || state != cloudState else { return }
        cloudState = state
        let label = NSMutableAttributedString(attributedString: plainLabel)
        if state != .none {
            let badge = CloudDrive.cloudBadge(font: nameField.font ?? .systemFont(ofSize: 12), downloading: state == .downloading)
            cloudBadgeWidth = ceil(badge.size().width)
            label.append(badge)
        }
        self.label = label
        if !itemView.isRenaming { nameField.attributedStringValue = label }
        applyLabelColor()
    }

    #if DEBUG
    /// For scenarios: where the cloud is (nil without one) and how it looks.
    var debugCloudBadge: (rect: NSRect, state: CloudProgress.CloudState)? {
        guard cloudURL != nil, cloudState != .none, let rect = cloudBadgeRect() else { return nil }
        return (rect, cloudState)
    }
    #endif

    /// Where the cloud is drawn: at the end of the name's last line.
    private func cloudBadgeRect() -> NSRect? {
        if mode.isHorizontalItem {
            let width = min(ceil(nameField.attributedStringValue.size().width) + 2, nameField.bounds.width)
            let field = nameField.frame
            return NSRect(x: field.minX + width - cloudBadgeWidth, y: field.minY, width: cloudBadgeWidth, height: field.height)
        }
        guard let line = itemView.lineRects.last else { return nil }
        return NSRect(x: line.maxX - cloudBadgeWidth, y: line.minY, width: cloudBadgeWidth, height: line.height)
    }

    private func stopVideo() {
        playing?.stop()
        playing = nil
        updatePlayButton()
    }


    override var isSelected: Bool {
        didSet {
            itemView.isSelected = isSelected
            applyLabelColor()
            updateSelectionShapes()
        }
    }

    /// The name as configured (tag dots + name), recoloured when selected.
    private var label = NSAttributedString()
    private var tagDotsLength = 0

    /// Icon views draw the name themselves, the way Finder (and the WinEx desktop) do: at most two
    /// lines, the second shortened in the middle, a pill behind each line when selected. The text
    /// field is only for list-like views and for renaming.
    private func applyLabelColor() {
        guard label.length > 0 else { return }
        let colored = NSMutableAttributedString(attributedString: label)
        let nameRange = NSRange(location: tagDotsLength, length: label.length - tagDotsLength)
        colored.addAttribute(.foregroundColor, value: isSelected && !mode.isHorizontalItem ? NSColor.white : (labelTextColor ?? .labelColor), range: nameRange)
        if mode.isHorizontalItem {
            if !itemView.isRenaming { nameField.attributedStringValue = colored }
        } else {
            // Two lines, as wide as the cell allows (like the desktop's); the item info goes under them
            // (rows are a line taller while item info is shown)
            itemView.labelLines = DesktopLabel.lines(colored, width: view.bounds.width - 4)
        }
    }

    private func updateSelectionShapes() {
        guard !mode.isHorizontalItem else {
            itemView.iconBacking = nil
            itemView.labelTop = nil
            return
        }
        // Like Finder: a square just around the icon's frame, reaching down close to the name
        let icon = iconView.frame
        let picture = iconView.image.map { DesktopView.aspectFit($0.size, in: icon) } ?? icon
        let backing = picture.insetBy(dx: -4, dy: -4)
        itemView.iconBacking = backing
        // What a click or a selection rectangle must reach: the picture itself (not the square around it)
        itemView.pictureArea = iconView.image.map { DesktopView.visibleRect(of: $0, in: picture, flipped: false) } ?? picture
        itemView.labelTop = icon.minY - 7
        updatePlayButton()
    }

    func configure(with file: FileItem, mode: ViewMode, image: NSImage) {
        self.mode = mode
        isFolder = file.isFolder
        iconView.image = image
        cloudBar.url = file.url
        plainName = file.name
        nameField.toolTip = file.name
        if mode.isHorizontalItem {
            nameField.alignment = .left
            nameField.maximumNumberOfLines = 1
            nameField.lineBreakMode = .byTruncatingTail
            nameField.cell?.wraps = false
        } else {
            nameField.alignment = .center
            nameField.maximumNumberOfLines = 2
            nameField.lineBreakMode = .byWordWrapping
            nameField.cell?.wraps = true
            nameField.cell?.truncatesLastVisibleLine = true
        }
        nameField.font = .systemFont(ofSize: mode == .extraLargeIcons ? 13 : 12)
        // Tag dots in front of the name, like on the desktop
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = nameField.alignment
        paragraph.lineBreakMode = nameField.lineBreakMode
        let attributes: [NSAttributedString.Key: Any] = [.font: nameField.font!, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
        let dots = FileTags.dots(for: file.tags, attributes: attributes)
        let label = NSMutableAttributedString(attributedString: dots)
        label.append(NSAttributedString(string: file.name, attributes: attributes))
        plainLabel = label
        cloudURL = file.isCloudOnly ? file.url : nil
        tagDotsLength = dots.length
        itemView.isHorizontal = mode.isHorizontalItem
        itemView.labelFont = nameField.font ?? .systemFont(ofSize: 12)
        nameField.isHidden = !mode.isHorizontalItem
        updateCloudBadge(force: true)
        detailField.isHidden = mode != .tiles
        detailField.stringValue = [file.typeDescription, file.sizeDescription].compactMap { $0 }.joined(separator: "\n")
        // Videos and sounds: the play button
        let isVideo = !file.isFolder && InlineVideo.isVideo(file.url)
        if videoURL != file.url { stopVideo() }
        videoURL = isVideo ? file.url : nil
        // Finder's item info under the name: a folder's count, a picture's size, a video's length
        itemView.detail = nil
        infoURL = file.url
        if showsItemInfo, !mode.isHorizontalItem {
            let url = file.url
            itemView.detail = ItemInfo.text(for: file) { [weak self] text in
                guard let self, self.infoURL == url else { return }
                self.itemView.detail = text
                self.applyLabelColor()
            }
        }
        updatePlayButton()
        view.needsLayout = true
    }

    func setImage(_ image: NSImage) {
        iconView.image = image
        updateSelectionShapes()
    }

    /// Cut files look faded until they are pasted or the cut is cancelled.
    func setCut(_ isCut: Bool) {
        iconView.alphaValue = isCut ? FileListViewController.cutAlpha : 1
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        let bounds = view.bounds
        let icon = customIconSide ?? mode.iconSize
        switch mode {
        case .smallIcons, .list:
            iconView.frame = NSRect(x: 4, y: (bounds.height - icon) / 2, width: icon, height: icon)
            nameField.frame = NSRect(x: 24, y: (bounds.height - 16) / 2, width: bounds.width - 28, height: 16)
        case .tiles:
            iconView.frame = NSRect(x: 6, y: (bounds.height - icon) / 2, width: icon, height: icon)
            nameField.frame = NSRect(x: 62, y: bounds.height - 24, width: bounds.width - 68, height: 16)
            detailField.frame = NSRect(x: 62, y: 6, width: bounds.width - 68, height: 30)
        default:
            iconView.frame = NSRect(x: (bounds.width - icon) / 2, y: bounds.height - icon - 10, width: icon, height: icon)
            // For renaming: just around the name, like Finder (not the whole bottom of the cell)
            nameField.frame = renameFrame()
        }
        // At the bottom of the picture (not of its square), most of its width — only while shown:
        // finding the picture's visible part reads its pixels
        if !cloudBar.isHidden {
            let picture = iconView.image.map { DesktopView.visibleRect(of: $0, in: DesktopView.aspectFit($0.size, in: iconView.frame), flipped: false) } ?? iconView.frame
            cloudBar.frame = CloudProgressBar.frame(onPicture: picture, iconSide: icon, flipped: false)
        }
        updateSelectionShapes()
        applyLabelColor()
    }

    // MARK: Inline rename

    /// The name field while renaming: as wide as the name (at most the cell), one or two lines,
    /// right under the icon's square.
    private func renameFrame() -> NSRect {
        let bounds = view.bounds
        let top = (itemView.labelTop ?? iconView.frame.minY - 7) + InlineRename.padding.height
        let text = itemView.isRenaming ? nameField.stringValue : plainName
        let size = InlineRename.size(of: text, font: nameField.font ?? .systemFont(ofSize: 12), maxWidth: bounds.width + 10)
        return NSRect(x: ((bounds.width - size.width) / 2).rounded(), y: top - size.height, width: size.width, height: size.height)
    }

    /// A point of the item's view is on its name: the lines as drawn in icon views (the text
    /// field there is hidden and only placed when renaming, so its frame may be anywhere — after
    /// «Показать в WinEx» it sat under the name and slow clicks missed it), the field otherwise.
    func nameContains(_ point: NSPoint) -> Bool {
        if mode.isHorizontalItem { return nameField.convert(nameField.bounds, to: view).contains(point) }
        return itemView.lineRects.contains { $0.insetBy(dx: -5, dy: -1).contains(point) }
    }

    func beginRename(onCommit: @escaping (String) -> Void) {
        onRename = onCommit
        nameField.stringValue = plainName  // without the tag dots
        originalName = plainName
        renameCancelled = false
        itemView.isRenaming = true
        nameField.isHidden = false
        nameField.attributedStringValue = NSAttributedString(string: plainName, attributes: [.font: nameField.font ?? .systemFont(ofSize: 12), .foregroundColor: NSColor.labelColor])
        if !mode.isHorizontalItem { nameField.frame = renameFrame() }
        nameField.isEditable = true
        nameField.isSelectable = true
        if !mode.isHorizontalItem {
            InlineRename.style(nameField)
            nameField.maximumNumberOfLines = 0
        } else {
            nameField.drawsBackground = true
            nameField.backgroundColor = .textBackgroundColor
        }
        nameField.delegate = self
        // A long name grows down over the next row: this item above the others meanwhile
        view.wantsLayer = true
        view.layer?.zPosition = 10
        view.window?.makeFirstResponder(nameField)
        InlineRename.began(nameField, isFolder: isFolder)
        nameField.currentEditor()?.selectedRange = FileOps.baseNameRange(of: originalName, isFolder: isFolder)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        renameCancelled = true
        nameField.stringValue = originalName
        view.window?.makeFirstResponder(collectionView)
        return true
    }

    func controlTextDidChange(_ obj: Notification) {
        // The frame grows (and wraps) with the name, as in Finder
        if !mode.isHorizontalItem { nameField.frame = renameFrame() }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        nameField.isEditable = false
        nameField.isSelectable = false
        InlineRename.unstyle(nameField)
        view.layer?.zPosition = 0
        InlineRename.resetCursor(in: view.window)
        if !mode.isHorizontalItem { nameField.maximumNumberOfLines = 2 }
        itemView.isRenaming = false
        let typed = nameField.stringValue
        let commit = onRename
        onRename = nil
        // Restore the drawn label only after reading what was typed
        nameField.isHidden = !mode.isHorizontalItem
        nameField.attributedStringValue = label
        applyLabelColor()
        if !renameCancelled { commit?(typed) }
        // Return keyboard focus to the grid after Return/Tab
        DispatchQueue.main.async { [weak self] in
            guard let self, let grid = self.collectionView, self.view.window?.firstResponder is NSWindow else { return }
            self.view.window?.makeFirstResponder(grid)
        }
    }
}

/// Item background, Finder style: in icon views a grey square behind the icon and blue pills
/// behind the name; in list-like views a rounded highlight of the whole row.
final class GridItemView: NSView {
    var isSelected = false { didSet { needsDisplay = true } }
    /// Files are dragged over this folder: drawn as selected (as Finder), its picture opening.
    var isDropTarget = false {
        didSet {
            guard isDropTarget != oldValue else { return }
            needsDisplay = true
            onDropTarget?(isDropTarget)
        }
    }
    var onDropTarget: ((Bool) -> Void)?
    var isRenaming = false { didSet { needsDisplay = true } }
    var isHorizontal = false { didSet { needsDisplay = true } }
    var iconBacking: NSRect? { didSet { needsDisplay = true } }
    /// The part of the icon's square the picture covers (what clicks and rectangles must reach).
    var pictureArea: NSRect?
    /// Icon views: the name's lines, drawn from `labelTop` down.
    var labelLines: [NSAttributedString] = [] { didSet { needsDisplay = true } }
    var labelTop: CGFloat? { didSet { needsDisplay = true } }
    var labelFont: NSFont = .systemFont(ofSize: 12)
    /// A line under the name in the accent colour (a video's length), as Finder's item info.
    var detail: String? { didSet { needsDisplay = true } }

    /// Where a click catches this item, in its own coordinates: in icon views the icon's square and
    /// the name's lines as wide as their text (and the info line) — as Finder; the whole row otherwise.
    /// The parts that catch it: the icon's square, and each line of the name as wide as its text
    /// (the info line too) — separately: the empty corners around them don't count.
    var catchRects: [NSRect] {
        guard !isHorizontal, let iconBacking, let top = labelTop else { return [bounds] }
        let lineHeight = ceil(labelFont.ascender - labelFont.descender + labelFont.leading)
        // The picture as drawn — the square shown around a selected item isn't part of it
        var rects = [pictureArea ?? iconBacking]
        for (n, line) in labelLines.enumerated() {
            let width = min(ceil(line.size().width), bounds.width - 4)
            rects.append(NSRect(x: bounds.midX - width / 2 - 5, y: top - lineHeight * CGFloat(n + 1) - 1, width: width + 10, height: lineHeight + 2))
        }
        if let detail {
            let width = ceil((detail as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: max(labelFont.pointSize - 2, 9))]).width)
            rects.append(NSRect(x: bounds.midX - width / 2 - 3, y: top - lineHeight * CGFloat(labelLines.count + 1) - 1, width: width + 6, height: lineHeight + 2))
        }
        return rects
    }

    /// What's dragged, as Finder: the icon with the name on its blue pill under it — the picture and
    /// where it is, in this view's coordinates (the icon itself where it's drawn: `iconFrame`).
    func dragPicture(icon: NSImage, iconFrame: NSRect) -> (image: NSImage, frame: NSRect) {
        guard !isHorizontal, let top = labelTop, !labelLines.isEmpty else { return (icon, iconFrame) }
        let lineHeight = ceil(labelFont.ascender - labelFont.descender + labelFont.leading)
        let lines = labelLines.enumerated().map { n, line -> (NSAttributedString, NSRect) in
            let width = min(ceil(line.size().width), bounds.width - 4)
            return (line, NSRect(x: bounds.midX - width / 2, y: top - lineHeight * CGFloat(n + 1), width: width, height: lineHeight))
        }
        let frame = lines.reduce(iconFrame) { $0.union($1.1.insetBy(dx: -5, dy: -1)) }.integral
        let image = NSImage(size: frame.size, flipped: false) { _ in
            icon.draw(in: iconFrame.offsetBy(dx: -frame.minX, dy: -frame.minY))
            for (line, rect) in lines {
                let shifted = rect.offsetBy(dx: -frame.minX, dy: -frame.minY)
                NSColor.selectedContentBackgroundColor.setFill()
                NSBezierPath(roundedRect: shifted.insetBy(dx: -5, dy: -1), xRadius: 5, yRadius: 5).fill()
                let white = NSMutableAttributedString(attributedString: line)
                white.addAttribute(.foregroundColor, value: NSColor.white, range: NSRange(location: 0, length: white.length))
                white.draw(in: shifted.insetBy(dx: -2, dy: 0))
            }
            return true
        }
        return (image, frame)
    }

    /// Where each line of the name is drawn (icon views).
    var lineRects: [NSRect] {
        guard !isHorizontal, let top = labelTop else { return [] }
        let lineHeight = ceil(labelFont.ascender - labelFont.descender + labelFont.leading)
        return labelLines.enumerated().map { n, line in
            let width = min(ceil(line.size().width), bounds.width - 4)
            return NSRect(x: bounds.midX - width / 2, y: top - lineHeight * CGFloat(n + 1), width: width, height: lineHeight)
        }
    }

    func catches(_ point: NSPoint) -> Bool {
        catchRects.contains { $0.contains(point) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Clicks go straight to the collection view (it implements selection), except while renaming.
        // Taking them here and letting them bubble up delivered each click to the grid twice.
        guard isRenaming else { return nil }
        // A long name being edited reaches out of the item (over the row below): the field takes
        // the clicks there too — the stock test stops at the item's own bounds
        let local = convert(point, from: superview)
        for subview in subviews.reversed() where !subview.isHidden && subview is NSTextField && subview.frame.contains(local) {
            if let hit = subview.hitTest(local) { return hit }
        }
        return super.hitTest(point)
    }

    override func draw(_ dirtyRect: NSRect) {
        let isSelected = isSelected || isDropTarget
        if isHorizontal || iconBacking == nil {
            guard isSelected else { return }
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6).fill()
            return
        }
        if isSelected, let iconBacking {
            NSColor.labelColor.withAlphaComponent(0.1).setFill()
            NSBezierPath(roundedRect: iconBacking, xRadius: 10, yRadius: 10).fill()
        }
        guard !isRenaming, let top = labelTop else { return }
        let lineHeight = ceil(labelFont.ascender - labelFont.descender + labelFont.leading)
        for (n, line) in labelLines.enumerated() {
            let width = min(ceil(line.size().width), bounds.width - 4)
            let rect = NSRect(x: bounds.midX - width / 2, y: top - lineHeight * CGFloat(n + 1), width: width, height: lineHeight)
            if isSelected {
                NSColor.selectedContentBackgroundColor.setFill()
                NSBezierPath(roundedRect: rect.insetBy(dx: -5, dy: -1), xRadius: 5, yRadius: 5).fill()
            }
            line.draw(in: rect.insetBy(dx: -2, dy: 0))
        }
        if let detail {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let font = NSFont.systemFont(ofSize: max(labelFont.pointSize - 2, 9))   // smaller than the name, as Finder's
            let height = ceil(font.ascender - font.descender)
            let y = top - lineHeight * CGFloat(labelLines.count) - height - 1
            NSAttributedString(string: detail, attributes: [.font: font, .foregroundColor: NSColor.controlAccentColor, .paragraphStyle: paragraph])
                .draw(in: NSRect(x: 4, y: y, width: bounds.width - 8, height: height))
        }
    }
}

// MARK: - Collection view

/// Icon/list/tile views with Explorer selection rules:
///  - click selects one item and sets the anchor;
///  - ⌘-click (Ctrl on Windows) toggles an item and moves the anchor;
///  - ⇧-click selects the range from the anchor, ⇧⌘-click adds that range;
///  - arrows move, ⇧+arrows extend from the anchor, Home/End jump;
///  - dragging on empty space draws a selection rectangle.
final class FileCollectionView: NSCollectionView {
    var onQuickLook: (() -> Void)?
    var onRename: (() -> Void)?
    var onOpen: (() -> Void)?
    var onGoUp: (() -> Void)?
    var onZoom: ((Int) -> Void)?
    var onSelectionChange: (() -> Void)?
    var itemName: ((Int) -> String)?
    var draggingItems: ((IndexSet) -> [NSDraggingItem])?
    /// «Группировать по»: a section per group (indexes here are those of the flat list).
    var groups = FileGroups()
    /// Where files dropped at a point go: a folder item (with its index, to highlight) or the current folder.
    var dropTarget: ((NSPoint) -> (url: URL, index: Int?)?)?
    /// A place that takes no drops (an opened archive): the operation shown while over it (nil:
    /// drops go to `dropTarget` as usual); dropping calls `onRefusedDrop` (to say why).
    var refusedDrop: ((NSDraggingInfo) -> NSDragOperation?)?
    var onRefusedDrop: (() -> Void)?
    private var highlightedDropIndex: Int? {
        didSet {
            guard highlightedDropIndex != oldValue else { return }
            for index in [oldValue, highlightedDropIndex].compactMap({ $0 }) {
                (item(at: groups.indexPath(for: index))?.view as? GridItemView)?.isDropTarget = index == highlightedDropIndex
            }
        }
    }

    /// Item under the last right click, -1 if none (like NSTableView.clickedRow).
    private(set) var clickedIndex = -1
    /// Counts the right clicks that asked for the menu.
    private(set) var menuClicks = 0

    private var anchor: Int?
    private var lead: Int?
    private var mouseDownIndex: Int?
    private var mouseDownPoint = NSPoint.zero
    private var dragStarted = false
    private var collapseOnMouseUp: Int?
    private var typeSelectBuffer = ""
    private var typeSelectTime = Date.distantPast
    private var zoom = ZoomGesture()
    private let slowClick = SlowClickRename()

    /// Like Finder, the click that activates the window also selects the icon.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var slowClickCandidate = false

    /// Item under a point, from the layout (item views don't take clicks, so the stock
    /// `indexPathForItem(at:)`, which hit-tests them, finds nothing).
    /// The item a point is on: its icon or its name's text in icon views (empty space between items
    /// starts a selection rectangle, as in Finder), the whole row in list-like views.
    func itemIndex(at point: NSPoint) -> Int? {
        indexPathsForVisibleItems().first { path in
            guard let frame = layoutAttributesForItem(at: path)?.frame, frame.contains(point) else { return false }
            guard let view = item(at: path)?.view as? GridItemView else { return true }
            return view.catches(view.convert(point, from: self))
        }.map(groups.index(of:))
    }

    /// The item files dragged at `point` go onto: over its icon, its name or the gap between them
    /// (one area, so a folder doesn't close and open again on the way from one to the other).
    func dropItemIndex(at point: NSPoint) -> Int? {
        indexPathsForVisibleItems().first { path in
            guard let frame = layoutAttributesForItem(at: path)?.frame, frame.contains(point) else { return false }
            guard let view = item(at: path)?.view as? GridItemView else { return true }
            return view.catchRects.reduce(NSRect.null) { $0.union($1) }.contains(view.convert(point, from: self))
        }.map(groups.index(of:))
    }

    /// A selection rectangle from `point` until the button goes up: the items it touches (their icon
    /// or name) join `base`.
    private func rubberBand(from point: NSPoint, base: IndexSet, rightButton: Bool = false) {
        RubberBand.track(in: self, from: point, rightButton: rightButton) { rect in
            let hit = (0..<count).filter { reaches($0, rect) }
            apply(base.union(IndexSet(hit)), lead: hit.last ?? lead ?? 0)
        }
        let selection = selectedIndexes
        anchor = selection.isEmpty ? nil : (anchor ?? selection.first)
    }

    /// The right button: dragged on empty space it draws a selection rectangle (as the left one);
    /// a click opens the context menu.
    override func rightMouseDown(with event: NSEvent) {
        let start = convert(event.locationInWindow, from: nil)
        guard itemIndex(at: start) == nil else { return super.rightMouseDown(with: event) }
        // A drag or a click? (Waits for the first move past a few points, or for the button to go up)
        while let next = NSApp.nextEvent(matching: [.rightMouseDragged, .rightMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true) {
            if next.type == .rightMouseUp { return super.rightMouseDown(with: event) }
            let point = convert(next.locationInWindow, from: nil)
            if hypot(point.x - start.x, point.y - start.y) > 4 {
                window?.makeFirstResponder(self)
                apply([], lead: lead ?? 0)
                NSApp.postEvent(next, atStart: true)   // (the rectangle starts from this move)
                rubberBand(from: start, base: [], rightButton: true)
                return
            }
        }
    }

    /// Whether a selection rectangle reaches an item: its icon or its name's text (not the whole cell).
    private func reaches(_ index: Int, _ rect: NSRect) -> Bool {
        let path = groups.indexPath(for: index)
        guard let frame = layoutAttributesForItem(at: path)?.frame, frame.intersects(rect) else { return false }
        guard let view = item(at: path)?.view as? GridItemView else { return true }
        return view.catchRects.contains { convert($0, from: view).intersects(rect) }
    }

    var count: Int { (0..<numberOfSections).reduce(0) { $0 + numberOfItems(inSection: $1) } }

    var selectedIndexes: IndexSet { IndexSet(selectionIndexPaths.map(groups.index(of:))) }

    /// Sets the selection programmatically; the anchor becomes `anchor` (or is cleared).
    func setSelection(_ indexes: IndexSet, anchor newAnchor: Int?) {
        anchor = newAnchor
        lead = newAnchor
        selectionIndexPaths = Set(indexes.map(groups.indexPath(for:)))
        onSelectionChange?()
    }

    func scrollToItem(_ index: Int) {
        guard index >= 0 && index < count else { return }
        scrollToItems(at: [groups.indexPath(for: index)],
                      scrollPosition: isHorizontalFlow ? .nearestVerticalEdge : .nearestHorizontalEdge)
    }

    private var isHorizontalFlow: Bool {
        (collectionViewLayout as? NSCollectionViewFlowLayout)?.scrollDirection == .horizontal
    }

    private func apply(_ selection: IndexSet, lead newLead: Int) {
        lead = newLead
        selectionIndexPaths = Set(selection.map(groups.indexPath(for:)))
        onSelectionChange?()
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        slowClick.cancel()
        slowClickCandidate = false
        window?.makeFirstResponder(self)
        clickedIndex = -1
        let point = convert(event.locationInWindow, from: nil)
        let modifiers = event.modifierFlags.intersection([.shift, .command])

        // The play button over a video's preview: plays / pauses it, nothing else
        if let index = itemIndex(at: point), let item = item(at: groups.indexPath(for: index)) as? FileGridItem,
           item.handlePlayClick(at: item.view.convert(point, from: self)) {
            return
        }
        // The cloud after a name: downloads the file, nothing else
        if event.clickCount == 1, modifiers.isEmpty, let index = itemIndex(at: point),
           let item = item(at: groups.indexPath(for: index)) as? FileGridItem,
           item.handleCloudClick(at: item.view.convert(point, from: self)) {
            return
        }
        guard let index = itemIndex(at: point) else {
            // Empty space: selection rectangle (⌘/⇧ add to the current selection)
            mouseDownIndex = nil
            let base = modifiers.isEmpty ? IndexSet() : selectedIndexes
            apply(base, lead: lead ?? 0)
            rubberBand(from: point, base: base)
            return
        }

        // Slow click on the label of the item that was already the only selected one → rename
        if SlowClickRename.isPlainClick(event), selectedIndexes == IndexSet(integer: index),
           let item = item(at: groups.indexPath(for: index)) as? FileGridItem, item.nameContains(convert(point, to: item.view)) {
            slowClickCandidate = true
        }
        mouseDownIndex = index
        mouseDownPoint = point
        dragStarted = false
        collapseOnMouseUp = nil
        var selection = selectedIndexes

        if modifiers.contains(.shift) {
            let from = anchor ?? lead ?? 0
            anchor = from
            let range = IndexSet(integersIn: min(from, index)...max(from, index))
            apply(modifiers.contains(.command) ? selection.union(range) : range, lead: index)
        } else if modifiers.contains(.command) {
            if selection.contains(index) { selection.remove(index) } else { selection.insert(index) }
            anchor = index
            apply(selection, lead: index)
        } else {
            if selection.contains(index) {
                // Keep a multi-selection so it can be dragged; collapse on mouse up otherwise
                if selection.count > 1 { collapseOnMouseUp = index }
            } else {
                selection = [index]
            }
            anchor = index
            apply(selection, lead: index)
            if event.clickCount == 2 { onOpen?() }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard mouseDownIndex != nil, !dragStarted else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - mouseDownPoint.x, point.y - mouseDownPoint.y) > 4 else { return }
        dragStarted = true
        collapseOnMouseUp = nil
        slowClickCandidate = false
        let items = draggingItems?(selectedIndexes) ?? []
        guard !items.isEmpty else { return }
        beginDraggingSession(with: items, event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        if !dragStarted, let index = collapseOnMouseUp {
            apply([index], lead: index)
        }
        if slowClickCandidate, !dragStarted, let index = mouseDownIndex {
            slowClick.schedule { [weak self] in
                guard let self, self.selectedIndexes == IndexSet(integer: index) else { return }
                self.onRename?()
            }
        }
        slowClickCandidate = false
        collapseOnMouseUp = nil
        mouseDownIndex = nil
    }

    override func draggingSession(_ session: NSDraggingSession,
                                  sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // Out of WinEx: everything, as Finder offers (the Dock keeps a folder dropped on it, the Trash takes it)
        context == .outsideApplication ? .every : [.copy, .move, .link, .generic]
    }

    override func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        DockStacks.dragEnded(session, at: screenPoint, operation: operation)
        // Dropped on the Trash in the Dock
        if operation == .delete {
            FileOps.trash(session.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
        }
    }

    // MARK: Drop destination (own handling instead of the stock insertion gaps)

    private func dropDestination(for sender: NSDraggingInfo) -> (url: URL, operation: NSDragOperation)? {
        let point = convert(sender.draggingLocation, from: nil)
        guard let target = dropTarget?(point) else { return nil }
        let operation = FileDrop.operation(for: sender, into: target.url)
        if operation == [], target.index != nil, let fallback = dropTarget?(NSPoint(x: -1, y: -1)) {
            // Can't drop onto that folder (e.g. it is being dragged): use the current folder
            highlightedDropIndex = nil
            return (fallback.url, FileDrop.operation(for: sender, into: fallback.url))
        }
        highlightedDropIndex = operation == [] ? nil : target.index
        return (target.url, operation)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if let refused = refusedDrop?(sender) { return refused }
        return dropDestination(for: sender)?.operation ?? []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if let refused = refusedDrop?(sender) { return refused }
        return dropDestination(for: sender)?.operation ?? []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        highlightedDropIndex = nil
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { highlightedDropIndex = nil }
        if let refused = refusedDrop?(sender) {
            if refused != [] { onRefusedDrop?() }
            return false
        }
        guard let destination = dropDestination(for: sender), destination.operation != [] else { return false }
        return FileDrop.perform(sender, into: destination.url)
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {}

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        clickedIndex = itemIndex(at: point) ?? -1
        menuClicks += 1
        // Like Explorer: right-clicking an unselected item selects it, empty space clears
        if clickedIndex < 0 {
            apply([], lead: lead ?? 0)
        } else if !selectedIndexes.contains(clickedIndex) {
            anchor = clickedIndex
            apply([clickedIndex], lead: clickedIndex)
        }
        return menu
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.command) else { return super.scrollWheel(with: event) }
        if let step = zoom.step(forScroll: event) { onZoom?(step) }
    }

    override func magnify(with event: NSEvent) {
        if let step = zoom.step(forMagnify: event) { onZoom?(step) }
    }

    override func selectAll(_ sender: Any?) {
        guard count > 0 else { return }
        anchor = 0
        apply(IndexSet(integersIn: 0..<count), lead: count - 1)
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        slowClick.cancel()
        let modifiers = event.modifierFlags.intersection([.shift, .command, .option, .control])
        if modifiers.isEmpty && (event.keyCode == 36 || event.keyCode == 76) {   // Return, Enter
            if Settings.windowsKeys { onOpen?() } else if !selectedIndexes.isEmpty { onRename?() }
        } else if modifiers.isEmpty && event.keyCode == 51 && Settings.windowsKeys {  // Backspace
            onGoUp?()
        } else if modifiers.isEmpty && event.keyCode == 49 && !isTypingName {    // Space
            onQuickLook?()
        } else if modifiers.isSubset(of: [.shift]), let target = navigationTarget(for: event.keyCode) {
            moveFocus(to: target, extend: modifiers.contains(.shift))
        } else if modifiers.isSubset(of: [.shift]), let chars = event.characters, isTypeSelect(chars) {
            typeSelect(chars)
        } else {
            super.keyDown(with: event)
        }
    }

    /// Items per row (vertical flow) or per column (horizontal flow).
    private func itemsPerLine() -> Int {
        let total = count
        guard total > 1, let first = layoutAttributesForItem(at: IndexPath(item: 0, section: 0))?.frame else { return 1 }
        var n = 1
        while n < total, let frame = layoutAttributesForItem(at: IndexPath(item: n, section: 0))?.frame,
              isHorizontalFlow ? abs(frame.minX - first.minX) < 1 : abs(frame.minY - first.minY) < 1 {
            n += 1
        }
        return n
    }

    private func navigationTarget(for keyCode: UInt16) -> Int? {
        let total = count
        guard total > 0 else { return nil }
        let arrows: Set<UInt16> = [123, 124, 125, 126, 115, 119]
        guard arrows.contains(keyCode) else { return nil }
        guard let current = lead ?? selectedIndexes.first else { return 0 }
        // In groups the lines don't follow from the index: the nearest item on the next line
        if groups.isGrouped, keyCode != 115, keyCode != 119 { return groupedTarget(from: current, keyCode: keyCode, total: total) ?? current }

        let perLine = itemsPerLine()
        let delta: Int
        switch keyCode {
        case 123: delta = isHorizontalFlow ? -perLine : -1   // ←
        case 124: delta = isHorizontalFlow ? perLine : 1     // →
        case 126: delta = isHorizontalFlow ? -1 : -perLine   // ↑
        case 125: delta = isHorizontalFlow ? 1 : perLine     // ↓
        case 115: return 0                                   // Home
        default: return total - 1                            // End
        }
        let target = current + delta
        if target < 0 { return current }
        if target >= total {
            // Moving to a shorter last line lands on the last item
            return abs(delta) > 1 && current / perLine < (total - 1) / perLine ? total - 1 : current
        }
        return target
    }

    /// The item an arrow goes to in groups: the next or previous one along a line, or the one
    /// closest across on the nearest line before or after.
    private func groupedTarget(from current: Int, keyCode: UInt16, total: Int) -> Int? {
        let horizontal = isHorizontalFlow
        let alongLine: Bool, forward: Bool
        switch keyCode {
        case 123: (alongLine, forward) = (!horizontal, false)
        case 124: (alongLine, forward) = (!horizontal, true)
        case 126: (alongLine, forward) = (horizontal, false)
        default: (alongLine, forward) = (horizontal, true)
        }
        if alongLine {
            let target = current + (forward ? 1 : -1)
            return (0..<total).contains(target) ? target : nil
        }
        guard let from = layoutAttributesForItem(at: groups.indexPath(for: current))?.frame else { return nil }
        // Lines across: rows (vertical flow) or columns (horizontal flow)
        func line(_ frame: NSRect) -> CGFloat { horizontal ? frame.midX : frame.midY }
        func across(_ frame: NSRect) -> CGFloat { horizontal ? frame.midY : frame.midX }
        let candidates = (0..<total).compactMap { index -> (index: Int, frame: NSRect)? in
            guard let frame = layoutAttributesForItem(at: groups.indexPath(for: index))?.frame,
                  forward ? line(frame) > line(from) + 1 : line(frame) < line(from) - 1 else { return nil }
            return (index, frame)
        }
        guard let nearest = candidates.map({ line($0.frame) }).min(by: { abs($0 - line(from)) < abs($1 - line(from)) }) else { return nil }
        return candidates.filter { abs(line($0.frame) - nearest) < 1 }
            .min { abs(across($0.frame) - across(from)) < abs(across($1.frame) - across(from)) }?.index
    }

    private func moveFocus(to target: Int, extend: Bool) {
        if extend {
            let from = anchor ?? lead ?? target
            anchor = from
            apply(IndexSet(integersIn: min(from, target)...max(from, target)), lead: target)
        } else {
            anchor = target
            apply([target], lead: target)
        }
        scrollToItem(target)
    }

    /// A space right after typed letters is part of a name being type-selected, not Quick Look.
    private var isTypingName: Bool {
        !typeSelectBuffer.isEmpty && Date().timeIntervalSince(typeSelectTime) < 1
    }

    private func isTypeSelect(_ chars: String) -> Bool {
        !chars.isEmpty && chars.unicodeScalars.allSatisfy {
            !CharacterSet.controlCharacters.contains($0) && !(0xF700...0xF8FF).contains($0.value)
        }
    }

    /// Typing jumps to the next item whose name starts with the typed text.
    private func typeSelect(_ chars: String) {
        let now = Date()
        if now.timeIntervalSince(typeSelectTime) > 1 { typeSelectBuffer = "" }
        typeSelectTime = now
        typeSelectBuffer += chars.lowercased()
        let total = count
        guard total > 0, let itemName else { return }
        let start = typeSelectBuffer.count == 1 ? (lead ?? -1) + 1 : (lead ?? 0)
        for offset in 0..<total {
            let i = (start + offset) % total
            if itemName(i).lowercased().hasPrefix(typeSelectBuffer) {
                moveFocus(to: i, extend: false)
                return
            }
        }
    }
}

extension Notification.Name {
    /// "Apply to all folders" was used; open windows switch to the new default view.
    static let folderViewDefaultsChanged = Notification.Name("WinExFolderViewDefaultsChanged")
}

/// The name field while renaming, as Finder draws it: just around the name (growing with it, one
/// line or more), the text background, a thin rounded frame in the accent colour, no focus ring.
enum InlineRename {
    static let padding = NSSize(width: 7, height: 3)

    /// Name fields being edited (files, the desktop, zone titles).
    nonisolated(unsafe) private static let active = NSHashTable<NSTextField>.weakObjects()

    /// Fields renaming a folder: its name has no extension to select apart.
    nonisolated(unsafe) private static let folders = NSHashTable<NSTextField>.weakObjects()

    static func began(_ field: NSTextField, isFolder: Bool = false) {
        active.add(field)
        if isFolder { folders.add(field) } else { folders.remove(field) }
    }

    /// F2 again while renaming in `window`: the selection goes round — the name without its
    /// extension, the whole name, the extension alone. False when nothing is being renamed there.
    @MainActor @discardableResult static func cycleSelection(in window: NSWindow?) -> Bool {
        guard let field = active.allObjects.first(where: { $0.window === window && $0.currentEditor() != nil }),
              let editor = field.currentEditor() else { return false }
        editor.selectedRange = FileOps.nextRenameSelection(after: editor.selectedRange, in: editor.string,
                                                           isFolder: folders.contains(field))
        editor.scrollRangeToVisible(editor.selectedRange)
        return true
    }

    /// The rename ended: the text cursor the field showed goes back to the arrow at once (the field's
    /// own cursor area is gone, so nothing else would change it until another one is crossed).
    @MainActor static func resetCursor(in window: NSWindow?) {
        window?.invalidateCursorRects(for: window?.contentView ?? NSView())
        window?.resetCursorRects()
        NSCursor.arrow.set()
    }

    /// A name being edited in `window`.
    @MainActor static func isEditing(in window: NSWindow?) -> Bool {
        active.allObjects.contains { $0.window === window && $0.currentEditor() != nil }
    }

    /// WinEx went to the background: a rename in progress ends (what's typed is kept, as when
    /// clicking elsewhere) — the field doesn't stay open waiting behind another app.
    @MainActor static func endAll() {
        for field in active.allObjects where field.currentEditor() != nil {
            field.window?.makeFirstResponder(nil)
        }
        active.removeAllObjects()
    }

    /// Another window (WinEx's or the desktop) was clicked: a rename in `window` ends the same way.
    @MainActor static func end(in window: NSWindow) {
        for field in active.allObjects where field.window === window && field.currentEditor() != nil {
            window.makeFirstResponder(nil)
            active.remove(field)
        }
    }

    static func style(_ field: NSTextField) {
        (field.cell as? InlineRenameCell)?.inset = NSSize(width: padding.width - 2, height: padding.height)
        field.isBordered = false
        field.isBezeled = false
        field.focusRingType = .none
        field.drawsBackground = true
        field.backgroundColor = .textBackgroundColor
        field.wantsLayer = true
        field.layer?.cornerRadius = 4
        field.layer?.borderWidth = 2
        field.effectiveAppearance.performAsCurrentDrawingAppearance {
            field.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.65).cgColor
        }
    }

    static func unstyle(_ field: NSTextField) {
        (field.cell as? InlineRenameCell)?.inset = .zero
        field.drawsBackground = false
        field.layer?.borderWidth = 0
    }

    /// The field's size for `text`: as wide as its longest line (at most `maxWidth`), as many lines as it takes.
    static func size(of text: String, font: NSFont, maxWidth: CGFloat) -> NSSize {
        // Inside: the padding, and the text's own margins while it's edited (2 pt a side) and the caret
        let extra = padding.width * 2 + 6
        let inner = maxWidth - extra
        let used = ((text.isEmpty ? " " : text) as NSString).boundingRect(
            with: NSSize(width: inner, height: 10_000), options: [.usesLineFragmentOrigin],
            attributes: [.font: font]).size
        let lineHeight = ceil(font.ascender - font.descender + font.leading)
        return NSSize(width: min(maxWidth, ceil(used.width) + extra),
                      height: max(lineHeight, ceil(used.height)) + padding.height * 2)
    }
}

/// A text cell with room inside its frame (the rename frame's padding), when drawn and edited.
final class InlineRenameCell: NSTextFieldCell {
    var inset = NSSize.zero

    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        super.drawingRect(forBounds: rect.insetBy(dx: inset.width, dy: inset.height))
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect {
        super.titleRect(forBounds: rect.insetBy(dx: inset.width, dy: inset.height))
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: rect.insetBy(dx: inset.width, dy: inset.height), in: controlView, editor: textObj, delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: rect.insetBy(dx: inset.width, dy: inset.height), in: controlView, editor: textObj, delegate: delegate,
                     start: selStart, length: selLength)
    }
}

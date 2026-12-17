import AppKit

/// An explorer window: tab strip, navigation bar with an editable path,
/// sidebar, file list and a status bar.
final class ExplorerWindowController: NSWindowController, NSWindowDelegate, NSTextFieldDelegate,
    NSSearchFieldDelegate, NSSplitViewDelegate, NSMenuItemValidation, FileListDelegate {

    /// Room for the traffic-light buttons to the left of the tab strip.

    private(set) var tabs: [ExplorerTab]
    private(set) var selectedIndex = 0
    var selectedTab: ExplorerTab { tabs[selectedIndex] }

    let tabBar = TabBarView()
    private let backButton = ExplorerWindowController.navButton("arrow.left", L("Назад (⌘[)"))
    private let forwardButton = ExplorerWindowController.navButton("arrow.right", L("Вперёд (⌘])"))
    private let upButton = ExplorerWindowController.navButton("arrow.up", L("Вверх (⌘↑)"))
    private let refreshButton = ExplorerWindowController.navButton("arrow.clockwise", L("Обновить (⌘R)"))
    /// The search field folded into a circle: shown while the field is idle and empty.
    private let searchButton = ExplorerWindowController.navButton("magnifyingglass", L("Поиск (⌘F)"))
    private var searchCircle: NSView?
    /// The search's width in the row: the circle's when folded, the field's when open (animated).
    private var searchWidth = NSLayoutConstraint()
    private var searchFolded = false
    /// The open field's width: like Finder's (it still gives way to the address bar in narrow windows).
    private static let searchOpenWidth: CGFloat = 300
    private let pathField = AddressField()
    private let viewModeButton = NSPopUpButton(frame: .zero, pullsDown: true)
    private let viewModeToggle = NSSegmentedControl()
    /// Next to the view toggles: the preview pane on and off (lit while it's shown).
    private let previewToggle = NSSegmentedControl()
    private let searchField = RoomySearchField()
    private let splitView = NSSplitView()
    private let sidebar = SidebarViewController()
    private let fileList = FileListViewController()
    #if DEBUG
    var debugFileList: FileListViewController { fileList }
    #endif
    private let previewPane = PreviewPane()
    private lazy var filesSplit = PreviewSplitView(files: fileList.view, pane: previewPane)
    private let statusLabel = NSTextField(labelWithString: "")
    /// After the status: «Фильтр: Тип, Размер · Сбросить» while the list's column filters hide something.
    private let filterStatus = FilterStatusView()
    /// The address bar's capsule (outlined in the accent colour while editing).
    private var addressCapsule = ToolbarCapsule(height: 32, views: [])
    private let breadcrumbs = BreadcrumbBar()
    private let commandBar = CommandBar()
    private var viewCapsule: NSView?
    private var commandBarHeight = NSLayoutConstraint()
    private let windowObservers = Observers()
    /// What the status bar says (item count, selection and its size).
    var statusText: String { statusLabel.stringValue }

    init(tabs: [ExplorerTab]) {
        precondition(!tabs.isEmpty)
        self.tabs = tabs
        let window = ExplorerWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        // The tab strip lives in the title bar area. If the window server may move the window, it
        // grabs every drag there (tabs included) before AppKit sees it — so we move the window ourselves.
        window.isMovable = false
        // The Dock menu lists folders (tabs included) itself; keep the system's per-window list out of it
        window.isExcludedFromWindowsMenu = true
        window.minSize = NSSize(width: 800, height: 360)
        // An empty unified toolbar: the tall macOS 26 title bar — window buttons with room around
        // them, the modern corner radius. The tabs are drawn in it by WinEx itself.
        let toolbar = NSToolbar(identifier: "WinExWindow")
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        super.init(window: window)
        window.delegate = self
        // A monitor unplugged (or the arrangement changed): macOS leaves a window that can't be
        // moved by the system (this one moves itself) where it was — bring it back on screen
        windowObservers.add(NSApplication.didChangeScreenParametersNotification) { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.keepOnScreen() }
        }
        buildUI()
        showSelectedTab()
    }

    required init?(coder: NSCoder) { fatalError() }

    private static func navButton(_ symbol: String, _ tip: String) -> NSButton {
        let button = NSButton()
        // Grey like Finder's toolbar (the toolbar bezel ignores contentTintColor)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
                .applying(.init(hierarchicalColor: .secondaryLabelColor)))
        // Borderless: the capsule around it (ToolbarCapsule) is the shape
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.imagePosition = .imageOnly
        button.toolTip = tip
        button.widthAnchor.constraint(equalToConstant: 40).isActive = true
        return button
    }

    /// Height of the title bar (the unified toolbar): the tab strip and the sidebar's top fit it.
    private var titleBarHeight: CGFloat {
        guard let window, let content = window.contentView else { return 52 }
        let height = content.frame.height - window.contentLayoutRect.height
        return height > 20 ? height : 52
    }

    /// Where the tab strip starts, in window coordinates (a torn-off tab keeps its grab point).
    var tabBarOriginX: CGFloat {
        window?.layoutIfNeeded()
        return tabBar.convert(NSPoint.zero, to: nil).x
    }

    // MARK: - UI

    private func buildUI() {
        guard let window, let content = window.contentView else { return }
        tabBar.controller = self

        backButton.target = self; backButton.action = #selector(goBack(_:))
        forwardButton.target = self; forwardButton.action = #selector(goForward(_:))
        upButton.target = self; upButton.action = #selector(goUp(_:))
        refreshButton.target = self; refreshButton.action = #selector(refresh(_:))
        searchButton.target = self; searchButton.action = #selector(focusSearchField(_:))

        // The capsule around it draws the field (same shape as the search field's)
        pathField.isBordered = false
        pathField.drawsBackground = false
        pathField.focusRingType = .none
        pathField.controlSize = .extraLarge
        pathField.font = .systemFont(ofSize: 14)
        pathField.usesSingleLineMode = true
        pathField.cell?.isScrollable = true
        pathField.cell?.wraps = false
        pathField.lineBreakMode = .byTruncatingHead
        pathField.placeholderString = L("Путь к папке")
        pathField.delegate = self
        pathField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        pathField.editMenu = { [weak self] in self?.pathEditMenu() }

        searchField.target = self
        searchField.action = #selector(searchChanged(_:))
        searchField.sendsSearchStringImmediately = true
        // (Not in a scenario run: the system keeps the recents in the app's standard defaults, which
        // the scenario copy shares with the user's WinEx — its searches would land in the user's history)
        if !Self.isScenarioRun { searchField.recentsAutosaveName = "WinExRecentSearches" }
        searchField.maximumRecents = 10
        searchField.controlSize = .extraLarge
        searchField.delegate = self
        searchField.font = .systemFont(ofSize: 14)
        searchField.editMenu = { [weak self] in self?.searchEditMenu() }
        searchField.optionsMenu = { [weak self] in self?.searchOptionsMenu() }
        pathField.widthAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true
        // Our own glass + arrow with a gap (the stock one squeezes them together)
        let image = RoomySearchFieldCell.buttonImage(pointSize: 15)
        (searchField.cell as? NSSearchFieldCell)?.searchButtonCell?.image = image
        (searchField.cell as? NSSearchFieldCell)?.searchButtonCell?.alternateImage = image

        setUpViewModeControls()

        // One style for the whole row, sized like the search field: capsules with a light fill
        let height = max(searchField.intrinsicContentSize.height, 32)
        let navGroup = ToolbarCapsule(height: height, views: [backButton, forwardButton, upButton], separators: true)
        // Breadcrumbs normally; the text field while typing a path (same place, one at a time)
        let addressArea = NSView()
        for view in [breadcrumbs, pathField] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addressArea.addSubview(view)
        }
        NSLayoutConstraint.activate([
            breadcrumbs.leadingAnchor.constraint(equalTo: addressArea.leadingAnchor, constant: -8),
            breadcrumbs.trailingAnchor.constraint(equalTo: addressArea.trailingAnchor, constant: 8),
            breadcrumbs.topAnchor.constraint(equalTo: addressArea.topAnchor),
            breadcrumbs.bottomAnchor.constraint(equalTo: addressArea.bottomAnchor),
            pathField.leadingAnchor.constraint(equalTo: addressArea.leadingAnchor),
            pathField.trailingAnchor.constraint(equalTo: addressArea.trailingAnchor),
            pathField.centerYAnchor.constraint(equalTo: addressArea.centerYAnchor),
            addressArea.heightAnchor.constraint(equalToConstant: height),
        ])
        pathField.isHidden = true
        breadcrumbs.onNavigate = { [weak self] url in self?.navigate(to: url) }
        breadcrumbs.onEdit = { [weak self] in self?.focusPathField(nil) }
        breadcrumbs.contextMenu = { [weak self] in self?.addressMenu() }
        watchClicksAwayFromFields()
        addressCapsule = ToolbarCapsule(height: height, views: [addressArea], padding: 14)
        let refreshCapsule = ToolbarCapsule(height: height, views: [refreshButton], round: true)
        let viewCapsule = ToolbarCapsule(height: height, views: [viewModeButton], padding: 6)
        // The command bar has "Просмотреть": the toolbar's own view button only without it
        self.viewCapsule = viewCapsule
        viewCapsule.isHidden = Settings.showCommandBar
        // Search at the right end, like Finder's: a circle until it's used, then the field grows
        // out of it to the left (the circle's glass stays where the field's is)
        let searchCircle = ToolbarCapsule(height: height, views: [searchButton], round: true)
        self.searchCircle = searchCircle
        let searchSlot = NSView()
        searchSlot.translatesAutoresizingMaskIntoConstraints = false
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchSlot.addSubview(searchField)
        searchSlot.addSubview(searchCircle)
        searchWidth = searchSlot.widthAnchor.constraint(equalToConstant: Self.searchOpenWidth)
        // Gives way first in narrow windows: to "never wider than the address bar" and to the
        // row's own margins (at 999 the row lost its left margin there once the field had opened)
        searchWidth.priority = .init(700)
        NSLayoutConstraint.activate([
            searchWidth,
            searchSlot.heightAnchor.constraint(equalToConstant: height),
            searchField.leadingAnchor.constraint(equalTo: searchSlot.leadingAnchor),
            searchField.trailingAnchor.constraint(equalTo: searchSlot.trailingAnchor),
            searchField.centerYAnchor.constraint(equalTo: searchSlot.centerYAnchor),
            searchCircle.leadingAnchor.constraint(equalTo: searchSlot.leadingAnchor),
            searchCircle.centerYAnchor.constraint(equalTo: searchSlot.centerYAnchor),
        ])
        let navStack = NSStackView(views: [navGroup, addressCapsule, refreshCapsule, viewCapsule, searchSlot])
        // Both are in the stack now (a constraint between views without a common ancestor throws)
        searchSlot.widthAnchor.constraint(lessThanOrEqualTo: addressCapsule.widthAnchor).isActive = true
        addressCapsule.setContentHuggingPriority(.defaultLow, for: .horizontal)
        navStack.orientation = .horizontal
        navStack.spacing = 8
        navStack.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        navStack.alignment = .centerY

        let navBar = NSView()
        navBar.addSubview(navStack)

        let barHeight = titleBarHeight
        sidebar.topInset = barHeight
        sidebar.onSelect = { [weak self] url in
            guard let self else { return }
            // An SSH computer with one folder connected: that folder, not a list of one
            if Places.isSSH(url), Places.isServerRoot(url), let only = SSHFolders.onlyFolder(on: url) {
                // Mounted: straight in; else its server's page says «Подключение…» meanwhile
                if SSHMounter.existingMount(for: only) == nil { navigate(to: url) }
                fileList(fileList, open: only.url, in: .current)
            } else {
                navigate(to: url)
            }
            // Like Finder: after picking a place, the keyboard works on its files (⌘V, arrows…)
            self.window?.makeFirstResponder(fileList.focusView)
        }
        fileList.delegate = self
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.delegate = self
        // Finder's layout: the sidebar runs the full height (window buttons sit on it); tabs, the
        // navigation row and the files are on the right
        let mainPane = NSView()
        splitView.addArrangedSubview(sidebar.view)
        splitView.addArrangedSubview(mainPane)
        // The sidebar keeps its width while the window gets narrower (the files give way), and
        // never gets narrower than its minimum
        splitView.setHoldingPriority(NSLayoutConstraint.Priority(260), forSubviewAt: 0)
        splitView.setHoldingPriority(NSLayoutConstraint.Priority(250), forSubviewAt: 1)

        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        let statusBar = NSView()
        statusBar.addSubview(statusLabel)
        statusBar.addSubview(filterStatus)
        filterStatus.onReset = { [weak self] in self?.fileList.resetFilters() }
        statusBar.addSubview(viewModeToggle)
        statusBar.addSubview(previewToggle)

        let topSeparator = NSBox(); topSeparator.boxType = .separator
        let bottomSeparator = NSBox(); bottomSeparator.boxType = .separator

        // The files and, beside them, the preview pane
        let fileView = filesSplit
        previewPane.onOpen = { [weak self] in self?.fileList.openSelected(nil) }
        filesSplit.isPaneShown = PreviewPane.isShownByDefault
        previewToggle.setSelected(filesSplit.isPaneShown, forSegment: 0)
        for view in [tabBar, navBar, navStack, topSeparator, commandBar, splitView, bottomSeparator, statusBar, statusLabel, filterStatus, viewModeToggle, previewToggle, fileView] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        content.addSubview(splitView)
        [tabBar, navBar, topSeparator, commandBar, fileView, bottomSeparator, statusBar].forEach(mainPane.addSubview)
        commandBarHeight = commandBar.heightAnchor.constraint(equalToConstant: Settings.showCommandBar ? CommandBar.height : 0)
        commandBar.isHidden = !Settings.showCommandBar
        setUpCommandBar()
        // The sidebar's top strip (under the window buttons) drags / zooms the window like a title bar
        let dragArea = WindowDragArea()
        (window as? ExplorerWindow)?.titleBarViews = [tabBar, dragArea]
        dragArea.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(dragArea)
        NSLayoutConstraint.activate([
            dragArea.topAnchor.constraint(equalTo: content.topAnchor),
            dragArea.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            dragArea.trailingAnchor.constraint(equalTo: tabBar.leadingAnchor),
            dragArea.heightAnchor.constraint(equalToConstant: barHeight),
        ])

        NSLayoutConstraint.activate([
            splitView.topAnchor.constraint(equalTo: content.topAnchor),
            splitView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            splitView.bottomAnchor.constraint(equalTo: content.bottomAnchor),

            tabBar.topAnchor.constraint(equalTo: mainPane.topAnchor),
            tabBar.leadingAnchor.constraint(equalTo: mainPane.leadingAnchor, constant: 8),
            tabBar.trailingAnchor.constraint(equalTo: mainPane.trailingAnchor, constant: -8),
            tabBar.heightAnchor.constraint(equalToConstant: barHeight),

            navBar.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            navBar.leadingAnchor.constraint(equalTo: mainPane.leadingAnchor),
            navBar.trailingAnchor.constraint(equalTo: mainPane.trailingAnchor),
            navBar.heightAnchor.constraint(equalToConstant: 50),
            navStack.leadingAnchor.constraint(equalTo: navBar.leadingAnchor),
            navStack.trailingAnchor.constraint(equalTo: navBar.trailingAnchor),
            navStack.centerYAnchor.constraint(equalTo: navBar.centerYAnchor),

            topSeparator.topAnchor.constraint(equalTo: navBar.bottomAnchor),
            topSeparator.leadingAnchor.constraint(equalTo: mainPane.leadingAnchor),
            topSeparator.trailingAnchor.constraint(equalTo: mainPane.trailingAnchor),

            commandBar.topAnchor.constraint(equalTo: topSeparator.bottomAnchor),
            commandBar.leadingAnchor.constraint(equalTo: mainPane.leadingAnchor),
            commandBar.trailingAnchor.constraint(equalTo: mainPane.trailingAnchor),
            commandBarHeight,

            fileView.topAnchor.constraint(equalTo: commandBar.bottomAnchor),
            fileView.leadingAnchor.constraint(equalTo: mainPane.leadingAnchor),
            fileView.trailingAnchor.constraint(equalTo: mainPane.trailingAnchor),
            fileView.bottomAnchor.constraint(equalTo: bottomSeparator.topAnchor),

            bottomSeparator.leadingAnchor.constraint(equalTo: mainPane.leadingAnchor),
            bottomSeparator.trailingAnchor.constraint(equalTo: mainPane.trailingAnchor),
            bottomSeparator.bottomAnchor.constraint(equalTo: statusBar.topAnchor),

            statusBar.leadingAnchor.constraint(equalTo: mainPane.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: mainPane.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: mainPane.bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 32),
            statusLabel.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor, constant: 14),
            statusLabel.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            filterStatus.leadingAnchor.constraint(equalTo: statusLabel.trailingAnchor, constant: 16),
            filterStatus.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            filterStatus.trailingAnchor.constraint(lessThanOrEqualTo: previewToggle.leadingAnchor, constant: -8),
            viewModeToggle.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor, constant: -8),
            viewModeToggle.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            previewToggle.trailingAnchor.constraint(equalTo: viewModeToggle.leadingAnchor, constant: -8),
            previewToggle.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
        ])

        window.layoutIfNeeded()
        splitView.setPosition(Self.sidebarWidth, ofDividerAt: 0)
        // Again once the window is on screen (the first layout can still move the divider)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            applyingSidebarWidth = true
            splitView.setPosition(Self.sidebarWidth, ofDividerAt: 0)
            applyingSidebarWidth = false
        }
        window.initialFirstResponder = fileList.focusView
    }

    // MARK: - Command bar

    private func setUpCommandBar() {
        commandBar.actionProvider = { [weak self] command in self?.barAction(command) }
        commandBar.enabledProvider = { [weak self] command in self?.canPerform(command) ?? false }
        commandBar.stateProvider = { [weak self] command in
            switch command {
            case .hiddenFiles: Settings.showHidden
            case .preview: self?.filesSplit.isPaneShown == true
            default: false
            }
        }
        commandBar.menuProvider = { [weak self] command in
            switch command {
            case .new: self?.fileList.makeNewItemMenu()
            case .sort: self?.fileList.makeSortMenu()
            case .group: self?.fileList.makeGroupMenu()
            case .view: self?.commandViewMenu()
            default: nil
            }
        }
        commandBar.contextualMenuProvider = { [weak self] command in self?.searchFilterMenu(command) }
        commandBar.contextualAction = { [weak self] command in
            switch command {
            case .extractAll: self.map { (#selector(ExplorerWindowController.extractWholeArchive(_:)), $0) }
            default: nil
            }
        }
        commandBar.moreMenu = { [weak self] in self?.commandMoreMenu() }
        commandBar.onCustomize = { [weak self] in self?.customizeCommandBar(nil) }
        commandBar.onHide = { [weak self] in self?.toggleCommandBar(nil) }
        windowObservers.add(FileClipboard.didChange) { [weak self] in self?.updateCommandBar() }
        // An SSH folder connected again at launch: tabs that were in it go back there
        NotificationCenter.default.addObserver(forName: SSHMounter.restored, object: nil, queue: .main) { [weak self] note in
            guard let volume = note.object as? URL, let server = note.userInfo?["server"] as? URL else { return }
            MainActor.assumeIsolated { self?.returnToSSHFolder(volume, of: server) }
        }
        // A server renamed or given an icon: its tabs and the window's title follow
        windowObservers.add(ServerLook.didChange) { [weak self] in
            guard let self else { return }
            self.tabBar.reload()
            self.window?.title = self.selectedTab.title
        }
        windowObservers.add(.commandBarSettingChanged) { [weak self] in
            guard let self else { return }
            updateCommandBarShown()
        }
    }

    /// Where a command of the bar (or of "…") goes.
    private func barAction(_ command: BarCommand) -> (action: Selector, target: AnyObject?)? {
        switch command {
        case .new, .sort, .group, .view: nil
        case .newFolder: (#selector(FileListViewController.newFolder(_:)), fileList)
        case .cut: (#selector(FileListViewController.cut(_:)), fileList)
        case .copy: (#selector(FileListViewController.copy(_:)), fileList)
        case .paste: (#selector(FileListViewController.paste(_:)), fileList)
        case .rename: (#selector(FileListViewController.renameSelected(_:)), fileList)
        case .duplicate: (#selector(FileListViewController.duplicate(_:)), fileList)
        case .share: (#selector(FileListViewController.share(_:)), fileList)
        case .airDrop: (#selector(FileListViewController.sendViaAirDrop(_:)), fileList)
        case .delete: (#selector(FileListViewController.moveToTrash(_:)), fileList)
        case .compress: (#selector(FileListViewController.compress(_:)), fileList)
        case .copyPath: (#selector(FileListViewController.copyPath(_:)), fileList)
        case .addToFavorites: (#selector(FileListViewController.addToFavorites(_:)), fileList)
        case .terminal: (#selector(FileListViewController.openInTerminal(_:)), fileList)
        case .quickLook: (#selector(FileListViewController.quickLook(_:)), fileList)
        case .properties: (#selector(FileListViewController.showProperties(_:)), fileList)
        case .analyseSpace: (#selector(FileListViewController.analyseSpace(_:)), fileList)
        case .selectAll: (#selector(FileListViewController.selectAllItems(_:)), fileList)
        case .selectNone: (#selector(FileListViewController.selectNone(_:)), fileList)
        case .invertSelection: (#selector(FileListViewController.invertSelection(_:)), fileList)
        case .undo: (Selector(("undo:")), nil)
        case .redo: (Selector(("redo:")), nil)
        case .hiddenFiles: (#selector(AppDelegate.toggleHiddenFiles(_:)), AppDelegate.shared)
        case .newTab: (#selector(newTab(_:)), self)
        case .preview: (#selector(togglePreviewPane(_:)), self)
        case .settings: (#selector(AppDelegate.showSettings(_:)), AppDelegate.shared)
        }
    }

    /// Whether a command can act on what's shown and selected now.
    private func canPerform(_ command: BarCommand) -> Bool {
        let selected = fileList.hasSelection && fileList.location != .trash
        // An opened archive is read-only (copying out and Quick Look extract what they need)
        if fileList.isInArchive {
            switch command {
            case .cut, .paste, .rename, .duplicate, .share, .airDrop, .delete, .compress, .new, .newFolder,
                 .copyPath, .addToFavorites, .terminal, .properties:
                return false
            default: break
            }
        }
        switch command {
        case .cut, .copy, .rename, .duplicate, .share, .delete, .compress, .quickLook: return selected
        case .paste: return FileClipboard.shared.canPaste && fileList.canCreateItems
        case .new, .newFolder: return fileList.canCreateItems
        case .copyPath, .addToFavorites, .terminal: return fileList.directory != nil || fileList.hasSelection
        case .selectNone: return fileList.hasSelection
        case .analyseSpace: return fileList.spaceAnalysisTarget != nil
        default: return true
        }
    }

    /// The command bar as set in Settings, but not over a device's page (its commands are for
    /// folders on the Mac); «Просмотреть» in the toolbar when the bar is off.
    private func updateCommandBarShown() {
        let onDevice: Bool
        if case .device = Location(selectedTab.url) { onDevice = true } else { onDevice = false }
        let shown = Settings.showCommandBar && !onDevice
        commandBar.contextualCommands = ContextualCommand.commands(for: Location(selectedTab.url))
        commandBar.isHidden = !shown
        commandBarHeight.constant = shown ? CommandBar.height : 0
        viewCapsule?.isHidden = Settings.showCommandBar || onDevice
    }

    /// What the commands can act on right now.
    private func updateCommandBar() {
        commandBar.updateState()
    }

    /// "Просмотреть": every view, the hidden files, "apply to all folders".
    private func commandViewMenu() -> NSMenu {
        let menu = NSMenu()
        for mode in ViewMode.allCases {
            let item = menu.addItem(withTitle: mode.title, action: #selector(selectViewMode(_:)), keyEquivalent: "")
            item.target = self
            item.tag = mode.rawValue
            item.image = NSImage(systemSymbolName: mode.symbol, accessibilityDescription: nil)
            item.state = fileList.viewMode == mode ? .on : .off
        }
        menu.addItem(.separator())
        // The folder's own option (Finder's «Show item info»); hidden files and the command bar are
        // in the settings — not a folder's view
        let info = menu.addItem(withTitle: L("Показывать свойства"), action: #selector(FileListViewController.toggleItemInfo(_:)), keyEquivalent: "")
        info.target = fileList
        info.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: nil)
        info.state = fileList.showsItemInfo ? .on : .off
        let preview = menu.addItem(withTitle: L("Панель предпросмотра"), action: #selector(togglePreviewPane(_:)), keyEquivalent: "")
        preview.target = self
        preview.image = NSImage(systemSymbolName: BarCommand.preview.symbol, accessibilityDescription: nil)
        preview.state = filesSplit.isPaneShown ? .on : .off
        menu.addItem(.separator())
        let applyAll = menu.addItem(withTitle: L("Применить ко всем папкам"), action: #selector(applyViewModeToAllFolders(_:)), keyEquivalent: "")
        applyAll.target = self
        applyAll.image = NSImage(systemSymbolName: "rectangle.stack", accessibilityDescription: nil)
        return menu
    }

    /// «Дата изменения ▾», «Дата создания ▾», «Тип ▾», «Расширение ▾», «Размер ▾» over search
    /// results: the values of the field's
    /// filter expression, the current one checked (typed by hand too); a choice rewrites the
    /// expression and searches again.
    private func searchFilterMenu(_ command: ContextualCommand) -> NSMenu? {
        guard command.isMenu else { return nil }
        let text = searchField.stringValue
        let menu = NSMenu()
        let choices = command == .extFilter ? command.choices(extensions: extensionChoices(for: text)) : command.choices
        for (index, choice) in choices.enumerated() {
            let item = menu.addItem(withTitle: choice.title, action: #selector(chooseSearchFilter(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = SearchFilterPick(command: command, choice: choice)
            item.state = command.isChecked(choice, in: text) ? .on : .off
            // «Любой» apart from the values
            if index == 0, choices.count > 1 { menu.addItem(.separator()) }
        }
        if !command.typedChoices.isEmpty { menu.addItem(.separator()) }
        for choice in command.typedChoices {
            let item = menu.addItem(withTitle: choice.title, action: #selector(chooseSearchFilter(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = SearchFilterPick(command: command, choice: choice)
        }
        return menu
    }

    /// The files found by the search without its extension filter: kept when «Расширение ▾» opens
    /// with none, so picking pdf still lists docx & co. to add (the results then show only pdf).
    private var filesBeforeExtensionFilter: (search: String, urls: [URL])?

    /// «Расширение ▾»'s list for the search `text`: the results' extensions — from before the
    /// extension filter when known — and the checked ones.
    private func extensionChoices(for text: String) -> [(name: String, count: Int)] {
        let checked = ContextualCommand.checkedExtensions(in: text)
        let base = SearchSyntax.setting(.ext, to: nil, in: text)
        if checked.isEmpty { filesBeforeExtensionFilter = (base, fileList.listedFileURLs) }
        let urls = filesBeforeExtensionFilter.flatMap { $0.search == base ? $0.urls : nil } ?? fileList.listedFileURLs
        return ContextualCommand.extensionChoices(of: urls, checked: checked)
    }

    /// What a search filter menu item writes.
    private final class SearchFilterPick: NSObject {
        let command: ContextualCommand
        let choice: ContextualCommand.Choice
        init(command: ContextualCommand, choice: ContextualCommand.Choice) {
            self.command = command
            self.choice = choice
        }
    }

    @objc private func chooseSearchFilter(_ sender: NSMenuItem) {
        guard let pick = sender.representedObject as? SearchFilterPick else { return }
        if pick.choice.typed {
            // The key and the comparison, the cursor after them: the search runs as the value is typed
            updateSearchFold(open: true)
            searchField.stringValue = pick.command.text(typing: pick.choice, in: searchField.stringValue)
            window?.makeFirstResponder(searchField)
            searchField.currentEditor()?.selectedRange = NSRange(location: (searchField.stringValue as NSString).length, length: 0)
            return
        }
        let text = pick.command.text(choosing: pick.choice, in: searchField.stringValue)
        updateSearchFold(open: true)
        searchField.stringValue = text
        searchSettle?.cancel()
        search(for: text)
        updateSearchFold()
    }

    /// «Распаковать всё» inside an archive: the whole archive next to it, with the password
    /// already given for it.
    @objc func extractWholeArchive(_ sender: Any?) {
        guard case .archive(let archive, _) = Location(selectedTab.url) else { return NSSound.beep() }
        let browser = fileList.archiveBrowser ?? ArchiveBrowser.existing(for: archive)
        FileCommands.extract(archive, password: browser?.password, window: window)
    }

    /// "…": the less frequent commands (those not on the bar itself).
    private func commandMoreMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let onBar = Set(CommandBarConfig.commands)
        let sections: [[BarCommand]] = [[.compress, .addToFavorites, .copyPath], [.selectAll, .selectNone, .invertSelection], [.properties, .analyseSpace, .settings]]
        for section in sections {
            let commands = section.filter { !onBar.contains($0) }
            guard !commands.isEmpty else { continue }
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            for command in commands {
                guard let (action, target) = barAction(command) else { continue }
                let item = menu.addItem(withTitle: command.title, action: action, keyEquivalent: "")
                item.target = target
                item.image = SidebarConfig.icon(command.symbol, pointSize: 14)
                item.isEnabled = canPerform(command)
            }
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        let customize = menu.addItem(withTitle: L("Настроить панель команд…"), action: #selector(customizeCommandBar(_:)), keyEquivalent: "")
        customize.target = self
        customize.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
        return menu
    }

    /// Finder's «Настроить панель инструментов…»: the bar is arranged by dragging, a sheet holds
    /// every command to choose from.
    @objc func customizeCommandBar(_ sender: Any?) {
        if let customizer { return customizer.makeKeyAndOrderFront(nil) }
        if !Settings.showCommandBar { toggleCommandBar(nil) }
        commandBar.isEditing = true
        window?.layoutIfNeeded()
        let panel = CommandBarCustomizer { [weak self] in
            self?.commandBar.isEditing = false
            self?.customizer = nil
        }
        customizer = panel
        panel.show(under: commandBar)
    }

    private var customizer: CommandBarCustomizer?

    /// ⇧⌘P: this window's preview pane; new windows open with it as it was left.
    @objc func togglePreviewPane(_ sender: Any?) {
        filesSplit.isPaneShown.toggle()
        PreviewPane.isShownByDefault = filesSplit.isPaneShown
        previewToggle.setSelected(filesSplit.isPaneShown, forSegment: 0)
        updatePreviewPane()
        commandBar.updateState()
    }

    /// The pane follows the selection (empty without one); nothing is read while it's hidden, and
    /// hiding it lets go of what it showed (a video stops, it's read afresh when shown again).
    private func updatePreviewPane() {
        guard filesSplit.isPaneShown else { return previewPane.show(selection: []) }
        previewPane.show(selection: fileList.selection)
    }

    #if DEBUG
    var debugPreviewPane: PreviewPane? { filesSplit.isPaneShown ? previewPane : nil }
    var debugPreviewToggle: NSSegmentedControl { previewToggle }
    #endif

    @objc func toggleCommandBar(_ sender: Any?) {
        Settings.showCommandBar.toggle()
        NotificationCenter.default.post(name: .commandBarSettingChanged, object: nil)
    }

    // MARK: - View mode controls

    private func setUpViewModeControls() {
        // Pull-down with every view (Explorer's "View" button)
        // Borderless inside its capsule, with the pull-down arrow
        viewModeButton.isBordered = false
        (viewModeButton.cell as? NSPopUpButtonCell)?.arrowPosition = .arrowAtCenter
        viewModeButton.contentTintColor = .secondaryLabelColor
        viewModeButton.toolTip = L("Вид")
        let menu = viewModeButton.menu!
        menu.addItem(NSMenuItem())  // title item of a pull-down: shows the current view's icon
        for mode in ViewMode.allCases {
            let item = menu.addItem(withTitle: mode.title, action: #selector(selectViewMode(_:)), keyEquivalent: "")
            item.target = self
            item.tag = mode.rawValue
            item.image = NSImage(systemSymbolName: mode.symbol, accessibilityDescription: nil)
        }
        menu.addItem(.separator())
        let info = menu.addItem(withTitle: L("Показывать свойства"), action: #selector(FileListViewController.toggleItemInfo(_:)), keyEquivalent: "")
        info.target = fileList
        info.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: nil)
        let preview = menu.addItem(withTitle: L("Панель предпросмотра"), action: #selector(togglePreviewPane(_:)), keyEquivalent: "")
        preview.target = self
        preview.image = NSImage(systemSymbolName: BarCommand.preview.symbol, accessibilityDescription: nil)
        menu.addItem(.separator())
        let applyAll = menu.addItem(withTitle: L("Применить ко всем папкам"), action: #selector(applyViewModeToAllFolders(_:)), keyEquivalent: "")
        applyAll.target = self
        applyAll.image = NSImage(systemSymbolName: "rectangle.stack", accessibilityDescription: nil)

        // Two quick toggles in the status bar, like Explorer's bottom-right corner
        viewModeToggle.segmentCount = 2
        viewModeToggle.trackingMode = .selectOne
        viewModeToggle.segmentStyle = .texturedRounded
        viewModeToggle.controlSize = .regular
        let toggleSymbol = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        viewModeToggle.setImage(NSImage(systemSymbolName: ViewMode.details.symbol, accessibilityDescription: L("Таблица"))?.withSymbolConfiguration(toggleSymbol), forSegment: 0)
        viewModeToggle.setImage(NSImage(systemSymbolName: ViewMode.largeIcons.symbol, accessibilityDescription: L("Значки"))?.withSymbolConfiguration(toggleSymbol), forSegment: 1)
        viewModeToggle.setWidth(34, forSegment: 0)
        viewModeToggle.setWidth(34, forSegment: 1)
        viewModeToggle.setToolTip(L("Таблица"), forSegment: 0)
        viewModeToggle.setToolTip(L("Значки"), forSegment: 1)
        viewModeToggle.target = self
        viewModeToggle.action = #selector(viewModeToggleChanged(_:))

        previewToggle.segmentCount = 1
        previewToggle.trackingMode = .selectAny
        previewToggle.segmentStyle = .texturedRounded
        previewToggle.controlSize = .regular
        previewToggle.setImage(NSImage(systemSymbolName: BarCommand.preview.symbol, accessibilityDescription: L("Панель предпросмотра"))?
            .withSymbolConfiguration(toggleSymbol), forSegment: 0)
        previewToggle.setWidth(34, forSegment: 0)
        previewToggle.setToolTip(L("Панель предпросмотра (⇧⌘P)"), forSegment: 0)
        previewToggle.target = self
        previewToggle.action = #selector(togglePreviewPane(_:))
    }

    private func updateViewModeControls() {
        let mode = fileList.viewMode
        let titleItem = viewModeButton.menu?.items.first
        titleItem?.image = NSImage(systemSymbolName: mode.symbol, accessibilityDescription: mode.title)?
            .withSymbolConfiguration(.init(hierarchicalColor: .secondaryLabelColor))
        titleItem?.title = ""
        for item in viewModeButton.menu?.items.dropFirst() ?? [] where item.action == #selector(selectViewMode(_:)) {
            item.state = item.tag == mode.rawValue ? .on : .off
        }
        viewModeToggle.selectedSegment = (fileList.deviceFilesAsIcons ?? (mode != .details)) ? 1 : 0
        updateViewModeToggleEnabled()
        if mode != .details { lastIconMode = mode }
    }

    /// Off on a device's «Основные» and «Фото»: they have one look.
    private func updateViewModeToggleEnabled() {
        let enabled = !fileList.deviceTabWithoutViews
        if viewModeToggle.isEnabled != enabled { viewModeToggle.isEnabled = enabled }
    }

    @objc func selectViewMode(_ sender: Any?) {
        guard let tag = (sender as? NSMenuItem)?.tag, let mode = ViewMode(rawValue: tag) else { return }
        fileList.viewMode = mode
    }

    @objc private func applyViewModeToAllFolders(_ sender: Any?) {
        fileList.applyViewModeToAllFolders()
    }

    /// The grid button switches to icons of the size used last (it doesn't pick a size).
    @objc private func viewModeToggleChanged(_ sender: NSSegmentedControl) {
        // A device's page: its files as the tree or as folders' icons
        if fileList.deviceFilesAsIcons != nil { return fileList.setDeviceFilesAsIcons(sender.selectedSegment == 1) }
        fileList.viewMode = sender.selectedSegment == 0 ? .details : lastIconMode
    }

    /// The icon view last used in this window (the saved default before that).
    private var lastIconMode: ViewMode {
        get { storedIconMode ?? (ViewMode.saved == .details ? .mediumIcons : ViewMode.saved) }
        set { storedIconMode = newValue }
    }
    private var storedIconMode: ViewMode?

    // MARK: - Showing the current tab

    private func showSelectedTab() {
        let tab = selectedTab
        // Leaving the address bar mid-edit (tab switch, sidebar click…) drops the edit and its selection
        if pathField.currentEditor() != nil { window?.makeFirstResponder(fileList.focusView) }
        pathField.stringValue = Location(tab.url).addressText
        breadcrumbs.show(Location(tab.url))
        // The field shows the query of a results tab; typing in it refines the search in place
        if case .search(let request) = Location(tab.url) {
            if searchField.stringValue != request.text { searchField.stringValue = request.text }
        } else {
            searchSettle?.cancel()
            searchField.stringValue = ""
        }
        searchField.placeholderString = Settings.searchWholeMac ? L("Поиск на Mac") : L("Поиск: %@", searchFolder.displayName)
        // No search inside an archive (its column filters work)
        let inArchive = tab.location.isArchive
        searchField.isEnabled = !inArchive
        searchButton.isEnabled = !inArchive
        if inArchive { searchField.placeholderString = L("Поиск в архиве недоступен") }
        updateSearchFold()
        // (With the tab's own column filters: switching tabs keeps each one's)
        fileList.load(tab.url, select: tab.pendingSelection, filters: tab.columnFilters)
        tab.pendingSelection = []
        updateCommandBarShown()
        updateViewModeControls()
        backButton.isEnabled = tab.canGoBack
        forwardButton.isEnabled = tab.canGoForward
        upButton.isEnabled = tab.canGoUp
        window?.title = tab.title
        sidebar.highlight(tab.url)
        tabBar.reload()
        Self.forgetUnshownArchives()
    }

    /// Archives (their listings and passwords) no tab of any window shows any more are forgotten.
    static func forgetUnshownArchives() {
        let urls = AppDelegate.shared.windowControllers.flatMap { $0.tabs.map(\.url) }
        ArchiveBrowser.keepOnly(ArchiveBrowser.archives(shownBy: urls))
    }

    @objc func connectToServer(_ sender: Any?) {
        connectToServer(prefilled: nil)
    }

    /// ⌘K with an address in it (an SSH computer's «Подключиться как…»), from the front window.
    static func connectToServer(prefilled: String) {
        let front = NSApp.keyWindow?.windowController as? ExplorerWindowController ?? AppDelegate.shared.windowControllers.first
        if let front { front.connectToServer(prefilled: prefilled) } else {
            NetworkMounter.askAndMount(prefilled: prefilled) { mounted in
                if let mounted { _ = AppDelegate.shared.openWindow(at: mounted) }
            }
        }
    }

    func connectToServer(prefilled: String?) {
        // (The window may be gone by the time the server answers: then a new one shows it)
        NetworkMounter.askAndMount(prefilled: prefilled) { [weak self] mounted in
            guard let mounted else { return }
            if let self, self.window?.isVisible == true {
                self.navigate(to: mounted)
                self.window?.makeKeyAndOrderFront(nil)
            } else {
                _ = AppDelegate.shared.openWindow(at: mounted)
            }
        }
    }

    @objc func goToNetwork(_ sender: Any?) { navigate(to: Places.networkURL) }
    @objc func goToTrash(_ sender: Any?) { navigate(to: Places.trashURL) }
    @objc func openAirDrop(_ sender: Any?) { Places.openAirDrop() }

    /// Tabs showing an SSH computer because its folder wasn't connected when they opened: back
    /// in that folder (where they were in it) now that it is.
    func returnToSSHFolder(_ volume: URL, of server: URL) {
        let volumePath = volume.standardizedFileURL.path
        var changed = false
        for (index, tab) in tabs.enumerated() where tab.location == .server(server) {
            let was = SSHFolders.waitingTabs.first { $0.value == server && ($0.key == volumePath || $0.key.hasPrefix(volumePath + "/")) }
            if let was { SSHFolders.waitingTabs[was.key] = nil }
            let target = was.map { URL(fileURLWithPath: $0.key) }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? volume
            tab.replace(with: target)
            changed = true
            if index == selectedIndex { showSelectedTab() }
        }
        if changed { tabBar.reload() }
        // A tab that stayed in it while it was connected again (its rclone had gone): shown anew
        if !changed, selectedTab.url.isFileURL {
            let path = selectedTab.url.standardizedFileURL.path
            if path == volumePath || path.hasPrefix(volumePath + "/") { showSelectedTab() }
        }
    }

    /// An SSH folder lost (its server out of reach): its tabs wait on the server's page, which
    /// says so, and come back to where they were when it's connected again (returnToSSHFolder).
    func waitForServer(_ server: URL, volume: URL) {
        let root = volume.standardizedFileURL.path
        var changed = false
        for (index, tab) in tabs.enumerated() where tab.url.isFileURL {
            let path = tab.url.standardizedFileURL.path
            guard path == root || path.hasPrefix(root + "/") else { continue }
            SSHFolders.waitingTabs[path] = server
            tab.replace(with: server)
            changed = true
            if index == selectedIndex { showSelectedTab() }
        }
        if changed { tabBar.reload() }
    }

    /// The server's last share was ejected: its tabs show "Сеть" instead of a list of nothing.
    func leaveServer(_ server: URL, volumes: [URL] = []) {
        let paths = volumes.map(\.standardizedFileURL.path)
        func inShare(_ tab: ExplorerTab) -> Bool {
            guard tab.url.isFileURL else { return false }
            let path = tab.url.standardizedFileURL.path
            return paths.contains { path == $0 || path.hasPrefix($0 + "/") }
        }
        for (index, tab) in tabs.enumerated() where tab.location == .server(server) || inShare(tab) {
            tab.navigate(to: Places.networkURL)
            if index == selectedIndex { showSelectedTab() }
        }
        tabBar.reload()
    }

    /// A share that dropped (not ejected): its tabs show its server, where it's opened again.
    func leaveVolume(_ volume: URL, for server: URL) {
        let root = volume.standardizedFileURL.path
        var changed = false
        for (index, tab) in tabs.enumerated() {
            guard let directory = Location(tab.url).directory?.standardizedFileURL.path,
                  directory == root || directory.hasPrefix(root + "/") else { continue }
            tab.navigate(to: server)
            changed = true
            if index == selectedIndex { showSelectedTab() }
        }
        if changed { tabBar.reload() }
    }

    func navigate(to url: URL) {
        // A share (from the path's "›") or an SSH folder is mounted, never handed to macOS
        // (Terminal takes ssh:// links)
        if Places.isServer(url), !Places.listsShares(url) {
            return fileList(fileList, open: url, in: .current)
        }
        guard Location(url).isBrowsable else {
            NSWorkspace.shared.open(url)
            return
        }
        selectedTab.navigate(to: url)
        showSelectedTab()
    }

    // MARK: - Tabs

    func selectTab(at index: Int) {
        guard index != selectedIndex, tabs.indices.contains(index) else { return }
        selectedIndex = index
        showSelectedTab()
    }

    /// Brings a tab forward (shown again even if it's the current one), with `urls` selected in it.
    func showTab(at index: Int, selecting urls: [URL]) {
        guard tabs.indices.contains(index) else { return }
        // Already in front and nothing to select: left as it is (scrolled where it was)
        if index == selectedIndex && urls.isEmpty { return }
        tabs[index].pendingSelection = urls
        selectedIndex = index
        showSelectedTab()
    }

    func addTab(url: URL, select: Bool = true) {
        tabs.insert(ExplorerTab(url: url), at: selectedIndex + 1)
        if select {
            selectedIndex += 1
            showSelectedTab()
        } else {
            tabBar.reload()
        }
    }

    func closeTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        if tabs.count == 1 {
            window?.close()
            return
        }
        let wasSelected = index == selectedIndex
        AppDelegate.shared.noteClosedTab(tabs[index].url, in: self, at: index)
        tabs.remove(at: index)
        if index < selectedIndex || selectedIndex >= tabs.count { selectedIndex -= 1 }
        if wasSelected { showSelectedTab() } else { tabBar.reload() }
        Self.forgetUnshownArchives()
    }

    func moveTab(from source: Int, to destination: Int) {
        let selected = selectedTab
        let tab = tabs.remove(at: source)
        tabs.insert(tab, at: destination)
        selectedIndex = tabs.firstIndex { $0 === selected } ?? 0
        tabBar.reload()
    }

    /// Removes the tab and opens it in a new window of the same size. Returns that window.
    func detachTab(at index: Int) -> NSWindow {
        let tab = tabs[index]
        closeTab(at: index)
        let size = window?.frame.size ?? NSSize(width: 1000, height: 640)
        let controller = AppDelegate.shared.openWindow(with: [tab], origin: .zero)
        controller.window?.setFrame(NSRect(origin: .zero, size: size), display: true)
        return controller.window!
    }

    func insertTabs(_ newTabs: [ExplorerTab], at index: Int) {
        let index = min(max(index, 0), tabs.count)
        tabs.insert(contentsOf: newTabs, at: index)
        selectedIndex = index
        showSelectedTab()
    }

    // MARK: - Actions

    @objc func newTab(_ sender: Any?) {
        // The place new windows open at (Settings ▸ Основные)
        addTab(url: Settings.startURL)
    }

    @objc func closeCurrentTab(_ sender: Any?) {
        closeTab(at: selectedIndex)
    }

    @objc func selectNextTab(_ sender: Any?) {
        selectTab(at: (selectedIndex + 1) % tabs.count)
    }

    @objc func selectPreviousTab(_ sender: Any?) {
        selectTab(at: (selectedIndex - 1 + tabs.count) % tabs.count)
    }

    @objc func goBack(_ sender: Any?) {
        selectedTab.goBack()
        showSelectedTab()
    }

    @objc func goForward(_ sender: Any?) {
        selectedTab.goForward()
        showSelectedTab()
    }

    @objc func goUp(_ sender: Any?) {
        selectedTab.goUp()
        showSelectedTab()
    }

    @objc func refresh(_ sender: Any?) {
        #if DEBUG
        Self.debugRefreshes += 1
        #endif
        fileList.reload()
    }

    /// Вид ▸ Полноэкранный режим (⌃⌘F).
    @objc func toggleFullScreenMode(_ sender: Any?) {
        #if DEBUG
        // Scenarios count it instead: a real full screen would switch the user's Spaces
        if Scenario.isRequested { Self.debugFullScreenToggles += 1; return }
        #endif
        window?.toggleFullScreen(sender)
    }

    #if DEBUG
    /// The names of the tags the list shows on each file now.
    var debugShownTags: [String: [String]] { fileList.debugShownTags }
    var debugShowsFinderLook: Bool { fileList.debugShowsFinderLook }
    static var debugRefreshes = 0
    static var debugFullScreenToggles = 0
    #endif

    /// ⌘L, F4, a click beside the breadcrumbs: type a path (the whole current one selected).
    @objc func focusPathField(_ sender: Any?) {
        breadcrumbs.isHidden = true
        pathField.isHidden = false
        window?.makeFirstResponder(pathField)
        pathField.currentEditor()?.selectAll(nil)
    }

    /// Explorer's address bar menu.
    private func addressMenu() -> NSMenu {
        let menu = NSMenu()
        let url = selectedTab.url
        let path = url.isFileURL ? url.path : nil
        func add(_ title: String, _ action: Selector, _ symbol: String, enabled: Bool = true) {
            let item = menu.addItem(withTitle: title, action: enabled ? action : nil, keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        add(L("Копировать адрес"), #selector(copyAddress(_:)), "doc.on.doc", enabled: path != nil)
        add(L("Копировать адрес как URL"), #selector(copyAddressAsURL(_:)), "link", enabled: path != nil)
        add(L("Изменить адрес"), #selector(focusPathField(_:)), "pencil")
        menu.addItem(.separator())
        if let path, URL(fileURLWithPath: path).isBrowsableDirectory, !SidebarConfig.isFavorite(url) {
            add(L("Добавить в избранное"), #selector(addCurrentFolderToFavorites(_:)), "star")
        }
        add(L("Очистить историю переходов"), #selector(clearBrowsingHistory(_:)), "clock.arrow.circlepath",
            enabled: tabs.contains { $0.canGoBack || $0.canGoForward })
        MenuStyle.decorate(menu)
        return menu
    }

    @objc private func copyAddress(_ sender: Any?) {
        guard selectedTab.url.isFileURL else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(selectedTab.url.path, forType: .string)
    }

    @objc private func copyAddressAsURL(_ sender: Any?) {
        guard selectedTab.url.isFileURL else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(selectedTab.url.absoluteString, forType: .string)
    }

    @objc func addCurrentFolderToFavorites(_ sender: Any?) {
        guard selectedTab.url.isFileURL else { return }
        SidebarConfig.pin(selectedTab.url)
    }

    /// Back / forward of every tab of this window start afresh.
    @objc private func clearBrowsingHistory(_ sender: Any?) {
        tabs.forEach { $0.clearHistory() }
        backButton.isEnabled = false
        forwardButton.isEnabled = false
    }

    /// Back to the breadcrumbs once the field lets go.
    private func endAddressEditing() {
        pathField.isHidden = true
        breadcrumbs.isHidden = false
    }

    // MARK: - Search

    private var searchSettle: DispatchWorkItem?

    /// Runs the search a moment after typing stops (each keystroke would start a Spotlight query).
    @objc private func searchChanged(_ sender: NSSearchField) {
        searchSettle?.cancel()
        let text = sender.stringValue
        let work = DispatchWorkItem { [weak self] in self?.search(for: text) }
        searchSettle = work
        // Return (or picking a recent search) searches right away
        let immediate = NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.keyCode == 36
        DispatchQueue.main.asyncAfter(deadline: .now() + (immediate ? 0 : 0.35), execute: work)
    }

    /// The folder searches start from: the current one, or the one the current results are for.
    private var searchFolder: URL {
        switch Location(selectedTab.url) {
        case .search(let request): request.folder ?? FileManager.default.homeDirectoryForCurrentUser
        case let location: location.directory ?? FileManager.default.homeDirectoryForCurrentUser
        }
    }

    private func search(for rawText: String) {
        let text = rawText.trimmingCharacters(in: .whitespaces)
        let tab = selectedTab
        let current = Location(tab.url)
        guard !text.isEmpty else {
            // Cleared: back to the folder the search was made in
            if case .search(let request) = current {
                if tab.canGoBack { tab.goBack() } else if let folder = request.folder { tab.navigate(to: folder) }
                showSelectedTab()
            }
            return
        }
        let request = SearchRequest(text: text, folder: searchFolder, wholeMac: Settings.searchWholeMac, contents: Settings.searchContents,
                                    subfolders: !Settings.searchFolderOnly)
        if case .search(let old) = current {
            guard old != request else { return }
            // Refining the query replaces the results; Back still leads to the folder
            tab.replace(with: request.url)
        } else {
            tab.navigate(to: request.url)
        }
        if !searchField.recentSearches.contains(text) {
            searchField.recentSearches = Array(([text] + searchField.recentSearches).prefix(searchField.maximumRecents))
        }
        showSelectedTab()
    }

    // ⌘X / ⌘C / ⌘V wherever the focus is in the window (the sidebar, a button…): the file list
    // isn't in the responder chain then, and the commands would do nothing
    @objc func paste(_ sender: Any?) { fileList.paste(sender) }
    @objc func copy(_ sender: Any?) { fileList.copy(sender) }
    @objc func cut(_ sender: Any?) { fileList.cut(sender) }

    @objc func focusSearchField(_ sender: Any?) {
        guard searchField.isEnabled else { return NSSound.beep() }
        // (A hidden field can't take the focus: unfold it first)
        updateSearchFold(open: true)
        window?.makeFirstResponder(searchField)
    }

    /// The search field is a magnifier circle while it's empty and not being typed in; the field
    /// itself otherwise (`open`: about to get the focus).
    private func updateSearchFold(open: Bool = false) {
        let folded = !open && searchField.stringValue.isEmpty && searchField.currentEditor() == nil
        guard let searchCircle, folded != searchFolded || searchField.isHidden == searchCircle.isHidden else { return }
        searchFolded = folded
        // Both are shown while one fades into the other; the one faded out goes away at the end
        // (unless the fold turned back meanwhile)
        searchField.isHidden = false
        searchCircle.isHidden = false
        let width = folded ? searchCircle.fittingSize.width : Self.searchOpenWidth
        guard window?.isVisible == true else {
            searchWidth.constant = width
            searchField.alphaValue = folded ? 0 : 1
            searchCircle.alphaValue = folded ? 1 : 0
            searchField.isHidden = folded
            searchCircle.isHidden = !folded
            return
        }
        // The constraint is animated, not the frames: the row is laid out afresh each frame (an
        // implicit frame animation made the breadcrumbs, rebuilt on layout, fly in from below)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            searchWidth.animator().constant = width
            searchField.animator().alphaValue = folded ? 0 : 1
            searchCircle.animator().alphaValue = folded ? 1 : 0
        }, completionHandler: { [weak self] in
            guard let self, let circle = self.searchCircle else { return }
            self.searchField.isHidden = self.searchFolded
            circle.isHidden = !self.searchFolded
        })
    }

    #if DEBUG
    var debugSearchFolded: Bool { searchFolded }
    func debugSearchOptionsMenu() -> NSMenu { searchOptionsMenu() }
    func debugSearchEditMenu() -> NSMenu { searchEditMenu() }
    func debugPathEditMenu() -> NSMenu { pathEditMenu() }
    #endif

    private static var isScenarioRun: Bool {
        #if DEBUG
        Scenario.isRequested
        #else
        false
        #endif
    }

    /// The magnifier's menu: where to search, what to match, filters, recent searches.
    private func searchOptionsMenu() -> NSMenu {
        let menu = NSMenu()
        func option(_ title: String, _ action: Selector, on: Bool) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.state = on ? .on : .off
        }
        menu.addItem(.sectionHeader(title: L("Где искать")))
        option(L("В этой папке и вложенных"), #selector(searchInFolder(_:)), on: !Settings.searchWholeMac && !Settings.searchFolderOnly)
        option(L("Только в этой папке"), #selector(searchInFolderOnly(_:)), on: !Settings.searchWholeMac && Settings.searchFolderOnly)
        option(L("На всём Mac"), #selector(searchWholeMac(_:)), on: Settings.searchWholeMac)
        menu.addItem(.sectionHeader(title: L("Что искать")))
        option(L("Имена и содержимое"), #selector(searchNamesAndContents(_:)), on: Settings.searchContents)
        option(L("Только имена"), #selector(searchNamesOnly(_:)), on: !Settings.searchContents)
        // Filters, as the command bar's over search results: each a submenu of its values and of
        // what can be typed («Больше…» writes `размер:>` to type the size)
        menu.addItem(.sectionHeader(title: L("Фильтры")))
        // (Not «Тип»: kinds are on the command bar over the results; here it only got in the way)
        for command in [ContextualCommand.dateFilter, .createdFilter, .extFilter, .sizeFilter] {
            guard let key = command.filterKey else { continue }
            let item = menu.addItem(withTitle: command.title, action: nil, keyEquivalent: "")
            item.submenu = searchFilterMenu(command)
            item.state = SearchSyntax.expressions(in: searchField.stringValue).contains { $0.key == key && $0.filter != nil } ? .on : .off
        }
        menu.addItem(.separator())
        addRecentSearches(to: menu)
        MenuStyle.decorate(menu)
        return menu
    }

    /// Right-click in the search field: editing, then the recent searches.
    private func searchEditMenu() -> NSMenu {
        let menu = MenuStyle.textEditingMenu()
        menu.addItem(.separator())
        addRecentSearches(to: menu)
        MenuStyle.decorate(menu)
        return menu
    }

    /// Right-click in the address bar while typing a path.
    private func pathEditMenu() -> NSMenu {
        let menu = MenuStyle.textEditingMenu(pasteAndGo: (#selector(pasteAndGo(_:)), self))
        menu.addItem(.separator())
        let clear = menu.addItem(withTitle: L("Очистить историю переходов"),
                                 action: tabs.contains { $0.canGoBack || $0.canGoForward } ? #selector(clearBrowsingHistory(_:)) : nil, keyEquivalent: "")
        clear.target = self
        clear.image = MenuStyle.symbol("clock.arrow.circlepath")
        MenuStyle.decorate(menu)
        return menu
    }

    /// The path on the clipboard replaces the typed one and is opened.
    @objc private func pasteAndGo(_ sender: Any?) {
        guard let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return }
        pathField.stringValue = text
        commitPath()
    }

    private func addRecentSearches(to menu: NSMenu) {
        menu.addItem(.sectionHeader(title: L("Недавние запросы")))
        let recents = searchField.recentSearches
        if recents.isEmpty {
            menu.addItem(withTitle: L("Нет недавних запросов"), action: nil, keyEquivalent: "")
        }
        let clear = NSMenuItem(title: L("Очистить историю поиска"),
                               action: recents.isEmpty ? nil : #selector(clearSearchHistory(_:)), keyEquivalent: "")
        clear.target = self
        clear.image = MenuStyle.symbol("trash")
        for text in recents {
            // A row with a cross on the right: the text searches again, the cross forgets the query
            let item = NSMenuItem(title: text, action: #selector(repeatSearch(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = text
            item.view = RemovableRowView(title: text, icon: MenuStyle.symbol("clock"), removeTip: L("Удалить из истории"),
                onRemove: { [weak self, weak menu, weak clear] row in
                    guard let self else { return }
                    self.searchField.recentSearches.removeAll { $0 == text }
                    menu?.removeItem(row)
                    if self.searchField.recentSearches.isEmpty {
                        clear?.action = nil
                        if let menu, let index = clear.map(menu.index(of:)), index >= 0 {
                            menu.insertItem(withTitle: L("Нет недавних запросов"), action: nil, keyEquivalent: "", at: index)
                            MenuStyle.decorate(menu)
                        }
                    }
                })
            menu.addItem(item)
        }
        menu.addItem(clear)
    }

    @objc private func repeatSearch(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String else { return }
        updateSearchFold(open: true)
        searchField.stringValue = text
        searchSettle?.cancel()
        search(for: text)
    }

    @objc private func clearSearchHistory(_ sender: Any?) {
        searchField.recentSearches = []
    }

    @objc private func searchInFolder(_ sender: Any?) { setSearchOptions(wholeMac: false, folderOnly: false) }
    @objc private func searchInFolderOnly(_ sender: Any?) { setSearchOptions(wholeMac: false, folderOnly: true) }
    @objc private func searchWholeMac(_ sender: Any?) { setSearchOptions(wholeMac: true) }
    @objc private func searchNamesAndContents(_ sender: Any?) { setSearchOptions(contents: true) }
    @objc private func searchNamesOnly(_ sender: Any?) { setSearchOptions(contents: false) }

    /// Changing an option re-runs the current search with it.
    private func setSearchOptions(wholeMac: Bool? = nil, folderOnly: Bool? = nil, contents: Bool? = nil) {
        if let wholeMac { Settings.searchWholeMac = wholeMac }
        if let folderOnly { Settings.searchFolderOnly = folderOnly }
        if let contents { Settings.searchContents = contents }
        searchField.placeholderString = Settings.searchWholeMac ? L("Поиск на Mac") : L("Поиск: %@", searchFolder.displayName)
        if case .search = Location(selectedTab.url) { search(for: searchField.stringValue) }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(paste(_:)), #selector(copy(_:)), #selector(cut(_:)): return fileList.validateMenuItem(menuItem)
        case #selector(goBack(_:)): return selectedTab.canGoBack
        case #selector(goForward(_:)): return selectedTab.canGoForward
        case #selector(goUp(_:)): return selectedTab.canGoUp
        case #selector(selectNextTab(_:)), #selector(selectPreviousTab(_:)): return tabs.count > 1
        case #selector(selectViewMode(_:)):
            menuItem.state = menuItem.tag == fileList.viewMode.rawValue ? .on : .off
            return true
        case #selector(togglePreviewPane(_:)):
            menuItem.state = filesSplit.isPaneShown ? .on : .off
            return true
        default: return true
        }
    }

    // MARK: - Path field

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        // Esc in the search field: drop the search (back to the folder) and leave the field
        if control === searchField, selector == #selector(NSResponder.cancelOperation(_:)) {
            searchField.stringValue = ""
            search(for: "")
            window?.makeFirstResponder(fileList.focusView)
            return true
        }
        guard control === pathField else { return false }
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            commitPath()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            pathField.stringValue = Location(selectedTab.url).addressText
            window?.makeFirstResponder(fileList.focusView)
            return true
        default:
            return false
        }
    }

    func controlTextDidBeginEditing(_ obj: Notification) {
        guard (obj.object as? NSTextField) === pathField else { return }
        addressCapsule.isFocused = true
    }

    private var clickAwayMonitor: Any?

    /// While a path or a search is typed, a click anywhere else in the window (empty space
    /// included, which takes no focus of its own) lets the field go, as Esc does; an empty search
    /// then folds back to its circle. The click itself still goes on.
    private func watchClicksAwayFromFields() {
        guard clickAwayMonitor == nil else { return }
        clickAwayMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self, let window = self.window, event.window === window else { return event }
            for (field, area) in [(self.pathField, self.addressCapsule), (self.searchField, self.searchField)] as [(NSTextField, NSView)]
            where field.currentEditor() != nil {
                if !area.bounds.contains(area.convert(event.locationInWindow, from: nil)) {
                    window.makeFirstResponder(self.fileList.focusView)
                }
            }
            return event
        }
    }

    private func stopWatchingClicksAwayFromFields() {
        if let monitor = clickAwayMonitor { NSEvent.removeMonitor(monitor) }
        clickAwayMonitor = nil
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        if (obj.object as? NSTextField) === searchField {
            // After the field editor has let go (`currentEditor` is still set during this call)
            DispatchQueue.main.async { [weak self] in self?.updateSearchFold() }
            return
        }
        guard (obj.object as? NSTextField) === pathField else { return }
        addressCapsule.isFocused = false
        endAddressEditing()
        pathField.stringValue = Location(selectedTab.url).addressText
    }

    /// Accepts "/path", "~/path", "file:///path" and a server ("smb://NAS/share"). A file path
    /// reveals the file in its folder.
    private func commitPath() {
        let raw = pathField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if let server = URL(string: raw), Places.isServer(server), server.host != nil {
            window?.makeFirstResponder(fileList.focusView)
            // The server shown now, as the address bar spells it: stay
            guard raw != Location(selectedTab.url).addressText else { return }
            fileList(fileList, open: server, in: .current)
            return
        }
        let path: String
        if raw.hasPrefix("file://"), let url = URL(string: raw) {
            path = url.path
        } else {
            path = (raw as NSString).expandingTildeInPath
        }
        // A path through an archive («…/file.zip/folder»): that folder of it
        if !path.isEmpty, !FileManager.default.fileExists(atPath: path) || ArchiveBrowser.canBrowse(URL(fileURLWithPath: path)),
           let place = ArchivePlace.typed(path) {
            window?.makeFirstResponder(fileList.focusView)
            return navigate(to: place.url)
        }
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else {
            NSSound.beep()
            return
        }
        let url = URL(fileURLWithPath: path)
        window?.makeFirstResponder(fileList.focusView)
        if url.isBrowsableDirectory {
            navigate(to: url)
        } else {
            selectedTab.pendingSelection = [url]
            selectedTab.navigate(to: url.deletingLastPathComponent())
            showSelectedTab()
        }
    }

    // MARK: - Shortcuts from Windows

    /// Keys handled before the focused view sees them. Always: ⌃Tab / ⌃⇧Tab switch tabs, ⌃1…9
    /// picks a tab. With "Клавиши как в Windows": F3 search, F4 / ⌥D address bar, F5 refresh,
    /// Delete → Trash, ⇧Delete → delete for good, ⌥← ⌥→ ⌥↑ back / forward / up,
    /// ⇧F10 context menu. Keys that edit text (arrows, Delete, ⌥D) are left to text fields.
    func handleShortcut(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let typing = window?.firstResponder is NSTextView
        switch (event.keyCode, modifiers) {
        case (48, [.control]): selectNextTab(nil); return true                       // ⌃Tab
        case (48, [.control, .shift]): selectPreviousTab(nil); return true           // ⌃⇧Tab
        case (_, [.control]) where Int(event.charactersIgnoringModifiers ?? "").map({ (1...9).contains($0) }) == true:
            guard let number = Int(event.charactersIgnoringModifiers ?? "") else { return false }
            // ⌃9 is the last tab, like in browsers
            selectTab(at: number == 9 ? tabs.count - 1 : min(number - 1, tabs.count - 1))
            return true
        case (36, [.option]) where !typing, (76, [.option]) where !typing:           // ⌥Enter: properties, like Alt+Enter
            fileList.showProperties(nil)
            return true
        default: break
        }
        guard Settings.windowsKeys else { return false }
        switch (event.keyCode, modifiers) {
        case (99, []): focusSearchField(nil)                                          // F3
        case (118, []): focusPathField(nil)                                           // F4
        case (96, []): refresh(nil)                                                   // F5
        case (109, [.shift]): fileList.showContextMenuForSelection()                  // ⇧F10
        case (2, [.option]) where !typing: focusPathField(nil)                        // ⌥D
        case (123, [.option]) where !typing: goBack(nil)                              // ⌥←
        case (124, [.option]) where !typing: goForward(nil)                           // ⌥→
        case (126, [.option]) where !typing: goUp(nil)                                // ⌥↑
        case (117, []) where !typing: fileList.moveToTrash(nil)                       // Delete
        case (117, [.shift]) where !typing: fileList.deleteSelectedForever()          // ⇧Delete
        default: return false
        }
        return true
    }

    // MARK: - FileListDelegate

    func fileList(_ list: FileListViewController, open url: URL, in target: FileListViewController.OpenTarget) {
        // A share of a server: mount it (the system login if needed), then show it. A whole
        // server is shown as a list of its shares (an NFS or FTP one mounts as it is)
        if Places.isServer(url), !Places.listsShares(url) {
            if !Places.isServerRoot(url), let mounted = NetworkMounter.existingMount(for: url) {
                return fileList(list, open: mounted, in: target)
            }
            // (Seconds for a server far away or slow: the server's page says it's connecting)
            let name = SSHAddress(url: url)?.displayName ?? Places.shareName(of: url)
            list.connecting = name.isEmpty ? Places.serverName(of: url) : name
            NetworkMounter.mount(url) { [weak self] mounted in
                list.connecting = nil
                guard let self, let mounted else { return }
                self.fileList(list, open: mounted, in: target)
            }
            return
        }
        // Inside an archive: a folder of it is shown like any folder; a file of it is opened by its browser
        if let place = ArchivePlace(url: url) {
            if let browser = ArchiveBrowser.existing(for: place.archive), let index = browser.index, !index.isFolder(place.path) {
                return browser.openFile(at: place.path, in: window)
            }
            switch target {
            case .current: navigate(to: url)
            case .newTab: addTab(url: url, select: false)
            case .newWindow: AppDelegate.shared.openWindow(at: url)
            }
            return
        }
        // An alias opens what it points to. An archive opens as a folder (Settings ▸ Основные can
        // make double-click extract it next to itself, like Finder; a new tab or window still
        // shows it as a folder)
        let url = FileCommands.resolved(url)
        if ArchiveBrowser.opensAsFolder(url) || (target != .current && ArchiveBrowser.canBrowse(url)) {
            return fileList(list, open: ArchivePlace(archive: url).url, in: target)
        }
        if FileCommands.canExtract(url), target == .current {
            FileCommands.extract(url)
            return
        }
        // An ISO (CDR, IMG) is mounted and its volume shown, like a folder; a DMG stays the system's
        if DiskImages.isMountable(url) {
            DiskImages.mount(url) { [weak self] volume in
                guard let self, let volume else { return }
                self.fileList(list, open: volume, in: target)
            }
            return
        }
        guard Location(url).isBrowsable else {
            NSWorkspace.shared.open(url)
            return
        }
        switch target {
        case .current: navigate(to: url)
        case .newTab: addTab(url: url, select: false)
        case .newWindow: AppDelegate.shared.openWindow(at: url)
        }
    }

    /// "Показать в папке" for a search result: its folder, with it selected.
    func fileList(_ list: FileListViewController, reveal url: URL) {
        // (An archive's item: its folder in the archive — the archive's own top, the folder it's in)
        if let up = ArchivePlace(url: url)?.up {
            selectedTab.pendingSelection = [up.select]
            return navigate(to: up.url)
        }
        selectedTab.pendingSelection = [url]
        navigate(to: url.deletingLastPathComponent())
    }

    /// An archive's password was cancelled: back where the user was (or, with nowhere to go back
    /// to, the archive's folder with the archive selected).
    func fileList(_ list: FileListViewController, didCancelArchive place: ArchivePlace) {
        let tab = selectedTab
        guard list.location == tab.location else { return }
        if tab.canGoBack {
            tab.goBack()
        } else {
            tab.pendingSelection = [place.archive]
            tab.replace(with: place.archive.deletingLastPathComponent())
        }
        showSelectedTab()
    }

    func fileList(_ list: FileListViewController, browse package: URL) {
        browse(package)
    }

    /// Shows a package (an app, a bundle) as a folder — `navigate` would open it.
    func browse(_ package: URL) {
        selectedTab.navigate(to: package)
        showSelectedTab()
    }

    func fileListGoUp(_ list: FileListViewController) {
        goUp(nil)
    }

    func fileList(_ list: FileListViewController, didUpdateStatus status: String) {
        statusLabel.stringValue = status
        filterStatus.show(list.filters.summary)
        updateCommandBar()
        updatePreviewPane()
    }

    func fileList(_ list: FileListViewController, didChangeFilters filters: FileFilters) {
        guard list.location == selectedTab.location else { return }
        selectedTab.columnFilters = filters
    }

    func fileList(_ list: FileListViewController, didChangeViewMode mode: ViewMode) {
        updateViewModeControls()
    }

    // MARK: - NSSplitViewDelegate

    /// The sidebar's width: what the user last dragged it to (200 pt at first), for every window.
    static var sidebarWidth: CGFloat {
        get { CGFloat(AppDefaults.store.object(forKey: "sidebarWidth") as? Double ?? 200) }
        set { AppDefaults.store.set(Double(newValue), forKey: "sidebarWidth") }
    }

    private var applyingSidebarWidth = false

    func splitViewDidResizeSubviews(_ notification: Notification) {
        // Only the user's drag counts (not window resizing or the initial layout)
        guard !applyingSidebarWidth, NSApp.currentEvent?.type == .leftMouseDragged else { return }
        Self.sidebarWidth = sidebar.view.frame.width
    }

    static let minimumSidebarWidth: CGFloat = 170

    /// Moves the window fully onto a monitor if most of it is off every monitor.
    func keepOnScreen() {
        guard let window, !window.styleMask.contains(.fullScreen),
              let frame = WindowPlacement.fitted(window.frame, visibleFrames: NSScreen.screens.map(\.visibleFrame)) else { return }
        window.setFrame(frame, display: true, animate: false)
    }

    /// Window resized: the sidebar keeps its width (at least the minimum), the files get the rest.
    func splitView(_ splitView: NSSplitView, resizeSubviewsWithOldSize oldSize: NSSize) {
        guard splitView.subviews.count == 2 else { return splitView.adjustSubviews() }
        let (side, main) = (splitView.subviews[0], splitView.subviews[1])
        let total = splitView.bounds.width - splitView.dividerThickness
        let width = min(max(side.frame.width, Self.minimumSidebarWidth), max(total - 300, Self.minimumSidebarWidth))
        side.frame = NSRect(x: 0, y: 0, width: width, height: splitView.bounds.height)
        main.frame = NSRect(x: width + splitView.dividerThickness, y: 0, width: max(total - width, 0), height: splitView.bounds.height)
    }

    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposed: CGFloat, ofSubviewAt index: Int) -> CGFloat {
        Self.minimumSidebarWidth
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposed: CGFloat, ofSubviewAt index: Int) -> CGFloat {
        400
    }

    // MARK: - NSWindowDelegate

    // Where the next window opens when none is open: the window moved, resized or closed last.
    // (Not "became active": closing a window activates another one by itself.)
    func windowDidMove(_ notification: Notification) { rememberPlacement() }
    func windowDidEndLiveResize(_ notification: Notification) { rememberPlacement() }
    func windowDidResize(_ notification: Notification) { if window?.inLiveResize == false { rememberPlacement() } }  // zoom
    func windowDidExitFullScreen(_ notification: Notification) { rememberPlacement() }

    private func rememberPlacement() {
        if let window { WindowPlacement.remember(window) }
    }

    /// Its tabs were dropped onto another window: closing it isn't closing them.
    var mergedAway = false

    func windowWillClose(_ notification: Notification) {
        if !AppDelegate.shared.isTerminating { rememberPlacement() }
        if !AppDelegate.shared.isTerminating && !mergedAway { AppDelegate.shared.noteClosedWindow(self) }
        customizer?.close()
        stopWatchingClicksAwayFromFields()
        fileList.stopWatching()
        AppDelegate.shared.windowControllerDidClose(self)
        Self.forgetUnshownArchives()
    }
}

/// Address bar: the first click selects the whole path, like a browser's address bar.
/// Clicks while already editing place the caret as usual.
final class AddressField: NSTextField {
    /// The right-click menu (WinEx's style instead of the system's text menu).
    var editMenu: (() -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? { editMenu?() ?? super.menu(for: event) }

    /// The field editor asks its delegate — this field — for the menu while a path is typed.
    @objc(textView:menu:forEvent:atIndex:)
    func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
        editMenu?() ?? menu
    }

    /// When this field last became the first responder (system uptime). The window does that
    /// while handling the mouse-down, before `mouseDown` runs — so "was it editing already?"
    /// can't be asked there, only "did the focus arrive with this very click?".
    private var focusedAt: TimeInterval = 0

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        focusedAt = ProcessInfo.processInfo.systemUptime
        return true
    }

    /// The click that focuses the field selects the whole path, like a browser's address bar.
    /// `super.mouseDown` returns once the click is over (the field editor tracks it until the
    /// button goes up), so this runs after the caret was placed — a deferred selectAll could run
    /// while the button was still down and be undone by the mouse-up.
    override func mouseDown(with event: NSEvent) {
        let sinceClick = focusedAt - event.timestamp
        let focusing = sinceClick >= 0 && sinceClick < 0.5
        focusedAt = 0
        super.mouseDown(with: event)
        // A drag that selected part of the path keeps its selection
        guard focusing, let editor = currentEditor(), editor.selectedRange.length == 0 else { return }
        editor.selectAll(nil)
    }
}

/// Clicks in the title bar area normally go to the (invisible) title bar view, not to the tab strip
/// drawn there. This window hands them to our title bar views directly; traffic lights keep theirs.
final class ExplorerWindow: NSWindow {
    var titleBarViews: [NSView] = []

    /// When a window is shown, AppKit may constrain it to the "current" monitor (the one with the
    /// Dock click or the active desktop) and pull a window restored on another monitor over to it.
    /// Constrain to the monitor the window is actually on instead.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        super.constrainFrameRect(frameRect, to: Self.screen(containing: frameRect) ?? screen)
    }

    /// The monitor showing the largest part of `rect`, if any part is visible.
    static func screen(containing rect: NSRect) -> NSScreen? {
        func area(_ screen: NSScreen) -> CGFloat {
            let overlap = screen.frame.intersection(rect)
            return overlap.isNull ? 0 : overlap.width * overlap.height
        }
        guard let best = NSScreen.screens.max(by: { area($0) < area($1) }), area(best) > 0 else { return nil }
        return best
    }

    /// One file-operation history for all windows and the desktop. NSWindow's own undo:/redo:
    /// use its internal manager, so they are answered here explicitly (text fields handle their own first).
    override var undoManager: UndoManager? { FileUndo.manager(for: self) }
    @objc func undo(_ sender: Any?) { FileUndo.manager(for: self).undo() }
    @objc func redo(_ sender: Any?) { FileUndo.manager(for: self).redo() }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        FileUndo.validate(menuItem, in: self) ?? super.validateMenuItem(menuItem)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let controller = windowController as? ExplorerWindowController,
           controller.handleShortcut(event) { return }
        let routed: Set<NSEvent.EventType> = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .otherMouseUp]
        guard routed.contains(event.type), let target = titleBarTarget(for: event) else {
            return super.sendEvent(event)
        }
        // Handed to the title bar's controls directly, the click wouldn't make this window the key
        // one (AppKit does that in its own handling): keys (Delete!) would still go to the other window
        if !isKeyWindow {
            NSApp.activate()
            makeKeyAndOrderFront(nil)
        }
        switch event.type {
        case .leftMouseDown: target.mouseDown(with: event)
        case .rightMouseDown: target.rightMouseDown(with: event)
        case .otherMouseDown: target.otherMouseDown(with: event)
        default: target.otherMouseUp(with: event)
        }
    }

    private func titleBarTarget(for event: NSEvent) -> NSView? {
        let point = event.locationInWindow
        // The window's edges resize it: leave them to AppKit (the strip under the window buttons
        // reaches the top-left corner, which then only moved the window)
        let edge: CGFloat = 6
        if point.x < edge || point.x > frame.width - edge || point.y > frame.height - edge { return nil }
        // Leave the close / minimize / zoom buttons alone
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            if let button = standardWindowButton(kind), !button.isHidden,
               button.convert(button.bounds, to: nil).contains(point) { return nil }
        }
        for view in titleBarViews where !view.isHidden {
            guard let superview = view.superview else { continue }
            let local = superview.convert(point, from: nil)
            if view.frame.contains(local) { return view.hitTest(local) ?? view }
        }
        return nil
    }
}

/// The search field with room between the magnifying glass and the arrow of its menu.
final class RoomySearchField: NSSearchField {
    override class var cellClass: AnyClass? {
        get { RoomySearchFieldCell.self }
        set {}
    }

    /// The right-click menu (WinEx's style instead of the system's text menu).
    var editMenu: (() -> NSMenu?)?
    /// The magnifier's menu (search options, recent searches), in WinEx's style.
    var optionsMenu: (() -> NSMenu?)?

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let cell = cell as? NSSearchFieldCell, cell.searchButtonRect(forBounds: bounds).contains(point),
              let menu = optionsMenu?() else { return super.mouseDown(with: event) }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: isFlipped ? bounds.maxY + 4 : -4), in: self)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        // Typing commands need the field editor: right-clicking the idle field starts editing
        if currentEditor() == nil { window?.makeFirstResponder(self) }
        return editMenu?() ?? super.menu(for: event)
    }

    /// The field editor asks its delegate — this field — for the menu while typing.
    @objc(textView:menu:forEvent:atIndex:)
    func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
        editMenu?() ?? menu
    }
}

final class RoomySearchFieldCell: NSSearchFieldCell {
    private static let gap: CGFloat = 8

    override func searchButtonRect(forBounds rect: NSRect) -> NSRect {
        var button = super.searchButtonRect(forBounds: rect)
        button.size.width += Self.gap
        return button
    }

    override func searchTextRect(forBounds rect: NSRect) -> NSRect {
        var text = super.searchTextRect(forBounds: rect)
        text.origin.x += Self.gap
        text.size.width -= Self.gap
        return text
    }

    /// Magnifying glass, a gap, then the small arrow that opens the menu.
    static func buttonImage(pointSize: CGFloat) -> NSImage {
        let glass = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: L("Поиск"))?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: .regular)) ?? NSImage()
        let arrow = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: pointSize * 0.55, weight: .semibold)) ?? NSImage()
        let spacing: CGFloat = 5
        let size = NSSize(width: glass.size.width + spacing + arrow.size.width, height: max(glass.size.height, arrow.size.height))
        let image = NSImage(size: size, flipped: false) { rect in
            glass.draw(in: NSRect(x: 0, y: (rect.height - glass.size.height) / 2, width: glass.size.width, height: glass.size.height))
            arrow.draw(in: NSRect(x: glass.size.width + spacing, y: (rect.height - arrow.size.height) / 2,
                                  width: arrow.size.width, height: arrow.size.height))
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// The toolbar's one shape: a capsule with a light fill and a hairline, as tall as the search
/// field. Holds borderless buttons (with thin separators between them) or the address field.
final class ToolbarCapsule: NSView {
    var isFocused = false { didSet { needsDisplay = true } }
    private let round: Bool

    init(height: CGFloat, views: [NSView], separators: Bool = false, padding: CGFloat = 0, round: Bool = false) {
        self.round = round
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: height).isActive = true
        if round { widthAnchor.constraint(equalToConstant: height).isActive = true }
        var arranged: [NSView] = []
        for (n, view) in views.enumerated() {
            if separators && n > 0 {
                let line = ColorView()
                line.color = .separatorColor
                line.translatesAutoresizingMaskIntoConstraints = false
                line.widthAnchor.constraint(equalToConstant: 1).isActive = true
                line.heightAnchor.constraint(equalToConstant: height * 0.5).isActive = true
                arranged.append(line)
            }
            arranged.append(view)
        }
        let stack = NSStackView(views: arranged)
        stack.spacing = 0
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        for view in views where view is NSButton { view.heightAnchor.constraint(equalTo: heightAnchor).isActive = true }
        if round, let only = views.first { only.widthAnchor.constraint(equalTo: widthAnchor).isActive = true }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let shape = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        NSColor.labelColor.withAlphaComponent(0.06).setFill()
        shape.fill()
        (isFocused ? NSColor.controlAccentColor : NSColor.labelColor.withAlphaComponent(0.12)).setStroke()
        shape.lineWidth = isFocused ? 2 : 1
        shape.stroke()
    }
}

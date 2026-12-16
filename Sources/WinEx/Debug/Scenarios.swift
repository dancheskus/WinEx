#if DEBUG
import AppKit
import AVFoundation
import Quartz

/// Regression scenarios for `scripts/run-scenario.sh <name>`.
@MainActor
enum Scenarios {
    static let all: [String: (Scenario) -> Void] = [
        "undo": undo,
        "batchrename": batchRename,
        "uninstall": uninstall,
        "grouping": grouping,
        "locked": locked,
        "preview": previewPane,
        "device": devicePage,
        "propsedit": propertiesEditing,
        "commandoverflow": commandOverflow,
        "commandcustomize": commandCustomize,
        "newfolder": newFolder,
        "slowclick": slowClick,
        "revealrename": revealRename,
        "perf": perf,
        "hittest": hitTest,
        "desktop": desktop,
        "placement": placement,
        "desktopreset": desktopReset,
        "placement2": placementSecondScreen,
        "mousedrag": mouseDrag,
        "monitorgone": monitorGone,
        "fileops": fileOps,
        "search": search,
        "searchfold": searchFold,
        "filecommands": fileCommands,
        "drives": drives,
        "trashaccess": trashAccess,
        "update": update,
        "settings": settingsTabs,
        "keyscolumns": keysColumns,
        "listboxes": listBoxes,
        "sidebar": sidebar,
        "sidebarnames": sidebarNames,
        "recents": recents,
        "commandbar": commandBarScenario,
        "menuswitch": menuSwitch,
        "properties": properties,
        "terminal": terminalMenu,
        "session": session,
        "apps": appsSettings,
        "backup": backup,
        "tabmerge": tabMerge,
        "wizard": wizard,
        "shell": shell,
        "fences": fences,
        "portal": portal,
        "look": look,
        "addressclick": addressClick,
        "breadcrumbs": breadcrumbs,
        "contextmenu": contextMenu,
        "contextswitch": contextMenuSwitch,
        "importmenu": importMenu,
        "unzip": unzip,
        "paste": pasteKeys,
        "keys": keyboardShortcuts,
        "threecopies": threeCopies,
        "dragpreview": dragPreview,
        "replaylayout": replayLayout,
        "finderbutton": finderButton,
        "tagwatch": tagWatch,
        "foldericon": folderIcon,
        "video": video,
        "twowindows": twoWindows,
        "reopen": reopen,
        "aliases": aliases,
        "extensions": extensions,
        "diskimage": diskImage,
        "finderlook": finderLook,
        "openwith": openWith,
        "hitareas": hitAreas,
        "dropfolder": dropOnFolder,
        "dropdesktop": dropOnDesktopFolder,
        "fencereturn": fenceReturn,
        "iteminfo": itemInfo,
        "desktophits": desktopHits,
        "crashoffer": crashOffer,
        "desktopkeys": desktopKeys,
        "renamefield": renameField,
        "desktopvideo": desktopVideo,
        "selfupdate": selfUpdate,
        "updated": updated,
        "quietupdate": quietUpdate,
        "settingsafterupdate": settingsAfterUpdate,
        "nas": nas,
        "ssh": ssh,
        "bonjour": bonjour,
        "releasenotes": releaseNotes,
        "deviceimport": deviceImport,
        "cloudprogress": cloudProgress,
        "browserdownload": browserDownload,
        "dockstack": dockStack,
        "devicemenu": deviceMenu,
        "scrollperf": scrollPerf,
        "foldersontop": foldersOnTop,
        "clouddrive": cloudDrive,
        "cloudclick": cloudClick,
        "foldersort": folderSort,
        "devicecontext": deviceContext,
        "archives": archives,
        "space": space,
        "spaceperf": spacePerf,
        "lowspace": lowSpace,
        "trashreminder": trashReminder,
        "iso": iso,
        "filters": filters,
    ]

    /// Sorting is each folder's own: sorted by date in one folder, another stays by name, and the
    /// first is by date again when come back to.
    static func folderSort(_ s: Scenario) {
        let a = s.makeFiles(["b.txt", "a.txt", "c.txt"], in: "A")
        let b = s.makeFiles(["z.txt", "y.txt", "x.txt"], in: "B")
        // Different dates in A: c newest, a oldest
        for (name, age) in [("a.txt", 300.0), ("b.txt", 200.0), ("c.txt", 100.0)] {
            try? FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: a.appendingPathComponent(name).path)
        }
        func shown() -> [String] {
            guard let table = s.table else { return [] }
            return (0..<table.numberOfRows).compactMap { (table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue }
        }
        s.window?.navigate(to: a)
        s.run([
            (1.0, "A by date, newest first", { s.setViewMode(.details); s.table?.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)] }),
            (0.6, "", { s.note("  A: \(shown())  expect c, b, a") }),
            (0.2, "to B", { s.window?.navigate(to: b) }),
            (1.0, "", { s.note("  B: \(shown())  expect x, y, z (by name)") }),
            (0.2, "back to A", { s.window?.navigate(to: a) }),
            (1.0, "", { s.note("  A: \(shown())  expect c, b, a (by date again)") }),
            // By tags: tagged first, by the tag's name; then the rest
            (0.2, "B by tags", {
                try? (b.appendingPathComponent("z.txt") as NSURL).setResourceValue(["Зелёный"], forKey: .tagNamesKey)
                try? (b.appendingPathComponent("y.txt") as NSURL).setResourceValue(["Апельсин"], forKey: .tagNamesKey)
                s.window?.navigate(to: b)
            }),
            (1.0, "", { s.table?.sortDescriptors = [NSSortDescriptor(key: "tags", ascending: true)] }),
            (0.6, "", { s.note("  B by tags: \(shown())  expect y (Апельсин), z (Зелёный), x") }),
            (0.2, "", { s.table?.sortDescriptors = [NSSortDescriptor(key: "opened", ascending: false)] }),
            (0.6, "", { s.note("  B by last opened: \(shown().count) items  expect 3 (no dates here: by name)") }),
        ])
    }

    /// iCloud Drive as Finder shows it: with the apps' folders (Pages, TextEdit…), a cloud after
    /// the files in iCloud only. Pictures of icons and of the list (reads only).
    static func cloudDrive(_ s: Scenario) {
        s.window?.window?.setFrame(NSRect(x: 100, y: 100, width: 1100, height: 700), display: true)
        s.window?.navigate(to: CloudDrive.root)
        func picture(_ name: String) {
            guard let view = s.window?.window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name + ".png"))
        }
        // A cloud never alone on the second line (narrow cells)
        let font = NSFont.systemFont(ofSize: 12)
        let name = NSMutableAttributedString(string: "MD uz 27.03.docx", attributes: [.font: font])
        let plainWidth = name.size().width
        name.append(CloudDrive.cloudBadge(font: font))
        for width in [plainWidth + 2, plainWidth + 6, plainWidth - 10] {
            let lines = DesktopLabel.lines(name, width: width).map { $0.string.replacingOccurrences(of: "\u{FFFC}", with: "☁").replacingOccurrences(of: "\u{00A0}", with: "_") }
            s.note("  width \(Int(width)): \(lines)  expect the cloud next to «docx»")
        }
        s.run([
            (1.0, "list", { s.setViewMode(.details) }),
            (2.0, "", {
                guard let table = s.table else { return }
                let shown = (0..<table.numberOfRows).compactMap { (table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue }
                s.note("  \(shown.count) items: \(shown)")
                picture("list")
            }),
            (0.2, "icons", { s.setViewMode(.largeIcons) }),
            (2.0, "", { picture("icons") }),
            // «Этот Mac»: a server's mounted shares as one tile
            (0.2, "this Mac", { s.window?.navigate(to: Places.computerURL) }),
            (2.5, "", { picture("thismac") }),
        ])
    }

    /// A narrow window: the commands that don't fit go into "…" (from the right), back as it widens.
    static func commandOverflow(_ s: Scenario) {
        func bar() -> CommandBar? { s.find(CommandBar.self, in: s.window?.window?.contentView) }
        func report(_ expect: String) {
            guard let bar = bar() else { return s.note("  (no command bar)") }
            bar.layoutSubtreeIfNeeded()
            let more = bar.moreMenuWithOverflow()?.items.prefix(bar.overflow.count + 1).map { $0.isSeparatorItem ? "—" : $0.title + ($0.submenu != nil ? " ▸" : "") } ?? []
            s.note("  width \(Int(bar.bounds.width)), in «…»: \(more)  \(expect)")
            let hidden = bar.overflow.filter { !$0.isHidden }
            if !hidden.isEmpty { s.note("  !! still shown: \(hidden.map(\.menuTitle))") }
        }
        func width(_ w: CGFloat) {
            guard let window = s.window?.window else { return }
            window.setFrame(NSRect(x: window.frame.minX, y: window.frame.minY, width: w, height: window.frame.height), display: true)
        }
        func snapshot(_ name: String) {
            guard let view = bar(), let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name))
        }
        s.run([
            (1.0, "wide", { width(1500) }),
            (0.5, "", { report("expect nothing"); snapshot("wide.png") }),
            (0.2, "narrower", { width(1000) }),
            (0.5, "", { report("expect Просмотреть, maybe Группировать"); snapshot("1000.png") }),
            (0.2, "narrow", { width(700) }),
            (0.5, "", { report("expect more, the file commands too"); snapshot("700.png") }),
            (0.2, "wide again", { width(1500) }),
            (0.5, "", { report("expect nothing") }),
        ])
    }

    /// The bar from the settings: other commands, dividers kept only between commands, "…" without
    /// what's on the bar; «Настроить панель команд…» puts the bar in arranging mode under a panel.
    static func commandCustomize(_ s: Scenario) {
        func bar() -> CommandBar? { s.find(CommandBar.self, in: s.window?.window?.contentView) }
        func report(_ expect: String) {
            guard let bar = bar() else { return s.note("  (no command bar)") }
            bar.layoutSubtreeIfNeeded()
            // The commands' stack (in its clipping strip), then «…»'s
            let stacks = s.findAll(NSStackView.self, in: bar).filter { $0.superview === bar || $0.superview?.superview === bar }
                .sorted { $0.superview === bar ? false : $1.superview === bar }
            let shown = stacks.flatMap(\.arrangedSubviews).filter { !$0.isHidden }.map { view in
                (view as? CommandButton).map { $0.command?.rawValue ?? "…" } ?? "|"
            }
            s.note("  bar: \(shown.joined(separator: " "))  \(expect)")
        }
        /// The bar's layers drawn over the window's dark grey (a mask kept, unlike `cacheDisplay`).
        func layerShot(_ view: NSView, _ name: String) {
            guard let layer = view.layer, let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2),
                pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0), let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return }
            ctx.cgContext.setFillColor(NSColor(white: 0.17, alpha: 1).cgColor)
            ctx.cgContext.fill(CGRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh))
            ctx.cgContext.scaleBy(x: 2, y: 2)
            layer.render(in: ctx.cgContext)
            try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name))
        }
        func moreTitles() -> [String] {
            bar()?.moreMenuWithOverflow()?.items.map { $0.isSeparatorItem ? "—" : $0.title } ?? []
        }
        func snapshot(_ view: NSView?, _ name: String) {
            guard let view, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name))
        }
        func width(_ w: CGFloat) {
            guard let window = s.window?.window else { return }
            window.setFrame(NSRect(x: window.frame.minX, y: window.frame.minY, width: w, height: window.frame.height), display: true)
        }
        func panel() -> CommandBarCustomizer? { s.window?.window?.childWindows?.compactMap { $0 as? CommandBarCustomizer }.first }
        s.run([
            (1.0, "default", { width(1500); report("expect new | cut copy paste rename share airDrop delete | sort group view | …") }),
            (0.2, "", {
                s.note("  «…»: \(moreTitles())")
                let dead = (bar()?.buttons ?? [:]).filter { !$0.key.isMenu && $0.value.action == nil }.map(\.key.rawValue)
                s.note("  commands without an action: \(dead)  expect []")
            }),
            (0.2, "own set", {
                CommandBarConfig.items = ["divider", "newFolder", "terminal", "divider", "divider", "compress", "hiddenFiles", "view", "divider"]
                s.note("  stored: \(CommandBarConfig.items)")
            }),
            (0.5, "", {
                report("expect newFolder terminal | compress hiddenFiles view | …"); snapshot(bar(), "own.png")
                let dead = (bar()?.buttons ?? [:]).filter { !$0.key.isMenu && $0.value.action == nil }.map(\.key.rawValue)
                s.note("  commands without an action: \(dead)  expect []")
            }),
            (0.2, "", { s.note("  «…» (no ZIP): \(moreTitles())") }),
            (0.2, "hidden files on", { AppDelegate.shared.toggleHiddenFiles(nil) }),
            (0.8, "", {
                s.note("  hiddenFiles on: \(bar()?.buttons[.hiddenFiles]?.isOn == true)  expect true")
                snapshot(bar(), "hidden-on.png")
                AppDelegate.shared.toggleHiddenFiles(nil)
            }),
            (0.5, "context menu", {
                guard let bar = bar(), let button = bar.buttons[.terminal] else { return s.note("  (no terminal button)") }
                let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
                let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                               windowNumber: bar.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                let titles = event.flatMap { bar.menu(for: $0) }?.items.map { $0.isSeparatorItem ? "—" : $0.title } ?? []
                s.note("  menu: \(titles)")
                let remove = event.flatMap { bar.menu(for: $0) }?.items.first
                if let remove, let action = remove.action { NSApp.sendAction(action, to: remove.target, from: remove) }
            }),
            (0.5, "", { report("expect newFolder | compress hiddenFiles view | …") }),
            (0.2, "customize", { s.window?.customizeCommandBar(nil) }),
            (0.8, "", {
                report("expect every item, the dividers too")
                s.note("  editing: \(bar()?.isEditing == true), panel: \(panel() != nil)  expect true, true")
                if let panel = panel(), let bar = bar(), let window = bar.window {
                    let barBottom = window.convertToScreen(bar.convert(bar.bounds, to: nil)).minY
                    s.note("  panel top \(Int(panel.frame.maxY)) under bar bottom \(Int(barBottom)): \(panel.frame.maxY <= barBottom)")
                }
                if let bar = bar(), let button = bar.buttons[.view] {
                    let point = bar.superview?.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), from: button) ?? .zero
                    s.note("  press goes to the bar: \(bar.hitTest(point) === bar)  expect true")
                }
                snapshot(bar(), "editing.png")
            }),
            (0.2, "offered", {
                s.note("  offered: \(panel()?.offered ?? [])  expect no newFolder/compress/hiddenFiles/view, a divider")
                CommandBarConfig.items = CommandBarConfig.dropping("terminal", from: nil, at: 0, into: CommandBarConfig.items)
            }),
            (0.4, "", {
                report("expect terminal first")
                s.note("  terminal offered: \(panel()?.offered.contains("terminal") == true)  expect false")
                snapshot(panel()?.contentView, "panel.png")
            }),
            (0.2, "cancel", { panel()?.cancelOperation(nil) }),
            (0.5, "", { report("expect newFolder | compress hiddenFiles view | … (as before)") }),
            (0.2, "customize again", { s.window?.customizeCommandBar(nil) }),
            (0.6, "", { s.note("  first mouse on the bar: \(bar()?.acceptsFirstMouse(for: nil) == true)  expect true") }),
            (0.2, "narrow while arranging", { CommandBarConfig.items = CommandBarConfig.defaultItems; width(800) }),
            (0.6, "", {
                guard let bar = bar() else { return }
                let more = bar.convert(bar.moreButton.bounds, from: bar.moreButton)
                s.note("  «…» shows inside the bar: \(!bar.moreButton.isHidden && bar.bounds.contains(more))  expect true")
                let view = bar.buttons[.view].map { bar.convert($0.bounds, from: $0) } ?? .zero
                s.note("  «Просмотреть» left of «…» (scrolled away): \(view.maxX > more.minX)  expect true")
                layerShot(bar, "narrow-editing.png")
                if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: -2000, wheel3: 0),
                   let event = NSEvent(cgEvent: cg) { bar.scrollWheel(with: event) }
            }),
            (0.4, "", {
                guard let bar = bar(), let button = bar.buttons[.view] else { return }
                let more = bar.convert(bar.moreButton.bounds, from: bar.moreButton)
                let view = bar.convert(button.bounds, from: button)
                s.note("  scrolled: «Просмотреть» just left of «…»: \(view.maxX <= more.minX && view.minX > 0)  expect true")
                layerShot(bar, "narrow-scrolled.png")
            }),
            (0.3, "done", { panel()?.close() }),
            (0.5, "", {
                s.note("  editing: \(bar()?.isEditing == true), panel: \(panel() != nil)  expect false, false")
                if let bar = bar(), let button = bar.buttons[.view] {
                    let point = bar.superview?.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), from: button) ?? .zero
                    s.note("  press goes to the command: \(bar.hitTest(point) !== bar)  expect true")
                }
            }),
            (0.2, "default again", { CommandBarConfig.items = CommandBarConfig.defaultItems }),
            (0.5, "", { report("expect the default"); s.note("  stored key gone: \(AppDefaults.store.object(forKey: "commandBarItems") == nil)") }),
        ])
    }

    /// «Группировать по ▸ Тип» from the sort menu: heading rows in the table, sections in the icon
    /// views, selection and arrows still on the right files; remembered for the folder only.
    /// ⇧⌘P: the preview pane beside the files — the folder with nothing selected, a picture with
    /// its live preview and details, a folder's item count, several items; hidden again, the files
    /// take the whole width.
    /// «Свойства» as Finder's: the name changed in place, tags, a comment, «Шаблон», an alias's
    /// original, Spotlight's details («Контент создан», «Создано в приложении»).
    static func propertiesEditing(_ s: Scenario) {
        let folder = s.makeFiles(["отчёт.txt", "другой.txt"], in: "props")
        let file = folder.appendingPathComponent("отчёт.txt")
        let alias = folder.appendingPathComponent("отчёт — псевдоним")
        if let data = try? file.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil) {
            try? URL.writeBookmarkData(data, to: alias)
        }
        func props() -> PropertiesWindowController? { PropertiesWindowController.debugLast }
        s.run([
            (0.5, "open", { PropertiesWindowController.show(for: [file]) }),
            (0.8, "", {
                let texts = props()?.debugTexts ?? []
                s.note("  cards: \(["Имя", "Теги", "Комментарии", "Добавить тег"].map { "\($0) \(texts.contains(L($0)))" })  expect true ×4 (the tag link is a button: false is fine)")
            }),
            (0.2, "rename", { props()?.debugRename("итог.txt") }),
            (0.5, "", { s.note("  files: \(s.files(in: folder))  expect итог.txt; window \(props()?.window?.title ?? "")") }),
            (0.2, "comment", { props()?.debugComment("Проверить к пятнице") }),
            (0.3, "", { s.note("  comment read back: «\(FinderInfo.comment(of: folder.appendingPathComponent("итог.txt")))»  expect Проверить к пятнице") }),
            (0.2, "stationery on", { props()?.debugStationery(true) }),
            (0.3, "", { s.note("  stationery: \(FinderInfo.isStationery(folder.appendingPathComponent("итог.txt")))  expect true") }),
            (0.2, "stationery off", { props()?.debugStationery(false) }),
            (0.3, "", { s.note("  stationery: \(FinderInfo.isStationery(folder.appendingPathComponent("итог.txt")))  expect false") }),
            (0.2, "a tag added", { props()?.debugTagStrip.onAdd?(FileTags.Tag(name: "Синий", color: 4)) }),
            (0.3, "", { s.note("  tags: \(FileTags.tags(of: folder.appendingPathComponent("итог.txt")).map(\.name))  expect Синий; plates \(props()?.debugTagStrip.debugPlates ?? [])") }),
            (0.2, "opened again for the same file", {
                let before = NSApp.windows.filter { $0.isVisible && $0.title.hasPrefix(L("Свойства")) }.count
                PropertiesWindowController.show(for: [folder.appendingPathComponent("итог.txt")])
                let after = NSApp.windows.filter { $0.isVisible && $0.title.hasPrefix(L("Свойства")) }.count
                s.note("  property windows \(before) → \(after)  expect the same")
            }),
            (0.2, "a code typed", { props()?.debugCode("9a1", save: false) }),
            (0.2, "", { s.note("  \(props()?.debugCodeState ?? "?")  expect save off") }),
            (0.2, "600 saved", { props()?.debugCode("600", save: true) }),
            (0.4, "", {
                let mode = ((try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("итог.txt").path))?[.posixPermissions] as? NSNumber)?.intValue ?? 0
                s.note("  mode \(String(mode, radix: 8)); \(props()?.debugCodeState ?? "?")  expect 600, save hidden")
            }),
            (0.2, "a name typed, Esc, the window closed", {
                props()?.debugTypeName("не-сохранять.txt")
                props()?.debugEscapeName()
                s.note("  window still open: \(props()?.window?.isVisible == true)  expect true")
                props()?.window?.close()
            }),
            (0.4, "", {
                s.note("  files: \(s.files(in: folder))  expect итог.txt still (Esc dropped the name)")
                PropertiesWindowController.show(for: [folder.appendingPathComponent("итог.txt")])
            }),
            (0.4, "a name typed, the window closed (no Return)", {
                props()?.debugTypeName("финал.txt")
                props()?.debugTypeComment("Без Return")
                props()?.window?.close()
            }),
            (0.4, "", {
                s.note("  files: \(s.files(in: folder))  expect финал.txt")
                s.note("  comment: «\(FinderInfo.comment(of: folder.appendingPathComponent("финал.txt")))»  expect Без Return")
            }),
            (0.2, "«Теги…»: Назначить теги", {
                guard let view = s.window?.window?.contentView else { return s.note("  (no window)") }
                TagAssigner.show(for: [folder.appendingPathComponent("финал.txt"), folder.appendingPathComponent("другой.txt")],
                                 relativeTo: NSRect(x: 100, y: 100, width: 20, height: 20), of: view)
            }),
            (0.6, "", {
                guard let assigner = TagAssigner.debugShown, let picker = assigner.debugPicker else { return s.note("  (no popover)") }
                s.note("  common plates \(assigner.debugPlates)  expect []; rows \(picker.debugRows.prefix(3))…")
                picker.debugClick("Зеленый")
            }),
            (0.4, "", {
                // scripts/capture-window.sh propsedit: the popover with a plate
                if let number = TagAssigner.debugShown?.view.window?.windowNumber {
                    try? "\(number)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
                }
            }),
            (0.4, "", {
                let tags = ["финал.txt", "другой.txt"].map { FileTags.tags(of: folder.appendingPathComponent($0)).map(\.name) }
                s.note("  tags \(tags), plates \(TagAssigner.debugShown?.debugPlates ?? [])  expect Зеленый on both (+Синий on финал)")
                TagAssigner.debugClose()
            }),
            (0.3, "the alias", { PropertiesWindowController.show(for: [alias]) }),
            (0.8, "", {
                let texts = props()?.debugTexts ?? []
                s.note("  alias card: \(texts.contains(L("Оригинал"))), original shown: \(texts.contains { $0.hasSuffix("финал.txt") })  expect true, true (it follows the renames)")
                props()?.window?.close()
            }),
            (0.3, "a picture's details", {
                let picture = folder.appendingPathComponent("картинка.png")
                let image = NSImage(size: NSSize(width: 40, height: 30), flipped: false) { NSColor.systemOrange.setFill(); $0.fill(); return true }
                if let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) { try? png.write(to: picture) }
                PropertiesWindowController.show(for: [picture])
            }),
            (1.5, "«Подробно» opened after a moment", { props()?.debugShowPage(1) }),
            (0.05, "", {
                // Already there: gathered when the window opened
                s.note("  at once: Изображение \((props()?.debugTexts ?? []).contains(L("Изображение")))  expect true")
            }),
            (0.5, "", {
                let texts = props()?.debugTexts ?? []
                s.note("  «Подробно»: Просмотр \(texts.contains(L("Просмотр"))), Изображение \(texts.contains(L("Изображение")))  expect true, true (Содержимое only once Spotlight indexed it)")
                props()?.window?.close()
            }),
        ])
    }

    /// An iPhone or iPad connected (cable or Wi‑Fi): in the sidebar, its page with the header
    /// filled, «Файлы» listing apps and one app's files, «Фото» its DCIM folders. Reads only.
    static func devicePage(_ s: Scenario) {
        func page() -> DevicePageView? { s.find(DevicePageView.self, in: s.window?.window?.contentView) }
        func snapshot(_ name: String) {
            guard let view = s.window?.window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name))
        }
        func shot(_ n: Int) {
            if let window = s.window?.window { try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-\(n)"), atomically: true, encoding: .utf8) }
        }
        func list(_ expect: String) {
            guard let list = page()?.debugList else { return s.note("  no list  \(expect)") }
            s.note("  message «\(list.debugMessage)», \(list.debugRows.count) rows  \(expect)")
            list.debugRows.prefix(14).forEach { s.note("    \($0)") }
        }
        s.window?.window?.setContentSize(NSSize(width: 1100, height: 720))
        s.run([
            (4.0, "devices found", {
                MobileDevices.shared.devices.forEach { s.note("  \($0.name) — \($0.modelName), \($0.version), wifi \($0.wifi), away \($0.away), remembered \($0.remembered)") }
                if MobileDevices.shared.devices.isEmpty { s.note("  none  expect one (the iPhone)") }
                let sidebar = s.findAll(NSTextField.self, in: s.window?.window?.contentView ?? NSView()).map(\.stringValue)
                s.note("  sidebar has it: \(MobileDevices.shared.devices.allSatisfy { sidebar.contains($0.name) })  expect true")
                if let device = MobileDevices.shared.devices.first(where: { !$0.away }) {
                    MobileDevices.queue.async {
                        let usage = try? MobileDevices.debugDiskUsage(device.udid)
                        DispatchQueue.main.async { s.note("  disk_usage: \(usage ?? "-")") }
                    }
                }
            }),
            (0.2, "open its page (Основные)", {
                guard let device = MobileDevices.shared.devices.first else { return }
                s.window?.navigate(to: Places.deviceURL(device.udid))
                page()?.debugSelectTab(0)
            }),
            (4.0, "", { s.note("  \(page()?.debugHeader ?? "no page")  expect name | model · iOS · battery · Wi‑Fi | Свободно … из …"); snapshot("general.png"); shot(0) }),
            (0.2, "«Файлы»", { page()?.debugSelectTab(1) }),
            (5.0, "", { list("expect the apps that share files"); snapshot("files.png") }),
            (0.2, "open VLC", { page()?.debugList?.debugExpand("VLC") }),
            (4.0, "", { list("expect VLC's files under it"); snapshot("files-open.png") }),
            (0.2, "«Файлы» as folders", {
                let toggle = s.findAll(NSSegmentedControl.self, in: s.window?.window?.contentView ?? NSView()).first { $0.segmentCount == 2 }
                s.note("  view buttons enabled \(toggle?.isEnabled ?? false)  expect true")
                page()?.debugSetFlat(true)
            }),
            (3.0, "", {
                list("expect (icons) and the apps")
                s.note("  url \(s.window?.selectedTab.url.absoluteString ?? "-")")
                let bar = s.findAll(CommandBar.self, in: s.window?.window?.contentView ?? NSView()).first
                s.note("  command bar hidden \(bar?.isHidden ?? true)  expect true")
                shot(1)
            }),
            (0.2, "into VLC (as a double-click would)", {
                guard let device = MobileDevices.shared.devices.first else { return }
                s.window?.navigate(to: Places.deviceURL(device.udid, path: "/com.apple.Pages"))
                guard let files = s.find(DeviceFilesView.self, in: s.window?.window?.contentView) else { return s.note("  no files view") }
                var states: [String] = []
                for n in 0..<40 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(n) * 0.05) {
                        let state = "spin \(files.spinning) rows \(files.shown.count) hidden \(files.isHidden)"
                        if states.last != state { states.append(state) }
                        if n == 2 { shot(2) }
                        if n == 39 { s.note("  states: \(states)  expect spin true first, then rows") }
                    }
                }
            }),
            (3.0, "", {
                list("expect VLC's files")
                s.note("  title «\(s.window?.selectedTab.title ?? "-")», can go up \(s.window?.selectedTab.canGoUp ?? false)  expect «Pages», true")
            }),
            (1.0, "up", { s.window?.goUp(nil) }),
            (2.0, "", {
                list("expect the apps again")
                s.note("  url \(s.window?.selectedTab.url.absoluteString ?? "-"), back \(s.window?.selectedTab.canGoBack ?? false)")
                page()?.debugSetFlat(false)
            }),
            (0.2, "«Фото»", { page()?.debugSelectTab(2) }),
            (6.0, "", {
                s.note("  \(page()?.debugPhotos.debugSummary ?? "-")  expect hundreds of photos, thumbnails coming"); snapshot("photos.png")
                let toggle = s.findAll(NSSegmentedControl.self, in: s.window?.window?.contentView ?? NSView()).first { $0.segmentCount == 2 }
                s.note("  view buttons enabled \(toggle?.isEnabled ?? true)  expect false (they act on «Файлы» only)")
                toggle?.selectedSegment = 1
                toggle?.sendAction(toggle?.action, to: toggle?.target)
                s.note("  pressed the grid button: still «Фото» \(page()?.debugList == nil)  expect true")
            }),
            (0.5, "filters", {
                s.note("  \(page()?.debugPhotos.debugFilters ?? "-")  expect counts, formats")
                page()?.debugPhotos.debugFilter(2)
            }),
            (0.5, "Live Photo, select all", {
                s.note("  \(page()?.debugPhotos.debugFilters ?? "-")  expect only live photos")
                page()?.debugPhotos.debugSelectAll()
                s.note("  \(page()?.debugPhotos.debugFilters ?? "-")  expect all selected, export (N)")
                snapshot("live.png"); shot(3)
            }),
            (1.5, "back to all", { page()?.debugPhotos.debugFilter(0) }),
            (3.0, "the window made big and small again (as zooming does)", {
                guard let window = s.window?.window else { return }
                var times: [String] = []
                let steps: [NSSize] = (1...20).map { (n: Int) -> NSSize in NSSize(width: Double(1100 + 73 * n), height: Double(720 + 34 * n)) }
                let back: [NSSize] = steps.reversed()
                for size in steps + back + steps + back {
                    let start = CACurrentMediaTime()
                    window.setContentSize(size)
                    window.layoutIfNeeded()
                    window.displayIfNeeded()
                    CATransaction.flush()
                    times.append(String(format: "%.0f ms", (CACurrentMediaTime() - start) * 1000))
                }
                s.note("  \(times.joined(separator: " "))  expect most under 16 ms (a new column count: more)")
            }),
            (0.5, "clicks and a drag over the photos", {
                guard let photos = page()?.debugPhotos else { return }
                let grid = photos.debugGrid
                guard let window = grid.window else { return }
                @MainActor func event(_ type: NSEvent.EventType, _ index: Int, clicks: Int = 1) -> NSEvent? {
                    NSEvent.mouseEvent(with: type, location: grid.convert(photos.debugCenter(index), to: nil), modifierFlags: [],
                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                       context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)
                }
                @MainActor func click(_ index: Int) { s.click(grid, at: photos.debugCenter(index)) }
                /// Down on `from`, moving over `path`, up: the moves and the up are queued first
                @MainActor func drag(_ from: Int, _ path: [Int]) {
                    for index in path { if let move = event(.leftMouseDragged, index) { NSApp.postEvent(move, atStart: false) } }
                    if let up = event(.leftMouseUp, path.last ?? from) { NSApp.postEvent(up, atStart: false) }
                    if let down = event(.leftMouseDown, from) { window.sendEvent(down) }
                }
                click(0); s.note("  click 0: \(photos.debugSelected)  expect [0]")
                click(0); s.note("  click 0 again: \(photos.debugSelected)  expect []")
                click(3); s.note("  click 3: \(photos.debugSelected)  expect [3]")
                drag(0, [1, 2]); s.note("  drag 0→2: \(photos.debugSelected)  expect [0, 1, 2, 3]")
                drag(3, [2, 1]); s.note("  drag 3→1 (3 marked: unmarks): \(photos.debugSelected)  expect [0]")
                s.note("  status «\(photos.statusText)»")
            }),
            (3.0, "Space on the first photo (not cached)", {
                s.note("  \(page()?.debugPhotos.debugSummary ?? "-")")
                if let device = MobileDevices.shared.devices.first { try? FileManager.default.removeItem(at: DevicePreview.cacheFolder(device.udid).appendingPathComponent("Media")) }
                page()?.debugPhotos.debugQuickLookFirst()
                var states: [String] = []
                for n in 0..<60 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(n) * 0.05) {
                        let panel = QLPreviewPanel.sharedPreviewPanelExists() ? QLPreviewPanel.shared() : nil
                        let state = "busy «\(page()?.debugPhotos.debugBusy ?? "")» panel \(panel?.isVisible ?? false)"
                        if states.last != state { states.append(state) }
                        if n == 59 { s.note("  states: \(states)  expect busy «Загрузка…» first, then the panel") }
                    }
                }
            }),
            (4.0, "", {
                let panel = QLPreviewPanel.sharedPreviewPanelExists() ? QLPreviewPanel.shared() : nil
                s.note("  panel visible \(panel?.isVisible ?? false), items \(panel?.dataSource?.numberOfPreviewItems(in: panel) ?? -1), item \((panel?.currentPreviewItem?.previewItemURL)??.lastPathComponent ?? "-")  expect true, 1, IMG_….HEIC")
                panel?.orderOut(nil)
            }),
        ])
    }

    static func previewPane(_ s: Scenario) {
        let base = s.makeFiles(["notes.txt", "Box/", "Box/one.txt", "Box/two.txt"], in: "preview")
        let longName = "transaction-statement_6aa1f557-8129-afd0-9620-65d664bed632_ru_d8f322.txt"
        try? "long".write(to: base.appendingPathComponent(longName), atomically: true, encoding: .utf8)
        try? "#!/usr/bin/env bash\n\nset -euo pipefail\n# Установка\nDEFAULT_PORT=\"8090\"\n".write(to: base.appendingPathComponent("install.sh"), atomically: true, encoding: .utf8)
        // A document of a few pages: Finder shows its first page whole
        let page = NSTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 700))
        page.string = (1...80).map { "Строка \($0): план действий, маршрут и всё остальное." }.joined(separator: "\n")
        try? page.dataWithPDF(inside: page.bounds).write(to: base.appendingPathComponent("document.pdf"))
        let picture = NSImage(size: NSSize(width: 64, height: 48), flipped: false) { rect in
            NSColor.systemTeal.setFill(); rect.fill(); return true
        }
        if let tiff = picture.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: base.appendingPathComponent("picture.png"))
        }
        s.window?.navigate(to: base)
        func pane() -> PreviewPane? { s.window?.debugPreviewPane }
        func report(_ expect: String) {
            guard let pane = pane() else { return s.note("  pane hidden  \(expect)") }
            s.note("  «\(pane.debugName)» — \(pane.debugKind); live \(pane.debugShowsLivePreview), picture \(pane.debugShowsThumbnail), text «\(pane.debugText)»; buttons \(pane.debugButtons)  \(expect)")
            s.note("    \(pane.debugLines)")
            s.note("    \(pane.debugGeometry)")
        }
        func widths() -> String {
            let files = s.table?.enclosingScrollView?.frame.width ?? -1
            return "files \(Int(files)), pane \(Int(pane()?.frame.width ?? 0))"
        }
        func snapshot(_ name: String) {
            guard let view = s.window?.window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name))
        }
        s.run([
            (1.0, "details view, pane off at first", { s.setViewMode(.details); report("expect hidden"); s.note("  \(widths())") }),
            (0.2, "⇧⌘P", { s.key("P", code: 35, modifiers: [.command, .shift], viaMenu: true) }),
            (0.5, "", { report("expect «» (empty: nothing selected), no buttons"); s.note("  \(widths())  expect pane 280") }),
            (0.2, "nothing selected, then the document: what shows meanwhile", {
                s.table?.deselectAll(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    s.select("document.pdf")
                    var states: [String] = []
                    for n in 0..<35 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + Double(n) * 0.02) {
                            let state = s.window?.debugPreviewPane?.debugTopState ?? "?"
                            if states.last != state { states.append(state) }
                            if n == 34 { s.note("  states: \(states)  expect blank → preview (no icon between)") }
                        }
                    }
                }
            }),
            (1.2, "nothing selected, then a folder", {
                s.table?.deselectAll(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    s.select("Box")
                    var states: [String] = []
                    for n in 0..<35 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + Double(n) * 0.02) {
                            let state = s.window?.debugPreviewPane?.debugTopState ?? "?"
                            if states.last != state { states.append(state) }
                            if n == 34 { s.note("  states: \(states)  expect blank → one icon (not two)") }
                        }
                    }
                }
            }),
            (1.2, "select the picture", { s.select("picture.png") }),
            (1.0, "", {
                report("expect picture.png, live true, Изображение: 64 × 48"); snapshot("picture.png")
                // scripts/capture-window.sh preview: the live preview is drawn by Quick Look's own process
                if let window = s.window?.window { try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8) }
            }),
            (1.0, "select the document", { s.select("document.pdf") }),
            (1.2, "", {
                report("expect picture true, live false; «Показать ещё», the page rows marked + and hidden")
                s.note("  more: \(s.window?.debugPreviewPane?.debugMore ?? "?"), rows shown \(s.window?.debugPreviewPane?.debugShownLines ?? -1)")
                s.window?.debugPreviewPane?.debugToggleMore()
                if let window = s.window?.window { try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-1"), atomically: true, encoding: .utf8) }
            }),
            (0.2, "select the script", { s.select("install.sh") }),
            (0.8, "", {
                report("expect text «#!/usr/bin/env bash…», picture false")
                if let window = s.window?.window { try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-2"), atomically: true, encoding: .utf8) }
            }),
            (0.2, "", { s.note("  after «Показать ещё»: \(s.window?.debugPreviewPane?.debugMore ?? "?"), rows shown \(s.window?.debugPreviewPane?.debugShownLines ?? -1)  expect Показать меньше, all") }),
            (0.2, "the long name", { s.select("transaction-statement_6aa1f557-8129-afd0-9620-65d664bed632_ru_d8f322.txt") }),
            (0.5, "", { report("expect the middle left out (two lines), …d8f322.txt kept") }),
            (0.2, "«Добавить тег»: the picker", { s.select("notes.txt") }),
            (0.4, "", {
                guard let picker = s.window?.debugPreviewPane?.debugTagStrip?.debugPicker() else { return s.note("  (no picker)") }
                s.note("  rows: \(picker.debugRows)  expect the favourites, «Показать все…» if there are more")
                picker.debugClick("Красный")
            }),
            (0.4, "a new tag typed, Return", {
                guard let picker = s.window?.debugPreviewPane?.debugTagStrip?.debugPicker() else { return s.note("  (no picker)") }
                picker.debugType("Проек")
                s.note("  rows for «Проек»: \(picker.debugRows)  expect Создать тег «Проек»")
                picker.debugType("Проект")
                picker.debugReturn()
            }),
            (0.6, "", {
                let tags = FileTags.tags(of: base.appendingPathComponent("notes.txt")).map { "\($0.name)/\($0.color)" }
                s.note("  on the file: \(tags)  expect Красный/6, Проект/0; plates \(s.window?.debugPreviewPane?.debugTagStrip?.debugPlates ?? [])")
                guard let pane = s.window?.debugPreviewPane, let scroll = s.find(NSScrollView.self, in: pane), let page = scroll.documentView else { return }
                page.scroll(NSPoint(x: 0, y: page.bounds.maxY))
                if let window = s.window?.window { try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-3"), atomically: true, encoding: .utf8) }
            }),
            (1.0, "Красный taken off", { s.window?.debugPreviewPane?.debugTagStrip?.onRemove?(FileTags.Tag(name: "Красный", color: 6)) }),
            (0.4, "", { s.note("  on the file: \(FileTags.tags(of: base.appendingPathComponent("notes.txt")).map(\.name))  expect Проект") }),
            (1.0, "select the folder", { s.select("Box") }),
            (0.8, "", { report("expect Box — Папка — 9 Б, live false, Содержит: 2"); s.note("  icon \(s.window?.debugPreviewPane?.debugIconWidth ?? -1)  expect 248 (the whole width)") }),
            (0.2, "select two", {
                guard let table = s.table else { return }
                table.selectRowIndexes(IndexSet(0..<2), byExtendingSelection: false)
            }),
            (0.5, "", { report("expect 2 объекта"); snapshot("two.png") }),
            (0.2, "narrow window", {
                guard let window = s.window?.window else { return }
                window.setFrame(NSRect(x: window.frame.minX, y: window.frame.minY, width: 820, height: window.frame.height), display: true)
            }),
            (0.4, "", { s.note("  \(widths())  expect files ≥ 300") }),
            (0.2, "", { s.note("  status bar button lit: \(s.window?.debugPreviewToggle.isSelected(forSegment: 0) == true)  expect true") }),
            (0.2, "icons", { s.setViewMode(.largeIcons) }),
            (0.5, "status bar button", {
                guard let toggle = s.window?.debugPreviewToggle else { return }
                s.click(toggle, at: NSPoint(x: toggle.bounds.midX, y: toggle.bounds.midY))
            }),
            (0.5, "", {
                report("expect hidden"); s.note("  lit: \(s.window?.debugPreviewToggle.isSelected(forSegment: 0) == true)  expect false")
                if let split = s.find(PreviewSplitView.self, in: s.window?.window?.contentView) {
                    s.note("  split \(split.frame), layer \(split.layer != nil), subviews: \(split.subviews.map { "\(type(of: $0)) \($0.frame) hidden \($0.isHidden)" })")
                    s.note("  (expect the 1-pt divider layer hidden) sublayers: \(split.layer?.sublayers?.map { "\(type(of: $0)) \($0.frame) hidden \($0.isHidden)" } ?? [])")
                }
                // No trace of the divider left over the files
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    if let window = s.window?.window { try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-4"), atomically: true, encoding: .utf8) }
                }
            }),
            (1.2, "⇧⌘P", { s.key("P", code: 35, modifiers: [.command, .shift], viaMenu: true) }),
            (0.5, "", { s.note("  lit: \(s.window?.debugPreviewToggle.isSelected(forSegment: 0) == true)  expect true") }),
            (0.2, "⇧⌘P again", { s.key("P", code: 35, modifiers: [.command, .shift], viaMenu: true) }),
            (0.5, "", { report("expect hidden"); s.note("  \(widths()); default now \(PreviewPane.isShownByDefault)  expect false") }),
        ])
    }

    /// Locked items (a FAT disk's read-only files, as on a micro:bit) get Finder's lock on their
    /// icons and previews, in the list and in icons; an unlocked one loses it.
    static func locked(_ s: Scenario) {
        let base = s.makeFiles(["locked.txt", "plain.txt", "Locked folder/", "Plain folder/"], in: "locked")
        func lock(_ name: String, _ on: Bool) {
            var url = base.appendingPathComponent(name)
            var values = URLResourceValues()
            values.isUserImmutable = on
            try? url.setResourceValues(values)
        }
        try? "Locked text\nline two\n".write(to: base.appendingPathComponent("locked.txt"), atomically: false, encoding: .utf8)
        lock("locked.txt", true)
        lock("Locked folder", true)
        s.window?.navigate(to: base)
        func snapshot(_ name: String) {
            guard let view = s.window?.window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name))
        }
        func lockedNames() -> [String] {
            ((try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? [])
                .map(FileItem.init(url:)).filter(\.isLocked).map(\.name).sorted()
        }
        s.run([
            (1.0, "large icons", { s.note("  locked \(lockedNames())  expect [Locked folder, locked.txt]"); s.setViewMode(.largeIcons) }),
            (1.5, "", { snapshot("icons.png") }),
            (0.2, "list", { s.setViewMode(.details) }),
            (1.0, "", { snapshot("list.png") }),
            (0.2, "unlock", { lock("locked.txt", false); lock("Locked folder", false); s.note("  locked \(lockedNames())  expect []") }),
        ])
    }

    static func grouping(_ s: Scenario) {
        let base = s.makeFiles(["b.txt", "a.txt", "c.pdf", "d.pdf", "e.pdf", "f.txt", "Zeta/", "Alpha/"], in: "one")
        let other = s.makeFiles(["x.txt", "y.pdf"], in: "two")
        s.window?.navigate(to: base)
        func rows() -> [String] {
            guard let table = s.table else { return [] }
            return (0..<table.numberOfRows).map { row in
                let view = table.view(atColumn: 0, row: row, makeIfNecessary: true)
                if let header = view as? GroupHeaderView { return "[\(header.title)]" }
                return (view as? NSTableCellView)?.textField?.stringValue ?? "?"
            }
        }
        func group(_ title: String) {
            guard let groupMenu = s.find(CommandBar.self, in: s.window?.window?.contentView)?.menuProvider?(.group),
                  let index = groupMenu.items.firstIndex(where: { $0.title == title }) else { return s.note("  (no «\(title)» under «Группировать по»)") }
            groupMenu.performActionForItem(at: index)
        }
        func selected() -> [String] { s.selectedNames }
        func snapshot(_ name: String) {
            guard let view = s.window?.window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name))
        }
        s.run([
            (1.0, "group by type", { s.setViewMode(.details); group(L("Тип")) }),
            (0.8, "", { s.note("  \(rows())"); snapshot("details.png") }),
            (0.2, "select the second row of the pdfs", {
                guard let table = s.table, let row = rows().firstIndex(of: "d.pdf") else { return }
                table.selectRowIndexes([row], byExtendingSelection: false)
            }),
            (0.3, "", { s.note("  selected \(selected())  expect d.pdf") }),
            (0.2, "icons", { s.setViewMode(.mediumIcons) }),
            (0.8, "", {
                s.note("  sections \(s.grid?.numberOfSections ?? -1), selected \(selected())  expect d.pdf kept")
                snapshot("icons.png")
            }),
            (0.2, "arrow right twice", {
                guard let grid = s.grid else { return }
                s.window?.window?.makeFirstResponder(grid)
                for _ in 0..<2 { s.key("\u{F703}", code: 124) }
            }),
            (0.3, "", { s.note("  selected \(selected())  expect e.pdf (the last)") }),
            (0.2, "other folder", { s.window?.navigate(to: other) }),
            (1.0, "", { s.setViewMode(.details) }),
            (0.5, "", { s.note("  \(rows())  expect no groups there") }),
            (0.2, "back", { s.window?.navigate(to: base) }),
            (1.0, "", {
                s.note("  view \(s.window.map { _ in s.grid?.enclosingScrollView?.isHidden == false ? "icons" : "table" } ?? ""), sections \(s.grid?.numberOfSections ?? -1)  expect icons, 3 (remembered)")
                s.setViewMode(.details)
            }),
            (0.5, "", { s.note("  \(rows())  expect groups") }),
            (0.2, "no groups", { group(L("Без групп")) }),
            (0.8, "", { s.note("  \(rows())") }),
            // The sidebar: a section collapsed and opened again keeps the place shown highlighted
            (0.2, "sidebar: Desktop, collapse, expand", {
                s.window?.navigate(to: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop"))
            }),
            (1.0, "", {
                guard let outline = s.find(NSOutlineView.self, in: s.window?.window?.contentView), let section = outline.item(atRow: 0) else { return s.note("  (no sidebar)") }
                s.note("  before: row \(outline.selectedRow)")
                outline.collapseItem(section)
                s.note("  collapsed: row \(outline.selectedRow)")
                outline.expandItem(section)
                s.note("  expanded: row \(outline.selectedRow)  expect the row before")
            }),
        ])
    }

    /// «Папки сверху» from the sort menu, each folder's own: off by default (folders sorted in
    /// among the files, like Finder — a film, then its folder), on in one folder only.
    static func foldersOnTop(_ s: Scenario) {
        let base = s.makeFiles(["Show - 02.mp4", "Show - 01.trickplay/", "Show - 01.mp4", "Show - 02.trickplay/", "Zeta/"], in: "one")
        let other = s.makeFiles(["b.txt", "a/", "c/"], in: "two")
        s.window?.navigate(to: base)
        func shown() -> [String] {
            guard let table = s.table else { return [] }
            return (0..<table.numberOfRows).compactMap { (table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue }
        }
        /// Clicks «Папки сверху» in the sort menu; its state before the click.
        func toggle() {
            guard let menu = s.find(CommandBar.self, in: s.window?.window?.contentView)?.menuProvider?(.sort),
                  let index = menu.items.firstIndex(where: { $0.title == L("Папки сверху") }) else { return s.note("  (no «Папки сверху» in the sort menu)") }
            s.note("  menu: «Папки сверху» was \(menu.items[index].state == .on ? "on" : "off")")
            menu.performActionForItem(at: index)
        }
        s.run([
            (1.0, "default", { s.setViewMode(.details) }),
            (0.8, "", { s.note("  \(shown())  expect 01.mp4, 01.trickplay, 02.mp4, 02.trickplay, Zeta") }),
            (0.2, "on", { toggle() }),
            (0.8, "", { s.note("  \(shown())  expect folders first") }),
            (0.2, "other folder", { s.window?.navigate(to: other) }),
            (1.0, "", { s.note("  \(shown())  expect a, b.txt, c (off there)") }),
            (0.2, "back", { s.window?.navigate(to: base) }),
            (1.0, "", { s.note("  \(shown())  expect folders first (remembered)") }),
            (0.2, "off", { toggle() }),
            (0.8, "", { s.note("  \(shown())  expect 01.mp4, 01.trickplay, 02.mp4, 02.trickplay, Zeta") }),
        ])
    }

    /// Scrolling a big folder in big icons (WINEX_SCROLL_FOLDER, default a NAS folder of videos):
    /// how long each step of scrolling takes, drawn.
    static func scrollPerf(_ s: Scenario) {
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["WINEX_SCROLL_FOLDER"] ?? "/Volumes/video/TV/Rebelde Way/Season 1")
        s.window?.window?.setFrame(NSRect(x: 100, y: 100, width: 1200, height: 800), display: true)
        s.window?.navigate(to: folder)
        NSApp.activate(ignoringOtherApps: true)
        s.window?.window?.makeKeyAndOrderFront(nil)
        func measure(_ label: String) {
            guard let grid = s.grid, let clip = grid.enclosingScrollView?.contentView else { return s.note("  (no grid)") }
            var times: [Double] = []
            var y: CGFloat = 0
            let maxY = max(grid.frame.height - clip.bounds.height, 0)
            for _ in 0..<80 {
                y = min(y + 60, maxY)
                let start = CACurrentMediaTime()
                clip.scroll(to: NSPoint(x: 0, y: y))
                grid.enclosingScrollView?.reflectScrolledClipView(clip)
                grid.window?.displayIfNeeded()
                times.append((CACurrentMediaTime() - start) * 1000)
                if y >= maxY { break }
            }
            let sorted = times.sorted()
            s.note(String(format: "  %@: %d steps, median %.1f ms, 90%% %.1f ms, max %.1f ms, total %.0f ms", label, times.count,
                          sorted[sorted.count / 2], sorted[min(sorted.count - 1, sorted.count * 9 / 10)], sorted.last ?? 0, times.reduce(0, +)))
            clip.scroll(to: .zero)
        }
        s.run([
            (1.0, "", { s.setViewMode(.largeIcons) }),
            (6.0, "first scroll (thumbnails being made)", { s.note("  items \(s.grid?.numberOfItems(inSection: 0) ?? 0)"); measure("first") }),
            (3.0, "second scroll", { measure("second") }),
        ])
    }

    /// Context menus opened as a right click opens them, in a window and on the desktop: no device
    /// entries of AppKit's own at the end (plug-ins off; seen only on screen, not in `items`), and
    /// «Снять фото» on the desktop puts its sheet on a small clear window (turns the iPhone's camera on).
    static func deviceContext(_ s: Scenario) {
        let base = s.makeFiles(["a.txt"])
        s.window?.navigate(to: base)
        NSApp.activate(ignoringOtherApps: true)
        s.window?.window?.makeKeyAndOrderFront(nil)
        func open(plugIns: Bool) {
            guard let table = s.table, let window = table.window else { return }
            let menu = NSMenu()
            menu.addItem(withTitle: "Обновить", action: NSSelectorFromString("refresh:"), keyEquivalent: "")
            DeviceImport.addItems(to: menu, into: base)
            menu.allowsContextMenuPlugIns = plugIns
            MenuStyle.decorate(menu)
            let point = table.convert(NSPoint(x: 60, y: 60), to: nil)
            guard let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            let check = Timer(timeInterval: 0.3, repeats: false) { _ in
                s.note("  plug-ins \(plugIns): \(menu.items.map { ($0.isHidden ? "(h)" : "") + ($0.isSeparatorItem ? "—" : $0.title.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespaces)) })")
                menu.cancelTracking()
            }
            RunLoop.main.add(check, forMode: .common)
            NSMenu.popUpContextMenu(menu, with: event, for: table)
        }
        let controller = DesktopController()
        func desktop() -> DesktopView? { NSApp.windows.compactMap { $0.contentView as? DesktopView }.first { $0.window?.screen == NSScreen.screens.first } }
        func openDesktop() {
            guard let view = desktop(), let window = view.window else { return s.note("  (no desktop)") }
            window.makeKey()
            let point = NSPoint(x: window.frame.width - 300, y: 300)
            guard let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
                  let menu = view.menu(for: event) else { return s.note("  (no menu)") }
            let check = Timer(timeInterval: 3, repeats: false) { _ in
                s.note("  desktop: \(menu.items.map { ($0.isHidden ? "(h)" : "") + ($0.isSeparatorItem ? "—" : $0.title.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespaces)) })")
                let row = menu.items.first { $0.identifier == DeviceImport.rowIdentifier }
                menu.cancelTracking()
                // «Снять фото» (turns on the iPhone's camera): the sheet must not go on the desktop
                if let sub = row?.submenu, let take = sub.items.firstIndex(where: { $0.title.contains("фото") }) {
                    DispatchQueue.main.async { sub.performActionForItem(at: take) }
                    let later = Timer(timeInterval: 2.5, repeats: false) { _ in
                        s.note("  desktop window has a sheet: \(window.attachedSheet != nil)  expect false")
                        let others = NSApp.windows.filter { $0.isVisible && $0.attachedSheet != nil }.map { "\(type(of: $0)) \($0.frame.size)" }
                        s.note("  windows with a sheet: \(others)  expect the small clear one")
                        let key = NSApp.keyWindow
                        let answer = key?.firstResponder.flatMap { first -> Any? in
                            var responder: NSResponder? = first
                            while let r = responder { if let found = r.validRequestor(forSendType: nil, returnType: .init("public.jpeg")) { return found }; responder = r.nextResponder }
                            return nil
                        }
                        s.note("  key window \(key.map { String(describing: type(of: $0)) } ?? "none") answers \(answer.map { String(describing: type(of: $0)) } ?? "nothing")  expect HelperWindow, Anchor")
                        window.attachedSheet.map { window.endSheet($0) }
                        NSApp.windows.compactMap(\.attachedSheet).forEach { $0.sheetParent?.endSheet($0) }
                    }
                    RunLoop.main.add(later, forMode: .common)
                }
            }
            RunLoop.main.add(check, forMode: .common)
            NSMenu.popUpContextMenu(menu, with: event, for: view)
        }
        s.run([
            (1.5, "", { s.window?.window?.makeFirstResponder(s.table); open(plugIns: true) }),
            (0.5, "", { open(plugIns: false) }),
            (0.5, "", { controller.show() }),
            (2.0, "", { openDesktop() }),
            (4.5, "", { controller.hide() }),
        ])
    }

    /// «Импортировать с iPhone» in a WinEx menu: as it opens, AppKit's hidden item has the devices
    /// near, and they move into WinEx's row (needs an iPhone near).
    static func deviceMenu(_ s: Scenario) {
        let menu = NSMenu()
        menu.addItem(withTitle: "Обновить", action: NSSelectorFromString("refresh:"), keyEquivalent: "")
        DeviceImport.addItems(to: menu, into: FileManager.default.temporaryDirectory)
        MenuStyle.decorate(menu)
        s.run([
            (0.5, "", {
                let check = Timer(timeInterval: 0.1, repeats: false) { _ in
                    let row = menu.items.first { $0.identifier == DeviceImport.rowIdentifier }
                    s.note("  row «\(row?.title ?? "-")» hidden \(row?.isHidden ?? true), view \(row?.view.map { String(describing: type(of: $0)) } ?? "none")  expect «Импортировать с iPhone», shown, SubmenuRowView")
                    s.note("  its submenu \(row?.submenu?.items.map(\.title) ?? [])  expect the iPhone and its actions")
                    s.note("  whole menu: \(menu.items.map { ($0.isHidden ? "(h)" : "") + ($0.isSeparatorItem ? "—" : $0.title.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespaces)) })  expect no device entries in it")
                    s.note("  AppKit's item still in the menu: \(menu.items.contains { $0.identifier == NSMenuItem.importFromDeviceIdentifier })  expect false")
                    menu.cancelTracking()
                }
                RunLoop.main.add(check, forMode: .common)
                menu.popUp(positioning: nil, at: NSPoint(x: 300, y: 300), in: nil)
            }),
        ])
    }

    /// A click on the cloud after a name (iCloud Drive, icons and list) starts the download: the
    /// cloud loses its arrow, the sidebar's circle shows. Nothing is really downloaded (a stub).
    static func cloudClick(_ s: Scenario) {
        s.window?.window?.setFrame(NSRect(x: 100, y: 100, width: 1100, height: 700), display: true)
        NSApp.activate(ignoringOtherApps: true)
        s.window?.window?.makeKeyAndOrderFront(nil)
        s.window?.navigate(to: CloudDrive.root)
        var asked: [URL] = []
        CloudProgress.shared.debugDownload = { asked.append($0) }
        func picture(_ name: String) {
            guard let view = s.window?.window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name + ".png"))
        }
        func click(_ grid: FileCollectionView, _ point: NSPoint) {
            guard let window = grid.window else { return }
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(with: type, location: grid.convert(point, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
                if type == .leftMouseDown { grid.mouseDown(with: event) } else { grid.mouseUp(with: event) }
            }
        }
        var clicked: FileGridItem?
        s.run([
            (1.0, "icons", { s.setViewMode(.largeIcons) }),
            (2.0, "click a cloud", {
                guard let grid = s.grid else { s.note("  (no grid)"); return }
                let items = (0..<grid.numberOfItems(inSection: 0)).compactMap { grid.item(at: IndexPath(item: $0, section: 0)) as? FileGridItem }
                guard let item = items.first(where: { $0.debugCloudBadge != nil }), let badge = item.debugCloudBadge else { s.note("  (no cloud shown)"); return }
                clicked = item
                let point = grid.convert(NSPoint(x: badge.rect.midX, y: badge.rect.midY), from: item.view)
                s.note("  \(item.textField?.stringValue ?? "?"): badge \(badge.rect), caught by the item: \(grid.itemIndex(at: point) != nil)  expect true")
                picture("icons-before")
                click(grid, point)
                s.note("  asked to download \(asked.map(\.lastPathComponent))  expect that file; selection \(grid.selectedIndexes.sorted())  expect []")
            }),
            (0.6, "", {
                s.note("  its cloud now: \(clicked?.debugCloudBadge.map { "\($0.state)" } ?? "none")  expect downloading; total \(CloudProgress.shared.total ?? -1)  expect 0")
                picture("icons-downloading")
            }),
            (0.2, "list", { s.setViewMode(.details) }),
            (1.5, "click a cloud in the list", {
                guard let table = s.table else { s.note("  (no table)"); return }
                let buttons = (0..<table.numberOfRows).compactMap { row in
                    (table.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView)?.subviews.compactMap { $0 as? CloudDownloadButton }.first
                }
                guard let button = buttons.first(where: { !$0.isHidden && $0.image?.name() != "icloud" && $0.toolTip != nil }),
                      let window = table.window else { s.note("  (no cloud button)"); return }
                let center = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
                let hit = window.contentView?.hitTest(window.contentView?.superview?.convert(center, from: nil) ?? center)
                s.note("  a click there reaches the cloud: \(hit === button)  expect true; \(button.frame.size)")
                let before = asked.count
                button.performClick(nil)
                s.note("  asked to download: \(asked.count - before)  expect 1; still shown (plain): \(!button.isHidden)  expect true")
            }),
            (0.6, "", { picture("list-downloading") }),
            (0.2, "done", {
                for url in asked { CloudProgress.shared.debugSet(nil, for: url) }
                CloudProgress.shared.debugDownload = nil
            }),
            (0.6, "", { picture("list-done") }),
        ])
    }

    /// A WinEx stack in the Dock (never the user's Dock: its list is left alone in scenarios): a
    /// fan for a few items, a grid for many, the list's menu; then the whole way from a click —
    /// the stack's app made and started, «clicked» again (LaunchServices' reopen, as the Dock's
    /// click), WinEx shows the stack; files «dropped» on it are moved into the folder.
    static func dockStack(_ s: Scenario) {
        let few = s.makeFiles(["Отчёт.pdf", "Не подтвержден 491184.crdownload", "packing-list-backup-2026-09-20.json", "stock.bin", "Фото/", "notes.txt"], in: "few")
        let many = s.makeFiles((1...34).map { "Файл с довольно длинным именем \($0).txt" } + ["Папка/"], in: "many")
        s.makeFiles(["inside.txt"], in: "many/Папка")
        let dropped = s.makeFiles(["dropped.txt"], in: "elsewhere").appendingPathComponent("dropped.txt")
        let screen = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let anchor = StackAnchor.at(NSPoint(x: screen.midX + 200, y: screen.minY + 20))
        var fewStack = DockStack(id: "scenariofew", path: few.path)
        fewStack.sort = .name
        let manyStack = DockStack(id: "scenariomany", path: many.path)
        DockStacks.all = [fewStack, manyStack]
        let download = Progress(totalUnitCount: 100)
        download.completedUnitCount = 55
        func picture(_ name: String) {
            guard let panel = DockStackPanel.current, let view = panel.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return s.note("  no stack shown for \(name)") }
            if name != "fan-opening" { (view as? StackFanView)?.debugFinish() }
            view.cacheDisplay(in: view.bounds, to: rep)
            // On a dark backdrop (the blur behind a grid isn't in the picture)
            let image = NSImage(size: view.bounds.size, flipped: false) { rect in
                NSColor(white: 0.18, alpha: 1).setFill()
                rect.fill()
                rep.draw(in: rect)
                return true
            }
            guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return }
            try? bitmap.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name + ".png"))
        }
        s.run([
            (0.5, "fan: six items", {
                CloudProgress.shared.debugSet(download, for: few.appendingPathComponent("Не подтвержден 491184.crdownload"), browserDownload: true)
                DockStackPanel.show(fewStack, folder: few, anchor: anchor)
            }),
            (0.8, "", {
                let fan = DockStackPanel.current?.contentView as? StackFanView
                s.note("  fan \(fan != nil), rows \(fan?.entries.map(\.title) ?? [])  expect true, by name + «Открыть в WinEx» last")
                s.note("  on screen \(DockStackPanel.current?.isVisible == true), above the Dock \((DockStackPanel.current?.frame.minY ?? 0) >= anchor.point.y - 13)  expect true, true")
                picture("fan")
            }),
            (0.05, "mid-way", {
                (DockStackPanel.current?.contentView as? StackFanView)?.debugFinish(at: 0.45)
                picture("fan-opening")
            }),
            (0.2, "the same tile again: closes", { DockStacks.handle(id: fewStack.id, action: "show", at: NSPoint(x: anchor.point.x, y: screen.minY + 20), paths: []) }),
            (0.4, "", {
                s.note("  open \(DockStackPanel.current != nil), window gone after closing \(NSApp.windows.contains { $0 is DockStackPanel && $0.isVisible } == false)  expect false, true")
            }),
            (0.2, "a fan of 35: what fits", {
                var fan = manyStack
                fan.view = .fan
                DockStackPanel.show(fan, folder: many, anchor: anchor)
            }),
            (0.6, "", {
                let panel = DockStackPanel.current
                let fan = panel?.contentView as? StackFanView
                s.note("  rows \(fan?.entries.count ?? 0) (capacity \(DockStackPanel.fanCapacity(anchor))), last «\(fan?.entries.last?.title ?? "")», top \(Int(panel?.frame.maxY ?? 0)) ≤ \(Int(anchor.visible.maxY))")
                s.note("  the top row's outline inside the window \(fan.map { $0.bounds.height > 0 } ?? false)")
                picture("fan-many")
                panel?.dismiss()
            }),
            (0.2, "grid: 35 items", { DockStackPanel.show(manyStack, folder: many, anchor: anchor) }),
            (0.8, "", {
                let grid = DockStackPanel.current?.contentView as? StackGridView
                s.note("  grid \(grid != nil), items \(grid?.document.entries.count ?? 0)  expect true, 36")
                picture("grid")
            }),
            (0.2, "into «Папка»", {
                if let folder = (DockStackPanel.current?.contentView as? StackGridView)?.document.entries.first(where: { $0.item?.isFolder == true })?.item?.url {
                    DockStackPanel.current?.navigate(to: folder)
                }
            }),
            (0.6, "", {
                let grid = DockStackPanel.current?.contentView as? StackGridView
                s.note("  inside: \(grid?.document.entries.map(\.title) ?? [])  expect inside.txt + open")
                picture("grid-inside")
                DockStackPanel.current?.goBack()
            }),
            (0.4, "", {
                s.note("  back: \((DockStackPanel.current?.contentView as? StackGridView)?.document.entries.count ?? 0)  expect 36")
                DockStackPanel.current?.dismiss()
            }),
            (0.2, "tile pictures: stack, folder, the open tile's arrow", {
                func save(_ image: NSImage, _ name: String) {
                    guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return }
                    try? bitmap.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name + ".png"))
                }
                var asStack = fewStack, asFolder = fewStack
                asStack.display = .stack
                asFolder.display = .folder
                DockStacks.pictures(for: asStack) { pictures in
                    s.note("  stack pictures \(pictures.count)  expect 3")
                    save(DockStacks.icon(for: asStack, pictures: pictures), "tile-stack")
                }
                DockStacks.pictures(for: asFolder) { pictures in save(DockStacks.icon(for: asFolder, pictures: pictures), "tile-folder") }
                save(DockTileArrow.picture(side: 128), "tile-open")
            }),
            (1.5, "", {}),
            (0.4, "the stack's app: made, started", {
                do {
                    try DockStacks.makeBundle(for: fewStack)
                    let app = DockStacks.bundleURL(for: fewStack)
                    let plist = app.flatMap { NSDictionary(contentsOf: $0.appendingPathComponent("Contents/Info.plist")) }
                    s.note("  app \(app?.lastPathComponent ?? "none"), id \(plist?["CFBundleIdentifier"] ?? ""), icon \(app.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("Contents/Resources/icon.icns").path) } ?? false)")
                    if let app { try? FileManager.default.copyItem(at: app.appendingPathComponent("Contents/Resources/icon.icns"), to: s.output.appendingPathComponent("icon.icns")) }
                    if let icns = app.flatMap({ NSImage(contentsOf: $0.appendingPathComponent("Contents/Resources/icon.icns")) }),
                       let tiff = icns.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) {
                        try? bitmap.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent("icon.png"))
                    }
                } catch { s.note("  makeBundle failed: \(error)") }
                DockStacks.launchInBackground(fewStack)
            }),
            (2.0, "", {
                s.note("  running \(!NSRunningApplication.runningApplications(withBundleIdentifier: DockStacks.bundleID(for: fewStack)).isEmpty), no stack yet \(DockStackPanel.current == nil)  expect true, true")
            }),
            (0.2, "clicked (reopen)", {
                guard let app = DockStacks.bundleURL(for: fewStack) else { return }
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = false
                NSWorkspace.shared.openApplication(at: app, configuration: configuration)
            }),
            (1.5, "", {
                s.note("  shown \(DockStackPanel.current?.stack.id ?? "none")  expect scenariofew")
                DockStackPanel.current?.dismiss()
            }),
            (0.3, "a file dropped on the tile", {
                guard let app = DockStacks.bundleURL(for: fewStack) else { return }
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = false
                NSWorkspace.shared.open([dropped], withApplicationAt: app, configuration: configuration)
            }),
            (2.0, "", {
                s.note("  moved in \(FileManager.default.fileExists(atPath: few.appendingPathComponent("dropped.txt").path)), stack shown \(DockStackPanel.current != nil)  expect true, false")
                for running in NSRunningApplication.runningApplications(withBundleIdentifier: DockStacks.bundleID(for: fewStack)) { running.terminate() }
                try? FileManager.default.removeItem(at: DockStacks.bundlesRoot)
                CloudProgress.shared.debugSet(nil, for: few.appendingPathComponent("Не подтвержден 491184.crdownload"))
            }),
        ])
    }

    /// A browser's download (Chrome's «.crdownload»): it publishes the file's progress as a
    /// download outside iCloud; the file gets the bar in the list and in icons, the sidebar's
    /// iCloud circle stays away; unpublished, the bar is gone.
    static func browserDownload(_ s: Scenario) {
        let base = s.makeFiles(["a.txt", "Не подтвержден 491184.crdownload"])
        let file = base.appendingPathComponent("Не подтвержден 491184.crdownload")
        s.window?.navigate(to: base)
        s.window?.window?.setFrame(NSRect(x: 150, y: 200, width: 900, height: 500), display: true)
        func picture(_ name: String) {
            guard let view = s.window?.window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name + ".png"))
        }
        let progress = Progress(totalUnitCount: 100)
        progress.kind = .file
        progress.fileOperationKind = .downloading
        progress.fileURL = file
        progress.completedUnitCount = 30
        s.run([
            (1.2, "published at 30 %", { s.setViewMode(.details); progress.publish() }),
            (1.0, "", {
                s.note("  fraction \(CloudProgress.shared.fraction(for: file) ?? -1), in lists \(CloudProgress.shared.showsBarInLists(file)), iCloud total \(CloudProgress.shared.total ?? -1), active \(CloudProgress.shared.isActive)  expect 0.3, true, -1, false")
                picture("list")
            }),
            (0.2, "70 %, big icons", { progress.completedUnitCount = 70; s.setViewMode(.largeIcons) }),
            (1.0, "", {
                s.note("  fraction \(CloudProgress.shared.fraction(for: file) ?? -1)  expect 0.7")
                picture("icons")
            }),
            (0.2, "finished", { progress.unpublish() }),
            (1.0, "", {
                s.note("  fraction \(CloudProgress.shared.fraction(for: file) ?? -1)  expect -1")
                picture("icons-done")
            }),
        ])
    }

    /// iCloud's uploads: a bar on the file's icon (list and icons) and a circle by «iCloud Drive»
    /// in the sidebar — first with a made-up 40 %, then for real: a file written into iCloud Drive
    /// (and one in a folder there) is followed while it uploads, then deleted.
    static func cloudProgress(_ s: Scenario) {
        let base = s.makeFiles(["a.txt", "b.txt"])
        let file = base.appendingPathComponent("a.txt")
        s.window?.navigate(to: base)
        s.window?.window?.setFrame(NSRect(x: 150, y: 200, width: 900, height: 500), display: true)
        NSApp.activate(ignoringOtherApps: true)
        s.window?.window?.makeKeyAndOrderFront(nil)
        let fake = Progress(totalUnitCount: 100)
        fake.completedUnitCount = 40
        func picture(_ name: String) {
            guard let view = s.window?.window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name + ".png"))
        }
        let cloud = CloudProgress.root.appendingPathComponent("WinEx scenario.bin")
        let folder = CloudProgress.root.appendingPathComponent("WinEx scenario")
        let inner = folder.appendingPathComponent("inner.bin")
        // Not shown in any window: found through iCloud Drive's file events
        let deep = folder.appendingPathComponent("deep/deeper/deep.bin")
        var seen: [String: Double] = [:]
        var watch: Timer?
        s.run([
            (1.2, "40 % in the list", {
                s.setViewMode(.details)
                CloudProgress.shared.debugSet(fake, for: file)
            }),
            (0.8, "", {
                s.note("  fraction \(CloudProgress.shared.fraction(for: file) ?? -1), total \(CloudProgress.shared.total ?? -1)  expect 0.4, 0.4")
                picture("list")
            }),
            (0.2, "big icons", { s.setViewMode(.largeIcons) }),
            (0.8, "", { picture("icons") }),
            (0.2, "done: bar gone", { CloudProgress.shared.debugSet(nil, for: file) }),
            (0.6, "", {
                s.note("  active \(CloudProgress.shared.isActive)  expect false")
                picture("icons-done")  // a tick in the sidebar's circle
            }),
            (2.5, "", { picture("icons-faded") }),  // the circle gone
            (0.2, "open a folder in iCloud Drive", {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                s.setViewMode(.details)
                s.window?.navigate(to: folder)
            }),
            (1.0, "real upload", {
                var data = Data(count: 12_000_000)
                data.withUnsafeMutableBytes { if let p = $0.baseAddress { arc4random_buf(p, 12_000_000) } }
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? data.write(to: cloud)
                try? data.write(to: inner)
                try? FileManager.default.createDirectory(at: deep.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: deep)
                watch = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
                    MainActor.assumeIsolated {
                        for url in [cloud, inner, deep] {
                            if let f = CloudProgress.shared.fraction(for: url) { seen[url.lastPathComponent] = max(seen[url.lastPathComponent] ?? 0, f) }
                        }
                        if CloudProgress.shared.fraction(for: inner) != nil { picture("uploading") }
                    }
                }
            }),
            (20, "", {
                watch?.invalidate()
                s.note("  followed (highest fraction): \(seen)  expect all three files")
                try? FileManager.default.removeItem(at: cloud)
                try? FileManager.default.removeItem(at: folder)
            }),
        ])
    }

    /// «Импортировать с iPhone»: in a folder's background menu, filled by AppKit with the
    /// nearby devices when the menu opens; what a device sends is saved in the folder.
    static func deviceImport(_ s: Scenario) {
        let base = s.makeFiles(["a.txt"])
        s.window?.navigate(to: base)
        NSApp.activate(ignoringOtherApps: true)
        s.window?.window?.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            guard let table = s.table, let menu = table.menu else { s.note("  (no table)"); return s.run([]) }
            s.window?.window?.makeFirstResponder(table)
            menu.delegate?.menuNeedsUpdate?(menu)
            func describe() -> String {
                guard let item = menu.items.first(where: { $0.identifier == NSMenuItem.importFromDeviceIdentifier }) else { return "no item" }
                let entries = item.submenu?.items.map { $0.isSeparatorItem ? "—" : $0.title } ?? []
                return "hidden \(item.isHidden), enabled \(item.isEnabled), submenu \(entries)"
            }
            s.note("  built: \(describe())")
            // Opened as a context menu is (a real menu, closed a moment later)
            let check = Timer(timeInterval: 1.5, repeats: false) { _ in
                s.note("  open: \(describe())")
                menu.cancelTracking()
            }
            RunLoop.main.add(check, forMode: .common)
            menu.popUp(positioning: nil, at: NSPoint(x: 40, y: 40), in: table)
            // What a device sends, as AppKit hands it over
            let requestor = table.validRequestor(forSendType: nil, returnType: .init("public.jpeg")) as AnyObject?
            s.note("  requestor for the folder: \(requestor.map { String(describing: type(of: $0)) } ?? "nil")")
            let board = NSPasteboard(name: .init("winex.scenario.import"))
            board.clearContents()
            let image = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in NSColor.red.setFill(); rect.fill(); return true }
            if let tiff = image.tiffRepresentation, let jpeg = NSBitmapImageRep(data: tiff)?.representation(using: .jpeg, properties: [:]) {
                board.setData(jpeg, forType: .init("public.jpeg"))
            }
            let saved = (requestor as? NSServicesMenuRequestor)?.readSelection?(from: board) ?? false
            s.run([(1.0, "saved", { s.note("  saved \(saved): \(s.files(in: base))  expect a.txt + Снимок ….jpeg") })])
        }
    }

    /// The update window's notes: the latest release's, styled, as a picture.
    static func releaseNotes(_ s: Scenario) {
        Task { @MainActor in
            guard let url = URL(string: "https://api.github.com/repos/\(Updater.repository)/releases/latest"),
                  let data = try? await URLSession.shared.data(from: url).0,
                  let release = try? JSONDecoder().decode(Updater.Release.self, from: data) else {
                s.note("(no release)")
                return s.run([])
            }
            let alert = NSAlert()
            alert.messageText = L("Доступна новая версия WinEx %@", release.version)
            alert.informativeText = L("У вас %@.", "0.9.6")
            alert.accessoryView = ReleaseNotes.view(ReleaseNotes.styled(release.body ?? ""))
            alert.addButton(withTitle: L("Обновить и перезапустить"))
            alert.addButton(withTitle: L("Позже"))
            alert.layout()
            // Shown as the updater shows it (modal): where the notes start, a moment after opening
            let check = Timer(timeInterval: 0.6, repeats: false) { _ in
                if let scroll = alert.accessoryView as? NSScrollView {
                    s.note("  modal: notes scrolled to y \(Int(scroll.contentView.bounds.minY))  expect 0; doc \(scroll.documentView?.frame ?? .zero), clip \(scroll.contentView.frame), flipped \(scroll.contentView.isFlipped); first responder \(String(describing: alert.window.firstResponder.map { type(of: $0) }))")
                }
                NSApp.abortModal()
            }
            RunLoop.main.add(check, forMode: .common)
            alert.runModal()
            s.run([
                (0.2, "", {
                    alert.window.appearance = NSAppearance(named: .aqua)
                    alert.window.orderFront(nil)
                }),
                (0.5, "picture", {
                    guard let view = alert.window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent("notes.png"))
                    s.note("  window \(alert.window.frame.size)")
                    alert.window.orderOut(nil)
                }),
            ])
        }
    }

    /// The file servers found on the network sit in the sidebar's "Места", as Finder's "Bonjour
    /// computers"; switched off in Settings, they go. Mounts and logs in to nothing.
    static func bonjour(_ s: Scenario) {
        func found() -> [String] {
            guard let outline = s.findAll(NSOutlineView.self, in: s.window?.window?.contentView ?? NSView())
                .first(where: { $0.dataSource is SidebarViewController }) else { return [] }
            return (0..<outline.numberOfRows).compactMap { outline.item(atRow: $0) as? SidebarViewController.Item }
                .filter { $0.place == .bonjour }.map { "\($0.title) \($0.url.absoluteString)" }
        }
        s.run([
            (4.0, "servers found", {
                s.note("  browser: \(NetworkBrowser.shared.servers.map(\.name))")
                s.note("  sidebar: \(found())  expect the same")
            }),
            (0.5, "switched off", { SidebarConfig.setShows(.bonjour, false) }),
            (0.5, "gone?", { s.note("  sidebar: \(found())  expect []") }),
            (0.2, "switched back on", { SidebarConfig.setShows(.bonjour, true) }),
        ])
    }

    /// A file server as Finder shows it: found by Bonjour, its shares listed with the saved login
    /// (nothing mounted), one opened (mounted), the sidebar's one entry for it, "Отключить" → "Сеть".
    /// Mounts and ejects a real share of the first SMB server found.
    static func nas(_ s: Scenario) {
        NetworkBrowser.shared.start()
        var server: URL?
        func outline() -> NSOutlineView? {
            s.findAll(NSOutlineView.self, in: s.window?.window?.contentView ?? NSView()).first { $0.dataSource is SidebarViewController }
        }
        func servers() -> [String] {
            guard let outline = outline() else { return [] }
            return (0..<outline.numberOfRows).compactMap { outline.item(atRow: $0) as? SidebarViewController.Item }
                .filter { $0.place == .servers }.map { "\($0.title) \($0.url.absoluteString) eject=\($0.ejectable)" }
        }
        func texts(_ view: NSView?) -> [String] {
            guard let view, !view.isHidden else { return [] }
            var result: [String] = []
            if let field = view as? NSTextField, !field.isEditable, !field.stringValue.isEmpty, field.frame.height < 30 { result.append(field.stringValue) }
            if let button = view as? NSButton, !button.title.isEmpty { result.append("[\(button.title)]") }
            return result + view.subviews.flatMap(texts)
        }
        func bar() -> [String] {
            texts(s.window?.window?.contentView).filter { $0.hasPrefix("Подключ") || $0.hasPrefix("Не подключ") || $0.hasPrefix("[Подключ") || $0 == "[Отключить]" }
        }
        func snapshot(_ name: String) {
            guard let view = s.window?.window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name))
        }
        s.run([
            (3.0, "find a server", {
                server = NetworkBrowser.shared.servers.first { $0.url.scheme == "smb" }?.url
                s.note("  \(server?.absoluteString ?? "none")  mounted now: \(Places.mountedShares().map(\.volume.path))")
                if let server { s.window?.navigate(to: server) }
                s.setViewMode(.mediumIcons)
            }),
            (4.0, "shares listed with the saved login", {
                s.note("  bar: \(bar())")
                s.note("  sidebar (nothing mounted): \(servers())  expect NAS")
                let menu = NSMenu()
                if let list = s.window?.window?.contentView.flatMap({ s.findAll(NSTableView.self, in: $0).first { $0.menu?.delegate is FileListViewController } }),
                   let delegate = list.menu?.delegate {
                    delegate.menuNeedsUpdate?(menu)
                }
                s.note("  background menu: \(menu.items.map { $0.isSeparatorItem ? "—" : $0.title })")
                snapshot("server.png")
                s.setViewMode(.details)
            }),
            (1.0, "", { s.note("  \(s.names())") }),
            (0.2, "open Daniel (mounts it)", {
                s.select("Daniel")
                s.send("openSelected:")
            }),
            (6.0, "opened", {
                s.note("  tab: \(s.window?.selectedTab.url.path ?? "-")")
                s.note("  sidebar: \(servers())  expect one entry")
                s.window?.goUp(nil)
            }),
            (3.0, "back on the server", {
                s.note("  tab: \(s.window?.selectedTab.url.absoluteString ?? "-") selected \(s.selectedNames)")
                s.note("  bar: \(bar())  expect Подключен + Отключить")
                snapshot("connected.png")
                if let server { Places.disconnect(server) }
            }),
            (0.5, "connect window", {
                ConnectToServerWindow.show { s.note("  connect to \($0)") }
            }),
            (1.0, "Просмотреть", {
                let before = AppDelegate.shared.windowControllers.count
                if let window = ConnectToServerWindow.shared?.window {
                    s.findAll(NSButton.self, in: window.contentView ?? NSView()).first { $0.title == L("Просмотреть") }?.performClick(nil)
                }
                s.note("  windows \(before) → \(AppDelegate.shared.windowControllers.count); connect window open: \(ConnectToServerWindow.shared?.window?.isVisible == true)")
                ConnectToServerWindow.shared?.window?.close()
            }),
            (5.0, "after Отключить", {
                s.note("  tab: \(s.window?.selectedTab.url.absoluteString ?? "-")  expect network")
                s.note("  sidebar: \(servers())  expect none; mounted: \(Places.mountedShares().map(\.volume.path))")
            }),
        ])
    }

    /// A video in icon view: its preview, its length under the name, the play button on hover, and
    /// playing in place; in the details view a small preview instead of the file type's icon.
    static func video(_ s: Scenario) {
        let folder = s.makeFiles(["notes.txt"], in: "videos")
        let clip = folder.appendingPathComponent("clip.mov")
        makeClip(at: clip, seconds: 3)
        // A sound too: a quiet two-second tone
        let tone = folder.appendingPathComponent("tone.caf")
        if let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1),
           let file = try? AVAudioFile(forWriting: tone, settings: format.settings),
           let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 88_200), let samples = buffer.floatChannelData?[0] {
            buffer.frameLength = 88_200
            for i in 0..<88_200 { samples[i] = 0.02 * sin(Float(i) * 2 * .pi * 440 / 44_100) }
            try? file.write(from: buffer)
        }
        s.window?.navigate(to: folder)
        func grid() -> FileCollectionView? {
            func find(_ view: NSView) -> FileCollectionView? { (view as? FileCollectionView) ?? view.subviews.lazy.compactMap(find).first }
            return s.window?.window?.contentView.flatMap(find)
        }
        func clipItem() -> FileGridItem? {
            guard let grid = grid() else { return nil }
            return (0..<grid.numberOfItems(inSection: 0)).lazy.compactMap { grid.item(at: IndexPath(item: $0, section: 0)) as? FileGridItem }
                .first { $0.textField?.stringValue.hasSuffix("clip.mov") == true }
        }
        func shot(_ n: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                if let number = s.window?.window?.windowNumber {
                    try? "\(number)".write(to: s.output.appendingPathComponent("tab-\(n)"), atomically: true, encoding: .utf8)
                }
            }
        }
        s.run([
            (1.0, "icons", { s.setViewMode(.largeIcons) }),
            (1.5, "hover", {
                guard let item = clipItem(), let event = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
                                                                                windowNumber: s.window?.window?.windowNumber ?? 0, context: nil,
                                                                                eventNumber: 0, trackingNumber: 0, userData: nil) else { s.note("  (no clip item: \(s.names()), grid \(grid() != nil), file \(FileManager.default.fileExists(atPath: clip.path)))"); return }
                item.mouseEntered(with: event)
                shot(0)
            }),
            (1.0, "play", {
                guard let item = clipItem() else { return }
                let button = item.view.subviews.first { $0 is VideoPlayButton }
                let center = button.map { NSPoint(x: $0.frame.midX, y: $0.frame.midY) } ?? .zero
                s.note("  play button shown: \(button?.isHidden == false); click plays: \(item.handlePlayClick(at: center))  expect true, true")
            }),
            (1.2, "playing", {
                guard let item = clipItem() else { return }
                let video = item.view.subviews.first { $0 is InlineVideoView } as? InlineVideoView
                s.note("  playing in place: \(video != nil), at \(String(format: "%.1f", video?.player.currentTime().seconds ?? 0)) s  expect true, > 0")
                shot(1)
            }),
            (0.3, "the sound: play button and playing", {
                guard let grid = grid(), let item = (0..<grid.numberOfItems(inSection: 0)).lazy
                    .compactMap({ grid.item(at: IndexPath(item: $0, section: 0)) as? FileGridItem })
                    .first(where: { $0.textField?.stringValue.hasSuffix("tone.caf") == true }),
                      let event = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
                                                         windowNumber: s.window?.window?.windowNumber ?? 0, context: nil,
                                                         eventNumber: 0, trackingNumber: 0, userData: nil) else { s.note("  (no tone item)"); return }
                item.mouseEntered(with: event)
                let button = item.view.subviews.first { $0 is VideoPlayButton }
                let center = button.map { NSPoint(x: $0.frame.midX, y: $0.frame.midY) } ?? .zero
                let played = item.handlePlayClick(at: center)
                (item.view.subviews.first { $0 is InlineVideoView } as? InlineVideoView)?.player.volume = 0
                s.note("  sound: play button shown: \(button?.isHidden == false); click plays: \(played)  expect true, true")
                // One at a time: the video started before has stopped
                let videoStill = clipItem().map { $0.view.subviews.contains { $0 is InlineVideoView } } ?? false
                s.note("  the video still playing too: \(videoStill)  expect false")
                // Mouse away from the sound: a faint button stays
                if let exit = NSEvent.enterExitEvent(with: .mouseExited, location: .zero, modifierFlags: [], timestamp: 0,
                                                     windowNumber: s.window?.window?.windowNumber ?? 0, context: nil,
                                                     eventNumber: 0, trackingNumber: 0, userData: nil) {
                    item.mouseExited(with: exit)
                    s.note("  mouse away: button shown \(button?.isHidden == false), faint \(button.map { $0.alphaValue < 1 } ?? false)  expect true, true")
                }
            }),
            (1.0, "details", { s.setViewMode(.details) }),
            (1.5, "details shot", { shot(2) }),
            (1.0, "done", {}),
        ])
    }

    /// A video on the desktop plays in place (a video already there is used, read only, muted);
    /// no length under its name there.
    static func desktopVideo(_ s: Scenario) {
        let videos = ((try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? [])
            .filter { InlineVideo.isVideo(URL(fileURLWithPath: $0)) }
        guard let name = videos.first else { s.note("  (no video on the desktop)"); return s.run([]) }
        let controller = DesktopController()
        controller.show()
        func view() -> DesktopView? {
            NSApp.windows.compactMap { $0.contentView as? DesktopView }.first { $0.debugCenter(of: name) != nil }
        }
        s.run([
            (2.0, "play", {
                guard let view = view() else { s.note("  (\(name) not shown)"); return }
                let (shown, played) = view.debugPlayVideo(name)
                s.note("  play button over \(name): \(shown); click plays: \(played)  expect true, true")
            }),
            (1.2, "playing", {
                guard let state = view()?.debugVideoState() else { s.note("  not playing"); return }
                s.note("  playing at \(String(format: "%.1f", state.seconds)) s over the preview: \(state.picture.insetBy(dx: 1.5, dy: 1.5) == state.frame)  expect > 0, true")
                if let window = view()?.window {
                    try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
                }
            }),
            (1.0, "done", {
                view()?.debugStopVideo()
                controller.hide()
            }),
        ])
    }

    /// Renaming: F2 again doesn't end it; clicks reach the name field — in icon view and in the details view.
    static func renameField(_ s: Scenario) {
        let long = "Инструкция_Пассажирская_таможенная_декларация_документ.docx"
        let folder = s.makeFiles(["report.txt", long] + (1...12).map { "файл \($0).txt" }, in: "rename")
        s.window?.navigate(to: folder)
        func editor() -> NSTextView? { s.window?.window?.firstResponder as? NSTextView }
        func check(_ mode: String) {
            guard let editor = editor(), let layout = editor.layoutManager, let container = editor.textContainer else {
                s.note("  \(mode): not renaming"); return
            }
            s.send("renameSelected:")   // F2 again
            let still = editor === s.window?.window?.firstResponder
            // A double click on "txt": where the last character is drawn
            let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: editor.string.count - 2, length: 1), actualCharacterRange: nil)
            var rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
            rect.origin.x += editor.textContainerOrigin.x
            rect.origin.y += editor.textContainerOrigin.y
            // A click in the extension puts the caret there (the mouse works in the field)
            s.click(editor, at: NSPoint(x: rect.maxX + 1, y: rect.midY))
            let caret = editor.selectedRange()
            s.note("  \(mode): still renaming after F2: \(still); a click after the «x» of «txt» puts the caret at \(caret.location)  expect true, \(editor.string.count - 1)")
            s.window?.window?.makeFirstResponder(nil)
        }
        // F2 pressed for real (Windows keys) over and over: name → whole name → extension → name
        func cycle(_ mode: String) {
            Settings.windowsKeys = true
            NotificationCenter.default.post(name: .keyboardSettingsChanged, object: nil)
            var seen: [String] = []
            for _ in 0..<4 {
                guard let window = s.window?.window,
                      let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .function, timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, characters: String(Character(UnicodeScalar(NSF2FunctionKey) ?? " ")),
                                                   charactersIgnoringModifiers: String(Character(UnicodeScalar(NSF2FunctionKey) ?? " ")), isARepeat: false, keyCode: 120) else { break }
                NSApp.sendEvent(event)
                guard let editor = editor() else { seen.append("-"); continue }
                seen.append((editor.string as NSString).substring(with: editor.selectedRange()))
            }
            s.note("  \(mode): F2 F2 F2 F2 select \(seen.joined(separator: " | "))  expect report.txt | txt | report | report.txt")
            s.window?.window?.makeFirstResponder(nil)
            Settings.windowsKeys = false
            NotificationCenter.default.post(name: .keyboardSettingsChanged, object: nil)
        }
        s.run([
            (0.8, "icons: F2 goes round", { s.setViewMode(.largeIcons); s.select("report.txt"); s.send("renameSelected:") }),
            (0.5, "icons: F2 ×4", { cycle("icons") }),
            (0.5, "details: F2 goes round", { s.setViewMode(.details); s.select("report.txt"); s.send("renameSelected:") }),
            (0.5, "details: F2 ×4", { cycle("details") }),
            (0.8, "icons: rename", { s.setViewMode(.largeIcons); s.select("report.txt"); s.send("renameSelected:") }),
            (0.5, "icons: F2 and the mouse", { check("icons") }),
            (0.5, "details: rename", { s.setViewMode(.details); s.select("report.txt"); s.send("renameSelected:") }),
            (0.5, "details: F2 and the mouse", { check("details") }),
            (0.5, "rename, then another WinEx window", {
                s.setViewMode(.largeIcons); s.select("report.txt"); s.send("renameSelected:")
                let other = AppDelegate.shared.openWindow(at: folder)
                other.window?.makeKeyAndOrderFront(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    let editing = s.window?.window.map { InlineRename.isEditing(in: $0) } ?? false
                    s.note("  still renaming in the first window: \(editing)  expect false")
                    other.window?.close()
                }
            }),
            (0.8, "a long name: a click on its last line, over the row below", {
                s.setViewMode(.largeIcons); s.select(long); s.send("renameSelected:")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    guard let editor = editor(), let field = editor.delegate as? NSTextField, let item = field.superview,
                          let window = editor.window, let layout = editor.layoutManager, let container = editor.textContainer else {
                        s.note("  not renaming"); return
                    }
                    let last = layout.glyphRange(forCharacterRange: NSRange(location: editor.string.count - 2, length: 1), actualCharacterRange: nil)
                    var rect = layout.boundingRect(forGlyphRange: last, in: container)
                    rect.origin.x += editor.textContainerOrigin.x
                    rect.origin.y += editor.textContainerOrigin.y
                    let point = editor.convert(NSPoint(x: rect.midX, y: rect.midY), to: item)
                    s.note("  the last line is outside the item: \(!item.bounds.contains(point))  expect true")
                    s.click(item, at: point)
                    let still = window.firstResponder === editor
                    s.note("  still renaming: \(still); caret at \(editor.selectedRange().location) of \(editor.string.count)  expect true, near the end")
                    window.makeFirstResponder(nil)
                }
            }),
            (1.0, "done", {}),
        ])
    }

    /// Two windows on one folder, a selection in each; back in the first, Delete trashes the first
    /// window's selection — with ⌘⌫ (through the menu) and with the Delete key (Windows keys).
    static func twoWindows(_ s: Scenario) {
        let names = (1...6).map { "тест\($0).txt" }
        let folder = s.makeFiles(names, in: "two")
        s.window?.navigate(to: folder)
        let second = AppDelegate.shared.openWindow(at: folder)
        var trashed: [String] = []
        FileOps.debugTrashed = { urls in trashed = urls.map(\.lastPathComponent).sorted() }
        func grid(_ controller: ExplorerWindowController?) -> FileCollectionView? {
            func find(_ view: NSView) -> FileCollectionView? { (view as? FileCollectionView) ?? view.subviews.lazy.compactMap(find).first }
            return controller?.window?.contentView.flatMap(find)
        }
        func select(_ wanted: [String], in controller: ExplorerWindowController?) {
            guard let grid = grid(controller) else { s.note("  (no grid)"); return }
            let indexes = (0..<grid.numberOfItems(inSection: 0)).filter { i in
                (grid.item(at: IndexPath(item: i, section: 0)) as? FileGridItem)?.textField.map { field in wanted.contains { field.stringValue.hasSuffix($0) } } == true
            }
            controller?.window?.makeKeyAndOrderFront(nil)
            controller?.window?.makeFirstResponder(grid)
            grid.setSelection(IndexSet(indexes), anchor: indexes.first)
        }
        func press(_ code: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags) {
            guard let window = NSApp.keyWindow,
                  let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, characters: characters,
                                               charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { return }
            NSApp.sendEvent(event)
        }
        func check(_ how: String) {
            s.note("  \(how): key window is the first: \(NSApp.keyWindow === s.window?.window); trashed \(trashed)  expect true, [тест1.txt, тест2.txt, тест3.txt]")
            trashed = []
        }
        let windowsKeys = Settings.windowsKeys
        s.run([
            (1.0, "select", {
                for controller in [s.window, second] { controller?.selectViewMode({ let item = NSMenuItem(); item.tag = ViewMode.largeIcons.rawValue; return item }()) }
            }),
            (0.8, "1–3 in the first window, 4–6 in the second", {
                select(Array(names[0..<3]), in: s.window)
                select(Array(names[3..<6]), in: second)
            }),
            (0.4, "back to the first window (a click on its tab bar)", {
                guard let window = s.window?.window, let tabs = s.find(TabBarView.self, in: window.contentView) else { s.note("  (no tab bar)"); return }
                s.click(tabs, at: NSPoint(x: tabs.bounds.maxX - 40, y: tabs.bounds.midY))
            }),
            (0.4, "⌘⌫", { press(51, "\u{7f}", .command) }),
            (0.4, "check ⌘⌫", { check("⌘⌫") }),
            (0.2, "Delete with Windows keys", { Settings.windowsKeys = true; press(117, String(Character(UnicodeScalar(NSDeleteFunctionKey)!)), .function) }),
            (0.4, "check Delete", {
                check("Delete")
                Settings.windowsKeys = windowsKeys
                FileOps.debugTrashed = nil
                second.window?.close()
            }),
            (0.4, "done", {}),
        ])
    }

    /// «Показывать свойства» belongs to a folder: off in one, the other still shows it; «Применить
    /// ко всем папкам» from the first turns it off everywhere.
    static func itemInfo(_ s: Scenario) {
        let one = s.makeFiles(["Внутри/", "x.txt"], in: "info-one")
        let two = s.makeFiles(["Внутри/", "y.txt"], in: "info-two")
        let defaultInfo = Settings.showItemInfo
        func shows() -> Bool {
            guard let grid = s.grid else { return false }
            return (0..<grid.numberOfItems(inSection: 0)).contains { (grid.item(at: IndexPath(item: $0, section: 0))?.view as? GridItemView)?.detail != nil }
        }
        s.window?.navigate(to: one)
        s.run([
            (0.8, "icons; off in the first folder", { s.setViewMode(.largeIcons); Settings.showItemInfo = true }),
            (0.5, "toggle", { s.send("toggleItemInfo:") }),
            (0.6, "the second folder", { s.note("  first folder shows item info: \(shows())  expect false"); s.window?.navigate(to: two) }),
            (0.8, "still on there", { s.note("  second folder shows item info: \(shows())  expect true"); s.window?.navigate(to: one) }),
            (0.8, "apply to all from the first", { ViewMode.applyToAllFolders(.largeIcons, itemInfo: false); s.window?.navigate(to: two) }),
            (0.8, "off everywhere", {
                s.note("  second folder after «Применить ко всем папкам»: \(shows())  expect false")
                Settings.showItemInfo = defaultInfo
            }),
            (0.4, "done", {}),
        ])
    }

    /// Icon views: a click catches an item on its icon or its name's text only (beside a short
    /// name it's empty space); the right button dragged on empty space selects like the left one.
    static func hitAreas(_ s: Scenario) {
        let folder = s.makeFiles(["a.txt", "b.txt", "c.txt", "d.txt", "Инструкция_Предварительная_уплата_документ.docx", "План действий для поездки в РБ.docx"], in: "hitareas")
        s.window?.navigate(to: folder)
        s.run([
            (0.8, "icons", { s.setViewMode(.largeIcons) }),
            (1.0, "clicks", {
                guard let grid = s.grid else { s.note("  (no grid)"); return }
                let names = (0..<grid.numberOfItems(inSection: 0)).compactMap { (grid.item(at: IndexPath(item: $0, section: 0)) as? FileGridItem)?.textField?.stringValue }
                guard let ia = names.firstIndex(where: { $0.hasSuffix("a.txt") }), let ib = names.firstIndex(where: { $0.hasSuffix("b.txt") }),
                      let frame = grid.layoutAttributesForItem(at: IndexPath(item: ia, section: 0))?.frame else { s.note("  (no a.txt)"); return }
                let onIcon = grid.itemIndex(at: NSPoint(x: frame.midX, y: frame.minY + 50))
                let besideName = grid.itemIndex(at: NSPoint(x: frame.minX + 4, y: frame.maxY - 30))
                s.note("  on the icon: \(onIcon == ia); in the cell beside the short name: \(besideName.map(String.init) ?? "nothing")  expect true, nothing")
                // Inside the square shown around a selected icon, but beside the picture (a document is narrow)
                if let view = grid.item(at: IndexPath(item: ia, section: 0))?.view as? GridItemView, let square = view.iconBacking, let picture = view.pictureArea {
                    let beside = grid.convert(NSPoint(x: square.minX + 2, y: picture.midY), from: view)
                    s.note("  in the selection square beside the picture: \(grid.itemIndex(at: beside).map(String.init) ?? "nothing")  expect nothing")
                }
                // The right button dragged from that empty spot across the first two items
                guard let window = grid.window, let second = grid.layoutAttributesForItem(at: IndexPath(item: ib, section: 0))?.frame else { return }
                func event(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent? {
                    NSEvent.mouseEvent(with: type, location: grid.convert(point, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                }
                let start = NSPoint(x: frame.minX + 4, y: frame.maxY - 30), end = NSPoint(x: second.midX, y: second.minY + 40)
                guard grid.itemIndex(at: start) == nil, let down = event(.rightMouseDown, start), let drag = event(.rightMouseDragged, end), let drag2 = event(.rightMouseDragged, end),
                      let up = event(.rightMouseUp, end) else { return }
                NSApp.postEvent(drag, atStart: false)
                NSApp.postEvent(drag2, atStart: false)
                NSApp.postEvent(up, atStart: false)
                grid.rightMouseDown(with: down)
                s.note("  right-dragged across a.txt and b.txt: selected both \(grid.selectedIndexes == IndexSet([ia, ib]))  expect true")
                // A small rectangle in the gap between two long-named items, at the icons' height:
                // it reaches neither (their names' lines are wide, but not up there)
                guard let first = names.firstIndex(where: { $0.hasPrefix("Инструкция") }), let next = names.firstIndex(where: { $0.hasPrefix("План") }),
                      let a = grid.layoutAttributesForItem(at: IndexPath(item: first, section: 0))?.frame,
                      let b = grid.layoutAttributesForItem(at: IndexPath(item: next, section: 0))?.frame, abs(a.minY - b.minY) < 1 else { s.note("  (long names not side by side)"); return }
                let left = min(a.maxX, b.maxX) - 6, y = a.minY + 40
                guard let down2 = event(.rightMouseDown, NSPoint(x: left, y: y)), let drag3 = event(.rightMouseDragged, NSPoint(x: left + 12, y: y + 12)),
                      let drag4 = event(.rightMouseDragged, NSPoint(x: left + 12, y: y + 12)), let up2 = event(.rightMouseUp, NSPoint(x: left + 12, y: y + 12)) else { return }
                NSApp.postEvent(drag3, atStart: false)
                NSApp.postEvent(drag4, atStart: false)
                NSApp.postEvent(up2, atStart: false)
                grid.rightMouseDown(with: down2)
                s.note("  a small rectangle between two long-named items: selected \(grid.selectedIndexes.sorted())  expect []")
            }),
            (0.5, "done", {}),
        ])
    }

    /// Files dragged onto a folder in a window (icon view, then the list): the folder is highlighted,
    /// let go they move into it; which view the window gives the drag to at the folder's icon.
    static func dropOnFolder(_ s: Scenario) {
        let base = s.makeFiles(["a.txt", "b.txt", "box/", "box/inside.txt"], in: "dropfolder")
        s.window?.navigate(to: base)
        NSApp.activate(ignoringOtherApps: true)
        s.window?.window?.makeKeyAndOrderFront(nil)
        let drag = FakeDrag(urls: [base.appendingPathComponent("a.txt"), base.appendingPathComponent("b.txt")])
        var boxView: GridItemView?
        func shot(_ n: Int) {
            if let window = s.window?.window { try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-\(n)"), atomically: true, encoding: .utf8) }
        }
        s.run([
            (0.8, "icons", { s.setViewMode(.largeIcons) }),
            (1.0, "drag a.txt and b.txt over box", {
                guard let grid = s.grid, let window = grid.window else { s.note("  (no grid)"); return }
                let names = (0..<grid.numberOfItems(inSection: 0)).compactMap { (grid.item(at: IndexPath(item: $0, section: 0)) as? FileGridItem)?.textField?.stringValue }
                guard let ib = names.firstIndex(of: "box"), let view = grid.item(at: IndexPath(item: ib, section: 0))?.view as? GridItemView else { s.note("  (no box) \(names)"); return }
                boxView = view
                let picture = view.pictureArea ?? view.iconBacking ?? view.bounds
                let point = grid.convert(NSPoint(x: picture.midX, y: picture.midY), from: view)
                func registered(_ v: NSView) -> [String] {
                    (v.registeredDraggedTypes.isEmpty || v === grid ? [] : ["\(type(of: v))"]) + v.subviews.flatMap(registered)
                }
                // The window gives a drag to the deepest view under it that takes drags: none inside the grid
                s.note("  views inside the grid taking drags: \(registered(grid))  expect []")
                drag.location = grid.convert(point, to: nil)
                drag.source = grid
                _ = grid.draggingEntered(drag)
                let updated = grid.draggingUpdated(drag)
                if let icon = (grid.item(at: IndexPath(item: ib, section: 0)) as? FileGridItem)?.imageView?.image {
                    for size in [64, 96, 128, 192, 256, 512] {
                        let p = OpenFolderView.Parts(of: icon, pixels: size)
                        s.note("  \(size): front top \(p?.frontTop ?? -1), bottom \(p?.bottom ?? -1), sides \(p?.left ?? -1)…\(p?.right ?? -1)")
                    }
                    let parts = OpenFolderView.Parts(of: icon, pixels: 192)
                    for (name, part) in [("back", parts?.back), ("front", parts?.front)] {
                        if let part, let png = NSBitmapImageRep(cgImage: part).representation(using: .png, properties: [:]) {
                            try? png.write(to: s.output.appendingPathComponent("part-\(name).png"))
                        }
                    }
                    s.note("  folder's parts: front top \(parts?.frontTop ?? -1), bottom \(parts?.bottom ?? -1), sides \(parts?.left ?? -1)…\(parts?.right ?? -1)")
                }
                s.note("  operation \(updated == .move ? "move" : "\(updated.rawValue)"), box highlighted \(view.isDropTarget), opening \(view.subviews.contains { $0 is OpenFolderView })  expect move, true, true")
                _ = window
            }),
            (0.5, "open (shot 0)", { shot(0) }),
            (0.3, "on through the gap to the name", {
                guard let grid = s.grid, let view = boxView, let window = grid.window, let top = view.labelTop,
                      let picture = view.pictureArea ?? view.iconBacking else { return }
                let opening = view.subviews.first { $0 is OpenFolderView }
                var same = true
                for y in [(picture.minY + top) / 2, top - 6] {
                    drag.location = grid.convert(grid.convert(NSPoint(x: picture.midX, y: y), from: view), to: nil)
                    _ = grid.draggingUpdated(drag)
                    same = same && view.isDropTarget && view.subviews.first(where: { $0 is OpenFolderView }) === opening
                }
                s.note("  still open, the same opening (no second animation): \(same)  expect true")
                drag.location = grid.convert(grid.convert(NSPoint(x: picture.midX, y: picture.midY), from: view), to: nil)
                _ = grid.draggingUpdated(drag)
                _ = window
            }),
            (0.6, "drag leaves", {
                s.grid?.draggingExited(drag)
                s.note("  box highlighted \(boxView?.isDropTarget ?? true)  expect false")
            }),
            (0.6, "closed (shot 1)", {
                shot(1)
                s.note("  opening gone \(!(boxView?.subviews.contains { $0 is OpenFolderView } ?? true))  expect true")
            }),
            (0.5, "back over box, let go", {
                guard let grid = s.grid else { return }
                _ = grid.draggingEntered(drag)
                s.note("  performed \(grid.performDragOperation(drag))  expect true")
            }),
            (1.5, "moved?", {
                let fm = FileManager.default
                s.note("  a.txt, b.txt in box: \(fm.fileExists(atPath: base.appendingPathComponent("box/a.txt").path)), \(fm.fileExists(atPath: base.appendingPathComponent("box/b.txt").path))  expect true, true")
            }),
            (0.8, "done", {}),
        ])
    }

    /// A file dragged over a folder on the desktop (only hovering: nothing is dropped there): the
    /// folder opens; dragged away, it closes. scripts/capture-window.sh dropdesktop 2
    static func dropOnDesktopFolder(_ s: Scenario) {
        let controller = DesktopController()
        controller.show()
        let file = s.makeFiles(["a.txt"], in: "dropdesktop").appendingPathComponent("a.txt")
        let drag = FakeDrag(urls: [file])
        func view() -> DesktopView? { NSApp.windows.compactMap { $0.contentView as? DesktopView }.first { $0.window?.screen == NSScreen.screens.first } }
        func opening() -> Bool {
            guard let view = view() else { return false }
            func find(_ v: NSView) -> Bool { v is OpenFolderView || v.subviews.contains(where: find) }
            return find(view)
        }
        func shot(_ n: Int) {
            if let window = view()?.window { try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-\(n)"), atomically: true, encoding: .utf8) }
        }
        s.run([
            (1.5, "over a folder", {
                guard let view = view() else { s.note("  (no desktop)"); return }
                let folders = ((try? FileManager.default.contentsOfDirectory(at: DesktopView.desktopURL, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey])) ?? [])
                    .filter { let v = try? $0.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]); return v?.isDirectory == true && v?.isPackage != true }
                guard let folder = folders.first(where: { view.debugCenter(of: $0.lastPathComponent) != nil }), let center = view.debugCenter(of: folder.lastPathComponent) else { s.note("  (no folder on the desktop)"); return }
                drag.location = view.convert(center, to: nil)
                let operation = view.draggingEntered(drag)
                s.note("  operation \(operation == .move ? "move" : "\(operation.rawValue)"), opening \(opening())  expect move, true")
            }),
            (0.5, "open (shot 0)", { shot(0) }),
            (0.5, "away", { view()?.draggingExited(drag) }),
            (0.6, "closed (shot 1)", { shot(1); s.note("  opening gone \(!opening())  expect true") }),
            (0.8, "done", { controller.hide() }),
        ])
    }

    /// A file leaving the desktop (into a folder, to the Trash) and coming back (⌘Z): it's in its
    /// fence again, where it was in it, and at its place; one never fenced gets its place back.
    /// The layout alone, in the scenario's own settings (nothing on the real desktop moves).
    static func fenceReturn(_ s: Scenario) {
        let desktop = s.makeFiles([], in: "fencereturn")
        let layout = DesktopLayout(desktop: desktop, screens: [.init(id: "S", size: CGSize(width: 1000, height: 800))])
        layout.fences = [DesktopFence(title: "Ограда", screenID: "S", x: 100, y: 100, width: 300, height: 200, members: ["a.txt", "b.txt", "c.txt"])]
        let loose = DesktopLayout.Place(point: CGPoint(x: 0.8, y: 0.3), screenID: "S")
        layout.setPlace(loose, for: "d.txt")
        let all: Set<String> = ["a.txt", "b.txt", "c.txt", "d.txt"]
        s.run([
            (0.2, "b.txt and d.txt leave", {
                layout.prune(keeping: all.subtracting(["b.txt", "d.txt"]))
                s.note("  fence \(layout.fences.first?.members ?? []), d.txt placed \(layout.place(for: "d.txt") != nil)  expect [a.txt, c.txt], false")
            }),
            (0.2, "they come back", {
                layout.prune(keeping: all)
                s.note("  fence \(layout.fences.first?.members ?? []), d.txt at its place \(layout.place(for: "d.txt") == loose)  expect [a.txt, b.txt, c.txt], true")
            }),
            (0.2, "a fence gone meanwhile", {
                layout.prune(keeping: all.subtracting(["a.txt"]))
                layout.fences = []
                layout.prune(keeping: all)
                s.note("  fences \(layout.fences.count), a.txt placed \(layout.place(for: "a.txt") != nil)  expect 0, false (a free cell, as a new file)")
            }),
            (0.2, "done", {}),
        ])
    }

    /// The desktop: a click catches an icon on its picture or name's text; the right button dragged
    /// on the wallpaper selects (nothing is moved or changed).
    static func desktopHits(_ s: Scenario) {
        let controller = DesktopController()
        controller.show()
        func view() -> DesktopView? { NSApp.windows.compactMap { $0.contentView as? DesktopView }.first { $0.window?.screen == NSScreen.screens.first } }
        s.run([
            (1.5, "clicks", {
                guard let view = view(), let name = ((try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? [])
                        .filter({ !$0.hasPrefix(".") }).first(where: { view.debugCenter(of: $0) != nil }),
                      let center = view.debugCenter(of: name), let rect = view.debugClickRect(name) else { s.note("  (no desktop icon)"); return }
                let beside = NSPoint(x: rect.minX - 3, y: rect.maxY - 6)   // left of the name's text, still in the cell
                s.note("  on the picture: \(view.debugHit(center) == name); just left of the name's text: \(view.debugHit(beside) ?? "nothing")  expect true, nothing")
                // Right-drag from the wallpaper across that icon
                guard let window = view.window else { return }
                func event(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent? {
                    NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                }
                let end = NSPoint(x: center.x + 5, y: center.y + 5)
                let candidates = [(-1, -1), (1, -1), (-1, 1), (1, 1), (0, -1), (-1, 0), (1, 0), (0, 1)].map { dx, dy in
                    NSPoint(x: center.x + CGFloat(dx) * (rect.width / 2 + 12), y: center.y + CGFloat(dy) * (rect.height / 2 + 12))
                }
                guard let start = candidates.first(where: { view.debugHit($0) == nil && view.bounds.contains($0) }), let down = event(.rightMouseDown, start), let drag = event(.rightMouseDragged, end),
                      let up = event(.rightMouseUp, end) else { s.note("  (no empty spot near it)"); return }
                NSApp.postEvent(drag, atStart: false)
                NSApp.postEvent(up, atStart: false)
                view.rightMouseDown(with: down)
                s.note("  right-dragged over it: selected \(view.debugSelection.contains(name))  expect true")
            }),
            (0.5, "done", { controller.hide() }),
        ])
    }

    /// «Открыть с помощью»: for files of one type, the checkbox «Всегда открывать…» under the apps
    /// (nothing is opened, no default changed).
    static func openWith(_ s: Scenario) {
        let folder = s.makeFiles(["a.txt", "b.txt", "c.pdf"], in: "openwith")
        func hasCheckbox(_ names: [String]) -> Bool {
            OpenWithMenu.item(for: names.map { folder.appendingPathComponent($0) })?.submenu?.items.contains { $0.view is AlwaysOpenWithView } ?? false
        }
        s.note("  two .txt: checkbox \(hasCheckbox(["a.txt", "b.txt"])); .txt and .pdf: checkbox \(hasCheckbox(["a.txt", "c.pdf"]))  expect true, false")
        s.run([(0.3, "done", {})])
    }

    /// A disk image styled for Finder (WINEX_DMG, mounted read-only and hidden here): its window in
    /// WinEx shows the background and the icons where Finder puts them.
    static func finderLook(_ s: Scenario) {
        guard let dmg = ProcessInfo.processInfo.environment["WINEX_DMG"] else { s.note("  (no WINEX_DMG)"); return s.run([]) }
        let mount = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("winex-finderlook")
        func hdiutil(_ arguments: [String]) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
            process.waitUntilExit()
        }
        try? FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        hdiutil(["attach", dmg, "-readonly", "-nobrowse", "-mountpoint", mount.path, "-quiet"])
        let look = FinderLook.read(mount)
        s.note("  look: background \(look?.background.map { "\(Int($0.size.width))×\(Int($0.size.height))" } ?? "-"), icons \(Int(look?.iconSize ?? 0)), places \(look?.positions.count ?? 0), dark text \(look?.textColor == .black)")
        s.window?.navigate(to: mount)
        s.run([
            (0.5, "icons", { s.setViewMode(.largeIcons) }),
            (0.5, "styled", {
                // (Read with the listing in the background, not on the main thread)
                s.note("  window shows the look: \(s.window?.debugShowsFinderLook ?? false)  expect \(look != nil)")
                s.window?.navigate(to: FileManager.default.homeDirectoryForCurrentUser)
            }),
            (0.5, "another folder: not styled", {
                s.note("  home styled: \(s.window?.debugShowsFinderLook ?? true)  expect false")
                s.window?.navigate(to: mount)
            }),
            (1.0, "shot", {
                if let number = s.window?.window?.windowNumber {
                    try? "\(number)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
                }
            }),
            (1.5, "detach", {
                s.window?.navigate(to: FileManager.default.homeDirectoryForCurrentUser)
                DispatchQueue.global().async { hdiutil(["detach", mount.path, "-quiet"]) }
            }),
            (1.0, "done", {}),
        ])
    }

    /// A disk image shown in a WinEx window: ejected, its window closes (the image is mounted with
    /// hdiutil here, then detached).
    static func diskImage(_ s: Scenario) {
        let image = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("winex-scenario.dmg")
        try? FileManager.default.removeItem(at: image)
        func run(_ arguments: [String]) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
            process.waitUntilExit()
        }
        run(["create", "-size", "2m", "-fs", "APFS", "-volname", "WinExScenario", image.path])
        var before = 0
        s.run([
            (0.5, "mounted", {
                before = AppDelegate.shared.windowControllers.count
                DispatchQueue.global().async { run(["attach", image.path, "-quiet"]) }
            }),
            (3.0, "no window of its own; then shown in one, and ejected", {
                s.note("  new windows on mounting: \(AppDelegate.shared.windowControllers.count - before)  expect 0")
                // Every folder in the details view: the image still opens with icons
                let defaultMode = ViewMode.saved
                ViewMode.saved = .details
                let window = AppDelegate.shared.openWindow(at: URL(fileURLWithPath: "/Volumes/WinExScenario"))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    func find(_ view: NSView) -> FileCollectionView? { (view as? FileCollectionView) ?? view.subviews.lazy.compactMap(find).first }
                    let icons = window.window?.contentView.flatMap(find)?.enclosingScrollView?.isHidden == false
                    s.note("  disk image with «details» as the default: icons \(icons)  expect true")
                    ViewMode.saved = defaultMode
                    DispatchQueue.global().async { run(["detach", "/Volumes/WinExScenario", "-quiet"]) }
                }
            }),
            (2.0, "its window closed", {
                s.note("  windows left: \(AppDelegate.shared.windowControllers.count - before)  expect 0")
                try? FileManager.default.removeItem(at: image)
            }),
            (0.5, "done", {}),
        ])
    }

    /// Hidden extensions: a file whose extension is hidden shows without it once «Показывать все
    /// расширения» is off; renamed, it keeps its extension.
    static func extensions(_ s: Scenario) {
        let folder = s.makeFiles(["report.pdf", "plain.txt"], in: "extensions")
        var report = folder.appendingPathComponent("report.pdf")
        var values = URLResourceValues()
        values.hasHiddenExtension = true
        try? report.setResourceValues(values)
        let before = Settings.showAllExtensions
        s.window?.navigate(to: folder)
        s.setViewMode(.details)
        s.run([
            (0.8, "all extensions shown", { s.note("  \(s.names())  expect [plain.txt, report.pdf]") }),
            (0.3, "not all", { Settings.showAllExtensions = false }),
            (0.8, "the hidden one without it", { s.note("  \(s.names())  expect [plain.txt, report]") }),
            (0.3, "rename it to «summary»", {
                s.select("report")
                s.send("renameSelected:")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    guard let editor = s.window?.window?.firstResponder as? NSTextView else { s.note("  not renaming"); return }
                    editor.selectAll(nil)
                    editor.insertText("summary", replacementRange: editor.selectedRange())
                    editor.insertNewline(nil)   // Return
                }
            }),
            (1.0, "kept its extension", {
                let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
                s.note("  on disk: \(files)  expect [plain.txt, summary.pdf]")
            }),
            (0.3, "details: rename, then a click elsewhere (no Return)", {
                s.select("plain.txt")
                s.send("renameSelected:")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    guard let editor = s.window?.window?.firstResponder as? NSTextView else { s.note("  not renaming"); return }
                    editor.selectAll(nil)
                    editor.insertText("clicked.txt", replacementRange: editor.selectedRange())
                    s.window?.window?.makeFirstResponder(nil)
                }
            }),
            (1.0, "kept what was typed", {
                let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
                s.note("  on disk: \(files)  expect [clicked.txt, summary.pdf]")
                Settings.showAllExtensions = before
            }),
            (0.5, "done", {}),
        ])
    }

    /// Aliases look like what they point to, with the alias arrow: a folder, an app, a picture's
    /// preview, a text file, Downloads (with its glyph).
    static func aliases(_ s: Scenario) {
        let base = s.makeFiles(["note.txt", "Папка/"], in: "aliases-originals")
        let picture = base.appendingPathComponent("pic.png")
        let image = NSImage(size: NSSize(width: 200, height: 120), flipped: false) { rect in
            NSColor.systemOrange.setFill(); rect.fill()
            NSColor.systemBlue.setFill(); NSRect(x: 0, y: 0, width: 80, height: 120).fill()
            return true
        }
        if let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: picture)
        }
        let folder = s.makeFiles([], in: "aliases")
        let originals = [base.appendingPathComponent("Папка"), URL(fileURLWithPath: "/System/Applications/Calculator.app"), picture,
                         base.appendingPathComponent("note.txt"), FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]]
        for original in originals {
            let alias = folder.appendingPathComponent(original.deletingPathExtension().lastPathComponent + " псевдоним")
            if let data = try? original.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil) {
                try? URL.writeBookmarkData(data, to: alias)
            }
        }
        s.window?.navigate(to: folder)
        s.run([
            (1.0, "icons", { s.setViewMode(.largeIcons) }),
            (1.5, "shot", {
                if let number = s.window?.window?.windowNumber {
                    try? "\(number)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
                }
            }),
            (1.5, "done", {}),
        ])
    }

    /// Started after a crash (the "running" mark left, windows written down): WinEx offers them
    /// back, and «Восстановить окна» opens them with their tabs and frames.
    static func crashOffer(_ s: Scenario) {
        let folder = s.makeFiles(["a.txt"], in: "crashed")
        let store = AppDefaults.store
        s.run([
            (0.8, "a crash left two windows behind", {
                AppDelegate.shared.windowControllers.forEach { $0.window?.close() }
                store.set(true, forKey: "running")
                store.set([["tabs": [folder.absoluteString, FileManager.default.homeDirectoryForCurrentUser.absoluteString], "selected": 1,
                            "frame": NSStringFromRect(NSRect(x: 150, y: 150, width: 720, height: 480))],
                           ["tabs": [folder.absoluteString], "selected": 0, "frame": NSStringFromRect(NSRect(x: 260, y: 220, width: 640, height: 420))]],
                          forKey: "liveSession")
                AppDelegate.shared.debugCrashAnswer = true
                AppDelegate.shared.debugOfferWindowsAfterCrash()
            }),
            (1.2, "restored", {
                let windows = AppDelegate.shared.windowControllers
                s.note("  windows: \(windows.count); tabs: \(windows.map { $0.tabs.count }); first frame \(windows.first?.window.map { "\(Int($0.frame.width))×\(Int($0.frame.height))" } ?? "-")  expect 2, [2, 1], 720×480")
                s.note("  marked as running again: \(store.bool(forKey: "running"))  expect true")
                AppDelegate.shared.debugCrashAnswer = nil
                windows.dropFirst().forEach { $0.window?.close() }
            }),
            (0.5, "done", {}),
        ])
    }

    /// A folder another app opens (as Chrome's «Show downloads»): already open in a tab → that
    /// window and tab come forward, no new window; WinEx's own «new window» opens one each time.
    static func reopen(_ s: Scenario) {
        let folder = s.makeFiles(["a.txt", "b.txt"], in: "reopen")
        let other = s.makeFiles(["c.txt"], in: "elsewhere")
        s.window?.navigate(to: other)
        func count() -> Int { AppDelegate.shared.windowControllers.count }
        var start = 0
        s.run([
            (0.8, "the folder in a second tab", {
                start = count()
                s.window?.addTab(url: folder, select: false)
            }),
            (0.5, "another app opens it", {
                AppDelegate.shared.application(NSApp, open: [folder])
            }),
            (0.6, "shown, not opened again", {
                let shown = s.window?.selectedTab.url.lastPathComponent ?? "?"
                s.note("  windows: \(count() - start) new; front tab: \(shown)  expect 0 new, reopen")
            }),
            (0.3, "a file in it is revealed", {
                AppDelegate.shared.application(NSApp, open: [folder.appendingPathComponent("b.txt")])
            }),
            (0.8, "selected in that tab", {
                s.note("  windows: \(count() - start) new; selected \(s.selectedNames)  expect 0 new, [b.txt]")
            }),
            (0.3, "WinEx hidden (⌘H), the folder opened from the desktop", {
                NSApp.hide(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { AppDelegate.shared.open(folder) }
            }),
            (0.8, "shown again, not opened again", {
                s.note("  windows: \(count() - start) new; WinEx hidden: \(NSApp.isHidden); front tab: \(s.window?.selectedTab.url.lastPathComponent ?? "?")  expect 0 new, false, reopen")
            }),
            (0.3, "⌘N three times", { for _ in 0..<3 { s.send("newWindow:") } }),
            (0.8, "three new windows", {
                s.note("  windows: \(count() - start) new  expect 3 new")
                for controller in AppDelegate.shared.windowControllers.dropFirst() { controller.window?.close() }
            }),
            (0.5, "close the folder's tab, then ⇧⌘T", {
                guard let window = s.window, let index = window.tabs.firstIndex(where: { $0.url.lastPathComponent == "reopen" }) else { return }
                window.closeTab(at: index)
                s.note("  tabs after closing: \(window.tabs.map(\.url.lastPathComponent))")
                s.key("T", code: 17, modifiers: [.command, .shift], viaMenu: true)
            }),
            (0.6, "the tab is back where it was", {
                s.note("  tabs: \(s.window?.tabs.map(\.url.lastPathComponent) ?? [])  expect [elsewhere, reopen]")
            }),
            (0.3, "a window with two tabs closed, then ⇧⌘T", {
                let extra = AppDelegate.shared.openWindow(with: [ExplorerTab(url: folder), ExplorerTab(url: other)])
                extra.window?.setFrame(NSRect(x: 200, y: 200, width: 700, height: 500), display: true)
                start = count()
                extra.window?.close()
                s.window?.window?.makeKeyAndOrderFront(nil)
                s.key("T", code: 17, modifiers: [.command, .shift], viaMenu: true)
            }),
            (0.8, "the window is back with its tabs", {
                let back = AppDelegate.shared.windowControllers.last
                s.note("  windows: \(count() - start + 1) back; its tabs: \(back?.tabs.map(\.url.lastPathComponent) ?? []); frame \(back?.window.map { "\(Int($0.frame.width))×\(Int($0.frame.height))" } ?? "-")  expect 1 back, [reopen, elsewhere], 700×500")
                if back !== s.window { back?.window?.close() }
            }),
            (0.5, "done", {}),
        ])
    }

    /// WinEx in the background, a window of it open: a click on a desktop icon makes WinEx active
    /// with the desktop as key window, and ⌘⌫ trashes that icon (caught here: nothing is trashed).
    static func desktopKeys(_ s: Scenario) {
        let controller = DesktopController()
        controller.show()
        var trashed: [String] = []
        FileOps.debugTrashed = { urls in trashed = urls.map(\.lastPathComponent) }
        func view() -> DesktopView? { NSApp.windows.compactMap { $0.contentView as? DesktopView }.first { $0.window?.screen == NSScreen.screens.first } }
        let name = ((try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? []).filter { !$0.hasPrefix(".") }
            .first { view()?.debugCenter(of: $0) != nil }
        s.run([
            (1.5, "WinEx to the background", {
                s.window?.window?.makeKeyAndOrderFront(nil)
                // Another app in front (Finder: only brought forward, nothing in it touched)
                NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.activate()
            }),
            (1.0, "click a desktop icon", {
                guard let view = view(), let name, let center = view.debugCenter(of: name) else { s.note("  (no desktop icon)"); return }
                s.note("  active before the click: \(NSApp.isActive)  expect false")
                s.click(view, at: center)
            }),
            (1.0, "⌘⌫", {
                s.note("  active: \(NSApp.isActive); key window is the desktop: \(NSApp.keyWindow is DesktopWindow)  expect true, true")
                guard let window = NSApp.keyWindow,
                      let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}",
                                                   isARepeat: false, keyCode: 51) else { return }
                NSApp.sendEvent(event)
            }),
            (0.6, "check", {
                s.note("  trashed \(trashed)  expect [\(name ?? "?")]")
                FileOps.debugTrashed = nil
                controller.hide()
            }),
            (0.4, "done", {}),
        ])
    }

    /// A short video: coloured frames, `seconds` long.
    private static func makeClip(at url: URL, seconds: Int) {
        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return }
        let size = CGSize(width: 320, height: 180)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264,
                                                                           AVVideoWidthKey: size.width, AVVideoHeightKey: size.height])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        let fps = 10
        for frame in 0..<(seconds * fps) {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32ARGB, nil, &buffer)
            guard let buffer else { continue }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                       bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) {
                context.setFillColor(NSColor.systemOrange.cgColor)
                context.fill(CGRect(origin: .zero, size: size))
                context.setFillColor(NSColor.systemBlue.cgColor)
                context.fill(CGRect(x: CGFloat(frame) * 8, y: 40, width: 80, height: 100))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.01) }
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps)))
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
    }

    /// Customized folder icons (symbol, emoji, tag colors) as pictures, and the customization popover.
    static func folderIcon(_ s: Scenario) {
        let samples: [(Int?, FolderCustomization?)] = [(nil, .symbol("person.crop.circle")), (5, .symbol("person.crop.circle")),
                                                       (2, .symbol("star.fill")), (nil, .emoji("🐱")), (6, nil), (nil, nil)]
        let sheet = NSImage(size: NSSize(width: 160 * CGFloat(samples.count), height: 160), flipped: false) { _ in
            for (n, sample) in samples.enumerated() {
                FolderIcon.render(tagColor: sample.0, customization: sample.1, filled: n % 2 == 0).draw(in: NSRect(x: CGFloat(n) * 160, y: 0, width: 160, height: 160))
            }
            return true
        }
        if let tiff = sheet.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: s.output.appendingPathComponent("icons.png"))
        }
        // The popover, on a folder with one tag and a symbol
        let folder = s.makeFiles(["Папка/", "alicorn-ui/", "dynamic_list/", "TorrServerMacInstaller/", "WinEx/",
                                  "План действий для поездки.docx", "Инструкция_Пассажирская_таможенная_декларация_документ.docx"]
                                  + (1...10).map { "файл \($0).txt" } + ["архив.zip"], in: "custom").appendingPathComponent("Папка")
        try? FileTags.setTags([FileTags.Tag(name: "Желтый", color: 5)], on: folder)
        try? FolderCustomization.write(.symbol("person.crop.circle"), to: folder)
        s.window?.navigate(to: folder.deletingLastPathComponent())
        s.run([
            (1.0, "grid", {
                // The icon grid (medium icons, one selected) for comparing with Finder's
                s.setViewMode(.mediumIcons)
                s.select("WinEx")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    if let number = s.window?.window?.windowNumber {
                        try? "\(number)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
                    }
                }
            }),
            (1.2, "rename", {
                // Finder's rename frame: just around the name, several lines for a long one — over the row below
                s.select("Инструкция_Пассажирская_таможенная_декларация_документ.docx")
                s.send("renameSelected:")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    if let number = s.window?.window?.windowNumber {
                        try? "\(number)".write(to: s.output.appendingPathComponent("tab-1"), atomically: true, encoding: .utf8)
                    }
                }
            }),
            (1.5, "end rename", { s.window?.window?.makeFirstResponder(nil) }),
            (1.0, "popover", {
                guard let view = s.window?.window?.contentView else { return }
                FolderCustomizationController.show(for: folder, relativeTo: NSRect(x: 300, y: 300, width: 10, height: 10), of: view)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    guard let popover = NSApp.windows.first(where: { $0.isVisible && $0.className.contains("Popover") }) else { return }
                    // A click on a circle at the right: the row must stay where it is
                    func buttons(_ view: NSView) -> [NSButton] { view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons($0) } }
                    let circles = buttons(popover.contentView ?? NSView()).filter { $0.identifier != nil && $0.frame.width == 26 }
                    let before = circles.first.map { $0.convert($0.bounds, to: nil).minX } ?? 0
                    circles.dropLast().last?.performClick(nil)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        let after = buttons(popover.contentView ?? NSView()).filter { $0.identifier != nil && $0.frame.width == 26 }
                            .first.map { $0.convert($0.bounds, to: nil).minX } ?? 0
                        s.note((abs(after - before) < 0.5 ? "ok" : "FAIL") + " tag circles after a click: \(before) → \(after)")
                        try? "\(popover.windowNumber)".write(to: s.output.appendingPathComponent("tab-2"), atomically: true, encoding: .utf8)
                    }
                }
            }),
            (4.0, "done", {}),
        ])
    }

    /// A tag put on a file by another app (here: the xattr tool) shows in WinEx at once.
    static func tagWatch(_ s: Scenario) {
        let folder = s.makeFiles(["a.txt"], in: "tags")
        s.window?.navigate(to: folder)
        s.setViewMode(.details)
        s.run([
            (1.0, "tagged from outside", {
                let data = (try? PropertyListSerialization.data(fromPropertyList: ["Зеленый\n2", "Желтый\n5"], format: .binary, options: 0)) ?? Data()
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
                process.arguments = ["-wx", "com.apple.metadata:_kMDItemUserTags", data.map { String(format: "%02x", $0) }.joined(), folder.appendingPathComponent("a.txt").path]
                try? process.run(); process.waitUntilExit()
            }),
            (1.5, "shown", {
                s.note("  a.txt shows: \(s.window?.debugShownTags["a.txt"] ?? [])  expect [Зеленый, Желтый]")
                s.send("refresh:")
            }),
            (1.0, "a folder with four tags (the last one added: yellow)", {
                let dir = folder.appendingPathComponent("Папка")
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try? FileTags.setTags([FileTags.Tag(name: "Зеленый", color: 2), FileTags.Tag(name: "Красный", color: 6),
                                       FileTags.Tag(name: "Синий", color: 4), FileTags.Tag(name: "Желтый", color: 5)], on: dir)
                s.setViewMode(.largeIcons)
                s.send("refresh:")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    if let window = s.window?.window { try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8) }
                }
            }),
            (3.0, "done", {}),
        ])
    }

    /// Finder's "Open in WinEx" button, made in the sandbox (not run: it would control Finder).
    static func finderButton(_ s: Scenario) {
        let app = ProcessInfo.processInfo.environment["WINEX_BUTTON_AT"].map { URL(fileURLWithPath: $0) } ?? s.sandbox.appendingPathComponent("Open in WinEx.app")
        do {
            try FinderToolbarButton.install(at: app)
            let plist = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
            let icon = FileManager.default.fileExists(atPath: app.appendingPathComponent("Contents/Resources/applet.icns").path)
            let verify = Process()
            verify.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            verify.arguments = ["--verify", "--deep", "--strict", app.path]
            try verify.run(); verify.waitUntilExit()
            let decompile = Process(), out = Pipe()
            decompile.executableURL = URL(fileURLWithPath: "/usr/bin/osadecompile")
            decompile.arguments = [app.appendingPathComponent("Contents/Resources/Scripts/main.scpt").path]
            decompile.standardOutput = out
            try decompile.run(); decompile.waitUntilExit()
            let script = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            s.note("  built: no Dock icon \(plist?["LSUIElement"] as? Bool == true), asks for Finder \(plist?["NSAppleEventsUsageDescription"] != nil), WinEx icon \(icon && plist?["CFBundleIconName"] == nil && !FileManager.default.fileExists(atPath: app.appendingPathComponent("Contents/Resources/Assets.car").path)), signed \(verify.terminationStatus == 0), opens WinEx \(script.contains("open -b \(Bundle.main.bundleIdentifier ?? "")"))  expect true ×5")
        } catch {
            s.note("  FAIL: \(error.localizedDescription)")
        }
        // What the button sends: two files of one folder → one window, both selected
        let folder = s.makeFiles(["a.txt", "b.txt", "c.txt"], in: "sel")
        AppDelegate.shared.windowControllers.forEach { $0.window?.close() }
        let before = AppDelegate.shared.windowControllers.count
        AppDelegate.shared.application(NSApp, open: [folder.appendingPathComponent("a.txt"), folder.appendingPathComponent("c.txt")])
        s.run([
            (1.5, "opened", {
                let new = AppDelegate.shared.windowControllers.count - before
                s.note("  windows opened: \(new), in \(AppDelegate.shared.windowControllers.last?.selectedTab.url.lastPathComponent ?? "-"), selected \(s.selectedNames.sorted())  expect 1, sel, [a.txt, c.txt]")
            }),
        ])
    }

    /// A copy of a real desktop arrangement (WINEX_LAYOUT_FILE, the JSON of "desktopLayout") shown
    /// on the monitors connected now, in the scenario's own settings; the main desktop is photographed.
    static func replayLayout(_ s: Scenario) {
        guard let path = ProcessInfo.processInfo.environment["WINEX_LAYOUT_FILE"], let data = FileManager.default.contents(atPath: path) else {
            s.note("  (no WINEX_LAYOUT_FILE)"); return s.run([])
        }
        // (The scenario's own settings get their arrangement back afterwards)
        let before = AppDefaults.store.data(forKey: "desktopLayout")
        AppDefaults.store.set(data, forKey: "desktopLayout")
        // (WINEX_COPY_FENCE_STYLE: the zones' settings of the user's own WinEx too — grid, look)
        if ProcessInfo.processInfo.environment["WINEX_COPY_FENCE_STYLE"] != nil, let own = UserDefaults.standard.persistentDomain(forName: "dev.winex.WinEx") {
            for (key, value) in own where key.hasPrefix("fence") { AppDefaults.store.set(value, forKey: key) }
        }
        let controller = DesktopController()
        controller.show()
        s.run([
            (2.0, "shown", {
                guard let view = NSApp.windows.compactMap({ $0.contentView as? DesktopView }).first(where: { $0.window?.screen == NSScreen.screens.first }),
                      let window = view.window, let size = window.screen?.frame.size else { return }
                for fence in view.layout.fences {
                    let frame = view.debugFenceView(fence.id)?.frame ?? .zero
                    s.note("  «\(fence.title)» at \(Int(frame.minX)),\(Int(frame.minY)): \(Int(size.width - frame.maxX)) pt from the right edge")
                }
                let shownFences = view.layout.fences.compactMap { fence in view.debugFenceView(fence.id).map { (fence.title, $0.frame) } }
                var overlaps: [String] = []
                for (k, a) in shownFences.enumerated() {
                    for b in shownFences[(k + 1)...] where a.1.intersects(b.1) { overlaps.append("«\(a.0)» × «\(b.0)»") }
                }
                s.note("  fences on top of each other: \(overlaps.isEmpty ? "none" : overlaps.joined(separator: ", "))  expect none")
                if let select = ProcessInfo.processInfo.environment["WINEX_SELECT"] {
                    for v in NSApp.windows.compactMap({ $0.contentView as? DesktopView }) { v.debugSelect(select.components(separatedBy: "|")); v.displayIfNeeded() }
                }
                let shown = ((try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? [])
                    .filter { name in !name.hasPrefix(".") && !view.layout.fences.contains { $0.members.contains(name) } && view.debugCenter(of: name) != nil }
                s.note("  icons in grid cells: \(shown.filter(view.debugOnGrid).count) of \(shown.count)  (grid on: \(view.layout.alignToGrid))")
                try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
                // The same arrangement moved to another size (WINEX_TARGET_SIZE, e.g. 1710x1107)
                if let target = ProcessInfo.processInfo.environment["WINEX_TARGET_SIZE"]?.split(separator: "x").compactMap({ Double($0) }), target.count == 2 {
                    let to = CGSize(width: target[0], height: target[1])
                    let names = ((try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? [])
                        .filter { name in !name.hasPrefix(".") && !view.layout.fences.contains { $0.members.contains(name) } && view.debugCenter(of: name) != nil }
                    let iconRects = names.compactMap { view.debugCenter(of: $0).map { DesktopLayout.cell(around: $0) } }
                    let fenceRects = view.layout.fences.compactMap { view.debugFenceView($0.id)?.frame }
                    let offsets = ScreenAnchoring.offsets(for: iconRects + fenceRects, from: size, to: to)
                    s.note("  on \(Int(to.width))×\(Int(to.height)):")
                    for (n, name) in names.enumerated() {
                        let r = iconRects[n].offsetBy(dx: offsets[n].dx, dy: offsets[n].dy)
                        s.note("    \(name): centre \(Int(r.midX)),\(Int(r.midY))  (right edge \(Int(to.width - r.maxX)), bottom \(Int(to.height - r.maxY)))")
                    }
                    for (k, fence) in view.layout.fences.enumerated() where k < fenceRects.count {
                        let r = fenceRects[k].offsetBy(dx: offsets[names.count + k].dx, dy: offsets[names.count + k].dy)
                        s.note("    «\(fence.title)»: \(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))×\(Int(r.height))  (right edge \(Int(to.width - r.maxX)))")
                    }
                }
            }),
            (2.0, "done", {
                controller.hide()
                if let before { AppDefaults.store.set(before, forKey: "desktopLayout") } else { AppDefaults.store.removeObject(forKey: "desktopLayout") }
            }),
        ])
    }

    /// Dragging from a window in icon view: the drag shows the preview, where the icon is drawn.
    static func dragPreview(_ s: Scenario) {
        let base = s.makeFiles([], in: "pics")
        // A wide picture: its preview isn't square, unlike the file type's icon
        let picture = base.appendingPathComponent("wide.png")
        let image = NSImage(size: NSSize(width: 400, height: 200), flipped: false) { rect in
            NSColor.systemOrange.setFill(); rect.fill()
            NSColor.systemBlue.setFill(); NSRect(x: 0, y: 0, width: 200, height: 200).fill()
            return true
        }
        if let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: picture)
        }
        s.window?.navigate(to: base)
        s.setViewMode(.largeIcons)
        s.run([
            (2.0, "drag it", {
                guard let grid = s.grid, let items = grid.draggingItems?([0]), let item = items.first else { s.note("  (no drag)"); return }
                let contents = item.imageComponents?.first?.contents as? NSImage
                let shown = (grid.item(at: IndexPath(item: 0, section: 0)) as? FileGridItem)?.imageView
                let shownImage = shown?.image
                _ = shownImage
                // Finder's: the preview with the name on its pill, starting over the icon as shown
                if let shown {
                    let box = shown.convert(shown.bounds, to: grid)
                    s.note("  drag picture \(Int(contents?.size.width ?? 0))×\(Int(contents?.size.height ?? 0)) from \(item.draggingFrame.integral), covering the icon \(box.integral) and below it: \(item.draggingFrame.insetBy(dx: -1, dy: -1).intersects(box) && item.draggingFrame.maxY > box.maxY)  expect true")
                }
                if let contents, let tiff = contents.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: s.output.appendingPathComponent("drag.png"))
                }
            }),
        ])
    }

    /// Three copies at once: how their windows look and sit, and cancelling the middle one alone.
    static func threeCopies(_ s: Scenario) {
        let fm = FileManager.default
        let from = s.makeFiles([], in: "from")
        let names = ["Видео.mov", "Архив.zip", "Образ.dmg"]
        for name in names {
            let url = from.appendingPathComponent(name)
            fm.createFile(atPath: url.path, contents: nil)
            if let handle = try? FileHandle(forWritingTo: url) {
                let chunk = Data(repeating: 0x5A, count: 8 << 20)
                for _ in 0..<15 { handle.write(chunk) }  // 120 MB
                try? handle.close()
            }
        }
        let targets = (1...3).map { s.makeFiles([], in: "to\($0)") }
        FileOperation.cloneFiles = false
        FileOperation.slowDownForTesting = 0.12
        func progressWindows() -> [NSWindow] {
            NSApp.windows.filter { $0.isVisible && $0.windowController is FileOperationWindowController }.sorted { $0.windowNumber < $1.windowNumber }
        }
        s.run([
            (0.5, "start three copies, a moment apart", {
                for (n, name) in names.enumerated() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(n) * 0.4) {
                        FileOperations.start(.copy, [from.appendingPathComponent(name)], to: targets[n])
                    }
                }
            }),
            (2.5, "the window", {
                let windows = progressWindows()
                s.note("  progress windows: \(windows.count)  expect 1")
                guard let window = windows.first, let content = window.contentView else { return }
                let cancels = s.findAll(NSButton.self, in: content).filter { $0.toolTip == L("Отмена") }
                s.note("  «\(window.title)», \(Int(window.frame.width))×\(Int(window.frame.height)), cancel buttons: \(cancels.count)  expect «Выполняется 3 операции», 3")
                try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
            }),
            (1.5, "fewer details", {
                guard let window = progressWindows().first, let content = window.contentView else { return }
                s.findAll(NSButton.self, in: content).first { $0.title == L("Меньше подробностей") }?.performClick(nil)
                s.note("  \(Int(window.frame.width))×\(Int(window.frame.height))")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-1"), atomically: true, encoding: .utf8)
                }
            }),
            (1.5, "cancel the second one", {
                guard let window = progressWindows().first, let content = window.contentView else { s.note("  (no window)"); return }
                let cancels = s.findAll(NSButton.self, in: content).filter { $0.toolTip == L("Отмена") }
                    .sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
                guard cancels.count >= 2 else { s.note("  (\(cancels.count) cancel buttons)"); return }
                cancels[1].performClick(nil)
            }),
            (1.5, "right after", {
                guard let window = progressWindows().first, let content = window.contentView else { s.note("  (no window)"); return }
                let cancels = s.findAll(NSButton.self, in: content).filter { $0.toolTip == L("Отмена") }
                s.note("  «\(window.title)», blocks left: \(cancels.count)  expect «Выполняется 2 операции», 2")
                try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-2"), atomically: true, encoding: .utf8)
                s.findAll(NSButton.self, in: content).first { $0.title == L("Больше подробностей") }?.performClick(nil)
            }),
            (25.0, "when the others are done", {
                for (n, target) in targets.enumerated() {
                    let size = (try? fm.attributesOfItem(atPath: target.appendingPathComponent(names[n]).path)[.size] as? Int) ?? nil
                    s.note("  \(names[n]): \(size.map { "\($0 >> 20) MB" } ?? "no file")  expect \(n == 1 ? "no file (cancelled)" : "120 MB")")
                }
                s.note("  windows left: \(progressWindows().count)  expect 0")
                FileOperation.slowDownForTesting = 0
                FileOperation.cloneFiles = true
            }),
        ])
    }

    /// Every shortcut of Settings ▸ Клавиатура, in both modes, as a real keyboard sends it (arrows and
    /// F-keys with their function / numeric-pad flags), through the application like real key
    /// presses. Full screen and refresh are counted rather than done.
    static func keyboardShortcuts(_ s: Scenario) {
        let base = s.makeFiles(["Папка/", "file.txt", "del.txt", "gone.txt"])
        s.makeFiles(["Внутри/"], in: "Папка")
        let folder = base.appendingPathComponent("Папка")
        s.window?.navigate(to: base)
        s.setViewMode(.details)
        func press(_ characters: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], ignoring: String? = nil) {
            var flags = modifiers
            let scalar = characters.unicodeScalars.first.map { Int($0.value) } ?? 0
            if (0xF700...0xF703).contains(scalar) { flags.formUnion([.function, .numericPad]) }       // arrows
            if (0xF704...0xF8FF).contains(scalar) { flags.insert(.function) }                         // F-keys, ⌦
            guard let window = s.window?.window,
                  let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, characters: characters,
                                               charactersIgnoringModifiers: ignoring ?? characters, isARepeat: false, keyCode: code) else { return }
            NSApp.sendEvent(event)
        }
        func fn(_ key: Int) -> String { String(Character(UnicodeScalar(key) ?? " ")) }
        let down = fn(NSDownArrowFunctionKey), up = fn(NSUpArrowFunctionKey), left = fn(NSLeftArrowFunctionKey), right = fn(NSRightArrowFunctionKey)
        let f2 = fn(NSF2FunctionKey), f3 = fn(NSF3FunctionKey), f4 = fn(NSF4FunctionKey), f5 = fn(NSF5FunctionKey)
        let f10 = fn(NSF10FunctionKey), forwardDelete = fn(NSDeleteFunctionKey)
        var here: String { s.window?.selectedTab.url.lastPathComponent ?? "?" }
        var focus: String {
            let responder = s.window?.window?.firstResponder
            if let editor = responder as? NSTextView {
                if editor.delegate is RoomySearchField { return "search" }
                if editor.delegate is AddressField { return "address" }
                return "rename"
            }
            return "list"
        }
        func reset(in url: URL = base) {
            press("\u{1b}", 53)  // Esc: ends whatever is being typed
            s.window?.navigate(to: url)
        }
        func check(_ title: String, _ result: @escaping @autoclosure () -> String, _ expected: String, after: Double = 0.4) {
            DispatchQueue.main.asyncAfter(deadline: .now() + after) {
                let got = result()
                s.note("  \(got == expected ? "ok  " : "FAIL") \(title): \(got)  expect \(expected)")
            }
        }
        func mode(_ windows: Bool) -> Scenario.Step {
            (0.5, windows ? "— Как в Windows —" : "— Как в Finder —", {
                Settings.windowsKeys = windows
                NotificationCenter.default.post(name: .keyboardSettingsChanged, object: nil)
                reset()
            })
        }
        // A keypress test: get ready (navigate), then select, press and look
        func test(_ title: String, in url: URL = base, select name: String? = nil, _ action: @escaping () -> Void,
                  _ result: @escaping () -> String, _ expected: String) -> [Scenario.Step] {
            [(0.7, "", { reset(in: url) }),
             (0.8, title, {
                 if let name { s.select(name) } else { s.window?.window?.makeFirstResponder(s.table) }
                 action()
                 check(title, result(), expected)
             })]
        }
        func counted(_ title: String, _ counter: @escaping () -> Int, _ action: @escaping () -> Void) -> [Scenario.Step] {
            var before = 0
            return [(0.7, "", { reset() }),
                    (0.8, title, { before = counter(); s.window?.window?.makeFirstResponder(s.table); action(); check(title, counter() - before == 1 ? "done" : "not done", "done") })]
        }
        func trash(_ title: String, _ action: @escaping () -> Void) -> [Scenario.Step] {
            [(0.7, "", { reset() }),
             (0.8, title, { s.select("del.txt"); action(); check(title, s.files().contains("del.txt") ? "still there" : "in the Trash", "in the Trash", after: 1.2) }),
             (1.6, "⌘Z (back from the Trash)", { s.key("z", code: 6, modifiers: .command, viaMenu: true); FileUndo.waitForFileWork() }),
             (0.8, "", { check("undo", s.files().contains("del.txt") ? "back" : "missing", "back", after: 0) })]
        }
        func properties(_ title: String, _ action: @escaping () -> Void) -> [Scenario.Step] {
            [(1.0, "", { reset() }),
             (0.8, title, {
                 s.select("file.txt")
                 action()
                 DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                     let window = NSApp.windows.first { $0.isVisible && $0.windowController is PropertiesWindowController }
                     s.note("  \(window != nil ? "ok  " : "FAIL") \(title): \(window != nil ? "Свойства open" : "nothing")  expect Свойства open")
                     window?.close()
                 }
             })]
        }
        let refreshes = { ExplorerWindowController.debugRefreshes }
        let fullScreens = { ExplorerWindowController.debugFullScreenToggles }

        var steps: [Scenario.Step] = [(0.8, "start", {})]
        // Finder
        steps.append(mode(false))
        steps += test("⌘↓ opens", select: "Папка", { press(down, 125, .command) }, { here }, "Папка")
        steps += test("⌘O opens", select: "Папка", { press("o", 31, .command) }, { here }, "Папка")
        steps += test("Enter renames", select: "file.txt", { press("\r", 36) }, { focus }, "rename")
        steps += test("F2 does nothing", select: "file.txt", { press(f2, 120) }, { focus }, "list")
        steps += test("⌘↑ goes up", in: folder, { press(up, 126, .command) }, { here }, base.lastPathComponent)
        steps += test("Backspace does nothing", in: folder, { press("\u{7f}", 51) }, { here }, "Папка")
        steps += test("⌘[ back", in: folder, { press("[", 33, .command) }, { here }, base.lastPathComponent)
        steps += [(0.6, "⌘] forward", { press("]", 30, .command); check("⌘] forward", here, "Папка") })]
        steps += test("⌘F search", { press("f", 3, .command) }, { focus }, "search")
        steps += test("⌘L address bar", { press("l", 37, .command) }, { focus }, "address")
        steps += counted("⌘R refresh", refreshes) { press("r", 15, .command) }
        steps += counted("⌃⌘F full screen", fullScreens) { press("f", 3, [.command, .control]) }
        steps += trash("⌘⌫ to the Trash (Backspace)") { press("\u{8}", 51, .command) }
        steps += trash("⌘⌫ to the Trash (DEL)") { press("\u{7f}", 51, .command) }
        steps += properties("⌘I properties") { press("i", 34, .command) }
        steps += properties("⌥Enter properties") { press("\r", 36, .option) }
        // Windows
        steps.append(mode(true))
        steps += test("Enter opens", select: "Папка", { press("\r", 36) }, { here }, "Папка")
        steps += test("⌘↓ still opens", select: "Папка", { press(down, 125, .command) }, { here }, "Папка")
        steps += test("F2 renames", select: "file.txt", { press(f2, 120) }, { focus }, "rename")
        steps += test("Backspace goes up", in: folder, { press("\u{7f}", 51) }, { here }, base.lastPathComponent)
        steps += test("⌥↑ goes up", in: folder, { press(up, 126, .option) }, { here }, base.lastPathComponent)
        steps += test("⌘↑ still goes up", in: folder, { press(up, 126, .command) }, { here }, base.lastPathComponent)
        steps += test("⌥← back", in: folder, { press(left, 123, .option) }, { here }, base.lastPathComponent)
        steps += [(0.6, "⌥→ forward", { press(right, 124, .option); check("⌥→ forward", here, "Папка") })]
        steps += test("F3 search", { press(f3, 99) }, { focus }, "search")
        steps += test("F4 address bar", { press(f4, 118) }, { focus }, "address")
        steps += test("⌥D address bar", { press("∂", 2, .option, ignoring: "d") }, { focus }, "address")
        steps += counted("F5 refresh", refreshes) { press(f5, 96) }
        steps += trash("⌦ Delete to the Trash") { press(forwardDelete, 117) }
        steps += [(0.7, "", { reset() }),
                  (0.8, "⇧⌦ deletes for good (after the question)", {
                      s.select("gone.txt")
                      // The question is modal: answer «Удалить» from inside its loop
                      var asked = false
                      let answer = Timer(timeInterval: 0.3, repeats: false) { _ in
                          MainActor.assumeIsolated {
                              asked = NSApp.modalWindow != nil
                              NSApp.stopModal(withCode: .alertFirstButtonReturn)
                          }
                      }
                      RunLoop.main.add(answer, forMode: .modalPanel)
                      press(forwardDelete, 117, .shift)
                      check("asked first", asked ? "asked" : "not asked", "asked", after: 0)
                      check("⇧⌦ deletes for good", s.files().contains("gone.txt") ? "still there" : "gone", "gone", after: 1.2)
                  })]
        steps += [(1.6, "", { reset() }),
                  (0.8, "⇧F10 context menu", {
                      s.select("file.txt")
                      var shown = false
                      var menu: NSMenu?
                      let observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
                          MainActor.assumeIsolated {
                              shown = true
                              menu = note.object as? NSMenu
                          }
                      }
                      // The menu runs its own loop: closed from inside it
                      let close = Timer(timeInterval: 0.4, repeats: false) { _ in MainActor.assumeIsolated { menu?.cancelTracking() } }
                      RunLoop.main.add(close, forMode: .eventTracking)
                      press(f10, 109, .shift)
                      close.invalidate()
                      NotificationCenter.default.removeObserver(observer)
                      check("⇧F10 context menu", shown ? "menu shown" : "no menu", "menu shown", after: 0)
                  })]
        steps += properties("⌥Enter properties") { press("\r", 36, .option) }
        // Tabs, both modes
        steps += [(0.8, "— Вкладки —", {
                      reset()
                      s.window?.addTab(url: folder)
                      s.window?.addTab(url: base)
                  }),
                  (0.8, "⌃1 first tab", { press("1", 18, .control); check("⌃1 first tab", "\(s.window?.selectedIndex ?? -1)", "0") }),
                  (0.6, "⌃Tab next", { press("\t", 48, .control); check("⌃Tab next", "\(s.window?.selectedIndex ?? -1)", "1") }),
                  (0.6, "⌃⇧Tab previous", { press("\u{19}", 48, [.control, .shift], ignoring: "\t"); check("⌃⇧Tab previous", "\(s.window?.selectedIndex ?? -1)", "0") }),
                  (0.6, "⌃9 last tab", { press("9", 25, .control); check("⌃9 last tab", "\(s.window?.selectedIndex ?? -1)", "2") }),
                  (0.8, "back to Finder keys", { Settings.windowsKeys = false }),
        ]
        s.run(steps)
    }

    /// A real-timed click (button held 0.15 s) beside the breadcrumbs switches to typing with the
    /// whole path selected — five times in a row; Esc brings the breadcrumbs back each time.
    static func addressClick(_ s: Scenario) {
        let base = s.makeFiles(["a.txt"])
        s.window?.navigate(to: base)
        func bar() -> BreadcrumbBar? { s.find(BreadcrumbBar.self, in: s.window?.window?.contentView) }
        func selection() -> String {
            guard let editor = s.window?.window?.firstResponder as? NSTextView else { return "not editing" }
            let range = editor.selectedRange, length = (editor.string as NSString).length
            return range.length == length && length > 0 ? "all" : "\(range.length) of \(length)"
        }
        var results: [String] = []
        func round(_ n: Int) {
            guard n < 5 else {
                s.note("  5 clicks: \(results)  expect all")
                s.run([])
                return
            }
            guard let bar = bar(), let window = bar.window else { s.note("  (no breadcrumbs)"); s.run([]); return }
            window.makeFirstResponder(s.table)
            let point = bar.convert(NSPoint(x: bar.bounds.maxX - 12, y: bar.bounds.midY), to: nil)
            func event(_ type: NSEvent.EventType) -> NSEvent? {
                NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            }
            let release = Timer(timeInterval: 0.15, repeats: false) { _ in
                if let up = event(.leftMouseUp) { NSApp.postEvent(up, atStart: false) }
            }
            RunLoop.main.add(release, forMode: .common)
            if let down = event(.leftMouseDown) { NSApp.sendEvent(down) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                results.append(selection())
                s.key("\u{1b}", code: 53)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { round(n + 1) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { round(0) }
    }

    /// The breadcrumb bar: steps for a few places, a click on a step, a click beside them (typing),
    /// Esc back; photographed wide (scripts/capture-window.sh breadcrumbs).
    static func breadcrumbs(_ s: Scenario) {
        let deep = s.makeFiles(["x.txt"], in: "Проекты/2026/Отчёты")
        let fm = FileManager.default
        for place in [fm.homeDirectoryForCurrentUser.appendingPathComponent("Desktop"), Places.trashURL, Places.computerURL] {
            let crumbs = BreadcrumbBar.path(for: Location(place)).crumbs.map(\.title)
            s.note("  \(place.lastPathComponent): \(crumbs.joined(separator: " › "))")
        }
        s.window?.navigate(to: deep)
        s.window?.window?.setFrame(NSRect(x: 150, y: 200, width: 1400, height: 600), display: true)
        NSApp.activate(ignoringOtherApps: true)
        s.window?.window?.makeKeyAndOrderFront(nil)
        func bar() -> BreadcrumbBar? { s.find(BreadcrumbBar.self, in: s.window?.window?.contentView) }
        func buttons() -> [CrumbButton] { bar().map { s.findAll(CrumbButton.self, in: $0) } ?? [] }
        s.run([
            (1.0, "photograph", {
                s.note("  steps: \(buttons().compactMap(\.toolTip).suffix(4))")
                if let window = s.window?.window {
                    try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
                }
            }),
            (2.0, "click the step «Проекты»", {
                guard let step = buttons().first(where: { $0.toolTip?.hasSuffix("/Проекты") == true }), let event = NSApp.currentEvent else { s.note("  (no step)"); return }
                step.mouseDown(with: event)
            }),
            (0.6, "where", { s.note("  now in: \(s.window?.selectedTab.title ?? "?")  expect Проекты") }),
            (0.2, "click beside the steps", {
                guard let bar = bar(), let window = bar.window,
                      let event = NSEvent.mouseEvent(with: .leftMouseDown, location: bar.convert(NSPoint(x: bar.bounds.maxX - 10, y: bar.bounds.midY), to: nil),
                                                     modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                     context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
                bar.mouseDown(with: event)
            }),
            (0.4, "typing?", {
                let editor = s.window?.window?.firstResponder as? NSTextView
                let all = editor.map { $0.selectedRange.length == ($0.string as NSString).length } ?? false
                s.note("  typing: \(editor != nil), all selected: \(all), breadcrumbs hidden: \(bar()?.isHidden == true)  expect true, true, true")
                s.key("\u{1b}", code: 53)
            }),
            (0.4, "after Esc", { s.note("  breadcrumbs back: \(bar()?.isHidden == false)  expect true") }),
        ])
    }

    /// Sidebar drops without the mouse (a stand-in NSDraggingInfo goes to the data source):
    /// folders pinned between the favourites, favourites reordered, files dropped on a folder,
    /// on a tag, on the Trash bar; then the sidebar and the Trash are photographed.
    static func sidebar(_ s: Scenario) {
        let base = s.makeFiles(["в папку.txt", "с тегом.txt"])
        let fm = FileManager.default
        for name in ["Альфа", "Бета", "Цель"] { try? fm.createDirectory(at: base.appendingPathComponent(name), withIntermediateDirectories: true) }
        let (alpha, beta, target) = (base.appendingPathComponent("Альфа"), base.appendingPathComponent("Бета"), base.appendingPathComponent("Цель"))
        s.window?.navigate(to: base)
        NSApp.activate(ignoringOtherApps: true)
        s.window?.window?.makeKeyAndOrderFront(nil)
        func outline() -> NSOutlineView? {
            s.findAll(NSOutlineView.self, in: s.window?.window?.contentView ?? NSView()).first { $0.dataSource is SidebarViewController }
        }
        func sidebar() -> SidebarViewController? { outline()?.dataSource as? SidebarViewController }
        func section(_ kind: SidebarViewController.Section.Kind) -> SidebarViewController.Section? {
            guard let outline = outline() else { return nil }
            return (0..<outline.numberOfRows).lazy.compactMap { outline.item(atRow: $0) as? SidebarViewController.Section }.first { $0.kind == kind }
        }
        func favorites() -> [String] { section(.favorites)?.items.map(\.title) ?? [] }
        func drop(_ info: FakeDrag, on item: Any?, index: Int) -> String {
            guard let outline = outline(), let sidebar = sidebar() else { return "no sidebar" }
            let operation = sidebar.outlineView(outline, validateDrop: info, proposedItem: item, proposedChildIndex: index)
            guard operation != [] else { return "refused" }
            return sidebar.outlineView(outline, acceptDrop: info, item: item, childIndex: index) ? "op \(operation.rawValue)" : "failed"
        }
        s.run([
            (1.0, "pin Альфа", {
                SidebarConfig.pin(alpha)
                s.note("  favourites end with: \(favorites().suffix(2))  expect […, Альфа]")
            }),
            (0.3, "drop Бета between the first two favourites", {
                let result = drop(FakeDrag(urls: [beta]), on: section(.favorites), index: 1)
                s.note("  \(result); favourites start: \(favorites().prefix(3))  expect Бета second")
            }),
            (0.3, "drop a file between favourites (only folders pin)", {
                s.note("  \(drop(FakeDrag(urls: [base.appendingPathComponent("в папку.txt")]), on: section(.favorites), index: 0))  expect refused")
            }),
            (0.3, "drag favourite Альфа to the top", {
                let result = drop(FakeDrag(favorite: alpha.path), on: section(.favorites), index: 0)
                s.note("  \(result); favourites start: \(favorites().prefix(3))  expect Альфа first")
            }),
            (0.3, "pin Цель, drop a file on it", {
                SidebarConfig.pin(target)
                let item = section(.favorites)?.items.first { $0.title == "Цель" }
                s.note("  \(drop(FakeDrag(urls: [base.appendingPathComponent("в папку.txt")]), on: item, index: -1))")
            }),
            (1.5, "moved?", { s.note("  in Цель: \(s.files(in: target))  expect [в папку.txt]") }),
            (0.2, "drop a file on the tag «Красный»", {
                let item = section(.tags)?.items.first { $0.title == "Красный" }
                let file = base.appendingPathComponent("с тегом.txt")
                s.note("  \(drop(FakeDrag(urls: [file]), on: item, index: -1)); tags: \(FileTags.tags(of: file).map(\.name))  expect [Красный]")
            }),
            (0.3, "remove Бета from the sidebar", {
                SidebarConfig.unpin(beta)
                s.note("  favourites: \(favorites())")
            }),
            (0.5, "photograph the sidebar", {
                if let window = s.window?.window {
                    try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
                }
            }),
            (1.5, "the Trash", { s.window?.navigate(to: Places.trashURL) }),
            (1.0, "photograph the Trash", {
                if let window = s.window?.window {
                    try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-1"), atomically: true, encoding: .utf8)
                }
            }),
            (1.5, "unpin the sandbox folders", { [alpha, target].forEach(SidebarConfig.unpin) }),
        ])
    }

    /// A favourite renamed in the sidebar and its own name brought back; the favourites lit up
    /// while a folder is dragged over another place (photographed), not over their gap or for a
    /// file; the address bar's folder steps draggable.
    static func sidebarNames(_ s: Scenario) {
        let base = s.makeFiles(["файл.txt"])
        let alpha = base.appendingPathComponent("Альфа")
        try? FileManager.default.createDirectory(at: alpha, withIntermediateDirectories: true)
        s.window?.navigate(to: base)
        NSApp.activate(ignoringOtherApps: true)
        s.window?.window?.makeKeyAndOrderFront(nil)
        func outline() -> SidebarOutlineView? {
            s.findAll(SidebarOutlineView.self, in: s.window?.window?.contentView ?? NSView()).first
        }
        func sidebar() -> SidebarViewController? { outline()?.dataSource as? SidebarViewController }
        func section(_ kind: SidebarViewController.Section.Kind) -> SidebarViewController.Section? {
            guard let outline = outline() else { return nil }
            return (0..<outline.numberOfRows).lazy.compactMap { outline.item(atRow: $0) as? SidebarViewController.Section }.first { $0.kind == kind }
        }
        func favorites() -> [String] { section(.favorites)?.items.map(\.title) ?? [] }
        func validate(_ info: FakeDrag, on item: Any?, index: Int) -> String {
            guard let outline = outline(), let sidebar = sidebar() else { return "no sidebar" }
            let operation = sidebar.outlineView(outline, validateDrop: info, proposedItem: item, proposedChildIndex: index)
            return "op \(operation.rawValue), zone \(outline.pinZone.map { "\(Int($0.minY))–\(Int($0.maxY))" } ?? "none")"
        }
        func snapshot(_ name: String) {
            guard let view = outline()?.enclosingScrollView?.superview, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name + ".png"))
        }
        s.run([
            (1.0, "pin Альфа, rename it", {
                SidebarConfig.pin(alpha)
                SidebarConfig.renameFavorite(alpha, to: "  Проекты ")
                s.note("  favourites end: \(favorites().suffix(1)), folder still \(FileManager.default.fileExists(atPath: alpha.path))  expect [Проекты], true")
            }),
            (0.3, "rename to its own name / empty", {
                SidebarConfig.renameFavorite(alpha, to: "Альфа")
                let a = SidebarConfig.favoriteNames[SidebarConfig.key(alpha)] ?? "nil"
                SidebarConfig.renameFavorite(alpha, to: "X")
                SidebarConfig.renameFavorite(alpha, to: " ")
                s.note("  stored after own name: \(a), after empty: \(SidebarConfig.favoriteNames[SidebarConfig.key(alpha)] ?? "nil"); shown \(favorites().suffix(1))  expect nil, nil, [Альфа]")
            }),
            (0.3, "rename a standard folder, restore", {
                let home = FileManager.default.homeDirectoryForCurrentUser
                SidebarConfig.renameFavorite(home, to: "Дом")
                let renamed = favorites().contains("Дом")
                SidebarConfig.renameFavorite(home, to: nil)
                s.note("  renamed shown \(renamed), restored \(favorites().contains(SidebarConfig.originalTitle(of: home)))  expect true, true")
            }),
            (0.3, "renamed then unpinned: the name is forgotten", {
                SidebarConfig.renameFavorite(alpha, to: "Временно")
                SidebarConfig.unpin(alpha)
                SidebarConfig.pin(alpha)
                s.note("  \(favorites().suffix(1))  expect [Альфа]")
            }),
            (0.3, "drag a folder over the Trash", {
                let trash = section(.places)?.items.first { $0.place == .trash }
                s.note("  \(validate(FakeDrag(urls: [alpha]), on: trash, index: -1))  expect op 2 (move), a zone")
                snapshot("zone")
            }),
            (0.3, "over the favourites' gap", {
                s.note("  \(validate(FakeDrag(urls: [alpha]), on: section(.favorites), index: 1))  expect op 4 (link), zone none")
            }),
            (0.3, "a file over the Trash", {
                let trash = section(.places)?.items.first { $0.place == .trash }
                s.note("  \(validate(FakeDrag(urls: [base.appendingPathComponent("файл.txt")]), on: trash, index: -1))  expect zone none")
                snapshot("nozone")
            }),
            (0.3, "a favourite dragged over a place (reordering)", {
                let trash = section(.places)?.items.first { $0.place == .trash }
                s.note("  \(validate(FakeDrag(favorite: alpha.path), on: trash, index: -1))  expect op 0, a zone")
                outline()?.draggingExited(nil)
                s.note("  after exit: \(outline()?.pinZone == nil)  expect true")
            }),
            (0.3, "address bar steps", {
                let crumbs = s.findAll(CrumbButton.self, in: s.window?.window?.contentView ?? NSView())
                s.note("  draggable: \(crumbs.compactMap(\.dragURL).map(\.lastPathComponent).suffix(2))  expect […, \(base.lastPathComponent)]")
            }),
            (0.3, "unpin", { SidebarConfig.unpin(alpha) }),
            (0.3, "a favourite on a share that isn't mounted", {
                let away = URL(fileURLWithPath: "/Volumes/WinExНетТакого/Папка", isDirectory: true)
                SidebarConfig.pin(away)
                let volume = URL(fileURLWithPath: "/Volumes/WinExНетТакого", isDirectory: true)
                SidebarConfig.noteShares([MountTable.Mount(volume: volume, isHidden: false, remount: URL(string: "smb://NAS._smb._tcp.local/Share"))])
                NotificationCenter.default.post(name: SidebarConfig.didChange, object: nil)
                let remount = SidebarConfig.remount(of: away)
                let item = section(.favorites)?.items.first { $0.url.path == away.path }
                s.note("  remount \(remount?.server.absoluteString ?? "nil") + \(remount?.path ?? "nil"); shown \(item != nil), unavailable \(item?.unavailable == true), tip \(item?.toolTip ?? "nil")")
                s.note("  expect smb://NAS._smb._tcp.local/Share + Папка; shown true, unavailable true, tip …«NAS»")
                snapshot("unavailable")
                SidebarConfig.unpin(away)
                s.note("  after unpin: \(SidebarConfig.remount(of: away) == nil)  expect true")
            }),
            (0.3, "a favourite's icon: a symbol and colour, an emoji, the usual one back", {
                SidebarConfig.pin(alpha)
                @MainActor func shown() -> String {
                    guard let item = section(.favorites)?.items.first(where: { $0.url.path == alpha.path }) else { return "missing" }
                    return "\(item.symbol), emoji \(item.image != nil), tint \(item.tint != nil)"
                }
                SidebarConfig.setLook(ServerLook.Look(symbol: "star.fill", color: 6), ofFavorite: alpha)
                let a = shown()
                SidebarConfig.setLook(ServerLook.Look(emoji: "🎮"), ofFavorite: alpha)
                let b = shown()
                SidebarConfig.setLook(ServerLook.Look(), ofFavorite: alpha)
                s.note("  \(a) | \(b) | \(shown())  expect star.fill, tint true | emoji true | folder, emoji false, tint false")
                // The popover's big picture for «Программы» (one of Finder's glyphs) and a folder in a colour
                for (name, look, symbol) in [("icon-apps", ServerLook.Look(color: 4), "finder:SidebarApplicationsFolder"),
                                             ("icon-folder", ServerLook.Look(color: 4), "folder")] {
                    if let image = ServerLook.largeImage(look, defaultSymbol: symbol, size: 72, always: true),
                       let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                        try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name + ".png"))
                    }
                }
                SidebarConfig.setLook(ServerLook.Look(emoji: "🎮"), ofFavorite: alpha)
                SidebarConfig.unpin(alpha)
                s.note("  after unpin: \(SidebarConfig.look(ofFavorite: alpha).hasIcon)  expect false")
            }),
            (0.3, "a deleted folder on a disk that's there is skipped", {
                let gone = base.appendingPathComponent("Нет")
                SidebarConfig.pin(gone)
                s.note("  shown \(section(.favorites)?.items.contains { $0.url == gone } == true)  expect false")
                SidebarConfig.unpin(gone)
            }),
        ])
    }

    /// The command bar, its menus, the column header menu and the address bar menu, each
    /// photographed by scripts/capture-window.sh commandbar 7.
    static func commandBarScenario(_ s: Scenario) {
        let base = s.makeFiles(["отчёт.docx", "заметки.txt", "фото.png"])
        s.window?.navigate(to: base)
        s.setViewMode(.details)
        s.window?.window?.setFrame(NSRect(x: 150, y: 200, width: 1200, height: 560), display: true)
        NSApp.activate(ignoringOtherApps: true)
        s.window?.window?.makeKeyAndOrderFront(nil)
        let content = s.window?.window?.contentView
        func bar() -> CommandBar? { s.find(CommandBar.self, in: content) }
        /// Hands a window to the script and goes on once it has been photographed.
        @MainActor func shot(_ index: Int, window number: Int?, then next: @escaping @MainActor () -> Void) {
            if let number { try? "\(number)".write(to: s.output.appendingPathComponent("tab-\(index)"), atomically: true, encoding: .utf8) }
            @MainActor func wait(_ tries: Int) {
                if FileManager.default.fileExists(atPath: s.output.appendingPathComponent("shot-\(index)").path) || tries == 0 || number == nil { return next() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { wait(tries - 1) }
            }
            wait(50)
        }
        /// Opens a menu (the call blocks while it tracks), photographs it, closes it with Esc.
        @MainActor func menuShot(_ index: Int, open: () -> Void, then next: @escaping @MainActor () -> Void) {
            let find = Timer(timeInterval: 0.6, repeats: false) { _ in
                let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
                let menus = list.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == getpid() && ($0[kCGWindowLayer as String] as? Int ?? 0) == 101 }
                if let number = menus.first?[kCGWindowNumber as String] as? Int {
                    try? "\(number)".write(to: s.output.appendingPathComponent("tab-\(index)"), atomically: true, encoding: .utf8)
                } else {
                    s.note("  (no menu window)")
                }
                let close = Timer(timeInterval: 0.2, repeats: true) { timer in
                    guard FileManager.default.fileExists(atPath: s.output.appendingPathComponent("shot-\(index)").path) || menus.isEmpty else { return }
                    timer.invalidate()
                    if let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                                  isARepeat: false, keyCode: 53) {
                        NSApp.postEvent(esc, atStart: false)
                    }
                }
                RunLoop.main.add(close, forMode: .common)
            }
            RunLoop.main.add(find, forMode: .common)
            // The sort menu: highlight "Дополнительно" (↓ × 4) and open it (→), for the arrow
            if index == 1 {
                let keys = Timer(timeInterval: 0.25, repeats: false) { _ in
                    for (key, code) in [(NSDownArrowFunctionKey, 125), (NSDownArrowFunctionKey, 125), (NSDownArrowFunctionKey, 125),
                                        (NSDownArrowFunctionKey, 125), (NSRightArrowFunctionKey, 124)] {
                        guard let scalar = UnicodeScalar(key) else { continue }
                        let text = String(Character(scalar))
                        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text,
                                                        isARepeat: false, keyCode: UInt16(code)) {
                            NSApp.postEvent(event, atStart: false)
                        }
                    }
                }
                RunLoop.main.add(keys, forMode: .common)
            }
            open()
            DispatchQueue.main.async { next() }
        }
        func rightClick(_ view: NSView, at point: NSPoint) -> NSEvent? {
            guard let window = view.window else { return nil }
            return NSEvent.mouseEvent(with: .rightMouseDown, location: view.convert(point, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            s.select("заметки.txt")
            s.note("  bar: \(bar() != nil), cut enabled: \(bar()?.buttons[.cut]?.isEnabled == true), new enabled: \(bar()?.buttons[.new]?.isEnabled == true)  expect true, true, true")
            if let bar = bar(), let content = bar.window?.contentView {
                let tips = ([BarCommand.cut, .copy, .paste, .rename, .share, .delete].compactMap { bar.buttons[$0] } + [bar.moreButton]).map { button in
                    content.hitTest(content.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), from: button))?.toolTip ?? "none"
                }
                s.note("  tooltips under the mouse: \(tips)")
            }
            shot(0, window: s.window?.window?.windowNumber) {
                menuShot(1, open: { bar()?.buttons[.sort]?.onClick?() }) {
                    menuShot(2, open: { bar()?.buttons[.view]?.onClick?() }) {
                        menuShot(3, open: { bar()?.moreButton.onClick?() }) {
                            guard let table = s.table, let header = table.headerView,
                                  let typeColumn = Optional(table.column(withIdentifier: .init("type"))), typeColumn >= 0,
                                  let event = rightClick(header, at: NSPoint(x: header.headerRect(ofColumn: typeColumn).midX, y: header.bounds.midY)) else {
                                s.note("  (no header)"); s.run([]); return
                            }
                            menuShot(4, open: {
                                if let menu = header.menu(for: event) { NSMenu.popUpContextMenu(menu, with: event, for: header) }
                            }) {
                                guard let crumbs = s.find(BreadcrumbBar.self, in: content),
                                      let event = rightClick(crumbs, at: NSPoint(x: crumbs.bounds.maxX - 30, y: crumbs.bounds.midY)) else {
                                    s.note("  (no address bar)"); s.run([]); return
                                }
                                menuShot(5, open: {
                                    if let menu = crumbs.menu(for: event) { NSMenu.popUpContextMenu(menu, with: event, for: crumbs) }
                                }) {
                                    // Show "Дата создания", fit every column
                                    guard let table = s.table else { s.run([]); return }
                                    table.tableColumn(withIdentifier: .init("created"))?.isHidden = false
                                    let before = table.tableColumns.filter { !$0.isHidden }.map { "\($0.identifier.rawValue) \(Int($0.width))" }
                                    s.note("  columns: \(before)")
                                    shot(6, window: s.window?.window?.windowNumber) { s.run([]) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// With "Просмотреть" open, a click on "Сортировать" should open the sort menu (Explorer),
    /// and nothing should reopen "Просмотреть" afterwards. Clicks are posted events.
    static func menuSwitch(_ s: Scenario) {
        let base = s.makeFiles(["a.txt"])
        s.window?.navigate(to: base)
        s.window?.window?.setFrame(NSRect(x: 150, y: 200, width: 1200, height: 560), display: true)
        NSApp.activate(ignoringOtherApps: true)
        s.window?.window?.makeKeyAndOrderFront(nil)
        var opened: [String] = []
        func bar() -> CommandBar? { s.find(CommandBar.self, in: s.window?.window?.contentView) }
        func click(_ button: NSView?) {
            guard let button else { return s.note("  !! no such command") }
            guard let window = button.window else { return }
            let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                    NSApp.postEvent(event, atStart: false)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            guard let bar = bar() else { s.note("  (no bar)"); s.run([]); return }
            bar.onMenuOpen = { opened.append($0) }
            click(bar.buttons[.view])
            // While "Просмотреть" tracks: click "Сортировать"
            let second = Timer(timeInterval: 0.8, repeats: false) { _ in click(bar.buttons[.sort]) }
            RunLoop.main.add(second, forMode: .common)
            // Close whatever is open after that
            let closer = Timer(timeInterval: 0.4, repeats: true) { timer in
                guard opened.count >= 2 else { return }
                timer.invalidate()
                if let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                              isARepeat: false, keyCode: 53) {
                    NSApp.postEvent(esc, atStart: false)
                }
            }
            RunLoop.main.add(closer, forMode: .common)
            s.run([
                (3.5, "menus opened", { s.note("  \(opened)  expect [view, sort]") }),
                (0.2, "click Сортировать once more", { opened = []; click(bar.buttons[.sort]) }),
                (1.0, "which opened", {
                    s.note("  \(opened)  expect [sort]")
                    if let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                                  isARepeat: false, keyCode: 53) {
                        NSApp.postEvent(esc, atStart: false)
                    }
                }),
            ])
        }
    }

    /// The properties window: a photo with camera data (all three tabs), a folder, an app's
    /// details. Photographed by scripts/capture-window.sh properties 5.
    /// «Недавние» and «Общий доступ» in the sidebar and their lists; a folder's «Доступ» tab with
    /// editable permissions and network sharing (photographed with scripts/capture-window.sh recents 3).
    static func recents(_ s: Scenario) {
        let folder = s.makeFiles(["a.txt"], in: "Общая")
        func outline() -> NSOutlineView? {
            s.findAll(NSOutlineView.self, in: s.window?.window?.contentView ?? NSView()).first { $0.dataSource is SidebarViewController }
        }
        func titles() -> [String] {
            guard let outline = outline() else { return [] }
            return (0..<outline.numberOfRows).compactMap { (outline.item(atRow: $0) as? SidebarViewController.Item)?.title }
        }
        func properties() -> NSWindow? { NSApp.windows.first { $0.isVisible && $0.title.hasPrefix(L("Свойства")) } }
        func shot(_ index: Int, _ window: NSWindow?) {
            if let number = window?.windowNumber {
                try? "\(number)".write(to: s.output.appendingPathComponent("tab-\(index)"), atomically: true, encoding: .utf8)
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        s.window?.window?.makeKeyAndOrderFront(nil)
        s.run([
            (1.0, "sidebar", {
                s.note("  on top: \(titles().prefix(3))  expect [Недавние, Общий доступ, <home>]")
                s.window?.navigate(to: Places.recentsURL)
            }),
            (3.0, "Recents", {
                s.note("  title: \(s.window?.window?.title ?? "")")
                shot(0, s.window?.window)
            }),
            (2.0, "Shared", { s.window?.navigate(to: Places.sharedURL) }),
            (3.0, "Shared shown", { shot(1, s.window?.window) }),
            (2.0, "hide Recents, show it again", {
                SidebarConfig.setShows(.recents, false)
                let gone = !titles().contains(L("Недавние"))
                SidebarConfig.setShows(.recents, true)
                s.note("  removed: \(gone), back first: \(titles().first == L("Недавние"))  expect true, true")
                s.note("  shares: \(FolderSharing.shares().map(\.name)); file sharing on: \(FolderSharing.isFileSharingOn)")
                PropertiesWindowController.show(for: [folder])
            }),
            (1.5, "Доступ tab", { s.find(PropertiesTabBar.self, in: properties()?.contentView)?.onSelect?(1) }),
            (1.0, "photograph", { shot(2, properties()) }),
            (2.0, "done", { properties()?.close() }),
        ])
    }

    static func properties(_ s: Scenario) {
        let photo = s.sandbox.appendingPathComponent("фото.jpg")
        let size = 640
        if let context = CGContext(data: nil, width: size, height: size / 4 * 3, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
            if let image = context.makeImage(),
               let destination = CGImageDestinationCreateWithURL(photo as CFURL, "public.jpeg" as CFString, 1, nil) {
                let properties: [CFString: Any] = [
                    kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Canon", kCGImagePropertyTIFFModel: "Canon EOS R6"],
                    kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:07:14 18:32:05",
                                                     kCGImagePropertyExifExposureTime: 1.0 / 250, kCGImagePropertyExifFNumber: 2.8,
                                                     kCGImagePropertyExifISOSpeedRatings: [200], kCGImagePropertyExifFocalLength: 35.0,
                                                     kCGImagePropertyExifLensModel: "RF 35mm F1.8 MACRO IS STM"],
                    kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 55.7539, kCGImagePropertyGPSLatitudeRef: "N",
                                                    kCGImagePropertyGPSLongitude: 37.6208, kCGImagePropertyGPSLongitudeRef: "E"],
                ]
                CGImageDestinationAddImage(destination, image, properties as CFDictionary)
                CGImageDestinationFinalize(destination)
            }
        }
        let folder = s.makeFiles(["a.txt", "b.txt"], in: "Папка")
        func window() -> NSWindow? { NSApp.windows.first { $0.isVisible && $0.title.hasPrefix(L("Свойства")) } }
        func tabs() -> PropertiesTabBar? { s.find(PropertiesTabBar.self, in: window()?.contentView) }
        @MainActor func shot(_ index: Int, then next: @escaping @MainActor () -> Void) {
            guard let number = window()?.windowNumber else { s.note("  (no window for shot \(index))"); return next() }
            s.note("  shot \(index): \(window()?.title ?? "") \(Int(window()?.frame.height ?? 0)) pt")
            try? "\(number)".write(to: s.output.appendingPathComponent("tab-\(index)"), atomically: true, encoding: .utf8)
            @MainActor func wait(_ tries: Int) {
                if FileManager.default.fileExists(atPath: s.output.appendingPathComponent("shot-\(index)").path) || tries == 0 { return next() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { wait(tries - 1) }
            }
            wait(50)
        }
        func after(_ seconds: Double, _ block: @escaping @MainActor () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { block() }
        }
        NSApp.activate(ignoringOtherApps: true)
        PropertiesWindowController.show(for: [photo])
        after(1.5) {
            shot(0) {
                tabs()?.onSelect?(1)
                after(2.0) {
                    shot(1) {
                        tabs()?.onSelect?(2)
                        after(1.0) {
                            shot(2) {
                                window()?.close()
                                PropertiesWindowController.show(for: [folder])
                                after(1.5) {
                                    shot(3) {
                                        window()?.close()
                                        PropertiesWindowController.show(for: [URL(fileURLWithPath: "/System/Applications/Calculator.app")])
                                        after(1.0) {
                                            tabs()?.onSelect?(1)
                                            after(1.5) {
                                                shot(4) {
                                                    window()?.close()
                                                    // WINEX_PROPS_FILE: one more file's details (read only)
                                                    guard let extra = ProcessInfo.processInfo.environment["WINEX_PROPS_FILE"] else { return s.run([]) }
                                                    PropertiesWindowController.show(for: [URL(fileURLWithPath: extra)])
                                                    after(1.0) {
                                                        tabs()?.onSelect?(1)
                                                        after(2.5) { shot(5) { window()?.close(); s.run([]) } }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// "Открыть в терминале": off by default, then in the file, folder-background and desktop
    /// menus (nothing is launched).
    static func terminalMenu(_ s: Scenario) {
        let base = s.makeFiles(["a.txt"])
        s.window?.navigate(to: base)
        s.note("  terminals here: \(TerminalLauncher.installed.map(\.name)); chosen: \(TerminalLauncher.chosen?.name ?? "none")")
        s.note("  off by default: \(TerminalLauncher.menuItem(for: [base]) == nil)  expect true")
        Settings.terminalInMenu = true
        let item = TerminalLauncher.menuItem(for: [base.appendingPathComponent("a.txt")])
        s.note("  item: \(item?.title ?? "none")")
        let script = base.appendingPathComponent("скрипт.sh")
        try? "echo hi".write(to: script, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        s.note("  script: \(TerminalLauncher.isScript(script)), \(TerminalLauncher.menuItem(for: [script])?.title ?? "none"); a.txt: \(TerminalLauncher.isScript(base.appendingPathComponent("a.txt")))  expect true, Запустить в …, false")
        s.run([
            (1.0, "file menu", {
                s.select("a.txt")
                guard let table = s.table, let menu = table.menu else { s.note("  (no table)"); return }
                menu.delegate?.menuNeedsUpdate?(menu)
                s.note("  has it: \(menu.items.contains { $0.action == NSSelectorFromString("openFromMenu:") })  expect true")
            }),
            (0.3, "folder menu", {
                try? FileManager.default.createDirectory(at: base.appendingPathComponent("папка"), withIntermediateDirectories: true)
                s.window?.refresh(nil)
            }),
            (0.8, "folder menu items", {
                s.setViewMode(.details)
                s.select("папка")
                guard let table = s.table, let menu = table.menu else { return }
                s.note("  selected: \(s.selectedNames)")
                guard let list = table.delegate as? FileListViewController else { return }
                menu.removeAllItems()
                FileContextMenu.addItems(to: menu, for: [base.appendingPathComponent("папка")], target: list, folderTabs: true, customizableFolder: true)
                s.note("  folder menu: \(menu.items.map { $0.attributedTitle?.string.trimmingCharacters(in: .whitespaces) ?? $0.title }.filter { !$0.isEmpty })")
            }),
            (0.3, "squeeze the window", {
                guard let window = s.window?.window else { return }
                window.setFrame(NSRect(x: 200, y: 200, width: 800, height: 500), display: true)
                window.layoutIfNeeded()
                let sidebar = s.findAll(NSOutlineView.self, in: window.contentView ?? NSView()).first?.enclosingScrollView?.superview
                s.note("  window \(Int(window.frame.width)), sidebar \(Int(sidebar?.frame.width ?? 0))  expect window ≥ 760, sidebar ≥ 170")
                try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
            }),
            (2.0, "photographed", {}),
        ])
    }

    /// A language change restarts WinEx with the same windows: saved, closed, restored here
    /// (without the restart itself). Also: «Как в системе» follows macOS, not WinEx's language.
    static func session(_ s: Scenario) {
        let a = s.makeFiles(["1.txt"], in: "A"), b = s.makeFiles(["2.txt"], in: "B")
        s.note("  running English: \(Localization.isEnglish); system language means: \(Localization.resolved(.system))")
        let app = AppDelegate.shared
        app.windowControllers.forEach { $0.window?.close() }
        let first = app.openWindow(at: a)
        first.addTab(url: b)
        first.window?.setFrame(NSRect(x: 120, y: 140, width: 900, height: 560), display: true)
        let second = app.openWindow(at: b)
        second.window?.setFrame(NSRect(x: 300, y: 200, width: 820, height: 500), display: true)
        func describe() -> [String] {
            app.windowControllers.filter { $0.window?.isVisible == true }.map {
                "\($0.tabs.map(\.url.lastPathComponent)) sel \($0.selectedIndex) \(Int($0.window?.frame.minX ?? 0)),\(Int($0.window?.frame.minY ?? 0)) \(Int($0.window?.frame.width ?? 0))"
            }.sorted()
        }
        s.run([
            (0.8, "save and close", {
                s.note("  before: \(describe())")
                app.saveSession(settingsOpen: true)
                app.windowControllers.forEach { $0.window?.close() }
            }),
            (0.8, "restore", {
                s.note("  restored something: \(app.restoreSession())")
            }),
            (0.8, "compare", {
                s.note("  after:  \(describe())  expect the same")
                s.note("  settings open: \(NSApp.windows.contains { $0.isVisible && $0.contentViewController is NSTabViewController })  expect true")
                s.note("  session cleared: \(!app.restoreSession())  expect true")
            }),
        ])
    }

    /// Settings ▸ Программы: an added app with its own item, a hidden app, a custom template; a
    /// switched-on app moves up among the others that are on, the list doesn't scroll.
    static func appsSettings(_ s: Scenario) {
        var switched = "", scrollY: CGFloat = 0
        func tables(_ view: NSView?) -> [NSTableView] {
            guard let view else { return [] }
            return (view as? NSTableView).map { [$0] } ?? view.subviews.flatMap(tables)
        }
        func offeredTable() -> NSTableView? {
            let window = NSApp.windows.first { $0.isVisible && $0.contentViewController is NSTabViewController }
            return tables(window?.contentView).first { $0.tableColumns.first?.identifier.rawValue == "shown" }
        }
        func checkbox(_ table: NSTableView, row: Int) -> NSButton? {
            table.view(atColumn: 0, row: row, makeIfNecessary: true)?.subviews.compactMap { $0 as? NSButton }.first
        }
        func names(_ table: NSTableView) -> [(name: String, on: Bool)] {
            (0..<table.numberOfRows).map { row in
                let name = (table.view(atColumn: 1, row: row, makeIfNecessary: true)?.subviews.first as? NSStackView)?
                    .arrangedSubviews.compactMap { ($0 as? NSTextField)?.stringValue }.first ?? "?"
                return (name, checkbox(table, row: row)?.state == .on)
            }
        }
        let base = s.makeFiles(["заметка.rtf"])
        let folder = base.appendingPathComponent("проект")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let workspace = NSWorkspace.shared
        let code = workspace.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode")
        let pages = workspace.urlForApplication(withBundleIdentifier: "com.apple.iWork.Pages")
        if let code { AppsConfig.apps = [AppsConfig.App(path: code.path, scope: .all, extensions: ["rtf", "md"], inMainMenu: true)] }
        // Pages isn't a basic app: off until switched on
        s.note("  shown by default: \(AppsConfig.shownApps)")
        let rtfFile = base.appendingPathComponent("заметка.rtf")
        s.note("  Pages in «Открыть с помощью»: \(pages.map { AppsConfig.showsInOpenWith($0, for: [rtfFile]) } ?? false)  expect false")
        let sample = base.appendingPathComponent("образец.md")
        try? "# Заметка\n".write(to: sample, atomically: true, encoding: .utf8)
        AppsConfig.templates = [AppsConfig.Template(title: "Заметка Markdown", fileName: "Заметка.md", sourcePath: sample.path)]
        AppsConfig.hiddenTemplates = ["pptx"]
        func titles(_ item: NSMenuItem?) -> [String] { item?.submenu?.items.map(\.title).filter { !$0.isEmpty } ?? [] }
        s.note("  VS Code: \(code != nil), Pages: \(pages != nil)")
        s.note("  folder «Открыть с помощью»: \(titles(OpenWithMenu.item(for: [folder])))")
        s.note("  folder own items: \(OpenWithMenu.mainMenuItems(for: [folder]).map(\.title))  expect [Открыть в Visual Studio Code]")
        let rtf = base.appendingPathComponent("заметка.rtf")
        s.note("  rtf «Открыть с помощью»: \(titles(OpenWithMenu.item(for: [rtf])))  expect no Pages, no VS Code (it's in the menu itself)")
        if let code { AppsConfig.change(code) { $0.inMainMenu = false } }
        s.note("  rtf «Открыть с помощью», VS Code not in the menu: \(titles(OpenWithMenu.item(for: [rtf])))  expect VS Code")
        s.note("  rtf own items: \(OpenWithMenu.mainMenuItems(for: [rtf]).map(\.title))  expect none")
        if let code { AppsConfig.change(code) { $0.inMainMenu = true } }
        s.note("  rtf own items: \(OpenWithMenu.mainMenuItems(for: [rtf]).map(\.title))")
        let script = base.appendingPathComponent("скрипт.sh")
        try? "echo".write(to: script, atomically: true, encoding: .utf8)
        let opener = workspace.urlForApplication(toOpen: script).map(OpenWithMenu.appName) ?? "-"
        if let code { AppsConfig.apps = [AppsConfig.App(path: code.path, scope: .all, extensions: [], inMainMenu: true)] }
        s.note("  .sh opens with \(opener); own items: \(OpenWithMenu.mainMenuItems(for: [script]).map(\.title))  expect none if VS Code is the default")
        s.note("  «Создать»: \(NewItemTemplate.availableFiles.map(\.title))  expect no PowerPoint, + Заметка Markdown")
        AppsConfig.templateTitles = ["txt": "Заметка TXT"]
        AppsConfig.templateFileNames = ["txt": "Заметка.txt"]
        let renamed = NewItemTemplate.files.first { $0.id == "txt" }
        s.note("  renamed txt: \(renamed?.title ?? "-") / \(renamed?.fileName ?? "-")  expect Заметка TXT / Заметка.txt")
        if let custom = NewItemTemplate.availableFiles.last, let made = try? custom.create(in: folder) {
            s.note("  created \(made.lastPathComponent): \((try? String(contentsOf: made, encoding: .utf8)) ?? "?")")
        }
        AppDelegate.shared.showSettings(tab: .apps)
        s.run([
            (1.2, "photograph", {
                if let window = NSApp.windows.first(where: { $0.isVisible && $0.contentViewController is NSTabViewController }) {
                    try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
                }
            }),
            (1.5, "switch on the first app that's off", {
                guard let table = offeredTable() else { return s.note("  (no table)") }
                let before = names(table)
                let on = before.filter(\.on).count
                guard on < before.count, let box = checkbox(table, row: on) else { return s.note("  (nothing to switch on)") }
                switched = before[on].name
                scrollY = table.enclosingScrollView?.contentView.bounds.origin.y ?? -1
                box.performClick(nil)
                s.note("  switched on \(switched) (row \(on) of \(before.count), \(on) on before)")
            }),
            (1.0, "order after", {
                guard let table = offeredTable() else { return }
                let after = names(table)
                let on = after.prefix { $0.on }
                s.note("  on rows: \(on.map(\.name))  expect sorted, with \(switched)")
                s.note("  every on row on top: \(after.drop { $0.on }.allSatisfy { !$0.on })  expect true")
                s.note("  scroll kept: \(table.enclosingScrollView?.contentView.bounds.origin.y == scrollY)  expect true")
                s.note("  stored: \(AppsConfig.shownApps.count) apps")
            }),
            (0.3, "scrolled to the end, switch the last app on (rows come into view as it leaves)", {
                guard let table = offeredTable(), table.numberOfRows > 0 else { return s.note("  (no table)") }
                let last = table.numberOfRows - 1
                table.scrollRowToVisible(last)
                guard let box = checkbox(table, row: last) else { return s.note("  (no checkbox)") }
                let name = names(table)[last].name
                box.performClick(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                    let after = names(table)
                    s.note("  switched on \(name); every on row on top: \(after.drop { $0.on }.allSatisfy { !$0.on })  expect true (and no crash)")
                    table.scrollRowToVisible(0)
                    if let row = after.firstIndex(where: { $0.name == name }), let box = checkbox(table, row: row) { box.performClick(nil) }
                }
            }),
            (1.2, "", {}),
            (0.5, "extensions VS Code opens anyway", {
                guard let table = offeredTable(), let code else { return }
                AppsConfig.change(code) { $0.extensions = ["rtf", "sh"] }
                guard let row = names(table).firstIndex(where: { $0.name == "Visual Studio Code" }) else { return s.note("  (no VS Code row)") }
                table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns))
                let field = table.view(atColumn: 3, row: row, makeIfNecessary: true)?.subviews.first as? NSTextField
                s.note("  ext tooltip: \(field?.toolTip ?? "none")  expect .sh only (if VS Code opens .sh)")
            }),
            (0.3, "switch «Создать ▸ Документ RTF» off", {
                let window = NSApp.windows.first { $0.isVisible && $0.contentViewController is NSTabViewController }
                guard let table = tables(window?.contentView).first(where: { $0.tableColumns.first?.identifier.rawValue == "on" }) else { return s.note("  (no table)") }
                let titles = { (0..<table.numberOfRows).map { row -> String in
                    let view = table.view(atColumn: 1, row: row, makeIfNecessary: true)?.subviews.first
                    return (view as? NSTextField)?.stringValue ?? (view as? NSStackView)?.arrangedSubviews.compactMap { ($0 as? NSTextField)?.stringValue }.first ?? "?"
                } }
                s.note("  before: \(titles())")
                let box = table.view(atColumn: 0, row: 1, makeIfNecessary: true)?.subviews.compactMap { $0 as? NSButton }.first
                box?.performClick(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { s.note("  after:  \(titles())  expect RTF after the switched-on ones") }
            }),
            (1.2, "photograph", {
                if let window = NSApp.windows.first(where: { $0.isVisible && $0.contentViewController is NSTabViewController }) {
                    try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-1"), atomically: true, encoding: .utf8)
                }
            }),
            (1.5, "done", {}),
        ])
    }

    /// Settings saved to a file, changed, loaded back; then reset (desktop layout kept).
    static func backup(_ s: Scenario) {
        Settings.showHidden = true
        Settings.windowsKeys = true
        SidebarConfig.showsTags = false
        AppDefaults.store.set(Data([1, 2, 3]), forKey: "desktopLayout")
        TagLibrary.favoriteNames = ["Работа", "Дом"]
        let sample = s.sandbox.appendingPathComponent("образец.md")
        try? "# Образец".write(to: sample, atomically: true, encoding: .utf8)
        AppsConfig.templates = [AppsConfig.Template(title: "Заметка", fileName: "Заметка.md", sourcePath: sample.path)]
        guard let data = try? SettingsBackup.fileData() else { s.note("  (no file)"); s.run([]); return }
        s.note("  file: \(data.count) bytes, readable: \(SettingsBackup.read(data) != nil)")
        Settings.showHidden = false
        Settings.windowsKeys = false
        SidebarConfig.showsTags = true
        TagLibrary.favoriteNames = ["Красный"]
        try? FileManager.default.removeItem(at: sample)  // as on another Mac
        if let file = SettingsBackup.read(data) { SettingsBackup.apply(file.settings, extras: file.extras) }
        let restored = AppsConfig.templates.first?.sourcePath.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
        s.note("  favourite tags: \(TagLibrary.favoriteNames)  expect [Работа, Дом]")
        s.note("  sample restored: \(restored ?? "none")  expect # Образец")
        s.note("  after loading: hidden \(Settings.showHidden), windows keys \(Settings.windowsKeys), sidebar tags \(SidebarConfig.showsTags)  expect true, true, false")
        SettingsBackup.reset()
        s.note("  after reset: hidden \(Settings.showHidden), windows keys \(Settings.windowsKeys), sidebar tags \(SidebarConfig.showsTags)  expect false, false, true")
        s.note("  desktop layout kept: \(AppDefaults.store.data(forKey: "desktopLayout") == Data([1, 2, 3]))  expect true")
        s.note("  not a settings file: \(SettingsBackup.read(Data("hello".utf8)) == nil)  expect true")
        s.run([])
    }

    /// A tab from another window over this window's strip: it's shown there before the drop.
    static func tabMerge(_ s: Scenario) {
        let a = s.makeFiles(["1.txt"], in: "Первая"), b = s.makeFiles(["2.txt"], in: "Вторая")
        let app = AppDelegate.shared
        app.windowControllers.forEach { $0.window?.close() }
        let target = app.openWindow(at: a)
        target.addTab(url: s.sandbox)
        target.window?.setFrame(NSRect(x: 150, y: 200, width: 1100, height: 500), display: true)
        let source = app.openWindow(at: b)
        source.window?.setFrame(NSRect(x: 600, y: 120, width: 700, height: 400), display: true)
        s.run([
            (1.0, "hover over the strip", {
                guard let bar = target.tabBar.window.map({ _ in target.tabBar }) else { return }
                let point = NSPoint(x: bar.screenFrame.minX + 150, y: bar.screenFrame.midY)
                s.note("  target found: \(app.mergeTarget(for: source.window ?? NSWindow(), at: point) === target)  expect true")
                bar.showIncoming(title: source.selectedTab.title, icon: source.selectedTab.location.icon, atScreenPoint: point)
                source.window?.alphaValue = 0
                target.window?.orderFront(nil)
            }),
            (0.6, "photograph", {
                if let number = target.window?.windowNumber {
                    try? "\(number)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
                }
            }),
            (1.5, "drop", {
                target.tabBar.clearIncoming()
                app.windowDragEnded(source.window ?? NSWindow(), at: NSPoint(x: target.tabBar.screenFrame.minX + 150, y: target.tabBar.screenFrame.midY))
                s.note("  tabs now: \(target.tabs.map(\.title))  expect Вторая second")
            }),
        ])
    }

    /// Every step of the setup assistant, photographed (scripts/capture-window.sh wizard 8).
    static func wizard(_ s: Scenario) {
        AppDelegate.shared.windowControllers.forEach { $0.window?.close() }
        // With WinEx's desktop (in the scenario's own settings) the zones step is there too
        let zones = ProcessInfo.processInfo.environment["WINEX_WIZARD_ZONES"] != nil
        if zones { Settings.replaceFinder = true }
        let last = zones ? 8 : 7
        SetupWizard.show()
        func window() -> NSWindow? { NSApp.windows.first { $0.isVisible && $0.windowController is SetupWizard } }
        @MainActor func step(_ index: Int) {
            guard let window = window() else { s.note("  (no wizard)"); return s.run([]) }
            // The other choice on the pages with pictures, so the pictures show it
            func click(_ title: String) {
                guard let content = window.contentView,
                      let label = s.findAll(NSTextField.self, in: content).first(where: { $0.stringValue == title }),
                      let event = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                else { s.note("  (no «\(title)»)"); return }
                content.hitTest(content.convert(NSPoint(x: label.bounds.midX, y: label.bounds.midY), from: label))?.mouseDown(with: event)
            }
            switch index {
            case 4 where zones && ProcessInfo.processInfo.environment["WINEX_WIZARD_DEFAULTS"] == nil: click(L("Зоны на рабочем столе"))
            case 3 where ProcessInfo.processInfo.environment["WINEX_WIZARD_DEFAULTS"] == nil: click(L("Окна и рабочий стол"))
            case 4: click(L("Как в Windows"))
            case 5:
                click(ViewMode.details.title)
                click(L("Показывать скрытые файлы"))
            default: break
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-\(index)"), atomically: true, encoding: .utf8)
            }
            if index == 3, let content = window.contentView,
               let label = s.findAll(NSTextField.self, in: content).first(where: { $0.stringValue.hasPrefix(L("Finder остаётся")) }) {
                // A click on a card's text lands on the card, not on a selectable label
                let hit = content.hitTest(content.convert(NSPoint(x: label.bounds.midX, y: label.bounds.midY), from: label))
                s.note("  card text under the mouse: \(hit.map { String(describing: type(of: $0)) } ?? "nil")  expect WizardCard")
            }
            @MainActor func wait(_ tries: Int) {
                if FileManager.default.fileExists(atPath: s.output.appendingPathComponent("shot-\(index)").path) || tries == 0 {
                    guard index < last else { window.close(); return s.run([]) }
                    // "Пропустить" (so nothing is applied to the scenario's settings… or the Mac)
                    let skip = s.findAll(NSButton.self, in: window.contentView ?? NSView()).first { $0.title == L(index == 0 ? "Начать" : "Пропустить") }
                    if index == 0 { skip?.performClick(nil) } else { skip?.performClick(nil) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { step(index + 1) }
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { wait(tries - 1) }
            }
            wait(50)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            step(0)
        }
    }

    /// `open` in the Terminal: the block goes into (a stand-in) ~/.zshrc and comes out cleanly.
    /// Run with WINEX_SHELL_HOME=<dir>.
    static func shell(_ s: Scenario) {
        do {
            try ShellIntegration.install()
            try ShellIntegration.install()  // twice: still one block
            s.note("  installed: \(ShellIntegration.isInstalled)  expect true")
            if ProcessInfo.processInfo.environment["WINEX_SHELL_REMOVE"] != nil {
                try ShellIntegration.uninstall()
                s.note("  removed: \(!ShellIntegration.isInstalled)  expect true")
            }
        } catch { s.note("  error: \(error)") }
        s.run([])
    }

    /// Fences on the desktop: one made from three icons (they move inside), rolled up (hidden),
    /// unrolled; snapping math; the desktop photographed (scripts/capture-window.sh fences).
    static func fences(_ s: Scenario) {
        let controller = DesktopController()
        controller.show()
        func mainView() -> DesktopView? {
            NSApp.windows.lazy.compactMap { $0.contentView as? DesktopView }.first { $0.window?.screen == NSScreen.screens.first }
        }
        // Snapping: 5 pt from another fence's right edge (+ gap) → clings to it
        let area = NSRect(x: 0, y: 30, width: 1500, height: 900)
        let other = NSRect(x: 100, y: 100, width: 300, height: 200)
        let (snapped, guides) = FenceSnap.snap(NSRect(x: 413, y: 104, width: 300, height: 200), edges: [.minX, .maxX, .minY, .maxY], area: area, others: [other])
        s.note("  snap: x \(Int(snapped.minX)) y \(Int(snapped.minY)), guides \(guides.count)  expect x 408 (400 + gap), y 100")
        let (resized, _) = FenceSnap.snap(NSRect(x: 100, y: 400, width: 295, height: 200), edges: [.maxX], area: area, others: [other])
        s.note("  resize: width \(Int(resized.width))  expect 300 (right edges lined up)")
        s.run([
            (2.0, "make a fence of three icons", {
                guard let view = mainView() else { s.note("  (no desktop)"); return }
                let names = ((try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? [])
                    .filter { !$0.hasPrefix(".") }.sorted().prefix(3)
                guard let id = view.debugMakeFence(at: NSPoint(x: 420, y: 160), members: Array(names)) else { s.note("  (no fence)"); return }
                view.needsDisplay = true
                view.displayIfNeeded()
                guard let fenceView = view.debugFenceView(id) else { s.note("  (no fence view)"); return }
                // The title being edited: typed, then a click elsewhere keeps it
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    if let field = fenceView.subviews.compactMap({ $0 as? NSTextField }).first {
                        let textY = field.frame.midY
                        field.stringValue = "Документы"
                        view.window?.makeFirstResponder(view)
                        s.note("  renamed by clicking away: \(view.layout.fences.last?.title ?? "?"), field centred at \(Int(textY))  expect Документы, 15")
                    } else { s.note("  (no rename field)") }
                }
                let inside = names.compactMap { view.debugCenter(of: $0) }.allSatisfy { fenceView.frame.contains($0) }
                s.note("  fence \(Int(fenceView.frame.width))×\(Int(fenceView.frame.height)); icons inside: \(inside)  expect true")
                if let window = view.window {
                    try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
                }
            }),
            (2.0, "select two icons outside: the hint", {
                guard let view = mainView() else { return }
                let names = ((try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? [])
                    .filter { !$0.hasPrefix(".") }.sorted().dropFirst(3).prefix(2)
                view.debugSelect(Array(names))
                if let window = view.window {
                    try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-1"), atomically: true, encoding: .utf8)
                }
            }),
            (2.0, "roll up", {
                guard let view = mainView(), let fence = view.layout.fences.last, let name = fence.members.first else { return }
                view.debugSelect([])
                let names = ((try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? [])
                    .filter { !$0.hasPrefix(".") && !fence.members.contains($0) }
                // One outside icon stored under the fence: shown beside it, and it must stay there
                if let under = names.first, let box = view.debugFenceView(fence.id)?.frame {
                    view.debugPlace(under, at: CGPoint(x: box.midX, y: box.midY))
                }
                let before = names.map { view.debugCenter(of: $0) }
                view.debugToggle(fence.id)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    s.note("  rolled up hides icons: \(view.debugIsHidden(name))  expect true")
                    s.note("  other icons stayed put: \(names.map { view.debugCenter(of: $0) } == before)  expect true")
                    if let window = view.window {
                        try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-2"), atomically: true, encoding: .utf8)
                    }
                }
            }),
            (2.5, "roll down", {
                guard let view = mainView(), let fence = view.layout.fences.last, let name = fence.members.first else { return }
                view.debugToggle(fence.id)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    s.note("  unrolled shows icons: \(!view.debugIsHidden(name))  expect true")
                }
            }),
            (1.0, "a zone too small for its icons scrolls smoothly", {
                guard let view = mainView(), let window = view.window, let fence = view.layout.fences.first(where: { !$0.members.isEmpty }) else { return }
                // Wide enough for two icons a row, tall enough for one and a half rows
                let frame = NSRect(x: fence.x, y: fence.y, width: 240, height: DesktopFence.titleHeight + view.debugCellHeight * 1.5)
                view.debugSetFenceFrame(fence.id, frame)
                view.displayIfNeeded()
                // The zone's scroll view moves (as a trackpad moves it): the icons follow
                let fenceView = view.debugFenceView(fence.id)
                fenceView?.debugScroll(to: 40)
                s.note("  scrolled: \(Int(view.debugScroll(fence.id))) pt  expect 40")
                s.note("    \(fenceView?.debugScrollState ?? "no fence view")")
                // Pulled past the top, as the rubber band does: the icons go along
                fenceView?.debugScroll(to: -30)
                s.note("  pulled past the top: \(Int(view.debugScroll(fence.id))) pt  expect -30")
                // Exactly as tall as its rows (what the snapping gives): nothing to scroll
                let rows = Int(ceil(Double(fence.members.count) / 2))
                let whole = NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: view.debugRowsHeight(rows))
                view.debugSetFenceFrame(fence.id, whole)
                view.displayIfNeeded()
                s.note("  sized to its \(rows) rows: can scroll \(Int(view.debugMaxScroll(fence.id))) pt, scroll view: \(fenceView?.debugScrollState.hasPrefix("no scroll view") == true ? "none" : "there")  expect 0, none")
                view.debugSetFenceFrame(fence.id, frame)
                view.displayIfNeeded()
                view.debugFenceView(fence.id)?.debugScroll(to: 0)
                view.displayIfNeeded()
                // A rubber band just under the zone: the icons cut off at its bottom aren't caught
                let zoneFrame = view.debugFenceView(fence.id)?.frame ?? .zero
                func mouse(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent? {
                    NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                }
                if let down = mouse(.leftMouseDown, NSPoint(x: zoneFrame.minX + 4, y: zoneFrame.maxY + 6)) { view.mouseDown(with: down) }
                if let drag = mouse(.leftMouseDragged, NSPoint(x: zoneFrame.maxX - 4, y: zoneFrame.maxY + 70)) { view.mouseDragged(with: drag) }
                let caught = view.debugSelectedNames.filter { fence.members.contains($0) }
                if let up = mouse(.leftMouseUp, NSPoint(x: zoneFrame.maxX - 4, y: zoneFrame.maxY + 70)) { view.mouseUp(with: up) }
                s.note("  rubber band under the zone caught its icons: \(caught)  expect []")
                try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-3"), atomically: true, encoding: .utf8)
            }),
            (1.0, "let go of a dragged icon: it glides to its place", {
                guard let view = mainView(), let name = ((try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? [])
                        .first(where: { name in !name.hasPrefix(".") && !view.layout.fences.contains { $0.members.contains(name) } && view.debugCenter(of: name) != nil }),
                      let spot = view.debugEmptySpot(NSSize(width: 200, height: 200)) else { return }
                // Let go between grid cells, with the grid on: it pulls the icon into a cell
                view.layout.alignToGrid = true
                s.note("  align to grid: \(view.layout.alignToGrid)")
                let drop = NSPoint(x: spot.midX + 17, y: spot.midY + 13)
                let origin = view.debugCenter(of: name)
                view.debugDrop(name, at: drop)
                guard let place = view.debugCenter(of: name), let origin else { return }
                func distance(_ a: CGPoint, _ b: CGPoint) -> Int { Int(hypot(a.x - b.x, a.y - b.y)) }
                // A moment later, on screen: near the drop point (not on its way from where it was)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                    guard let frames = view.debugTileFrames(name) else { return }
                    let shown = CGPoint(x: frames.shown.midX, y: frames.shown.midY)
                    let offset = CGPoint(x: frames.place.midX - place.x, y: frames.place.midY - place.y)
                    let shownCenter = CGPoint(x: shown.x - offset.x, y: shown.y - offset.y)
                    s.note("  after 0.03 s: \(distance(shownCenter, drop)) pt from the drop point, \(distance(shownCenter, origin)) from where it was (drop → place: \(distance(drop, place)))  expect small, large")
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    if let frames = view.debugTileFrames(name) {
                        s.note("  after 0.5 s: \(Int(hypot(frames.shown.minX - frames.place.minX, frames.shown.minY - frames.place.minY))) pt from its place  expect 0")
                    }
                }
            }),
            (1.0, "another icon size: the zones' icons spread out at once", {
                guard let view = mainView(), let fence = view.layout.fences.first(where: { $0.members.count >= 2 && !$0.collapsed }) else { s.note("  (no zone with 2 icons)"); return }
                let before = view.layout.iconSize
                let other: DesktopIconSize = before == .large ? .medium : .large
                view.debugSetIconSize(other)
                let a = view.debugCenter(of: fence.members[0]) ?? .zero, b = view.debugCenter(of: fence.members[1]) ?? .zero
                let apart = abs(b.x - a.x) > 1 ? abs(b.x - a.x) : abs(b.y - a.y)
                let cell = abs(b.x - a.x) > 1 ? view.debugFenceCellWidth : view.debugFenceCellHeight
                s.note("  \(other): icons in the zone \(Int(apart)) pt apart, a cell is \(Int(cell))  expect the same")
                view.debugSetIconSize(before)
            }),
            (1.0, "files dropped from another folder, not arrived yet: kept in the zone", {
                guard let view = mainView(), var fence = view.layout.fences.first else { return }
                let present = Set(((try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? []).filter { !$0.hasPrefix(".") })
                // Two files on their way, one that isn't (a leftover)
                view.layout.expect(["on its way 1.txt", "on its way 2.txt"])
                for name in ["on its way 1.txt", "on its way 2.txt", "never coming.txt"] {
                    view.layout.setPlace(DesktopLayout.Place(point: CGPoint(x: 0.5, y: 0.5), screenID: fence.screenID), for: name)
                    fence.members.append(name)
                }
                view.layout.setFence(fence)
                // The desktop is read again before they arrive (another monitor, the first file landing)
                view.layout.prune(keeping: present)
                let members = view.layout.fences.first { $0.id == fence.id }?.members ?? []
                s.note("  still in the zone: \(members.contains("on its way 1.txt") && members.contains("on its way 2.txt")), place kept: \(view.layout.place(for: "on its way 1.txt") != nil), the other dropped: \(!members.contains("never coming.txt"))  expect true, true, true")
                fence.members.removeAll { $0.hasPrefix("on its way") || $0 == "never coming.txt" }
                view.layout.setFence(fence)
            }),
            (1.0, "a zone dragged near a row of cells snaps right beside it", {
                guard let view = mainView(), let fence = view.layout.fences.first, let fenceView = view.debugFenceView(fence.id),
                      let name = ((try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? [])
                        .first(where: { n in !n.hasPrefix(".") && !view.layout.fences.contains { $0.members.contains(n) } && view.debugCenter(of: n) != nil }),
                      let probeCell = view.debugCellBelow(NSRect(x: 600, y: 300, width: 300, height: 0)) else { return }
                // The zone's bottom 6 pt into the icon of the cell below it
                let cellIconTop = probeCell.y - view.layout.iconSize.iconSide / 2
                var rect = fenceView.frame
                rect.origin = NSPoint(x: probeCell.x - rect.width / 2, y: cellIconTop + 6 - rect.height)
                let snapped = fenceView.snap?(rect, [.minX, .maxX, .minY, .maxY]).0 ?? rect
                view.debugSetFenceFrame(fence.id, snapped)
                // An icon put in that cell: stays there (the zone doesn't take the cell)
                view.debugPlace(name, at: probeCell)
                let at = view.debugCenter(of: name) ?? .zero
                s.note("  zone bottom moved up \(Int(rect.maxY - snapped.maxY)) pt; the cell under it is free: \(abs(at.x - probeCell.x) < 1 && abs(at.y - probeCell.y) < 1)  expect a few pt, true")
            }),
            (1.0, "zones on the icon grid, and off it again", {
                guard let view = mainView() else { return }
                FenceStyle.onGrid = true
                view.displayIfNeeded()
                let ids = view.layout.fences.filter { !$0.collapsed }.map(\.id)
                s.note("  on the grid: \(ids.filter(view.debugFenceOnGrid).count) of \(ids.count)  expect all")
                let stored = view.layout.fences.map(\.frame)
                FenceStyle.onGrid = false
                view.displayIfNeeded()
                let shown = view.layout.fences.compactMap { view.debugFenceFrames[$0.id] }
                s.note("  off: shown where stored: \(zip(stored, shown).allSatisfy { abs($0.minX - $1.minX) < 1 && abs($0.minY - $1.minY) < 1 })  expect true")
                FenceStyle.onGrid = true
            }),
            (1.0, "an icon dragged out of a zone onto the desktop", {
                guard let view = mainView(), let fence = view.layout.fences.first(where: { !$0.members.isEmpty }),
                      let name = fence.members.first, let spot = view.debugEmptySpot(NSSize(width: 200, height: 200)) else { s.note("  (no zone with icons)"); return }
                view.debugDrop(name, at: NSPoint(x: spot.midX, y: spot.midY))
                view.displayIfNeeded()
                s.note("  out of the zone: \(!(view.layout.fences.first { $0.id == fence.id }?.members.contains(name) ?? true)), shown: \(view.debugIconShown(name))  expect true, true")
            }),
            (1.0, "an icon put on another's place stays where it went", {
                guard let view = mainView() else { return }
                // Two loose icons (not in a zone): the later one alphabetically gives way
                let loose = ((try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? [])
                    .filter { name in !name.hasPrefix(".") && !view.layout.fences.contains { $0.members.contains(name) } && view.debugCenter(of: name) != nil }
                    .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                guard loose.count >= 2, let spot = view.debugCenter(of: loose[0]), let free = view.debugEmptySpot(NSSize(width: 120, height: 120)) else {
                    s.note("  (not enough icons: \(loose.count), first at \(loose.first.flatMap { view.debugCenter(of: $0) }.map { "\($0)" } ?? "nil"), free spot: \(view.debugEmptySpot(NSSize(width: 120, height: 120)) != nil))")
                    return
                }
                let other = loose[loose.count - 1]
                view.debugPlace(other, at: spot)
                func distance(_ a: CGPoint?, _ b: CGPoint?) -> Int {
                    guard let a, let b else { return -1 }
                    return Int(hypot(a.x - b.x, a.y - b.y))
                }
                // One of the two stays on the spot, the other gives way
                let (stayer, mover) = distance(view.debugCenter(of: other), spot) < 5 ? (other, loose[0]) : (loose[0], other)
                let shown = view.debugCenter(of: mover)
                // The one on the spot leaves (as if deleted): the spot frees up
                view.debugPlace(stayer, at: NSPoint(x: free.midX, y: free.midY))
                let after = view.debugCenter(of: mover)
                s.note("  gave way: \(distance(shown, spot)) pt from the taken spot; after the spot freed: moved \(distance(shown, after)) pt  expect > 0, 0")
            }),
            (1.0, "select an empty area: «Создать зону здесь»", {
                guard let view = mainView(), let window = view.window, let spot = view.debugEmptySpot(NSSize(width: 260, height: 170)) else { s.note("  (no empty spot)"); return }
                // A real drag: down, dragged, up (in view coordinates → window)
                func event(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent? {
                    NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                }
                let start = NSPoint(x: spot.minX + 10, y: spot.minY + 10), end = NSPoint(x: spot.maxX - 10, y: spot.maxY - 10)
                if let down = event(.leftMouseDown, start) { view.mouseDown(with: down) }
                if let drag = event(.leftMouseDragged, end) { view.mouseDragged(with: drag) }
                if let up = event(.leftMouseUp, end) { view.mouseUp(with: up) }
                view.layoutSubtreeIfNeeded()
                view.displayIfNeeded()
                let before = view.layout.fences.count
                s.note("  hint: «\(view.debugHintTitle)»  expect «\(L("Пустая зона на месте выделенной области"))»")
                try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-4"), atomically: true, encoding: .utf8)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    view.debugClickHint()
                    s.note("  zones: \(before) → \(view.layout.fences.count), new one empty: \(view.layout.fences.last?.members.isEmpty == true)  expect +1, true")
                }
            }),
            (1.5, "style: square red corners", {
                FenceStyle.cornerRadius = 0
                FenceStyle.color = "#8B2E2E"
                FenceStyle.opacity = 0.8
                if let view = mainView(), let fence = view.layout.fences.last {
                    view.debugSetColor(fence.id, "#1C3D6E")
                    s.note("  own colour on screen: \(view.debugFenceView(fence.id)?.fence.color ?? "-")  expect #1C3D6E")
                }
                if let window = mainView()?.window {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-5"), atomically: true, encoding: .utf8)
                    }
                }
            }),
            (2.5, "done", { controller.hide() }),
        ])
    }

    /// A folder portal on the desktop (a sandbox folder), then quick-hide by double-click and back.
    static func portal(_ s: Scenario) {
        let folder = s.makeFiles(["Отчёт.txt", "План.md", "Бюджет.csv"], in: "Портал")
        try? FileManager.default.createDirectory(at: folder.appendingPathComponent("Вложенная"), withIntermediateDirectories: true)
        let controller = DesktopController()
        controller.show()
        func mainView() -> DesktopView? {
            NSApp.windows.lazy.compactMap { $0.contentView as? DesktopView }.first { $0.window?.screen == NSScreen.screens.first }
        }
        s.run([
            (2.0, "portal", {
                guard let view = mainView(), let id = view.debugMakePortal(folder, at: NSPoint(x: 420, y: 160)) else { s.note("  (no desktop)"); return }
                view.needsDisplay = true
                view.displayIfNeeded()
                let portal = view.debugFenceView(id)?.portalView
                s.note("  portal view: \(portal != nil)  expect true")
                if let window = view.window {
                    try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
                }
            }),
            (1.5, "items read", {
                guard let view = mainView(), let fence = view.layout.fences.last else { return }
                s.note("  items in the portal: \(view.debugFenceView(fence.id)?.portalView?.itemCount ?? -1)  expect 4")
                try? "внутри".write(to: folder.appendingPathComponent("Вложенная/файл.txt"), atomically: true, encoding: .utf8)
                view.debugFenceView(fence.id)?.portalView?.show(folder.appendingPathComponent("Вложенная"))
            }),
            (1.0, "inside a subfolder", {
                guard let view = mainView(), let fence = view.layout.fences.last, let portal = view.debugFenceView(fence.id)?.portalView else { return }
                s.note("  in \(portal.currentFolder.lastPathComponent), \(portal.itemCount) item(s), can go up: \(portal.canGoUp)  expect Вложенная, 1, true")
                if let window = view.window {
                    try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-1"), atomically: true, encoding: .utf8)
                }
                portal.show(URL(fileURLWithPath: "/tmp"))  // outside the portal: refused (opens a window instead)
                s.note("  outside stays inside: \(portal.currentFolder.lastPathComponent)  expect Вложенная")
                AppDelegate.shared.windowControllers.last?.window?.close()
            }),
            (2.0, "go up", {
                guard let view = mainView(), let fence = view.layout.fences.last else { return }
                view.debugFenceView(fence.id)?.portalView?.goUp()
                if let window = view.window {
                    try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-2"), atomically: true, encoding: .utf8)
                }
            }),
            (2.0, "back up", {
                guard let view = mainView(), let fence = view.layout.fences.last, let portal = view.debugFenceView(fence.id)?.portalView else { return }
                s.note("  back in \(portal.currentFolder.lastPathComponent), can go up: \(portal.canGoUp)  expect Портал, false")
                if let image = controller.previewImage(), let tiff = image.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: s.output.appendingPathComponent("preview.png"))
                    s.note("  preview \(Int(image.size.width))×\(Int(image.size.height))")
                }
                // Snapshots: take, change, restore
                DesktopSnapshots.take(automatic: false)
                let before = view.layout.fences.count
                view.layout.fences = []
                if let snapshot = DesktopSnapshots.all.last { DesktopSnapshots.restore(snapshot, saveCurrent: true) }
                controller.reloadLayout()  // (the app's own desktop is reloaded by the restore; this one is the scenario's)
                s.note("  snapshots: \(DesktopSnapshots.all.count), fences after restore: \(mainView()?.layout.fences.count ?? -1)  expect 2, \(before)")
                // Restoring without saving: no new snapshot
                if let snapshot = DesktopSnapshots.all.last { DesktopSnapshots.restore(snapshot, saveCurrent: false) }
                s.note("  after restoring without saving: \(DesktopSnapshots.all.count)  expect 2")
                // One with a picture, then Settings ▸ Снимки shows them
                DesktopSnapshots.take(automatic: false, preview: controller.previewImage())
                controller.reloadLayout()
                AppDelegate.shared.showSettings(tab: .fences)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    if let window = NSApp.windows.first(where: { $0.contentViewController is NSTabViewController }) {
                        try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-3"), atomically: true, encoding: .utf8)
                    }
                }
            }),
            (2.0, "close settings", { NSApp.windows.first(where: { $0.contentViewController is NSTabViewController })?.close() }),
            (1.0, "quick-hide", {
                guard let view = mainView() else { return }
                try? FileManager.default.removeItem(at: DesktopSnapshots.folder)
                view.setQuickHidden(true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    let fence = view.layout.fences.last.flatMap { view.debugFenceView($0.id) }
                    s.note("  hidden: \(view.quickHidden), fence alpha \(fence?.alphaValue ?? -1)  expect true, 0")
                    view.setQuickHidden(false)
                }
            }),
            (1.2, "back", {
                guard let view = mainView() else { return }
                let fence = view.layout.fences.last.flatMap { view.debugFenceView($0.id) }
                s.note("  shown: \(!view.quickHidden), fence alpha \(fence?.alphaValue ?? -1)  expect true, 1")
                controller.hide()
            }),
        ])
    }

    /// A drag that isn't one: its pasteboard carries files or a sidebar favourite.
    final class FakeDrag: NSObject, NSDraggingInfo {
        let draggingPasteboard = NSPasteboard.withUniqueName()
        @MainActor init(urls: [URL] = [], favorite: String? = nil) {
            super.init()
            if let favorite {
                let item = NSPasteboardItem()
                item.setString(favorite, forType: .init("dev.winex.sidebar-favorite"))
                draggingPasteboard.writeObjects([item])
            } else {
                draggingPasteboard.writeObjects(urls.map { $0 as NSURL })
            }
        }
        var draggingDestinationWindow: NSWindow? { nil }
        var draggingSourceOperationMask: NSDragOperation { [.copy, .move, .link, .generic] }
        var location = NSPoint.zero
        var source: AnyObject?
        var draggingLocation: NSPoint { location }
        var draggedImageLocation: NSPoint { .zero }
        var draggedImage: NSImage? { nil }
        var draggingSource: Any? { source }
        var draggingSequenceNumber: Int { 1 }
        func slideDraggedImage(to screenPoint: NSPoint) {}
        var draggingFormation: NSDraggingFormation = .default
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass],
                                    searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
                                    using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
        var springLoadingHighlight: NSSpringLoadingHighlight { .none }
        func resetSpringLoading() {}
    }

    /// A folder's menu, a file's twice, the folder's again: is «Импортировать с iPhone» in the
    /// folder's both times (a device must be near).
    static func importMenu(_ s: Scenario) {
        let base = s.makeFiles(["a.txt"])
        s.window?.navigate(to: base)
        s.setViewMode(.details)
        NSApp.activate(ignoringOtherApps: true)
        s.window?.window?.makeKeyAndOrderFront(nil)
        @MainActor func open(_ round: Int, onFile: Bool) {
            guard let table = s.table, let menu = table.menu, let window = table.window else { s.note("  (no table)"); return s.run([]) }
            if !onFile { table.deselectAll(nil) }
            let y = onFile ? table.rect(ofRow: 0).midY : table.bounds.maxY - 20
            let point = table.convert(NSPoint(x: onFile ? 80 : 300, y: y), to: nil)
            guard let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            let look = Timer(timeInterval: 0.8, repeats: false) { _ in
                MainActor.assumeIsolated {
                    let row = menu.items.first { $0.identifier == DeviceImport.rowIdentifier }
                    s.note("  round \(round) \(onFile ? "file" : "folder"): import row \(row.map { $0.isHidden ? "hidden" : "shown, \($0.submenu?.items.count ?? 0) entries" } ?? "absent"); last items: \(menu.items.suffix(4).map(\.title))")
                    menu.cancelTracking()
                }
            }
            RunLoop.main.add(look, forMode: .common)
            // (As a real right-click: the table notes the clicked row)
            NSMenu.popUpContextMenu(table.menu(for: event) ?? menu, with: event, for: table)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                if round < 4 { open(round + 1, onFile: round == 1 || round == 2) } else { s.run([]) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { open(1, onFile: false) }
    }

    /// Opens a file's context menu and hands its window to scripts/capture-window.sh contextmenu.
    static func contextMenu(_ s: Scenario) {
        let base = s.makeFiles(["отчёт.docx", "заметки.txt"])
        s.window?.navigate(to: base)
        s.setViewMode(.details)
        NSApp.activate(ignoringOtherApps: true)
        s.window?.window?.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            guard let table = s.table, let menu = table.menu, let window = table.window else { s.note("  (no table)"); s.run([]); return }
            s.select("отчёт.docx")
            let row = table.selectedRow
            let point = table.convert(NSPoint(x: 80, y: table.rect(ofRow: max(row, 0)).midY), to: nil)
            guard let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            // While the menu tracks, timers in the common modes still fire: find the menu's window,
            // let the script photograph it, then close the menu
            let find = Timer(timeInterval: 0.6, repeats: false) { _ in
                let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
                // The context menu itself: menu level, the tallest (a submenu may be open beside it)
                let mine = list.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == getpid() && ($0[kCGWindowLayer as String] as? Int ?? 0) == 101 }
                func height(_ info: [String: Any]) -> CGFloat {
                    (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }?.height ?? 0
                }
                if let number = mine.max(by: { height($0) < height($1) })?[kCGWindowNumber as String] as? Int {
                    try? "\(number)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
                }
                s.note("  menu items: \(menu.items.filter { !$0.isSeparatorItem }.map { $0.view != nil ? "[row]" : $0.title + ($0.image == nil ? "" : "🖼") }.prefix(9))")
                let close = Timer(timeInterval: 0.2, repeats: true) { timer in
                    if FileManager.default.fileExists(atPath: s.output.appendingPathComponent("shot-0").path) {
                        timer.invalidate()
                        menu.cancelTracking()
                    }
                }
                RunLoop.main.add(close, forMode: .common)
            }
            RunLoop.main.add(find, forMode: .common)
            // WINEX_MENU_TEST=N: highlight the N-th item with the keyboard (↓ × N) for the picture
            if let downs = Int(ProcessInfo.processInfo.environment["WINEX_MENU_TEST"] ?? ""), downs > 0 {
                let highlight = Timer(timeInterval: 0.3, repeats: false) { _ in
                    let arrow = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!))
                    for _ in 0..<downs {
                        if let down = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: 0, context: nil, characters: arrow, charactersIgnoringModifiers: arrow,
                                                       isARepeat: false, keyCode: 125) {
                            NSApp.postEvent(down, atStart: false)
                        }
                    }
                }
                RunLoop.main.add(highlight, forMode: .common)
            }
            // A real right-click on the row (the table records it as the clicked row)
            table.rightMouseDown(with: event)
            s.run([])
        }
    }

    /// A folder's context menu open, a file right-clicked: the menu that comes is the file's (it
    /// was the folder's background menu — the first menu's closing forgot the new click). The
    /// menu calls are made in the order AppKit makes them, with the first close's queued work
    /// running before the second menu is filled.
    static func contextMenuSwitch(_ s: Scenario) {
        let base = s.makeFiles(["папка/", "запись.mov"])
        s.window?.navigate(to: base)
        s.setViewMode(.mediumIcons)
        s.run([
            (1.0, "folder's menu, then the file right-clicked with it open", {
                guard let grid = s.grid, let window = grid.window, let menu = grid.menu, let delegate = menu.delegate else { return s.note("  (no grid)") }
                func event(on name: String) -> NSEvent? {
                    let urls = (0..<grid.count).compactMap { (grid.item(at: grid.groups.indexPath(for: $0)) as? FileGridItem)?.textField?.stringValue }
                    guard let index = urls.firstIndex(of: name),
                          let frame = grid.layoutAttributesForItem(at: grid.groups.indexPath(for: index))?.frame else { return nil }
                    return NSEvent.mouseEvent(with: .rightMouseDown, location: grid.convert(NSPoint(x: frame.midX, y: frame.minY + 30), to: nil),
                                              modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                              context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                }
                // (Titles carry the icon and spacing: "￼￼   Открыть\t⌘↓")
                func has(_ title: String) -> Bool { menu.items.contains { $0.title.contains(L(title)) } }
                guard let onFolder = event(on: "папка"), let onFile = event(on: "запись.mov") else { return s.note("  (items not found)") }
                _ = grid.menu(for: onFolder)
                delegate.menuNeedsUpdate?(menu)
                s.note("  folder's menu: «Открыть в новой вкладке»: \(has("Открыть в новой вкладке"))  expect true")
                delegate.menuDidClose?(menu)
                _ = grid.menu(for: onFile)
                DispatchQueue.main.async {
                    delegate.menuNeedsUpdate?(menu)
                    s.note("  file's menu: «Новая папка»: \(has("Новая папка"))  expect false; «Открыть с помощью»: \(has("Открыть с помощью"))  expect true")
                    s.note("  selected: \(s.selectedNames)  expect [запись.mov]")
                    delegate.menuDidClose?(menu)
                }
            }),
            (0.5, "done", {}),
        ])
    }

    /// A big archive: double-click opens it as a folder; set to extract, double-click shows the
    /// extraction window with its percentage (scripts/capture-window.sh unzip).
    static func unzip(_ s: Scenario) {
        let source = s.makeFiles([], in: "big")
        let chunk = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        for i in 1...1500 { FileManager.default.createFile(atPath: source.appendingPathComponent("file-\(i).bin").path, contents: chunk) }
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        zip.arguments = ["-c", "-k", "--keepParent", source.path, s.sandbox.appendingPathComponent("big.zip").path]
        try? zip.run()
        zip.waitUntilExit()
        try? FileManager.default.removeItem(at: source)
        s.note("  archive: \(s.files())")
        // Double-click opens it as a folder (the listing of 1500 files read in the background);
        // with Settings ▸ Основные set to extract, double-click extracts it with its progress window
        let savedDoubleClick = Settings.archiveDoubleClick
        Settings.archiveDoubleClick = .openAsFolder
        s.window?.navigate(to: s.sandbox)
        s.setViewMode(.details)
        func openZip() {
            s.select("big.zip")
            s.send("openSelected:")
        }
        func shownAsFolder(_ tries: Int) {
            if ArchivePlace(url: s.window?.selectedTab.url ?? s.sandbox) != nil, s.names() == ["big"] {
                s.note("  double-click: opened as a folder: \(s.names()), tabs \(s.window?.tabs.count ?? 0)  expect [big], 1")
                s.select("big")
                s.send("openSelected:")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    MainActor.assumeIsolated {
                        s.note("  big/: \(s.table?.numberOfRows ?? 0) items  expect 1500")
                        s.window?.navigate(to: s.sandbox)
                        Settings.archiveDoubleClick = .extract
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { MainActor.assumeIsolated { openZip(); wait(60) } }
                    }
                }
                return
            }
            guard tries > 0 else { s.note("  !! not opened as a folder: \(s.names())"); Settings.archiveDoubleClick = savedDoubleClick; s.run([]); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { MainActor.assumeIsolated { shownAsFolder(tries - 1) } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { MainActor.assumeIsolated { openZip(); shownAsFolder(100) } }
        func finish() {
            Settings.archiveDoubleClick = savedDoubleClick
            s.note("  extracted: \(s.files())  expect big, big.zip")
            s.run([])
        }
        func wait(_ tries: Int) {
            if let window = NSApp.windows.first(where: { $0.isVisible && ($0.title.contains("%") || $0.title.contains("Подготовка")) }) {
                s.note("  window: \(window.title)")
                try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) { MainActor.assumeIsolated { finish() } }   // lets the extraction finish
                return
            }
            guard tries > 0 else { s.note("  (no progress window — too fast?)"); finish(); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { MainActor.assumeIsolated { wait(tries - 1) } }
        }
    }

    /// ⌘C then ⌘V as real key presses (through the window, like the keyboard), in the table and
    /// in the icon view, before and after a context menu was built.
    static func pasteKeys(_ s: Scenario) {
        let base = s.makeFiles(["a.txt"])
        s.window?.navigate(to: base)
        func press(_ key: String, _ code: UInt16) { s.key(key, code: code, modifiers: .command) }
        s.run([
            (0.6, "table: ⌘C ⌘V", { s.setViewMode(.details); s.select("a.txt"); press("c", 8); press("v", 9) }),
            (1.0, "result", { s.note("  \(s.files())  expect a - копия.txt") }),
            (0.2, "open and close the context menu, then ⌘V", {
                if let table = s.table, let menu = table.menu { menu.delegate?.menuNeedsUpdate?(menu) }
                s.select("a.txt"); press("c", 8); press("v", 9)
            }),
            (1.0, "result", { s.note("  \(s.files())  expect a - копия (2).txt") }),
            (0.2, "icons: ⌘C ⌘V", {
                s.setViewMode(.mediumIcons)
                s.select("a.txt")
                let responder = s.window?.window?.firstResponder
                let pasteTarget = NSApp.target(forAction: #selector(NSText.paste(_:)))
                s.note("  first responder: \(responder.map { "\(type(of: $0))" } ?? "-"), paste goes to: \(pasteTarget.map { "\(type(of: $0))" } ?? "-"), selected: \(s.selectedNames)")
                press("c", 8)
                s.note("  clipboard after ⌘C: \(NSPasteboard.general.readObjects(forClasses: [NSURL.self]) as? [URL] ?? [])")
                press("v", 9)
            }),
            (1.0, "result", { s.note("  \(s.files())  expect a third copy") }),
            (0.2, "icons: ⌘V through the main menu directly", {
                s.select("a.txt")
                s.key("v", code: 9, modifiers: .command, viaMenu: true)
            }),
            (1.0, "result", { s.note("  \(s.files())  (main menu path)") }),
            (0.2, "focus in the sidebar (after a click there), then ⌘V", {
                if let outline = s.find(NSOutlineView.self, in: s.window?.window?.contentView) { s.window?.window?.makeFirstResponder(outline) }
                s.note("  paste goes to: \(NSApp.target(forAction: #selector(NSText.paste(_:))).map { "\(type(of: $0))" } ?? "nobody")")
                press("v", 9)
            }),
            (1.0, "result", { s.note("  \(s.files())  expect one more copy") }),
            (0.2, "who swallows ⌘V in the window?", {
                guard let window = s.window?.window,
                      let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
                                                   context: nil, characters: "v", charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9) else { return }
                @MainActor func walk(_ view: NSView, _ depth: Int) {
                    for sub in view.subviews where !sub.isHiddenOrHasHiddenAncestor {
                        if sub.performKeyEquivalent(with: event) { s.note("  handled by \(type(of: sub)) (depth \(depth))"); return }
                        walk(sub, depth + 1)
                    }
                }
                if let content = window.contentView { walk(content, 0) }
            }),
            (1.0, "result", { s.note("  \(s.files())") }),
        ])
    }

    /// A window to photograph (scripts/capture-window.sh look): two tabs, some files, the icon view.
    static func look(_ s: Scenario) {
        let base = s.makeFiles(["Документы/", "Проекты/", "отчёт.pdf", "заметки.txt", "фото.png", "таблица.xlsx", "xiaomi vacuum 5 pro token.rtf"])
        s.window?.navigate(to: base)
        s.window?.addTab(url: FileManager.default.homeDirectoryForCurrentUser, select: false)
        s.window?.window?.setFrame(NSRect(x: 200, y: 200, width: 1000, height: 620), display: true)
        NSApp.activate(ignoringOtherApps: true)
        s.window?.window?.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard let window = s.window?.window else { s.run([]); return }
            s.note("  view: \(ViewMode.saved.title)")
            let sidebar = s.find(NSOutlineView.self, in: window.contentView)?.enclosingScrollView?.superview
            s.note("  sidebar width: \(Int(sidebar?.frame.width ?? -1))  expect 200")
            // Finder-style selection: a folder and a long name
            if let grid = s.grid {
                let names = (0..<grid.count).map { (grid.item(at: IndexPath(item: $0, section: 0)) as? FileGridItem)?.textField?.stringValue ?? "" }
                let picked = IndexSet(names.indices.filter { names[$0] == "Проекты" || names[$0].hasPrefix("xiaomi") })
                grid.setSelection(picked, anchor: picked.first ?? 0)
                window.makeFirstResponder(grid)
                if ProcessInfo.processInfo.environment["WINEX_MENU_TEST"] == "rename" {
                    let one = IndexSet(names.indices.filter { names[$0] == "таблица.xlsx" })
                    grid.setSelection(one, anchor: one.first ?? 0)
                    s.send("renameSelected:")
                }
            }
            try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-0"), atomically: true, encoding: .utf8)
            @MainActor func wait(_ tries: Int) {
                if FileManager.default.fileExists(atPath: s.output.appendingPathComponent("shot-0").path) || tries == 0 { s.run([]); return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { MainActor.assumeIsolated { wait(tries - 1) } }
            }
            wait(50)
        }
    }

    /// Run by scripts/check-self-update.sh on a copy of the app: updates itself from a local feed.
    static func selfUpdate(_ s: Scenario) {
        s.note("  running \(Updater.shared.currentVersion) from \(Bundle.main.bundlePath)")
        // A second window with two tabs: both must come back after the update
        let second = AppDelegate.shared.openWindow(with: [ExplorerTab(url: s.sandbox), ExplorerTab(url: FileManager.default.temporaryDirectory)])
        second.selectTab(at: 1)
        second.window?.miniaturize(nil)
        AppDelegate.shared.showSettings(tab: .updates)
        s.note("  windows before: \(AppDelegate.shared.windowControllers.map { $0.tabs.count }), the 2-tab one minimized, Settings open")
        Updater.shared.check(userInitiated: true)
        // The update quits this process; if it doesn't within 20 s, say so
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { s.note("  (still running — no update happened)"); s.run([]) }
    }

    /// Updated by a version that left no word (before 0.9.22): the version alone tells it was.
    static func quietUpdate(_ s: Scenario) {
        AppDefaults.store.set("0.0.1", forKey: "lastRunVersion")  // (scenario builds are 0.3.0)
        let updated = Updater.shared.tellWhatsNewIfUpdated()
        s.note("  updated: \(updated)  expect true")
        s.note("  again: \(Updater.shared.tellWhatsNewIfUpdated())  expect false (told once)")
        func card() -> String { UpdatePopup.shared.debugText }
        func barLeft() -> String {
            let fill = UpdatePopup.shared.debugBar?.sublayers?.first
            return String(format: "%.2f", (fill?.presentation()?.value(forKeyPath: "transform.scale.x") as? Double) ?? -1)
        }
        s.run([
            (0.5, "told", { s.note("  \(Updater.shared.debugUpdateNotice ?? "nothing")  expect «обновлён до версии», «Была версия 0.0.1»") }),
            (0.6, "the card in the corner", {
                s.note("  card: «\(card())»  expect «WinEx обновлён до версии 0.3.0»")
                if let frame = UpdatePopup.shared.debugPanel?.frame, let screen = NSScreen.main?.visibleFrame {
                    s.note("  corner: right gap \(Int(screen.maxX - frame.maxX)), bottom gap \(Int(frame.minY - screen.minY))  expect 16, 16")
                }
                s.note("  bar left: \(barLeft())  expect a little under 1")
                picture(s, UpdatePopup.shared.debugPanel?.contentView, "update-card")
            }),
            (1.4, "the mouse comes over the card (2 s on)", {
                let owner = UpdatePopup.shared.debugPanel?.contentView?.trackingAreas.first?.owner as? NSObject
                s.note("  tracking area's owner answers mouseEntered: \(owner?.responds(to: NSSelectorFromString("mouseEntered:")) == true), mouseExited: \(owner?.responds(to: NSSelectorFromString("mouseExited:")) == true)  expect true, true")
                UpdatePopup.shared.mouseEntered(with: nil)
                s.note("  bar left: \(barLeft())  expect about 0.6")
            }),
            (2.0, "4 s on, the mouse still over it", { s.note("  bar left: \(barLeft())  expect the same, about 0.6") }),
            (2.0, "6 s on, the mouse still over it", {
                s.note("  card: «\(card())»  bar left: \(barLeft())  expect still there, about 0.6")
                UpdatePopup.shared.mouseExited(with: nil)
            }),
            (1.5, "the mouse gone 1.5 s", { s.note("  card: «\(card())»  bar left: \(barLeft())  expect still there, about 0.3") }),
            (2.0, "the mouse gone 3.5 s", { s.note("  card: «\(card())»  expect empty (closed by itself)") }),
            (0.2, "no version written down, but WinEx ran before (an update from before 0.9.22)", {
                AppDefaults.store.removeObject(forKey: "lastRunVersion")
                AppDefaults.store.set(false, forKey: "running")
                s.note("  updated: \(Updater.shared.tellWhatsNewIfUpdated())  expect true")
            }),
            (0.5, "told", { s.note("  \(Updater.shared.debugUpdateNotice ?? "nothing")  expect «обновлён до версии», no version before") }),
            (0.2, "never ran: the first launch", {
                AppDefaults.store.removeObject(forKey: "lastRunVersion")
                AppDefaults.store.removeObject(forKey: "running")
                s.note("  updated: \(Updater.shared.tellWhatsNewIfUpdated())  expect false")
            }),
        ])
    }

    /// Back from an update whose version before (0.9.23) asked for Settings too: not opened; back
    /// from a new language with Settings asked for: opened.
    static func settingsAfterUpdate(_ s: Scenario) {
        func settingsShown() -> Bool { NSApp.windows.contains { $0.isVisible && $0.contentViewController is NSTabViewController } }
        AppDefaults.store.set(["windows": [], "settings": true] as [String: Any], forKey: "restartSession")
        AppDefaults.store.set(["from": "0.9.23", "to": Updater.shared.currentVersion, "notes": ""], forKey: "justUpdated")
        _ = AppDelegate.shared.restoreSession()
        s.note("  after an update: Settings \(settingsShown())  expect false")
        AppDefaults.store.removeObject(forKey: "justUpdated")
        AppDefaults.store.set(["windows": [], "settings": true] as [String: Any], forKey: "restartSession")
        _ = AppDelegate.shared.restoreSession()
        s.note("  after a new language: Settings \(settingsShown())  expect true")
        s.run([])
    }

    /// The relaunched copy after "selfupdate": reports its version and quits.
    static func updated(_ s: Scenario) {
        s.note("  after the update: \(Updater.shared.currentVersion) from \(Bundle.main.bundlePath)")
        s.run([
            (1.0, "back", {
                s.note("  windows after: \(AppDelegate.shared.windowControllers.map { $0.tabs.count })  expect as before")
                s.note("  minimized: \(AppDelegate.shared.windowControllers.map { $0.window?.isMiniaturized == true })  expect the 2-tab one")
                s.note("  Settings open: \(NSApp.windows.contains { $0.isVisible && $0.contentViewController is NSTabViewController })  expect false")
                s.note("  told: \(Updater.shared.debugUpdateNotice ?? "nothing")  expect «обновлён до версии 99.0.0»")
            }),
        ])
    }

    /// Opens Settings and shows each tab in turn, waiting for an outside `screencapture -l` of the
    /// window (writes <out>/tab-N with the window number, waits for <out>/shot-N).
    static func settingsTabs(_ s: Scenario) {
        AppDelegate.shared.showSettings(nil)
        if let only = ProcessInfo.processInfo.environment["WINEX_SETTINGS_TAB"].flatMap(Int.init),
           let tab = SettingsWindowController.Tab(rawValue: only) { AppDelegate.shared.showSettings(tab: tab) }
        func tabs() -> NSTabViewController? { NSApp.windows.first { $0.title.hasPrefix("Настройки") || $0.contentViewController is NSTabViewController }?.contentViewController as? NSTabViewController }
        @MainActor func step(_ index: Int) {
            guard let tabs = tabs(), let window = tabs.view.window else { s.note("  (no settings window)"); s.run([]); return }
            guard index < tabs.tabViewItems.count else { window.close(); s.run([]); return }
            tabs.selectedTabViewItemIndex = index
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                s.note("  \(tabs.tabViewItems[index].label): \(Int(window.frame.width))×\(Int(window.frame.height))")
                try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-\(index)"), atomically: true, encoding: .utf8)
                @MainActor func wait(_ tries: Int) {
                    if FileManager.default.fileExists(atPath: s.output.appendingPathComponent("shot-\(index)").path) || tries == 0 { step(index + 1); return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { wait(tries - 1) }
                }
                wait(50)
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { step(0) }
    }

    /// Settings ▸ Клавиатура: a click anywhere on a column picks that mode, the other column lights
    /// up under the mouse. Pictures of each state.
    static func keysColumns(_ s: Scenario) {
        Settings.windowsKeys = false
        AppDelegate.shared.showSettings(tab: .keyboard)
        func find(_ view: NSView?) -> KeyboardModesView? {
            guard let view else { return nil }
            if let table = view as? KeyboardModesView { return table }
            return view.subviews.lazy.compactMap(find).first
        }
        func window() -> NSWindow? { NSApp.windows.first { find($0.contentView) != nil } }
        /// Taken from outside by scripts/capture-window.sh (shot-0…3: finder, hover windows, windows, hover finder).
        var shots = 0
        func picture() {
            guard let window = window() else { return }
            try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-\(shots)"), atomically: true, encoding: .utf8)
            shots += 1
        }
        /// A point in the column's middle, a third down (on the keys, not between rows).
        func point(_ fraction: CGFloat) -> NSPoint? {
            guard let table = find(window()?.contentView) else { return nil }
            return table.convert(NSPoint(x: table.bounds.width * fraction, y: table.bounds.height * 0.6), to: nil)
        }
        func send(_ type: NSEvent.EventType, _ fraction: CGFloat) {
            guard let window = window(), let at = point(fraction),
                  let event = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            else { return s.note("  (no table)") }
            if type == .mouseMoved, let table = find(window.contentView) { table.mouseMoved(with: event) } else { window.sendEvent(event) }
        }
        s.run([
            (1.0, "finder mode", { picture(); s.note("  windowsKeys=\(Settings.windowsKeys)") }),
            (0.3, "hover windows column", { send(.mouseMoved, 0.88) }),
            (0.4, "picture", { picture() }),
            (1.0, "click windows column (on a key)", { send(.leftMouseDown, 0.88); send(.leftMouseUp, 0.88) }),
            (0.5, "after click", { picture(); s.note("  windowsKeys=\(Settings.windowsKeys) (expect true)") }),
            (1.0, "hover finder column", { send(.mouseMoved, 0.62) }),
            (0.4, "picture", { picture() }),
            (1.0, "click finder column", { send(.leftMouseDown, 0.62); send(.leftMouseUp, 0.62) }),
            (0.5, "after click", { s.note("  windowsKeys=\(Settings.windowsKeys) (expect false)") }),
            (1.0, "click action label (outside columns)", { send(.leftMouseDown, 0.15); send(.leftMouseUp, 0.15) }),
            (0.3, "after", { s.note("  windowsKeys=\(Settings.windowsKeys) (expect false)") }),
        ])
    }

    /// Lists with + / − under them (ListBox): Settings ▸ Теги, ▸ Программы, «Подключение к серверу».
    /// Pictures by scripts/capture-window.sh listboxes 3.
    static func listBoxes(_ s: Scenario) {
        var shots = 0
        func picture(_ window: NSWindow?) {
            guard let window else { return s.note("  (no window)") }
            try? "\(window.windowNumber)".write(to: s.output.appendingPathComponent("tab-\(shots)"), atomically: true, encoding: .utf8)
            shots += 1
        }
        func settings() -> NSWindow? { NSApp.windows.first { $0.contentViewController is NSTabViewController } }
        s.run([
            (0.5, "tags", { AppDelegate.shared.showSettings(tab: .tags) }),
            (1.0, "picture", { picture(settings()) }),
            (1.0, "apps", { AppDelegate.shared.showSettings(tab: .apps) }),
            (1.0, "picture", { picture(settings()) }),
            (1.0, "connect to server", { settings()?.close(); ConnectToServerWindow.show { _ in } }),
            (1.0, "picture", { picture(ConnectToServerWindow.shared?.window) }),
            (1.0, "close", { ConnectToServerWindow.shared?.window?.close() }),
        ])
    }

    /// The updater's download and signature check (without the restart): a build signed with our
    /// certificate is accepted, an ad-hoc copy is refused. Uses this very app as the "release".
    static func update(_ s: Scenario) {
        let fm = FileManager.default
        let good = s.sandbox.appendingPathComponent("WinEx.app")
        let forged = s.sandbox.appendingPathComponent("forged/WinEx.app")
        try? fm.createDirectory(at: forged.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.copyItem(at: Bundle.main.bundleURL, to: good)
        try? fm.copyItem(at: Bundle.main.bundleURL, to: forged)
        func shell(_ command: String) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", command]
            try? process.run()
            process.waitUntilExit()
        }
        shell("codesign --force --sign - '\(forged.path)' 2>/dev/null")
        shell("cd '\(s.sandbox.path)' && ditto -c -k --keepParent WinEx.app good.zip && cd forged && ditto -c -k --keepParent WinEx.app ../forged.zip")
        s.note("  running app signed with a certificate: \(Updater.isSignedLikeUs(Bundle.main.bundleURL))")
        Task { @MainActor in
            // The latest real release from GitHub, as the updater would get it
            if let url = URL(string: "https://api.github.com/repos/\(Updater.repository)/releases/latest"),
               let data = try? await URLSession.shared.data(from: url).0,
               let release = try? JSONDecoder().decode(Updater.Release.self, from: data), let asset = release.archive,
               let app = try? await Updater.shared.download(asset.browser_download_url) {
                s.note("  GitHub \(release.tag_name): \(asset.name) → accepted: \(Updater.isSignedLikeUs(app))  expect true")
            } else {
                s.note("  (no release on GitHub)")
            }
            for name in ["good", "forged"] {
                do {
                    let app = try await Updater.shared.download(s.sandbox.appendingPathComponent("\(name).zip"))
                    s.note("  \(name).zip → \(app.lastPathComponent), accepted: \(Updater.isSignedLikeUs(app))  expect \(name == "good")")
                } catch {
                    s.note("  \(name).zip: \(error.localizedDescription)")
                }
            }
            s.run([])
        }
    }

    /// Can this build read the Trash (Full Disk Access)? Launch with `open` so that macOS checks
    /// WinEx itself, not the terminal that started it.
    static func trashAccess(_ s: Scenario) {
        s.run([
            (0.2, "read ~/.Trash", {
                do {
                    let items = try FileManager.default.contentsOfDirectory(atPath: Places.trashURL.path)
                    s.note("  ok: \(items.count) items")
                } catch {
                    s.note("  error: \(error.localizedDescription)")
                }
                // Granted once with the persistent signature: this build must read it without asking
                let desktop = (try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path))?.count
                s.note("  Desktop: \(desktop.map { "ok, \($0) items" } ?? "no access")")
            }),
        ])
    }

    /// "Этот Mac", empty-folder and Trash messages, the size of the selection, the start folder.
    static func drives(_ s: Scenario) {
        let base = s.makeFiles(["dir/", "empty/"])
        FileManager.default.createFile(atPath: base.appendingPathComponent("big.bin").path, contents: Data(count: 3_000_000))
        FileManager.default.createFile(atPath: base.appendingPathComponent("dir/inner.bin").path, contents: Data(count: 1_000_000))
        func status() -> String {
            s.window?.statusText ?? "?"
        }
        func message() -> String {
            guard let view = (s.window?.window?.contentView).flatMap({ s.find(EmptyStateView.self, in: $0) }), !view.isHidden else { return "-" }
            return s.findAll(NSTextField.self, in: view).map(\.stringValue).filter { !$0.isEmpty }.joined(separator: " | ")
        }
        s.run([
            (0.8, "Этот Mac", { s.window?.navigate(to: Places.computerURL) }),
            (1.5, "drives", {
                s.note("  \(s.window?.selectedTab.title ?? "?"): \(status())")
                guard let drives = (s.window?.window?.contentView).flatMap({ s.find(DrivesView.self, in: $0) }) else { return }
                let data = drives.dataWithPDF(inside: drives.bounds)
                if let image = NSImage(data: data), let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                    try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent("drives.png"))
                }
            }),
            (0.2, "an empty folder", { s.window?.navigate(to: base.appendingPathComponent("empty")) }),
            (0.8, "message", { s.note("  \(message())  expect Эта папка пуста") }),
            (0.2, "the Trash", { s.window?.navigate(to: Places.trashURL) }),
            (0.8, "message", { s.note("  \(message())") }),
            (0.2, "select big.bin and dir", {
                s.window?.navigate(to: base)
                s.setViewMode(.details)
            }),
            (0.8, "selection", {
                guard let table = s.table else { return }
                let rows = (0..<table.numberOfRows).filter { ["big.bin", "dir"].contains((table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue ?? "") }
                table.selectRowIndexes(IndexSet(rows), byExtendingSelection: false)
                s.note("  right away: \(status())")
            }),
            (1.0, "counted", { s.note("  later: \(status())  expect 4 MB") }),
            (0.2, "start folder: Рабочий стол", {
                Settings.startFolder = "desktop"
                AppDelegate.shared.newWindow(nil)
                s.note("  new window: \(AppDelegate.shared.windowControllers.last?.selectedTab.title ?? "?")  expect Рабочий стол / Desktop")
                Settings.startFolder = "home"
            }),
            (0.3, "the start folder menu in Settings", {
                AppDelegate.shared.showSettings(nil)
                let window = NSApp.windows.first { $0.title == "Настройки WinEx" }
                let popups = (window?.contentView).map { s.findAll(NSPopUpButton.self, in: $0) } ?? []
                let start = popups.first { $0.itemTitles.contains("Рабочий стол") }
                s.note("  items: \(start?.itemTitles ?? [])  selected: \(start?.titleOfSelectedItem ?? "-")")
                window?.close()
            }),
        ])
    }

    /// Duplicate, compress, extract (double-click), alias (open, show original), package contents,
    /// Windows keys, the global shortcut's registration.
    static func fileCommands(_ s: Scenario) {
        let base = s.makeFiles(["a.txt", "dir/", "Pkg.app/", "Pkg.app/Contents/"])
        s.makeFiles(["inner.txt"], in: "dir")
        s.window?.navigate(to: base)
        s.setViewMode(.details)
        func open(_ name: String) {
            s.select(name)
            s.send("openSelected:")
        }
        s.run([
            (0.8, "duplicate a.txt", { s.select("a.txt"); s.send("duplicate:") }),
            (0.8, "compress a.txt, then a.txt + dir", {
                s.note("  \(s.files())  expect a - копия.txt")
                s.select("a.txt"); s.send("compress:")
            }),
            (1.0, "compress two", {
                s.table?.selectRowIndexes(IndexSet((0..<(s.table?.numberOfRows ?? 0)).filter { row in
                    ["a.txt", "dir"].contains((s.table?.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue ?? "")
                }), byExtendingSelection: false)
                s.send("compress:")
            }),
            (1.5, "double-click Архив.zip", {
                s.note("  \(s.files())  expect a.txt.zip, Архив.zip")
                // A file compressed alone holds just the file, not its parent folder
                let list = Process()
                list.executableURL = URL(fileURLWithPath: "/usr/bin/zipinfo")
                list.arguments = ["-1", base.appendingPathComponent("a.txt.zip").path]
                let pipe = Pipe()
                list.standardOutput = pipe
                try? list.run()
                list.waitUntilExit()
                let entries = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    .split(separator: "\n").filter { !$0.hasPrefix("__MACOSX") }
                s.note("  a.txt.zip holds: \(entries)  expect [a.txt]")
                open("Архив.zip")
            }),
            (1.5, "extracted", {
                s.note("  \(s.files())  expect folder Архив")
                s.note("  Архив: \(s.files(in: base.appendingPathComponent("Архив")))  expect a.txt, dir")
            }),
            (0.2, "alias of dir", { s.select("dir"); s.send("makeAlias:") }),
            (0.8, "open the alias", {
                let alias = base.appendingPathComponent("dir псевдоним")
                s.note("  alias: \(FileCommands.isAlias(alias)), points to: \(FileCommands.original(of: alias)?.lastPathComponent ?? "-")")
                open("dir псевдоним")
            }),
            (0.8, "where are we", {
                s.note("  \(s.window?.selectedTab.title ?? "?")  expect dir")
                s.window?.goBack(nil)
            }),
            (0.8, "show package contents", { s.select("Pkg.app"); s.send("showPackageContents:") }),
            (0.8, "inside the package", {
                s.note("  \(s.window?.selectedTab.title ?? "?") → \(s.names())  expect Pkg, [Contents]")
            }),
            (0.2, "Windows keys: ⌥← back, ⌃Tab with two tabs", {
                Settings.windowsKeys = true
                s.window?.window?.makeFirstResponder(s.table)
                s.key("", code: 123, modifiers: .option)
            }),
            (0.6, "after ⌥←", {
                s.note("  \(s.window?.selectedTab.title ?? "?")  expect the sandbox folder")
                s.window?.newTab(nil)
            }),
            (0.5, "⌃1", {
                s.key("1", code: 18, modifiers: .control)
                s.note("  tab \((s.window?.selectedIndex ?? -1) + 1) of \(s.window?.tabs.count ?? 0)  expect 1 of 2")
                s.key("\t", code: 48, modifiers: .control)
                s.note("  after ⌃Tab: tab \((s.window?.selectedIndex ?? -1) + 1)  expect 2")
                Settings.windowsKeys = false
            }),
            (0.2, "global shortcut registers", {
                GlobalHotKey.preset = .controlOptionE
                GlobalHotKey.shared.apply()
                s.note("  ⌃⌥E registered: \(GlobalHotKey.shared.isRegistered)")
                GlobalHotKey.preset = .off
                GlobalHotKey.shared.apply()
            }),
        ])
    }

    /// Search in a folder (not indexed by Spotlight: the name walk), back to the folder, the whole
    /// Mac; CPU while results are shown and after leaving them.
    static func search(_ s: Scenario) {
        let base = s.makeFiles(["Отчёт 2024.txt", "report.txt", "other.txt"])
        s.makeFiles(["отчет старый.md"], in: "sub/deep")
        s.window?.navigate(to: base)
        s.setViewMode(.details)
        func field() -> NSSearchField? { s.find(NSSearchField.self, in: s.window?.window?.contentView) }
        func type(_ text: String) {
            guard let field = field(), let action = field.action else { s.note("  (no search field)"); return }
            field.stringValue = text
            NSApp.sendAction(action, to: field.target, from: field)
        }
        func status() -> String {
            (s.window?.window?.contentView).map { v in s.findAll(NSTextField.self, in: v) }?
                .first { $0.stringValue.hasPrefix("Найдено") || $0.stringValue.contains("элемент") || $0.stringValue.hasPrefix("Введите") }?.stringValue ?? "?"
        }
        func names() -> [String] {
            guard let table = s.table else { return [] }
            return (0..<table.numberOfRows).compactMap { (table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue }.sorted()
        }
        func cpuSeconds() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        }
        var cpuStart = 0.0
        Settings.searchWholeMac = false
        Settings.searchFolderOnly = false
        // (The crash of 0.9.4: the table, hidden in icon view, still counting the rows of a bigger folder)
        let big = s.makeFiles((1...30).map { "file \($0).txt" }, in: "big")
        s.run([
            (0.6, "a big folder in the details view", { s.window?.navigate(to: big) }),
            (0.8, "icons, then a smaller folder", { s.setViewMode(.largeIcons); s.window?.navigate(to: base) }),
            (0.8, "search from icon view (crashed in 0.9.4)", { type("test") }),
            (1.5, "still running", { s.note("  searched from icon view: no crash") ; type(""); s.setViewMode(.details) }),
            (0.8, "type «отчёт»", { type("отчёт") }),
            (2.5, "results", {
                s.note("  \(s.window?.selectedTab.title ?? "?") | \(status())")
                s.note("  \(names())  expect Отчёт 2024.txt, отчет старый.md")
                let folderColumn = s.table?.tableColumn(withIdentifier: .init("folder"))
                s.note("  folder column shown: \(folderColumn?.isHidden == false)")
                cpuStart = cpuSeconds()
            }),
            (0.1, "this folder only", { Settings.searchFolderOnly = true; type("отч") }),
            (1.5, "results, folder only", {
                s.note("  \(s.window?.selectedTab.title ?? "?") | \(status())")
                s.note("  \(names())  expect Отчёт 2024.txt only (отчет старый.md is in sub/deep)")
                Settings.searchFolderOnly = false
                type("отчёт")
            }),
            (2.5, "with subfolders again", { s.note("  \(names())  expect both") ; cpuStart = cpuSeconds() }),
            (5.0, "CPU with results on screen (5 s)", { s.note(String(format: "  %.1f%% of one core", (cpuSeconds() - cpuStart) / 5 * 100)) }),
            (0.1, "clear the field", { type("") }),
            (0.8, "back in the folder", {
                s.note("  \(s.window?.selectedTab.title ?? "?"), folder column hidden: \(s.table?.tableColumn(withIdentifier: .init("folder"))?.isHidden == true)")
                cpuStart = cpuSeconds()
            }),
            (5.0, "CPU after leaving the results (5 s)", { s.note(String(format: "  %.1f%% of one core", (cpuSeconds() - cpuStart) / 5 * 100)) }),
            (0.1, "type again, then Esc", {
                type("отч")
            }),
            (1.0, "Esc", {
                s.window?.window?.makeFirstResponder(field())
                s.key("\u{1b}", code: 53)
            }),
            (0.6, "after Esc", {
                let focus = s.window?.window?.firstResponder
                s.note("  field: «\(field()?.stringValue ?? "?")», \(s.window?.selectedTab.title ?? "?"), focus in the list: \(focus === s.table || focus === s.grid)  expect «», the folder, true")
            }),
            (0.1, "whole Mac, 1 letter", { Settings.searchWholeMac = true; type("W") }),
            (0.8, "too short", { s.note("  \(status())") }),
            (0.1, "whole Mac: «WinEx»", {
                cpuStart = cpuSeconds()
                type("WinEx")
            }),
            (4.0, "results", {
                s.note("  \(status()), CPU for the search: \(String(format: "%.2f", cpuSeconds() - cpuStart)) s")
                s.note("  includes this project: \(names().contains("WinEx"))")
                Settings.searchWholeMac = false
            }),
        ])
    }

    /// The search field folded into a magnifier circle while idle and empty; WinEx-styled menus
    /// of the search field and the address bar, clearing the search history.
    static func searchFold(_ s: Scenario) {
        let base = s.makeFiles(["отчёт.txt", "other.txt"])
        s.window?.navigate(to: base)
        s.setViewMode(.details)
        func field() -> NSSearchField? { s.find(NSSearchField.self, in: s.window?.window?.contentView) }
        func type(_ text: String) {
            guard let field = field(), let action = field.action else { s.note("  (no search field)"); return }
            field.stringValue = text
            NSApp.sendAction(action, to: field.target, from: field)
        }
        func folded() -> String { "\(s.window?.debugSearchFolded ?? false)" }
        func titles(_ menu: NSMenu?) -> [String] {
            (menu?.items ?? []).map { item in
                if item.isSeparatorItem { return "—" }
                let text = (item.attributedTitle?.string ?? item.title)
                    .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\u{FFFC}")))
                return item.isSectionHeader ? "[\(text)]" : text + (item.action == nil ? " (off)" : "")
            }
        }
        func snapshot(_ name: String) {
            // The navigation row (the window's content view doesn't draw it into a cache)
            guard let view = field()?.superview?.superview, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name))
            // Where the row's pieces are (x…x+width, the visible ones)
            let row = view.subviews.filter { !$0.isHidden }.map { "\(Swift.type(of: $0)) \(Int($0.frame.minX))+\(Int($0.frame.width))" }
            s.note("  row: \(row)")
        }
        /// The menu the field editor shows on a right-click (asks the field, its delegate).
        func editorMenu() -> NSMenu? {
            guard let editor = s.window?.window?.firstResponder as? NSTextView, let window = editor.window,
                  let event = NSEvent.mouseEvent(with: .rightMouseDown, location: editor.convert(NSPoint(x: 5, y: 5), to: nil), modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { s.note("  (not editing)"); return nil }
            return editor.menu(for: event)
        }
        field()?.recentSearches = []
        s.run([
            (0.8, "idle", { s.note("  folded: \(folded())  expect true"); snapshot("folded.png") }),
            (0.1, "⌘F", { s.key("f", code: 3, modifiers: .command) }),
            (0.5, "open", {
                s.note("  folded: \(folded()), typing in it: \(s.window?.window?.firstResponder === field()?.currentEditor())  expect false, true")
                snapshot("open.png")
            }),
            (0.1, "right-click while typing", { s.note("  \(titles(editorMenu()))") }),
            (0.1, "click the list", {
                s.window?.window?.makeFirstResponder(s.table)
                // The breadcrumbs during the fold: they keep their height (they once flew in from below)
                var ys = Set<Int>()
                let sample = Timer(timeInterval: 0.02, repeats: true) { timer in
                    if let crumbs = s.find(BreadcrumbBar.self, in: s.window?.window?.contentView) {
                        crumbs.subviews.forEach { ys.insert(Int($0.frame.minY)) }
                    }
                    if ys.count > 20 { timer.invalidate() }
                }
                RunLoop.main.add(sample, forMode: .common)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { sample.invalidate(); s.note("  breadcrumb y while folding: \(ys.sorted())  expect one value") }
            }),
            (0.12, "mid-fold", { s.note("  slot width now: \(Int(field()?.superview?.frame.width ?? -1))  expect between 36 and 300") }),
            (0.5, "left empty", { s.note("  folded: \(folded()), slot width \(Int(field()?.superview?.frame.width ?? -1))  expect true, 36") }),
            (0.1, "click the circle", {
                guard let button = s.findAll(NSButton.self, in: s.window?.window?.contentView ?? NSView())
                    .first(where: { $0.toolTip == L("Поиск (⌘F)") }) else { s.note("  (no circle)"); return }
                s.click(button, at: NSPoint(x: button.bounds.midX, y: button.bounds.midY))
            }),
            (0.4, "open again", { s.note("  folded: \(folded())  expect false") }),
            (0.1, "type «отчёт»", { type("отчёт") }),
            (1.5, "results, then the list", { s.window?.window?.makeFirstResponder(s.table) }),
            (0.5, "a query stays open", {
                s.note("  folded: \(folded()), recents: \(field()?.recentSearches ?? [])  expect false, [отчёт]")
            }),
            (0.1, "the magnifier's menu", { s.note("  \(titles(s.window?.debugSearchOptionsMenu()))") }),
            (0.1, "one more query", { type("other") }),
            (1.0, "remove «отчёт» with its cross", {
                let menu = s.window?.debugSearchOptionsMenu()
                guard let row = menu?.items.compactMap({ $0.view as? RemovableRowView }).first(where: { $0.accessibilityLabel() == "отчёт" }) else { s.note("  (no row)"); return }
                row.debugRemove()
                s.note("  recents: \(field()?.recentSearches ?? [])  expect [other]; menu now: \(titles(menu))")
            }),
            (0.1, "Esc in the field", {
                s.window?.window?.makeFirstResponder(field())
                s.key("\u{1b}", code: 53)
            }),
            (0.5, "after Esc", { s.note("  folded: \(folded()), \(s.window?.selectedTab.title ?? "?")  expect true, the folder") }),
            (0.1, "clear the history from the menu", {
                let menu = s.window?.debugSearchEditMenu()
                guard let item = menu?.items.first(where: { $0.attributedTitle?.string.contains(L("Очистить историю поиска")) == true }),
                      let action = item.action else { s.note("  (no clear item)"); return }
                NSApp.sendAction(action, to: item.target, from: item)
                s.note("  recents: \(field()?.recentSearches ?? ["?"])  expect []")
                s.note("  \(titles(s.window?.debugSearchEditMenu()))")
            }),
            (0.3, "fold, then open animated in a 989-pt window", {
                s.window?.window?.makeFirstResponder(s.table)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    guard let window = s.window?.window else { return }
                    window.setFrame(NSRect(origin: window.frame.origin, size: NSSize(width: 989, height: window.frame.height)), display: true)
                    s.click(s.findAll(NSButton.self, in: window.contentView ?? NSView()).first { $0.toolTip == L("Поиск (⌘F)") } ?? NSButton(), at: NSPoint(x: 10, y: 10))
                }
            }),
            (1.5, "the row stays inside the window", {
                let stack = field()?.superview?.superview
                let pieces = (stack?.subviews ?? []).filter { !$0.isHidden }
                s.note("  pieces \(pieces.map { "\(Int($0.frame.minX))+\(Int($0.frame.width))" }) in a row \(Int(stack?.bounds.width ?? -1)) wide  expect the first at 8, the last ending 8 before the edge")
                s.window?.window?.makeFirstResponder(s.table)
            }),
            (0.1, "the address bar while typing", { s.window?.focusPathField(nil) }),
            (0.3, "right-click", { s.note("  \(titles(editorMenu()))") }),
            (0.1, "done", { s.window?.window?.makeFirstResponder(s.table) }),
        ])
    }

    /// Copy with the progress window (pause, resume), then a move with name clashes decided per file.
    static func fileOps(_ s: Scenario) {
        let fm = FileManager.default
        let from = s.makeFiles(["a.txt", "b.txt", "c.txt", "d.txt"], in: "from")
        let to = s.makeFiles([], in: "to")
        let target = s.makeFiles(["a.txt", "b.txt", "c.txt"], in: "target")
        let big = from.appendingPathComponent("big.bin")
        fm.createFile(atPath: big.path, contents: nil)
        if let handle = try? FileHandle(forWritingTo: big) {
            let chunk = Data(repeating: 0x5A, count: 8 << 20)
            for _ in 0..<40 { handle.write(chunk) }  // 320 MB
            try? handle.close()
        }
        FileOperation.cloneFiles = false
        FileOperation.slowDownForTesting = 0.012

        func window(titled test: (String) -> Bool) -> NSWindow? { NSApp.windows.first { $0.isVisible && test($0.title) } }
        var progressWindow: NSWindow? { window { $0.contains("%") || $0.contains("Подготовка") || $0.contains("Приостановлено") } }
        var conflictWindow: NSWindow? { window { $0 == "Замена или пропуск файлов" } }
        func texts(_ view: NSView?) -> [String] {
            guard let view else { return [] }
            var result: [String] = []
            if let field = view as? NSTextField, !field.stringValue.isEmpty { result.append(field.stringValue) }
            if let button = view as? NSButton, !button.title.isEmpty { result.append("[\(button.title)]") }
            return result + view.subviews.flatMap(texts)
        }
        func snapshot(_ window: NSWindow?, _ name: String) {
            guard let view = window?.contentView else { return }
            let data = view.dataWithPDF(inside: view.bounds)
            guard let image = NSImage(data: data) else { return }
            let size = NSSize(width: view.bounds.width * 2, height: view.bounds.height * 2)
            let png = NSImage(size: size, flipped: false) { rect in
                NSColor.windowBackgroundColor.setFill(); rect.fill()
                image.draw(in: rect)
                return true
            }
            guard let tiff = png.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return }
            try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name))
        }
        func press(_ title: String, in view: NSView?) -> Bool {
            guard let view else { return false }
            if let button = view as? NSButton, button.title == title || button.toolTip == title { button.performClick(nil); return true }
            return view.subviews.contains { press(title, in: $0) }
        }
        func waitUntil(_ condition: @escaping () -> Bool, then next: @escaping () -> Void, tries: Int = 300) {
            if condition() || tries == 0 { next(); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { waitUntil(condition, then: next, tries: tries - 1) }
        }

        s.run([
            (0.3, "copy 320 MB", { FileOps.transfer([big], to: to, copy: true) }),
            (1.5, "progress window", {
                s.note("  \(progressWindow?.title ?? "(no progress window)")")
                s.note("  \(texts(progressWindow?.contentView).joined(separator: " | "))")
                snapshot(progressWindow, "progress.png")
            }),
            (0.1, "fewer / more details", {
                let full = progressWindow?.frame.height ?? 0
                _ = press("Меньше подробностей", in: progressWindow?.contentView)
                let small = progressWindow?.frame.height ?? 0
                _ = press("Больше подробностей", in: progressWindow?.contentView)
                s.note("  height: \(Int(full)) → \(Int(small)) → \(Int(progressWindow?.frame.height ?? 0))  expect smaller, then back")
            }),
            (0.1, "pause", { if !press("Приостановить", in: progressWindow?.contentView) { s.note("  (no pause button)") } }),
            (0.8, "paused?", {
                let first = progressWindow?.title ?? "-"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    s.note("  \(first) → \(progressWindow?.title ?? "-")  expect the same percentage (paused)")
                    snapshot(progressWindow, "paused.png")
                    // Full speed for the rest: the next steps expect the copy to be over
                    FileOperation.slowDownForTesting = 0
                    _ = press("Продолжить", in: progressWindow?.contentView)
                }
            }),
            (1.0, "wait for the copy", {
                waitUntil({ progressWindow == nil }) {
                    let size = (try? fm.attributesOfItem(atPath: to.appendingPathComponent("big.bin").path)[.size] as? Int) ?? 0
                    s.note("  copied: \(size / 1_048_576) MB, window gone: \(progressWindow == nil), undo: \(FileUndo.manager.undoActionName)")
                    FileOperation.slowDownForTesting = 0
                    // Move with clashes: a, b, c exist in target; d doesn't
                    FileOps.transfer(["a.txt", "b.txt", "c.txt", "d.txt"].map { from.appendingPathComponent($0) }, to: target, copy: false)
                }
            }),
            (1.5, "conflict dialog", {
                s.note("  \(texts(conflictWindow?.contentView).joined(separator: " | "))")
                snapshot(conflictWindow, "conflict.png")
                _ = press("Решить для каждого файла", in: conflictWindow?.contentView)
            }),
            (0.5, "decide for each", {
                snapshot(conflictWindow, "each.png")
                let popups = (conflictWindow?.contentView).map { v in s.findAll(NSPopUpButton.self, in: v) } ?? []
                // a: replace, b: skip, c: keep both
                for (popup, index) in zip(popups, [0, 1, 2]) { popup.selectItem(at: index) }
                s.note("  rows: \(popups.count), popups: \(popups.map { "\($0.convert($0.bounds, to: nil))" }), window: \(conflictWindow?.frame.size ?? .zero)")
                s.note("  \(texts(conflictWindow?.contentView).suffix(3).joined(separator: " | "))")
                _ = press("Продолжить", in: conflictWindow?.contentView)
            }),
            (1.0, "result", {
                s.note("  target: \(s.files(in: target))  expect a, b, c, c - копия, d")
                s.note("  from: \(s.files(in: from).filter { $0 != "big.bin" })  expect b (skipped)")
                FileOperation.cloneFiles = true
            }),
        ])
    }

    /// An icon whose monitor isn't connected shows on the main one; its place is kept for when the
    /// monitor comes back. (Pretends the second monitor's icons belong to a monitor that's gone.)
    static func monitorGone(_ s: Scenario) {
        let controller = DesktopController()
        controller.show()
        func views() -> [DesktopView] { NSApp.windows.compactMap { $0.contentView as? DesktopView } }
        func counts() -> String { views().forEach { $0.displayIfNeeded() }; return views().map { "\($0.window?.screen?.localizedName ?? "?"): \($0.subviews.count)" }.joined(separator: ", ") }
        var moved: [String] = []
        s.run([
            (1.5, "start", { s.note("  icons: \(counts())") }),
            (0.2, "second monitor's icons → a monitor that isn't connected", {
                guard let main = views().first(where: { $0.window?.screen == NSScreen.screens.first }),
                      let second = NSScreen.screens.dropFirst().first?.displayUUID else { s.note("  (one monitor only)"); return }
                let fm = FileManager.default
                let names = (try? fm.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? []
                for name in names {
                    guard let place = main.layout.place(for: name), place.screenID == second else { continue }
                    main.layout.setPlace(DesktopLayout.Place(point: place.point, screenID: "GONE"), for: name)
                    moved.append(name)
                }
                views().forEach { $0.reloadShared() }
                s.note("  moved \(moved.count); icons: \(counts())  expect all on the main monitor")
                let kept = moved.compactMap { main.layout.place(for: $0)?.screenID }
                s.note("  stored monitor kept: \(kept.allSatisfy { $0 == "GONE" } && !kept.isEmpty)")
                // Put them back (the layout lives in the scenario's own settings anyway)
                for name in moved {
                    if let place = main.layout.place(for: name) {
                        main.layout.setPlace(DesktopLayout.Place(point: place.point, screenID: second), for: name)
                    }
                }
                views().forEach { $0.reloadShared() }
                s.note("  back: \(counts())")
            }),
            (0.3, "set up on a laptop that's gone: a zone at its right edge, two icons at the top middle", {
                guard let main = views().first(where: { $0.window?.screen == NSScreen.screens.first }),
                      let here = NSScreen.screens.first?.frame.size else { return }
                let laptop = CGSize(width: 1200, height: 800)
                main.layout.debugSetSize(ofScreen: "LAPTOP", laptop)
                let names = ((try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? [])
                    .filter { name in !name.hasPrefix(".") && !main.layout.fences.contains { $0.members.contains(name) } }.sorted().prefix(2)
                guard names.count == 2, let a = names.first, let b = names.last else { s.note("  (need 2 icons)"); return }
                let saved = names.map { main.layout.place(for: $0) }
                // Side by side, in the laptop's right half, next to where the zone is
                main.layout.setPlace(DesktopLayout.Place(point: CGPoint(x: 700 / laptop.width, y: 400 / laptop.height), screenID: "LAPTOP"), for: a)
                main.layout.setPlace(DesktopLayout.Place(point: CGPoint(x: 820 / laptop.width, y: 400 / laptop.height), screenID: "LAPTOP"), for: b)
                // A zone 10 pt from the laptop's right edge, 60 pt from its top
                let zone = DesktopFence(title: "Laptop", screenID: "LAPTOP", x: laptop.width - 10 - 300, y: 60, width: 300, height: 200)
                main.layout.setFence(zone)
                views().forEach { $0.reloadShared() }
                main.displayIfNeeded()
                let (ca, cb) = (main.debugCenter(of: a) ?? .zero, main.debugCenter(of: b) ?? .zero)
                let frame = main.debugFenceView(zone.id)?.frame ?? .zero
                // At the right edge as on the laptop if there's room; else moved, whole, beside what's there
                let under = main.debugIconsUnder(frame)
                s.note("  zone: \(Int(frame.width))×\(Int(frame.height)), \(Int(here.width - frame.maxX)) pt from the right edge, \(Int(frame.minY)) from the top, icons under it: \(under.count)  expect 300×200, 10 (or beside what's there), 60, 0")
                s.note("  icons: \(Int(cb.x - ca.x)) pt apart, \(Int(cb.y - ca.y)) pt higher/lower, in grid cells: \(main.debugOnGrid(a) && main.debugOnGrid(b))  expect 120, 0 (still side by side), true (grid on: \(main.layout.alignToGrid))")
                // Something moved here: the arrangement as shown here is the one to go by from now on
                let shownZone = main.debugFenceView(zone.id)?.frame ?? .zero
                let shownA = main.debugCenter(of: a) ?? .zero
                main.debugDrop(a, at: shownA)
                let thisMonitor = NSScreen.screens.first?.displayUUID ?? "?"
                let storedZone = main.layout.fences.first { $0.id == zone.id }
                s.note("  after a change here: zone on \(storedZone?.screenID == thisMonitor ? "this monitor" : storedZone?.screenID ?? "-") at its shown place: \(storedZone.map { abs($0.x - shownZone.minX) < 1 && abs($0.y - shownZone.minY) < 1 } ?? false); icons on \(main.layout.place(for: b)?.screenID == thisMonitor ? "this monitor" : main.layout.place(for: b)?.screenID ?? "-")  expect this monitor, true, this monitor")
                // Put things back
                var fences = main.layout.fences
                fences.removeAll { $0.id == zone.id }
                main.layout.fences = fences
                for (name, place) in zip(names, saved) { if let place { main.layout.setPlace(place, for: name) } }
                main.layout.debugSetSize(ofScreen: "LAPTOP", nil)
                views().forEach { $0.reloadShared() }
            }),
            (0.3, "a monitor WinEx never saw (only macOS remembers it): its zone keeps its edge", {
                guard let main = views().first(where: { $0.window?.screen == NSScreen.screens.first }),
                      let here = NSScreen.screens.first?.frame.size else { return }
                let connected = Set(NSScreen.screens.compactMap { $0.displayUUID?.uppercased() })
                guard let (id, size) = SystemDisplays.known.first(where: { !connected.contains($0.key) && $0.value != here }) else {
                    s.note("  (no disconnected monitor of another size remembered by macOS)"); return
                }
                main.layout.debugSetSize(ofScreen: id, nil)
                let zone = DesktopFence(title: "Unseen", screenID: id, x: size.width - 8 - 440, y: 42, width: 440, height: 279)
                main.layout.setFence(zone)
                views().forEach { $0.reloadShared() }
                main.displayIfNeeded()
                let frame = main.debugFenceView(zone.id)?.frame ?? .zero
                s.note("  \(id.prefix(8)) remembered as \(Int(size.width))×\(Int(size.height)); zone \(Int(here.width - frame.maxX)) pt from the right edge, \(Int(frame.minY)) from the top, icons under it: \(main.debugIconsUnder(frame).count)  expect 8 (or beside what's there), 42, 0")
                var fences = main.layout.fences
                fences.removeAll { $0.id == zone.id }
                main.layout.fences = fences
                views().forEach { $0.reloadShared() }
            }),
            (0.3, "this monitor at another resolution for a while (as when waking up)", {
                guard let main = views().first(where: { $0.window?.screen == NSScreen.screens.first }),
                      let id = NSScreen.screens.first?.displayUUID, let here = NSScreen.screens.first?.frame.size else { return }
                let real = main.layout.recordedSize(ofScreen: id)
                // Its places measured on 1200×800: a zone 10 pt from the right edge, 20 from the bottom
                let old = CGSize(width: 1200, height: 800)
                main.layout.setRecordedSize(old, ofScreen: id)
                let zone = DesktopFence(title: "Set up at 1200×800", screenID: id, x: old.width - 10 - 300, y: old.height - 20 - 200, width: 300, height: 200)
                main.layout.setFence(zone)
                main.layout.noteScreens(DesktopView.layoutScreens())
                views().forEach { $0.reloadShared() }
                main.displayIfNeeded()
                let frame = main.debugFenceView(zone.id)?.frame ?? .zero
                let stored = main.layout.fences.first { $0.id == zone.id }
                s.note("  shown \(Int(here.width - frame.maxX)) pt from the right edge; stored place kept: \(stored?.x == old.width - 310 && stored?.y == old.height - 220), measured on \(main.layout.recordedSize(ofScreen: id).map { "\(Int($0.width))×\(Int($0.height))" } ?? "-")  expect about 10 (beside what's there if needed), true, 1200×800")
                // A new file arrives (a picture saved from a browser): the zone stays where it's shown
                let icons = ((try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? [])
                    .filter { name in !name.hasPrefix(".") && !main.layout.fences.contains { $0.members.contains(name) } }
                let placesBefore = Dictionary(icons.compactMap { name in main.layout.place(for: name).map { (name, $0) } }, uniquingKeysWith: { a, _ in a })
                if let newcomer = icons.first {
                    main.layout.debugForgetPlace(of: newcomer)
                    views().forEach { $0.reloadShared() }
                    main.displayIfNeeded()
                    let after = main.debugFenceView(zone.id)?.frame ?? .zero
                    s.note("  a new file appears: zone moved \(Int(after.minX - frame.minX)),\(Int(after.minY - frame.minY)); measured on \(main.layout.recordedSize(ofScreen: id).map { "\(Int($0.width))×\(Int($0.height))" } ?? "-")  expect 0,0 and this monitor's size \(Int(here.width))×\(Int(here.height))")
                    for (name, place) in placesBefore { main.layout.setPlace(place, for: name) }
                }
                var fences = main.layout.fences
                fences.removeAll { $0.id == zone.id }
                main.layout.fences = fences
                if let real { main.layout.setRecordedSize(real, ofScreen: id) }
                main.layout.save()
                views().forEach { $0.reloadShared() }
            }),
            (0.2, "an old «main monitor» place on top of an icon that lives there", {
                guard let main = views().first(where: { $0.window?.screen == NSScreen.screens.first }),
                      let id = NSScreen.screens.first?.displayUUID else { return }
                let names = ((try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? [])
                    .filter { !$0.hasPrefix(".") }.prefix(2)
                guard names.count == 2, let a = names.first, let b = names.last,
                      let placeA = main.layout.place(for: a), let placeB = main.layout.place(for: b) else { s.note("  (need 2 icons)"); return }
                main.layout.setPlace(DesktopLayout.Place(point: CGPoint(x: 0.5, y: 0.5), screenID: id), for: a)
                main.layout.setPlace(DesktopLayout.Place(point: CGPoint(x: 0.5, y: 0.5), screenID: nil), for: b)
                views().forEach { $0.reloadShared() }
                let (ca, cb) = (main.debugCenter(of: a) ?? .zero, main.debugCenter(of: b) ?? .zero)
                s.note("  \(a) at \(Int(ca.x)),\(Int(ca.y)); \(b) at \(Int(cb.x)),\(Int(cb.y))  expect different spots")
                s.note("  stored place of the moved one kept: \(main.layout.place(for: b)?.point == CGPoint(x: 0.5, y: 0.5))  expect true")
                main.layout.setPlace(placeA, for: a)
                main.layout.setPlace(placeB, for: b)
                views().forEach { $0.reloadShared() }
                controller.hide()
            }),
        ])
    }

    /// Real-mouse check, driven by `scripts/mouse-drag-check.swift` (run with the user's consent):
    /// the app places its window and writes where to grab it and where the close button is — only
    /// after checking that at those points the topmost window on screen is this one; the script
    /// drags with the real mouse and clicks close; then a new window opens and its place is logged.
    static func mouseDrag(_ s: Scenario) {
        let app = AppDelegate.shared
        let mainHeight = NSScreen.screens.first?.frame.maxY ?? 0
        func cg(_ p: NSPoint) -> String { "\(Int(p.x)) \(Int(mainHeight - p.y))" }
        func isOurs(_ p: NSPoint, _ window: NSWindow) -> Bool {
            NSWindow.windowNumber(at: p, belowWindowWithWindowNumber: 0) == window.windowNumber
        }
        func write(_ name: String, _ text: String) {
            try? text.write(to: s.output.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: s.output.appendingPathComponent(name).path) }
        func wait(for name: String, then next: @escaping () -> Void, tries: Int = 300) {
            if exists(name) { next(); return }
            guard tries > 0 else { s.note("  (timed out waiting for \(name))"); s.run([]); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { wait(for: name, then: next, tries: tries - 1) }
        }
        func describe(_ w: NSWindow?) -> String {
            guard let w else { return "-" }
            return "\(Int(w.frame.minX)),\(Int(w.frame.minY)) \(Int(w.frame.width))×\(Int(w.frame.height)) on \(w.screen?.localizedName ?? "?")"
        }
        guard let window = s.window?.window, let second = NSScreen.screens.dropFirst().first else {
            s.note("  (no window or one monitor only)"); s.run([]); return
        }
        window.setFrame(NSRect(x: 500, y: 400, width: 900, height: 600), display: true)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let grab = NSPoint(x: window.frame.maxX - 120, y: window.frame.maxY - 26)
            let target = NSPoint(x: second.frame.midX, y: second.frame.midY + 200)
            guard isOurs(grab, window) else { s.note("  another window covers the grab point — aborted"); write("abort", ""); s.run([]); return }
            s.note("  opened: \(describe(window))")
            write("grab.txt", "\(cg(grab)) \(cg(target))")
            wait(for: "dragged") {
                s.note("  after the mouse drag: \(describe(window))  saved on: \(WindowPlacement.saved.flatMap { p in NSScreen.screens.first { $0.displayUUID == p.screenID }?.localizedName } ?? "-")")
                guard let close = window.standardWindowButton(.closeButton) else { s.run([]); return }
                let frame = close.convert(close.bounds, to: nil)
                let point = window.convertPoint(toScreen: NSPoint(x: frame.midX, y: frame.midY))
                guard isOurs(point, window) else { s.note("  close button covered — aborted"); write("abort", ""); s.run([]); return }
                write("close.txt", cg(point))
                wait(for: "closed") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        s.note("  windows after the click on close: \(app.windowControllers.count)")
                        // Like a click on the Dock icon with no windows
                        _ = app.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                            s.note("  reopened: \(describe(s.window?.window))  expect on \(second.localizedName)")
                            s.run([])
                        }
                    }
                }
            }
        }
    }

    /// A window closed on the second monitor: the next one must open there. Logs every save.
    static func placementSecondScreen(_ s: Scenario) {
        let app = AppDelegate.shared
        guard let second = NSScreen.screens.dropFirst().first else { s.note("  (one monitor only)"); s.run([]); return }
        let target = CGRect(x: second.visibleFrame.minX + 200, y: second.visibleFrame.minY + 200, width: 900, height: 600)
        func saved() -> String {
            guard let p = WindowPlacement.saved else { return "-" }
            let screen = NSScreen.screens.first { $0.displayUUID == p.screenID }?.localizedName ?? p.screenID
            return "\(Int(p.frame.minX)),\(Int(p.frame.minY)) \(Int(p.frame.width))×\(Int(p.frame.height)) on \(screen)"
        }
        let main = CGRect(x: 300, y: 300, width: 640, height: 700)
        var onSecond: ExplorerWindowController?
        // Like with "WinEx instead of Finder": the WinEx desktop is on the main monitor
        let desktop = DesktopController()
        if ProcessInfo.processInfo.environment["WINEX_WITH_DESKTOP"] != nil { desktop.show() }
        s.run([
            (0.5, "window A on the main monitor, window B on the second", {
                s.window?.window?.setFrame(main, display: true)
                onSecond = app.openWindow(at: s.sandbox)
                onSecond?.window?.setFrame(target, display: true)
                s.note("  saved: \(saved())")
            }),
            (0.5, "close B (A becomes active by itself)", { onSecond?.window?.performClose(nil) }),
            (0.5, "after close", { s.note("  saved: \(saved())  expect B on \(second.localizedName)  windows: \(app.windowControllers.count)") }),
            (0.2, "open a window while A is open", {
                let w = app.openWindow(at: s.sandbox).window
                s.note("  cascades from A: \(w?.frame ?? .zero) on \(w?.screen?.localizedName ?? "?")")
            }),
            (0.5, "close A and the new one; move a last window to the second monitor and close it", {
                app.windowControllers.forEach { $0.window?.performClose(nil) }
                let last = app.openWindow(at: s.sandbox).window
                last?.setFrame(target, display: true)
                last?.performClose(nil)
            }),
            (0.5, "open after all closed", {
                // A click on the desktop makes it the key window (it's on the main monitor)
                NSApp.windows.first { $0 is DesktopWindow }?.makeKeyAndOrderFront(nil)
                // Opened while another app is active, like a click on the Dock icon
                if ProcessInfo.processInfo.environment["WINEX_INACTIVE"] != nil { NSApp.deactivate() }
                s.note("  key: \(NSApp.keyWindow.map { "\(type(of: $0))" } ?? "none"), NSScreen.main: \(NSScreen.main?.localizedName ?? "?")")
                let w = app.openWindow(at: s.sandbox).window
                s.note("  new: \(w?.frame ?? .zero) on \(w?.screen?.localizedName ?? "?")  expect \(target) on \(second.localizedName)")
            }),
            (0.5, "a moment later", {
                let w = s.window?.window
                s.note("  new: \(w?.frame ?? .zero) on \(w?.screen?.localizedName ?? "?")")
                desktop.hide()
            }),
        ])
    }

    /// Settings ▸ "Сбросить рабочий стол как в Finder…": Cancel keeps the layout, Reset takes Finder's.
    static func desktopReset(_ s: Scenario) {
        let desktop = DesktopController()
        desktop.show()
        let desktopURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        func stored() -> String {
            guard let data = AppDefaults.store.data(forKey: "desktopLayout"),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "-" }
            return "iconSize=\(json["iconSize"] ?? "?") positions=\((json["positions"] as? [String: Any])?.count ?? 0)"
        }
        func settingsWindow() -> NSWindow? { NSApp.windows.first { $0.title == "Настройки WinEx" } }
        func press(_ title: String, in view: NSView?) -> Bool {
            guard let view else { return false }
            if let button = view as? NSButton, button.title == title { button.performClick(nil); return true }
            return view.subviews.contains { press(title, in: $0) }
        }
        func answer(_ title: String) {
            guard let sheet = settingsWindow()?.attachedSheet else { s.note("  (no confirmation shown)"); return }
            s.note("  asked: \(sheet.contentView.flatMap { v in s.find(NSTextField.self, in: v)?.stringValue } ?? "?")")
            if !press(title, in: sheet.contentView) { s.note("  (no \(title) button)") }
        }
        s.run([
            (1.0, "scramble the WinEx layout", {
                s.note("  imported: \(stored())")
                let scrambled: [String: Any] = ["positions": ["x": [0.5, 0.5]], "iconSize": 2, "autoArrange": false,
                                                "alignToGrid": true, "showIcons": true, "sortKey": "name", "importedFromFinder": true]
                AppDefaults.store.set(try? JSONSerialization.data(withJSONObject: scrambled), forKey: "desktopLayout")
                s.note("  scrambled: \(stored())")
                AppDelegate.shared.showSettings(nil)
            }),
            (0.5, "settings layout", {
                guard let stack = settingsWindow()?.contentView as? NSStackView else { s.note("  (no stack)"); return }
                for v in stack.arrangedSubviews {
                    let title = (v as? NSButton)?.title ?? (v as? NSTextField)?.stringValue.prefix(30).description ?? "—"
                    s.note("  \(Int(v.frame.minY))…\(Int(v.frame.maxY)) x\(Int(v.frame.minX)) w\(Int(v.frame.width)) \(title)")
                }
                s.note("  window content: \(Int(stack.bounds.width))×\(Int(stack.bounds.height))")
            }),
            (0.5, "press reset", { if !press("Сбросить рабочий стол как в Finder…", in: settingsWindow()?.contentView) { s.note("  (no button)") } }),
            (0.5, "Cancel", { answer("Отмена") }),
            (0.5, "check", { s.note("  after cancel: \(stored())  expect scrambled") }),
            (0.2, "press reset", { _ = press("Сбросить рабочий стол как в Finder…", in: settingsWindow()?.contentView) }),
            (0.5, "Reset", { answer("Сбросить") }),
            (0.5, "check", {
                let finder = FinderDesktopLayout.iconPlaces(in: desktopURL, screenSizes: NSScreen.screens.map(\.frame.size))
                s.note("  after reset (WinEx desktop off): \(stored())  expect - (imported on next start)")
                AppDefaults.store.set(try? JSONSerialization.data(withJSONObject: ["iconSize": 2, "importedFromFinder": true, "positions": [:]]), forKey: "desktopLayout")
                desktop.resetToFinder()
                s.note("  reset of a running desktop: \(stored())  expect like imported (Finder knows \(finder.count) places, some gone)")
                desktop.hide()
            }),
        ])
    }

    /// Two windows moved around; after both close, a new window opens where the last used one was.
    static func placement(_ s: Scenario) {
        let app = AppDelegate.shared
        let visible = NSScreen.screens.first?.visibleFrame ?? .zero
        let first = CGRect(x: visible.minX + 40, y: visible.minY + 60, width: 800, height: 500)
        let second = CGRect(x: visible.minX + 300, y: visible.minY + 120, width: 900, height: 560)
        var other: ExplorerWindowController?
        func describe(_ r: CGRect?) -> String { r.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))×\(Int($0.height))" } ?? "-" }
        s.run([
            (0.5, "move first window", { s.window?.window?.setFrame(first, display: true) }),
            (0.3, "open a second window, move it", {
                other = app.openWindow(at: s.sandbox)
                other?.window?.setFrame(second, display: true)
            }),
            (0.3, "focus the first again, then the second", {
                s.window?.window?.makeKeyAndOrderFront(nil)
                other?.window?.makeKeyAndOrderFront(nil)
            }),
            (0.3, "close all", { app.windowControllers.forEach { $0.window?.close() } }),
            (0.3, "open a new window", {
                let frame = app.openWindow(at: s.sandbox).window?.frame
                s.note("  new: \(describe(frame))  expect \(describe(second))")
            }),
            (0.3, "a second new window cascades", {
                let frame = app.openWindow(at: s.sandbox).window?.frame
                s.note("  cascaded: \(describe(frame))  expect shifted, 900×560")
            }),
        ])
    }

    /// Shows the WinEx desktop, selects everything (⌘A) and saves a picture of it as desktop.png.
    static func desktop(_ s: Scenario) {
        let controller = DesktopController()
        controller.show()
        var view: DesktopView? { NSApp.windows.lazy.compactMap { $0.contentView as? DesktopView }.first }
        s.run([
            (2.0, "⌘A", {
                guard let view, let window = view.window,
                      let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                                   windowNumber: window.windowNumber, context: nil, characters: "a",
                                                   charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0) else { s.note("  (no desktop)"); return }
                view.keyDown(with: event)
                s.note("  icons: \(view.subviews.count) subviews")
            }),
            (0.5, "Quick Look transition picture", {
                let views = NSApp.windows.compactMap { $0.contentView as? DesktopView }
                let names = (try? FileManager.default.contentsOfDirectory(atPath: DesktopView.desktopURL.path)) ?? []
                for name in names where ["png", "jpg", "jpeg", "webp", "pdf"].contains((name as NSString).pathExtension.lowercased()) {
                    let url = DesktopView.desktopURL.appendingPathComponent(name) as NSURL
                    var rect = NSRect.zero
                    guard let view = views.first(where: { $0.previewPanel(nil, sourceFrameOnScreenFor: url) != .zero }),
                          let image = view.previewPanel(nil, transitionImageFor: url, contentRect: &rect) as? NSImage,
                          let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { continue }
                    let corner = rep.colorAt(x: 0, y: 0)?.alphaComponent ?? -1
                    let middle = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.alphaComponent ?? -1
                    s.note("  \(name): corner alpha \(corner), middle alpha \(middle)  expect 0, 1")
                    try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent("transition.png"))
                    break
                }
            }),
            (1.0, "snapshot of every monitor", {
                let views = NSApp.windows.compactMap { $0.contentView as? DesktopView }
                for view in views {
                    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                    view.cacheDisplay(in: view.bounds, to: rep)
                    let name = view.window?.screen?.localizedName ?? "?"
                    s.note("  \(name): \(view.subviews.count) icons")
                    try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent("desktop-\(name).png"))
                }
                controller.hide()
            }),
        ])
    }

    /// Does the window server count a nearly transparent window as "there" (so it gets clicks)?
    /// Asks it for the window under a point — no real mouse involved.
    static func hitTest(_ s: Scenario) {
        final class LayerFill: NSView {
            var alpha: CGFloat = 0
            override var wantsUpdateLayer: Bool { true }
            override func updateLayer() { layer?.backgroundColor = NSColor(white: 0, alpha: alpha).cgColor }
        }
        final class DrawFill: NSView {
            override func draw(_ dirtyRect: NSRect) { NSColor(white: 0, alpha: 0.005).setFill(); dirtyRect.fill(using: .copy) }
        }
        let clear = LayerFill(), layer = LayerFill()
        layer.alpha = 0.005
        let cases: [(String, NSView)] = [("clear layer (control)", clear), ("layer 0.005", layer), ("draw 0.005", DrawFill())]
        let screen = NSScreen.screens.first?.frame ?? .zero
        let windows = cases.enumerated().map { n, c -> NSWindow in
            let w = NSWindow(contentRect: NSRect(x: screen.minX + 20 + CGFloat(n) * 120, y: screen.minY + 200, width: 100, height: 100),
                             styleMask: .borderless, backing: .buffered, defer: false)
            w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false; w.isReleasedWhenClosed = false
            w.level = .floating
            w.contentView = c.1
            w.orderFront(nil)
            return w
        }
        s.run([
            (1.0, "query", {
                for (w, c) in zip(windows, cases) {
                    let hit = NSWindow.windowNumber(at: NSPoint(x: w.frame.midX, y: w.frame.midY), belowWindowWithWindowNumber: 0)
                    s.note("  \(c.0): \(hit == w.windowNumber ? "catches clicks" : "clicks pass through")")
                }
                windows.forEach { $0.orderOut(nil) }
            }),
        ])
    }

    /// «Удалить приложение…»: a made-up app and its files in a made-up Library — found by ID (and by
    /// name, unchecked), moved to the Trash together, one ⌘Z; then Delete on the app offers its files.
    /// scripts/capture-window.sh uninstall 2 photographs both windows.
    static func uninstall(_ s: Scenario) {
        let id = "dev.winex.scenario.Fake"
        let base = s.makeFiles(["Fake.app/Contents/", "notes.txt"], in: "Apps")
        let info: [String: Any] = ["CFBundleIdentifier": id, "CFBundleName": "Fake", "CFBundlePackageType": "APPL"]
        (info as NSDictionary).write(to: base.appendingPathComponent("Fake.app/Contents/Info.plist"), atomically: true)
        let library = s.makeFiles(["Caches/\(id)/", "Application Support/Fake/", "Saved Application State/\(id).savedState/"], in: "Library")
        s.makeFiles(["\(id).plist", "dev.winex.other.plist"], in: "Library/Preferences")
        s.makeFiles(["cache.db"], in: "Library/Caches/\(id)")
        UninstallWindowController.debugLibraries = (library, nil)
        let app = base.appendingPathComponent("Fake.app")
        func window() -> UninstallWindowController? { UninstallWindowController.debugLast }
        func picture(_ n: Int) {
            if let number = window()?.window?.windowNumber {
                try? "\(number)".write(to: s.output.appendingPathComponent("tab-\(n)"), atomically: true, encoding: .utf8)
            }
        }
        func undo() { s.key("z", code: 6, modifiers: .command, viaMenu: true); FileUndo.waitForFileWork() }
        var trashedApp: URL?
        func libraryFiles() -> [String] {
            ["Preferences", "Caches", "Application Support", "Saved Application State"].flatMap { place in
                s.files(in: library.appendingPathComponent(place)).map { "\(place)/\($0)" }
            }
        }
        s.window?.navigate(to: base)
        s.setViewMode(.details)
        s.run([
            (0.8, "the menu", {
                s.note("  app: \(UninstallWindowController.menuItem(for: [app])?.title ?? "none")  expect Удалить приложение…")
                s.note("  text file: \(UninstallWindowController.menuItem(for: [base.appendingPathComponent("notes.txt")])?.title ?? "none")  expect none")
                s.note("  two items: \(UninstallWindowController.menuItem(for: [app, app])?.title ?? "none")  expect none")
            }),
            (0.1, "Удалить приложение…", { UninstallWindowController.uninstall(app) }),
            (1.0, "", {
                s.note("  window: \(window()?.window?.title ?? "none")  expect Удалить «Fake»; searching \(window()?.debugSearching == true)")
                for row in window()?.debugRows ?? [] { s.note("    \(row)") }
                s.note("  expect [x] Fake.app, [x] the plist, cache, savedState; [ ] Fake (по названию); not dev.winex.other")
                s.note("  \(window()?.debugState ?? "")")
                picture(0)
            }),
            (1.0, "check «Fake» too, remove", {
                window()?.debugToggle("Fake")
                s.note("  \(window()?.debugState ?? "")")
                window()?.debugRemove()
            }),
            (1.5, "", {
                s.note("  folder: \(s.files(in: base))  expect notes.txt only")
                s.note("  library: \(libraryFiles())  expect Preferences/dev.winex.other.plist only")
                s.note("  window open: \(window()?.window?.isVisible == true)  expect false")
            }),
            (0.2, "⌘Z", {
                undo()
                s.note("  folder: \(s.files(in: base))  expect Fake.app back")
                s.note("  library: \(libraryFiles().count) files  expect 5")
            }),
            (0.5, "Delete on the app: its files are offered", {
                s.window?.window?.makeFirstResponder(s.table)
                s.select("Fake.app")
                s.send("moveToTrash:")
            }),
            (1.5, "", {
                s.note("  folder: \(s.files(in: base))  expect notes.txt only")
                s.note("  window: \(window()?.window?.title ?? "none")  expect Файлы приложения «Fake»")
                for row in window()?.debugRows ?? [] { s.note("    \(row)") }
                s.note("  \(window()?.debugState ?? "")")
                picture(1)
            }),
            (1.0, "remove", { window()?.debugRemove() }),
            (1.5, "", {
                s.note("  library: \(libraryFiles())  expect Application Support/Fake, Preferences/dev.winex.other.plist")
                undo()
                s.note("  after one ⌘Z: folder \(s.files(in: base)), library \(libraryFiles().count) files  expect Fake.app, 5")
                s.note("  undo left: \(FileUndo.manager.canUndo ? FileUndo.manager.undoActionName : "-")  expect - (the first uninstall was undone already)")
                UninstallWindowController.debugLibraries = nil
            }),
            (0.5, "trash notes.txt, then «Вернуть» from the Trash", {
                FileOperations.start(.trash, [base.appendingPathComponent("notes.txt")]) { result in
                    let trashed = result.done.map(\.to)
                    s.note("  remembered: \(trashed.map { Places.trashedFrom($0)?.lastPathComponent ?? "-" })  expect notes.txt")
                    let back = Places.putBack(trashed)
                    s.note("  put back: unknown \(back.unknown.count), failed \(back.failed.count); folder \(s.files(in: base))  expect 0, 0, notes.txt there")
                }
            }),
            (1.0, "Delete on the app again, its files too", {
                UninstallWindowController.debugLibraries = (library, nil)
                s.window?.window?.makeFirstResponder(s.table)
                s.select("Fake.app")
                s.send("moveToTrash:")
            }),
            (1.5, "", {
                trashedApp = window()?.debugTrashedApp
                window()?.debugRemove()
            }),
            (1.5, "«Вернуть» on the app in the Trash", {
                guard let trashed = trashedApp else { return s.note("  (no trashed app)") }
                s.note("  before: folder \(s.files(in: base)), library \(libraryFiles().count) files  expect notes.txt, 2")
                let back = Places.putBack([trashed])
                s.note("  put back: unknown \(back.unknown.count), failed \(back.failed.count); folder \(s.files(in: base)), library \(libraryFiles().count) files  expect 0, 0, Fake.app, 5")
            }),
            // «Анализ места»: the app marked and removed there offers its files too
            (0.5, "«Анализ места» on the folder", {
                window()?.window?.close()
                SpaceAnalysisWindowController.show(for: base)
            }),
            (1.5, "mark Fake.app, review, move to the Trash", {
                SpaceAnalysisWindowController.debugLast?.debugMark(app)
                SpaceAnalysisWindowController.debugLast?.debugReview()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { SpaceRemoval.debugLast?.debugConfirm() }
            }),
            (2.0, "", {
                s.note("  folder: \(s.files(in: base))  expect notes.txt only")
                s.note("  window: \(window()?.window?.isVisible == true ? window()?.window?.title ?? "none" : "none")  expect Файлы приложения «Fake»")
                window()?.window?.close()
                SpaceAnalysisWindowController.debugLast?.window?.close()
                UninstallWindowController.debugLibraries = nil
            }),
            (0.5, "", {}),
        ])
    }

    /// ⌘Z / ⇧⌘Z for rename, trash, move, new folder, tags; ⌘Z in a text field undoes typing.
    /// «Переименовать N объектов»: preview, conflicts, renaming, one ⌘Z for all; pictures of the window.
    static func batchRename(_ s: Scenario) {
        let base = s.makeFiles(["IMG_1.jpg", "IMG_2.jpg", "IMG_3.jpg", "заметка.txt", "Отпуск 1.jpg"])
        s.window?.navigate(to: base)
        s.setViewMode(.details)
        func sheet() -> BatchRenameWindowController? { BatchRenameWindowController.debugLast }
        // scripts/capture-window.sh batchrename 2: the window with a conflict, then ready
        func picture(_ n: Int) {
            if let number = sheet()?.window?.windowNumber {
                try? "\(number)".write(to: s.output.appendingPathComponent("tab-\(n)"), atomically: true, encoding: .utf8)
            }
        }
        func undo() { s.key("z", code: 6, modifiers: .command, viaMenu: true); FileUndo.waitForFileWork() }
        s.run([
            (0.8, "select the three IMG_, F2", {
                guard let table = s.table else { return s.note("  (no table)") }
                s.window?.window?.makeFirstResponder(table)
                let rows = (0..<table.numberOfRows).filter {
                    ((table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue ?? "").hasPrefix("IMG_")
                }
                table.selectRowIndexes(IndexSet(rows), byExtendingSelection: false)
                s.send("renameSelected:")
            }),
            (0.5, "", { s.note("  window: \(sheet()?.window?.title ?? "none")  expect Переименовать 3 объекта; editing \(s.editingText)") }),
            (0.2, "IMG_ → Фото ", {
                sheet()?.debugSet(find: "img_", replace: "Фото ")
                s.note("  \(sheet()?.debugNewNames ?? [])  \(sheet()?.debugState ?? "")  expect Фото 1…3, 3 of 3")
            }),
            (0.2, "«Отпуск» + numbers at the end: Отпуск 1 is taken", {
                sheet()?.debugSet(newName: "Отпуск", numbering: 2)
                s.note("  \(sheet()?.debugNewNames ?? [])  \(sheet()?.debugState ?? "")  expect a conflict, button off")
                picture(0)
            }),
            (1.0, "numbers from 2", {
                sheet()?.debugSet(newName: "Отпуск", numbering: 2, start: 2)
                s.note("  \(sheet()?.debugNewNames ?? [])  \(sheet()?.debugState ?? "")  expect Отпуск 2…4, button on")
                picture(1)
            }),
            (1.0, "rename", { sheet()?.debugRename() }),
            (0.8, "", { s.note("  \(s.files())  expect Отпуск 1…4 .jpg; window open: \(sheet()?.window?.isVisible == true)  expect false") }),
            (0.2, "", { s.note("  selected: \(s.selectedNames.sorted())  expect the three") }),
            (0.2, "⌘Z", { undo(); s.note("  \(s.files())  expect IMG_1…3 back") }),
            (0.5, "F2 again: opens empty", {
                guard let table = s.table else { return s.note("  (no table)") }
                s.window?.window?.makeFirstResponder(table)
                let rows = (0..<table.numberOfRows).filter {
                    ((table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue ?? "").hasPrefix("IMG_")
                }
                table.selectRowIndexes(IndexSet(rows), byExtendingSelection: false)
                s.send("renameSelected:")
            }),
            (0.5, "", {
                s.note("  \(sheet()?.debugState ?? "")  expect Пока имена не меняются, button off")
                s.note("  menu \(sheet()?.debugPresetMenu ?? [])  expect Как в прошлый раз, Сохранить (off)")
                sheet()?.debugApplyLast()
                s.note("  last: \(sheet()?.debugNewNames ?? [])  expect Отпуск 2…4")
                s.note("  digits kept: \(BatchRenameWindowController.lastRules?.digits ?? -1)  expect 1 (Авто made one digit)")
            }),
            (0.2, "saved as «Фото», reset, applied", {
                sheet()?.debugSet(prefix: "Проверочный ", numbering: 1, separator: 2, textCase: 2)
                sheet()?.debugSavePreset("Фото")
                s.note("  \(sheet()?.debugNewNames ?? [])  expect 1-ПРОВЕРОЧНЫЙ IMG_1… (the case of the added text too)")
                sheet()?.debugReset()
                s.note("  reset: \(sheet()?.debugState ?? "")  expect Пока имена не меняются")
                s.note("  menu \(sheet()?.debugPresetMenu ?? [])  expect Фото, —, Как в прошлый раз, —, Сохранить как шаблон (off)")
                sheet()?.debugApplyPreset("Фото")
                s.note("  menu \(sheet()?.debugPresetMenu ?? [])  expect ✓Фото … Сохранить изменения в «Фото» (off), Переименовать, Удалить")
            }),
            (0.2, "old numbers removed, numbered at the start", {
                sheet()?.debugSet(numbering: 1, removeNumbers: true)
                s.note("  \(sheet()?.debugNewNames ?? [])  \(sheet()?.debugState ?? "")  expect 1 IMG.jpg, 2 IMG.jpg, 3 IMG.jpg")
            }),
            (0.2, "old numbers removed, no new ones: the same names", {
                sheet()?.debugSet(removeNumbers: true)
                s.note("  \(sheet()?.debugState ?? "")  expect 3 can't — names repeat, turn on numbering (whole, one line under the list)")
                picture(2)
            }),
            (1.0, "closed", { sheet()?.window?.close() }),
        ])
    }

    static func undo(_ s: Scenario) {
        let base = s.makeFiles(["a.txt", "b.txt", "dir/"])
        s.window?.navigate(to: base)
        s.setViewMode(.details)
        // File work of undo / redo runs in the background: wait for it before looking at the files
        func undo() { s.key("z", code: 6, modifiers: .command, viaMenu: true); FileUndo.waitForFileWork() }
        func redo() { s.key("Z", code: 6, modifiers: [.command, .shift], viaMenu: true); FileUndo.waitForFileWork() }
        s.run([
            (0.8, "start", { s.note("  \(s.files())") }),
            (0.1, "rename a.txt → renamed.txt", {
                s.select("a.txt"); s.send("renameSelected:")
                if let editor = s.window?.window?.firstResponder as? NSTextView {
                    editor.selectAll(nil); editor.insertText("renamed.txt", replacementRange: editor.selectedRange()); editor.insertNewline(nil)
                }
            }),
            (0.5, "⌘Z", { undo(); s.note("  \(s.files())  expect a.txt") }),
            (0.5, "⇧⌘Z", { redo(); s.note("  \(s.files())  expect renamed.txt") }),
            (0.5, "⌘Z", { undo() }),
            (0.5, "trash b.txt", { s.select("b.txt"); s.send("moveToTrash:") }),
            (1.2, "⌘Z", { undo(); s.note("  \(s.files())  expect b.txt back") }),
            (0.5, "cut a.txt, paste into dir", { s.select("a.txt"); s.send("cut:"); FileClipboard.shared.paste(into: base.appendingPathComponent("dir")) }),
            (1.0, "⌘Z", { undo(); s.note("  \(s.files()) dir=\(s.files(in: base.appendingPathComponent("dir")))  expect a.txt back") }),
            (0.5, "tag b.txt", { FileTags.toggle(FileTags.Tag(name: "Красный", color: 6), on: [base.appendingPathComponent("b.txt")], add: true) }),
            (0.3, "⌘Z", { undo(); s.note("  tags: \(FileTags.tags(of: base.appendingPathComponent("b.txt")).map(\.name))  expect []") }),
            (0.3, "type in the address bar, ⌘Z", {
                s.send("focusPathField:")
                guard let editor = s.window?.window?.firstResponder as? NSTextView else { s.note("  (no editor)"); return }
                editor.moveToEndOfDocument(nil)
                for (ch, code) in [("x", UInt16(7)), ("y", 16)] { s.key(ch, code: code) }
                undo()
                s.note("  address: …\(editor.string.suffix(6))  expect no «xy»")
            }),
        ])
    }

    /// ⇧⌘N → type a name → Return: the new folder stays selected (table and icons).
    static func newFolder(_ s: Scenario) {
        let base = s.makeFiles(["file.txt"])
        s.window?.navigate(to: base)
        func typeName(_ name: String) {
            guard let editor = s.window?.window?.firstResponder as? NSTextView else { s.note("  (not editing)"); return }
            editor.selectAll(nil)
            editor.insertText(name, replacementRange: editor.selectedRange())
            s.key("\r", code: 36)
        }
        s.run([
            (0.3, "table", { s.setViewMode(.details) }),
            (0.5, "⇧⌘N", { s.key("N", code: 45, modifiers: [.command, .shift], viaMenu: true); s.note("  editing: \(s.editingText)") }),
            (0.5, "type «Проекты» + Return", { typeName("Проекты") }),
            (0.8, "check", { s.note("  selected: \(s.selectedNames)  expect [Проекты]") }),
            (0.2, "icons", { s.setViewMode(.mediumIcons) }),
            (0.5, "⇧⌘N", { s.key("N", code: 45, modifiers: [.command, .shift], viaMenu: true) }),
            (0.5, "type «Архив» + Return", { typeName("Архив") }),
            (0.8, "check", { s.note("  selected: \(s.selectedNames)  expect [Архив]") }),
        ])
    }

    /// Clicking the name of the already selected item renames it after a pause; other clicks don't.
    static func slowClick(_ s: Scenario) {
        let base = s.makeFiles(["alpha.txt", "beta.txt", "folder/"])
        s.window?.navigate(to: base)
        func point(_ name: String, label: Bool) -> (NSView, NSPoint)? {
            guard let grid = s.grid else { return nil }
            for i in 0..<grid.count {
                guard let item = grid.item(at: IndexPath(item: i, section: 0)) as? FileGridItem,
                      item.textField?.stringValue.hasSuffix(name) == true,
                      let frame = grid.layoutAttributesForItem(at: IndexPath(item: i, section: 0))?.frame else { continue }
                // The name's area (from the item's label frame) or the icon's middle
                if label, let field = item.textField {
                    let rect = field.convert(field.bounds, to: grid)
                    return (grid, NSPoint(x: rect.midX, y: rect.midY - 4))
                }
                return (grid, NSPoint(x: frame.midX, y: frame.minY + 40))
            }
            s.note("  (\(name) not found)")
            return nil
        }
        func click(_ name: String, label: Bool, clicks: Int = 1) {
            if let (view, p) = point(name, label: label) { s.click(view, at: p, clicks: clicks) }
        }
        s.run([
            (0.3, "icons", { s.setViewMode(.mediumIcons) }),
            (0.8, "click alpha icon", { click("alpha.txt", label: false) }),
            (1.0, "click alpha label", { click("alpha.txt", label: true); s.note("  right away: \(s.editingText)  expect -") }),
            (0.8, "later", { s.note("  editing: \(s.editingText)  expect alpha.txt"); s.window?.window?.makeFirstResponder(s.grid) }),
            (0.4, "click beta label (not selected)", { click("beta.txt", label: true) }),
            (1.0, "later", { s.note("  editing: \(s.editingText)  expect -") }),
            (0.1, "select folder, double-click its label", {
                click("folder", label: false)
                click("folder", label: true); click("folder", label: true, clicks: 2)
            }),
            (1.0, "later", { s.note("  location: \(s.window?.selectedTab.title ?? "?") editing: \(s.editingText)  expect folder, -") }),
        ])
    }

    /// «Показать в WinEx» from another window (the space analysis), then a slow click on the
    /// selected file's name: it must start renaming, in icons and in details.
    static func revealRename(_ s: Scenario) {
        let base = s.makeFiles(["alpha.txt", "beta.txt", "gamma.txt"])
        let other = s.sandbox.appendingPathComponent("elsewhere", isDirectory: true)
        try? FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        s.window?.navigate(to: other)
        var shown: ExplorerWindowController?
        func front() -> ExplorerWindowController? { AppDelegate.shared.windowControllers.first { $0.window?.isKeyWindow == true } }
        func labelPoint(_ name: String) -> (NSView, NSPoint)? {
            guard let controller = shown else { return nil }
            let grid = controller.debugFileList.collectionView
            if grid.window != nil {
                for i in 0..<grid.count {
                    // Icon views draw the name themselves (the text field is for renaming): its first line
                    guard let item = grid.item(at: IndexPath(item: i, section: 0)) as? FileGridItem,
                          item.textField?.stringValue.hasSuffix(name) == true, let view = item.view as? GridItemView,
                          let line = view.lineRects.first else { continue }
                    let rect = view.convert(line, to: grid)
                    return (grid, NSPoint(x: rect.midX, y: rect.midY))
                }
            }
            let table = controller.debugFileList.tableView
            if table.window != nil {
                for row in 0..<table.numberOfRows {
                    guard let rect = table.debugNameTextRect(row: row), let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false),
                          s.findAll(NSTextField.self, in: cell).contains(where: { $0.stringValue.hasSuffix(name) }) else { continue }
                    return (table, NSPoint(x: rect.midX, y: rect.midY))
                }
            }
            s.note("  (\(name) not found)")
            return nil
        }
        func editing() -> String { (shown?.window?.firstResponder as? NSTextView)?.string ?? "-" }
        func clickLabel(_ name: String) { if let (view, p) = labelPoint(name) { s.click(view, at: p) } }
        let analysis = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        s.run([
            (0.3, "icons", { s.setViewMode(.mediumIcons) }),
            (0.4, "another window in front, then reveal beta.txt", {
                analysis.makeKeyAndOrderFront(nil)
                AppDelegate.shared.reveal(base.appendingPathComponent("beta.txt"))
            }),
            (1.0, "", {
                shown = front()
                s.note("  front: \(shown?.selectedTab.title ?? "-") selected: \(shown?.debugFileList.debugSelectedNames ?? [])  expect beta.txt")
                clickLabel("beta.txt")
            }),
            (1.0, "", {
                s.note("  icons, editing: \(editing())  expect beta.txt")
                shown?.window?.makeFirstResponder(nil)
            }),
            (0.4, "details: the same", {
                s.setViewMode(.details)
                analysis.makeKeyAndOrderFront(nil)
                AppDelegate.shared.reveal(base.appendingPathComponent("gamma.txt"))
            }),
            (1.0, "", {
                shown = front()
                s.note("  selected: \(shown?.debugFileList.debugSelectedNames ?? [])  expect gamma.txt")
                clickLabel("gamma.txt")
            }),
            (1.0, "", { s.note("  details, editing: \(editing())  expect gamma.txt"); shown?.window?.makeFirstResponder(nil); analysis.close() }),
        ])
    }

    /// Opening / reloading a 10 000-file folder: how long, and how long the UI stalls.
    static func perf(_ s: Scenario) {
        let big = s.sandbox.appendingPathComponent("big")
        try? FileManager.default.createDirectory(at: big, withIntermediateDirectories: true)
        for i in 1...10_000 { FileManager.default.createFile(atPath: big.appendingPathComponent("file-\(i).txt").path, contents: nil) }
        s.note(String(format: "after launch: %.0f MB", s.footprintMB))

        // Watchdog on a background thread: every 5 ms it asks the main thread to answer; the longest
        // wait is the longest UI stall (a timer on the main thread can't see its own blockage)
        let watchdog = StallWatchdog()
        watchdog.start()
        var worst: TimeInterval { watchdog.worst }
        func loaded() -> Int { s.table?.numberOfRows ?? 0 }
        func measure(_ title: String, count: Int = 10_000, _ action: @escaping () -> Void, then next: @escaping () -> Void) {
            watchdog.reset()
            let start = Date()
            action()
            func poll() {
                if loaded() == count || Date().timeIntervalSince(start) > 10 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        s.note(String(format: "%@: %.0f ms until listed, longest UI stall %.0f ms", title, Date().timeIntervalSince(start) * 1000 - 50, worst * 1000))
                        next()
                    }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.01, execute: poll)
                }
            }
            poll()
        }
        s.setViewMode(.details)
        measure("open 10 000 files", { s.window?.navigate(to: big) }) {
            // A burst of 200 new files, like a copy in progress: wait until they're all listed
            measure("200 files added in a burst", count: 10_200, {
                for i in 1...200 { FileManager.default.createFile(atPath: big.appendingPathComponent("new-\(i).txt").path, contents: nil) }
            }) {
                s.note(String(format: "in the big folder: %.0f MB", s.footprintMB))
                let desktop = DesktopController()
                desktop.show()
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                    s.note(String(format: "with the desktop (+5 s): %.0f MB", s.footprintMB))
                    desktop.hide()
                    watchdog.stop()
                    s.run([])
                }
            }
        }
    }
}
/// Measures how long the main thread takes to answer, from a background thread.
final class StallWatchdog: @unchecked Sendable {
    private let lock = NSLock()
    private var longest: TimeInterval = 0
    private var running = false

    var worst: TimeInterval { lock.withLock { longest } }
    func reset() { lock.withLock { longest = 0 } }

    func start() {
        running = true
        Thread.detachNewThread { [self] in
            while lock.withLock({ running }) {
                let sent = Date()
                let answered = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { answered.signal() }
                answered.wait()
                let delay = Date().timeIntervalSince(sent)
                lock.withLock { longest = max(longest, delay) }
                Thread.sleep(forTimeInterval: 0.005)
            }
        }
    }

    func stop() { lock.withLock { running = false } }
}
#endif

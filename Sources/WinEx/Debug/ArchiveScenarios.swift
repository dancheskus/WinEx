#if DEBUG
import AppKit
import Quartz

// Scenarios for archives as folders, disk images and filters: `archives`, `iso`, `filters`
// (scripts/run-scenario.sh <name>). Pictures are drawn in-process (`cacheDisplay`) into the
// scenario's output, kept in build/scenario-<name>/.

/// Steps that go on when they're done (a condition met, a sheet answered), not after fixed delays.
@MainActor
final class ScenarioFlow {
    typealias Done = @MainActor () -> Void
    private let s: Scenario
    private var steps: [(title: String, action: (@escaping Done) -> Void)] = []
    /// Runs last, also after a step timed out (the ISO is detached there).
    var cleanup: Done = {}

    init(_ s: Scenario) { self.s = s }

    /// A step that acts at once (after `delay`).
    func step(_ title: String, after delay: Double = 0.3, _ action: @escaping Done) {
        steps.append((title, { done in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { action(); done() } }
        }))
    }

    /// Waits until `condition` holds (checked every 0.1 s), then `report(met)`; logs a timeout.
    func wait(_ title: String, timeout: Double = 10, until condition: @escaping @MainActor () -> Bool, then report: @escaping @MainActor (Bool) -> Void = { _ in }) {
        steps.append((title, { [s] done in
            let start = Date()
            @MainActor func poll() {
                if condition() { report(true); return done() }
                if Date().timeIntervalSince(start) > timeout {
                    let sheet = (s.window?.window?.attachedSheet?.contentView).map { s.findAll(NSTextField.self, in: $0).map(\.stringValue).filter { !$0.isEmpty } } ?? []
                    let alerts = NSApp.windows.filter { $0.isVisible && $0 !== s.window?.window }.map { "\(type(of: $0)) «\($0.title)»" }
                    s.note("  !! timed out waiting (\(title)); shown: \(s.names()), sheet: \(sheet), other windows: \(alerts)")
                    report(false)
                    return done()
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { MainActor.assumeIsolated { poll() } }
            }
            poll()
        }))
    }

    /// A step that says itself when it's done.
    func custom(_ title: String, _ action: @escaping (@escaping Done) -> Void) {
        steps.append((title, action))
    }

    func start() { go(0) }

    private func go(_ index: Int) {
        guard index < steps.count else {
            cleanup()
            return s.run([])
        }
        let step = steps[index]
        step.action { [self] in
            if !step.title.isEmpty { s.note("[\(index)] \(step.title)") }
            go(index + 1)
        }
    }
}

extension Scenarios {
    // MARK: Helpers

    /// The view drawn into `<name>.png` in the scenario's output.
    /// On the window's background colour: in dark mode white text drawn on nothing would vanish.
    static func picture(_ s: Scenario, _ view: NSView?, _ name: String) {
        guard let view, view.bounds.width > 0, view.bounds.height > 0 else { return s.note("  (no picture \(name))") }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return s.note("  (no picture \(name))") }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let canvas = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: rep.pixelsWide, pixelsHigh: rep.pixelsHigh, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: canvas) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(rep.pixelsWide) / rep.size.width, y: CGFloat(rep.pixelsHigh) / rep.size.height)
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.setFill()
            NSRect(origin: .zero, size: rep.size).fill()
            rep.draw(in: NSRect(origin: .zero, size: rep.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        }
        NSGraphicsContext.restoreGraphicsState()
        try? canvas.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name + ".png"))
    }

    /// A menu's lines drawn as the menu shows them (a menu's own window can't be drawn into a
    /// picture): checkbox lines (views) are put into a window of their own for the moment.
    static func menuPicture(_ s: Scenario, _ menu: NSMenu, _ name: String) {
        let width = max(menu.items.compactMap { $0.view?.frame.width }.max() ?? 0, 220)
        let lineHeight: CGFloat = 24
        let height = menu.items.reduce(CGFloat(10)) { $0 + ($1.isSeparatorItem ? 11 : ($1.view?.frame.height ?? lineHeight)) }
        let panel = NSPanel(contentRect: NSRect(x: 40, y: 40, width: width, height: height), styleMask: [.borderless], backing: .buffered, defer: false)
        let content = FlippedView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        panel.contentView = content
        var y: CGFloat = 5
        var moved: [(view: NSView, item: NSMenuItem)] = []
        for item in menu.items {
            if item.isSeparatorItem {
                let line = NSBox(frame: NSRect(x: 10, y: y + 5, width: width - 20, height: 1))
                line.boxType = .separator
                content.addSubview(line)
                y += 11
            } else if let view = item.view {
                item.view = nil
                view.frame.origin = NSPoint(x: 0, y: y)
                content.addSubview(view)
                moved.append((view, item))
                y += view.frame.height
            } else {
                let mark = item.state == .on ? "✓ " : "   "
                let label = NSTextField(labelWithString: mark + item.title)
                label.font = .menuFont(ofSize: 0)
                label.textColor = item.isEnabled ? .labelColor : .disabledControlTextColor
                label.frame = NSRect(x: 10, y: y + 3, width: width - 20, height: 18)
                content.addSubview(label)
                y += lineHeight
            }
        }
        panel.orderFront(nil)
        content.layoutSubtreeIfNeeded()
        content.display()
        picture(s, content, name)
        panel.orderOut(nil)
        for (view, item) in moved {
            view.removeFromSuperview()
            item.view = view
        }
    }

    final class FlippedView: NSView {
        override var isFlipped: Bool { true }
    }

    /// Runs a tool and waits for it; its exit status.
    @discardableResult
    nonisolated static func tool(_ path: String, _ arguments: [String], in folder: URL? = nil, environment: [String: String]? = nil) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        if let folder { process.currentDirectoryURL = folder }
        if let environment { process.environment = environment }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }

    static func fileList(_ s: Scenario) -> FileListViewController? {
        (s.table?.delegate as? FileListViewController) ?? (s.grid?.delegate as? FileListViewController)
    }

    /// Selects every row named in `names` (details view).
    static func selectRows(_ s: Scenario, _ names: [String]) {
        guard let table = s.table else { return }
        let rows = (0..<table.numberOfRows).filter { row in
            (table.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView).map { names.contains($0.textField?.stringValue ?? "") } ?? false
        }
        s.window?.window?.makeFirstResponder(table)
        table.selectRowIndexes(IndexSet(rows), byExtendingSelection: false)
    }

    /// Names shown in whichever view is on (a disk's volume opens with icons), sorted.
    static func shown(_ s: Scenario) -> [String] {
        if let table = s.table, !(table.enclosingScrollView?.isHidden ?? true) { return s.names() }
        guard let grid = s.grid else { return [] }
        return (0..<grid.count).compactMap { (grid.item(at: grid.groups.indexPath(for: $0)) as? FileGridItem)?.textField?.stringValue }.sorted()
    }

    /// Double-click on `name` («Открыть»).
    static func open(_ s: Scenario, _ name: String) {
        s.select(name)
        s.send("openSelected:")
    }

    /// Where the selected tab is: «folder name», «archive.zip › inner/path», or the location.
    static func place(_ s: Scenario) -> String {
        guard let url = s.window?.selectedTab.url else { return "-" }
        if let place = ArchivePlace(url: url) { return "\(place.archive.lastPathComponent) › \(place.path.isEmpty ? "(top)" : place.path)" }
        if case .folder(let folder) = Location(url) { return folder.lastPathComponent }
        return "\(Location(url))"
    }

    static func crumbs(_ s: Scenario) -> [String] {
        s.find(BreadcrumbBar.self, in: s.window?.window?.contentView)?.crumbs.map(\.title) ?? []
    }

    static func commandBar(_ s: Scenario) -> CommandBar? { s.find(CommandBar.self, in: s.window?.window?.contentView) }

    /// The navigation row (address bar and search field), drawn.
    static func navigationRow(_ s: Scenario) -> NSView? {
        s.find(NSSearchField.self, in: s.window?.window?.contentView)?.superview?.superview
    }

    /// The password sheet: answers it with `password` («Открыть») or cancels it (nil). Returns
    /// what it said.
    @discardableResult
    static func answerPassword(_ s: Scenario, _ password: String?) -> String {
        guard let sheet = s.window?.window?.attachedSheet, let content = sheet.contentView else { s.note("  (no password sheet)"); return "" }
        let texts = s.findAll(NSTextField.self, in: content).filter { !($0 is NSSecureTextField) && !$0.isEditable }.map(\.stringValue).filter { !$0.isEmpty }
        if let password { s.find(NSSecureTextField.self, in: content)?.stringValue = password }
        let title = password == nil ? L("Отменить") : L("Открыть")
        guard let button = s.findAll(NSButton.self, in: content).first(where: { $0.title == title }) else { s.note("  (no «\(title)» button)"); return texts.joined(separator: " | ") }
        button.performClick(nil)
        return texts.joined(separator: " | ")
    }

    static func contextualTitles(_ s: Scenario) -> [String] {
        commandBar(s)?.contextualButtons.map { $0.contextual?.title ?? "?" } ?? []
    }

    /// A small real PNG (the preview pane and Quick Look show it).
    static func pngData(_ color: NSColor) -> Data? {
        let image = NSImage(size: NSSize(width: 64, height: 48), flipped: false) { rect in
            color.setFill()
            rect.fill()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 16, dy: 10)).fill()
            return true
        }
        return image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])
    }

    // MARK: archives

    /// zip, 7z and tar.gz opened as folders (double-click, nested folders, Up, Back, the address
    /// bar), read-only commands, Quick Look and the preview pane on an item, copy → paste and a
    /// drag (file promise) out, «Распаковать всё», an encrypted 7z (wrong password, the right one,
    /// cancelled), «Сжать в ▸» each format (+ undo), double-click set to extract, «Распаковать в…».
    static func archives(_ s: Scenario) {
        let box = s.sandbox
        let src = s.makeFiles(["notes.txt", "docs/"], in: "src")
        FileManager.default.createFile(atPath: src.appendingPathComponent("photo.png").path, contents: pngData(.systemTeal))
        s.makeFiles(["readme.txt", "inner/"], in: "src/docs")
        s.makeFiles(["deep.txt"], in: "src/docs/inner")
        let secret = s.makeFiles(["secret.txt", "folder/"], in: "secret-src")
        s.makeFiles(["hidden.txt"], in: "secret-src/folder")
        guard let sevenZip = ArchiveEngine.shared.sevenZip?.path else { s.note("!! no 7zz in the app (build.sh copies it)"); return s.run([]) }
        let env = ArchiveEngine.sevenZipEnvironment
        let top = ["docs", "notes.txt", "photo.png"]
        tool("/usr/bin/ditto", ["-c", "-k", src.path, box.appendingPathComponent("a.zip").path])
        tool(sevenZip, ["a", "-t7z", "-bd", "-y", box.appendingPathComponent("a.7z").path] + top, in: src, environment: env)
        tool("/usr/bin/bsdtar", ["-czf", box.appendingPathComponent("a.tar.gz").path, "-C", src.path] + top)
        // (The password on the command line only here, for the fixture; header encryption: names need it too)
        let password = "Пароль 7z"
        for name in ["secret.7z", "secret2.7z"] {
            tool(sevenZip, ["a", "-t7z", "-bd", "-y", "-mhe=on", "-p" + password, box.appendingPathComponent(name).path, "secret.txt", "folder"], in: secret, environment: env)
        }
        try? FileManager.default.removeItem(at: secret)
        s.note("  fixtures: \(s.files())")
        s.window?.window?.setFrame(NSRect(x: 120, y: 120, width: 1150, height: 640), display: true)
        s.window?.navigate(to: box)
        s.setViewMode(.details)
        let zipArchive = box.appendingPathComponent("a.zip")
        let flow = ScenarioFlow(s)
        let savedPane = PreviewPane.isShownByDefault
        let savedDoubleClick = Settings.archiveDoubleClick
        Settings.archiveDoubleClick = .openAsFolder
        flow.cleanup = {
            Settings.archiveDoubleClick = savedDoubleClick
            PreviewPane.isShownByDefault = savedPane
        }
        func shows(_ expected: [String]) -> () -> Bool { { s.names() == expected } }

        // zip: in, down, Up, Up, Back
        flow.wait("the sandbox", until: { s.names().contains("a.zip") })
        flow.step("double-click a.zip") { open(s, "a.zip") }
        flow.wait("a.zip shown as a folder", until: shows(top)) { _ in
            s.note("  at \(place(s)), \(s.names())  expect a.zip › (top), \(top); tabs: \(s.window?.tabs.count ?? 0)  expect 1")
            s.note("  breadcrumbs: \(crumbs(s))  expect … \(box.lastPathComponent), a.zip")
            picture(s, navigationRow(s), "breadcrumbs-zip")
            let field = s.find(NSSearchField.self, in: s.window?.window?.contentView)
            s.note("  search field enabled: \(field?.isEnabled ?? true), placeholder «\(field?.placeholderString ?? "")»  expect false, «Поиск в архиве недоступен»")
            s.note("  contextual commands: \(contextualTitles(s))  expect [Распаковать всё]")
            picture(s, commandBar(s), "commandbar-archive")
        }
        flow.step("read-only commands", after: 0.2) {
            s.select("notes.txt")
            guard let bar = commandBar(s) else { return s.note("  (no command bar)") }
            bar.updateState()
            let states = [BarCommand.cut, .copy, .paste, .rename, .share, .delete, .new].compactMap { command in
                bar.buttons[command].map { "\(command.rawValue) \($0.isEnabled ? "on" : "off")" }
            }
            s.note("  bar: \(states)  expect copy on, the rest off")
            let menu = NSMenu()
            let items = [("moveToTrash:", "delete"), ("renameSelected:", "rename"), ("paste:", "paste"), ("newFolder:", "new folder"), ("copy:", "copy")].map { action, name in
                (menu.addItem(withTitle: name, action: Selector(action), keyEquivalent: ""), name)
            }
            if let list = fileList(s) {
                s.note("  menu items enabled: \(items.map { "\($0.1) \(list.validateMenuItem($0.0))" })  expect only copy true")
            }
        }
        flow.step("open «docs»") { open(s, "docs") }
        flow.wait("in docs", until: shows(["inner", "readme.txt"])) { _ in
            s.note("  at \(place(s)), breadcrumbs: \(crumbs(s).suffix(3))  expect a.zip › docs, … a.zip, docs")
            picture(s, navigationRow(s), "breadcrumbs-docs")
        }
        flow.step("Up") { s.window?.goUp(nil) }
        flow.wait("the archive's top, «docs» selected", until: { s.names() == top && s.selectedNames == ["docs"] }) { _ in
            s.note("  at \(place(s)), selected \(s.selectedNames)")
        }
        flow.step("Up from the archive's top") { s.window?.goUp(nil) }
        flow.wait("its folder, the archive selected", until: { s.names().contains("a.zip") && s.selectedNames == ["a.zip"] }) { _ in
            s.note("  at \(place(s)), selected \(s.selectedNames)  expect \(box.lastPathComponent), [a.zip]")
        }
        flow.step("Back") { s.window?.goBack(nil) }
        flow.wait("in the archive again", until: shows(top)) { _ in s.note("  at \(place(s))") }

        // Quick Look and the preview pane extract the item into the cache
        flow.step("Quick Look on notes.txt") {
            s.select("notes.txt")
            s.send("quickLook:")
        }
        var quickLooked: URL?
        flow.wait("Quick Look shows the extracted file", until: {
            guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible,
                  let item = panel.currentPreviewItem as? ArchivePreviewItem, let file = item.fileURL else { return false }
            quickLooked = file
            return true
        }) { _ in
            let file = quickLooked
            let text = file.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            let mode = file.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.posixPermissions] as? Int }
            s.note("  file: …/\(file?.pathComponents.suffix(3).joined(separator: "/") ?? "-"), text «\(text ?? "-")», mode \(mode.map { String($0, radix: 8) } ?? "-")  expect notes.txt, 444")
            s.note("  in the session cache: \(file?.path.hasPrefix(ArchiveCache.session.path) == true)  expect true")
            s.send("quickLook:"); if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { QLPreviewPanel.shared().orderOut(nil) }; s.window?.window?.makeKeyAndOrderFront(nil)
        }
        flow.step("preview pane, photo.png selected", after: 0.5) {
            if s.window?.debugPreviewPane == nil { s.window?.togglePreviewPane(nil) }
            s.select("photo.png")
            if let pane = s.window?.debugPreviewPane {
                let texts = s.findAll(NSTextField.self, in: pane).filter { !$0.isHidden }.map(\.stringValue).filter { !$0.isEmpty }
                s.note("  at once: \(texts.prefix(3))  expect photo.png, «… — Извлечение из архива…»")
                picture(s, pane, "preview-placeholder-at-once")
                // (After one turn of the run loop: what's on screen before the file is extracted)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { MainActor.assumeIsolated { picture(s, pane, "preview-placeholder") } }
            }
        }
        flow.wait("the preview shows the extracted picture", until: {
            ArchiveBrowser.existing(for: zipArchive)?.cached("photo.png") != nil
        }) { _ in }
        flow.step("", after: 0.8) {
            picture(s, s.window?.debugPreviewPane, "preview-extracted")
            s.window?.togglePreviewPane(nil)
        }

        // Out of the archive: copy → paste, a drag (the file promise), «Распаковать всё»
        let out = box.appendingPathComponent("out")
        flow.step("copy docs + notes.txt, paste into «out» (another tab)") {
            try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            if QLPreviewPanel.sharedPreviewPanelExists() { QLPreviewPanel.shared().close() }; s.window?.window?.makeKeyAndOrderFront(nil); selectRows(s, ["docs", "notes.txt"]); s.note("  key window: \(NSApp.keyWindow.map { "\(type(of: $0))" } ?? "-")")
            s.send("copy:")
            s.window?.addTab(url: out)
        }
        flow.wait("", until: { fileList(s)?.directory?.lastPathComponent == "out" }) { _ in s.window?.window?.makeKeyAndOrderFront(nil); s.window?.window?.makeFirstResponder(s.table); s.send("paste:") }
        flow.wait("pasted", until: { FileManager.default.fileExists(atPath: out.appendingPathComponent("docs/inner/deep.txt").path) && s.files(in: out).count == 2 }) { _ in
            let deep = try? String(contentsOf: out.appendingPathComponent("docs/inner/deep.txt"), encoding: .utf8)
            s.note("  out: \(s.files(in: out)), docs/inner/deep.txt «\(deep ?? "-")»  expect [docs, notes.txt], «deep.txt»")
            s.window?.closeTab(at: 1)
        }
        // Another app pasting (Finder): small items come as files, extracted when asked for
        flow.step("another app reads docs + notes.txt as files (small: extracted when asked)") {
            let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
            let deep = urls.first.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("inner/deep.txt").path) } ?? false
            s.note("  file URLs: \(urls.map(\.lastPathComponent)), docs/inner/deep.txt \(deep)  expect [docs, notes.txt], true")
        }
        let dragged = box.appendingPathComponent("dragged")
        flow.custom("drag readme.txt out (its file promise written into «dragged»)") { done in
            try? FileManager.default.createDirectory(at: dragged, withIntermediateDirectories: true)
            guard let browser = ArchiveBrowser.existing(for: zipArchive), let entry = browser.index?.entry(at: "docs/readme.txt"),
                  let provider = ArchiveBrowser.dragWriter(for: ArchiveBrowser.item(for: entry, in: zipArchive), window: s.window?.window) as? NSFilePromiseProvider,
                  let delegate = provider.delegate else { s.note("  (no promise)"); return done() }
            let name = delegate.filePromiseProvider(provider, fileNameForType: provider.fileType)
            s.note("  promised: \(name) (\(provider.fileType))")
            delegate.filePromiseProvider(provider, writePromiseTo: dragged.appendingPathComponent(name)) { error in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        s.note("  written: \(s.files(in: dragged)), error: \(error.map { "\($0)" } ?? "none")  expect [readme.txt], none")
                        done()
                    }
                }
            }
        }
        flow.step("back into a.zip, «Распаковать всё»") { s.window?.navigate(to: ArchivePlace(archive: zipArchive).url) }
        flow.wait("", until: shows(top)) { _ in
            guard let button = commandBar(s)?.contextualButtons.first(where: { $0.contextual == .extractAll }) else { return s.note("  (no «Распаковать всё»)") }
            button.perform()
        }
        flow.wait("extracted next to the archive", until: { FileManager.default.fileExists(atPath: box.appendingPathComponent("a/docs/inner/deep.txt").path) }) { _ in
            s.note("  a/: \(s.files(in: box.appendingPathComponent("a")))  expect \(top)")
        }

        // 7z: the address bar into a folder of it; tar.gz: in and Up
        let sevenZipArchive = box.appendingPathComponent("a.7z")
        flow.step("7z: double-click") { s.window?.navigate(to: box) }
        flow.wait("", until: { s.names().contains("a.7z") }) { _ in open(s, "a.7z") }
        flow.wait("a.7z shown", until: shows(top)) { _ in s.note("  at \(place(s))") }
        flow.step("typed into the address bar: …/a.7z/docs/inner") {
            let typed = sevenZipArchive.path + "/docs/inner"
            guard let place = ArchivePlace.typed(typed) else { return s.note("  !! not understood as a place in the archive") }
            s.window?.navigate(to: place.url)
        }
        flow.wait("a.7z › docs/inner", until: shows(["deep.txt"])) { _ in
            s.note("  at \(place(s)), breadcrumbs: \(crumbs(s).suffix(4))  expect …, a.7z, docs, inner")
        }
        flow.step("tar.gz: double-click") { s.window?.navigate(to: box) }
        flow.wait("", until: { s.names().contains("a.tar.gz") }) { _ in open(s, "a.tar.gz") }
        flow.wait("a.tar.gz shown", until: shows(top)) { _ in open(s, "docs") }
        flow.wait("a.tar.gz › docs", until: shows(["inner", "readme.txt"])) { _ in
            s.note("  at \(place(s))")
            s.window?.goUp(nil)
        }
        flow.wait("Up", until: shows(top)) { _ in s.note("  at \(place(s))") }

        // An encrypted 7z (names encrypted too): wrong password, then the right one
        let secretArchive = box.appendingPathComponent("secret.7z")
        flow.step("secret.7z: double-click") { s.window?.navigate(to: box) }
        flow.wait("", until: { s.names().contains("secret.7z") }) { _ in open(s, "secret.7z") }
        flow.wait("the password is asked", until: { s.window?.window?.attachedSheet != nil }) { _ in
            picture(s, s.window?.window?.attachedSheet?.contentView, "password")
            s.note("  sheet: «\(answerPassword(s, "wrong"))»  (answered a wrong one)")
        }
        flow.wait("asked again", until: {
            guard let sheet = s.window?.window?.attachedSheet?.contentView else { return false }
            return s.findAll(NSTextField.self, in: sheet).contains { $0.stringValue == L("Неверный пароль. Попробуйте ещё раз.") }
        }) { _ in
            picture(s, s.window?.window?.attachedSheet?.contentView, "password-wrong")
            s.note("  sheet: «\(answerPassword(s, password))»  (answered the right one)")
        }
        flow.wait("secret.7z shown", until: shows(["folder", "secret.txt"])) { _ in
            s.note("  at \(place(s)), password kept in memory: \(ArchiveBrowser.existing(for: secretArchive)?.password == password)  expect true")
        }
        let out2 = box.appendingPathComponent("out2")
        flow.step("copy secret.txt, paste into «out2» in another tab (no second question)") {
            try? FileManager.default.createDirectory(at: out2, withIntermediateDirectories: true)
            s.select("secret.txt")
            s.send("copy:")
            s.window?.addTab(url: out2)
        }
        flow.wait("", until: { fileList(s)?.directory?.lastPathComponent == "out2" }) { _ in s.window?.window?.makeKeyAndOrderFront(nil); s.window?.window?.makeFirstResponder(s.table); s.send("paste:") }
        flow.wait("pasted", until: { s.files(in: out2) == ["secret.txt"] }) { _ in
            let text = try? String(contentsOf: out2.appendingPathComponent("secret.txt"), encoding: .utf8)
            s.note("  out2: \(s.files(in: out2)) «\(text ?? "-")», asked: \(s.window?.window?.attachedSheet != nil)  expect [secret.txt] «secret.txt», false")
            s.window?.closeTab(at: 1)
        }
        flow.step("secret2.7z: double-click, then cancel the question") { s.window?.navigate(to: box) }
        flow.wait("", until: { s.names().contains("secret2.7z") }) { _ in open(s, "secret2.7z") }
        flow.wait("asked", until: { s.window?.window?.attachedSheet != nil }) { _ in answerPassword(s, nil) }
        flow.wait("back in the folder", until: { s.window?.window?.attachedSheet == nil && s.names().contains("secret2.7z") }) { _ in
            s.note("  at \(place(s))  expect \(box.lastPathComponent)")
        }

        // «Сжать в ▸» each format, undo of the last; then the listing of each archive made
        let made = CompressionFormat.allCases.map { box.appendingPathComponent("src." + $0.fileExtension) }
        for (format, archive) in zip(CompressionFormat.allCases, made) {
            flow.step("Сжать в ▸ \(format.title)") {
                s.select("src")
                let item = NSMenuItem()
                item.representedObject = format.rawValue
                // (To the scenario's window when WinEx isn't frontmost: no key window then)
                if !NSApp.sendAction(#selector(FileListViewController.compress(_:)), to: nil, from: item),
                   s.window?.window?.firstResponder?.tryToPerform(#selector(FileListViewController.compress(_:)), with: item) != true {
                    s.note("  (nobody compressed)")
                }
            }
            flow.wait("", until: { FileManager.default.fileExists(atPath: archive.path) && s.window?.window?.attachedSheet == nil })
        }
        flow.custom("each archive read back") { done in
            Task { @MainActor in
                for archive in made {
                    guard let format = ArchiveFormat.detect(archive) else { s.note("  \(archive.lastPathComponent): no format"); continue }
                    let entries = (try? await ArchiveEngine.shared.list(archive, format: format, password: nil)) ?? []
                    let deep = entries.contains { $0.path.hasSuffix("docs/inner/deep.txt") }
                    s.note("  \(archive.lastPathComponent): \(entries.count) entries, docs/inner/deep.txt: \(deep)  expect true")
                }
                done()
            }
        }
        flow.step("undo (the last archive made)", after: 0.5) {
            s.window?.window?.makeFirstResponder(s.table)
            s.send("undo:")
        }
        flow.wait("src.tar.gz gone", until: { !FileManager.default.fileExists(atPath: made[3].path) }) { gone in
            s.note("  src.tar.gz removed by undo: \(gone)")
        }

        // Settings ▸ Основные: double-click extracts; «Распаковать в…» (its folder given)
        var before: [String] = []
        flow.step("double-click set to extract; a.tar.gz double-clicked") {
            Settings.archiveDoubleClick = .extract
            before = s.files()
            open(s, "a.tar.gz")
        }
        flow.wait("extracted, not opened", until: { s.files().count == before.count + 1 }, then: { _ in
            s.note("  at \(place(s)), new: \(Set(s.files()).subtracting(before).sorted())  expect \(box.lastPathComponent), a folder «a …»")
            Settings.archiveDoubleClick = .openAsFolder
        })
        let chosen = box.appendingPathComponent("chosen")
        flow.step("Распаковать в… «chosen»: a.7z") {
            try? FileManager.default.createDirectory(at: chosen, withIntermediateDirectories: true)
            FileCommands.extract(sevenZipArchive, to: chosen, window: s.window?.window)
        }
        flow.wait("", until: { FileManager.default.fileExists(atPath: chosen.appendingPathComponent("a/notes.txt").path) }) { _ in
            s.note("  chosen/a: \(s.files(in: chosen.appendingPathComponent("a")))  expect \(top)")
        }
        flow.start()
    }

    // MARK: iso

    /// An ISO made with `hdiutil makehybrid`: «Подключить образ» in its menu, double-click mounts it
    /// and shows its volume in the same tab, again finds the same volume; ejected. Always detached
    /// at the end, also when a step failed.
    static func iso(_ s: Scenario) {
        let box = s.sandbox
        let content = s.makeFiles(["readme.txt", "docs/"], in: "disc")
        s.makeFiles(["a.txt"], in: "disc/docs")
        let name = "WinExISO\(Int.random(in: 1000...9999))"
        let image = box.appendingPathComponent("disc.iso")
        let made = tool("/usr/bin/hdiutil", ["makehybrid", "-quiet", "-iso", "-joliet", "-default-volume-name", name, "-o", image.path, content.path])
        try? FileManager.default.removeItem(at: content)
        s.note("  makehybrid: \(made), \(s.files())")
        var volume: URL?
        func detach() {
            // (Every volume of this image: by its name, also «name 1» if it was mounted twice)
            for path in ((try? FileManager.default.contentsOfDirectory(atPath: "/Volumes")) ?? []) where path.hasPrefix(name) {
                tool("/usr/bin/hdiutil", ["detach", "/Volumes/" + path, "-force", "-quiet"])
            }
        }
        // However the scenario ends: the watchdog, then the last step
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { detach() }
        s.window?.navigate(to: box)
        s.setViewMode(.details)
        let flow = ScenarioFlow(s)
        flow.cleanup = {
            detach()
            let left = ((try? FileManager.default.contentsOfDirectory(atPath: "/Volumes")) ?? []).filter { $0.hasPrefix(name) }
            s.note("  volumes left: \(left)  expect []")
        }
        flow.wait("the folder", until: { s.names() == ["disc.iso"] })
        flow.step("its context menu") {
            s.select("disc.iso")
            // (A right-click on its row: the table records the clicked row the menu is for)
            guard let table = s.table, let window = table.window,
                  let event = NSEvent.mouseEvent(with: .rightMouseDown, location: table.convert(NSPoint(x: 60, y: table.rect(ofRow: max(table.selectedRow, 0)).midY), to: nil),
                                                 modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
                  let menu = table.menu(for: event) else { return s.note("  (no menu)") }
            menu.delegate?.menuNeedsUpdate?(menu)
            let titles = menu.items.map { $0.title.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\u{FFFC}"))) }
            s.note("  «Подключить образ»: \(titles.contains { $0.contains(L("Подключить образ")) })  expect true")
            menu.delegate?.menuDidClose?(menu)
        }
        flow.step("double-click disc.iso") { open(s, "disc.iso") }
        flow.wait("its volume shown in the same tab", timeout: 20, until: { s.window?.selectedTab.url.path.hasPrefix("/Volumes/" + name) == true && shown(s).contains("readme.txt") }) { _ in
            volume = s.window?.selectedTab.url
            s.note("  at \(volume?.path ?? "-"), \(shown(s)) (\(fileList(s)?.viewMode == .details ? "details" : "icons")), tabs \(s.window?.tabs.count ?? 0)  expect /Volumes/\(name), [docs, readme.txt], 1")
            s.note("  breadcrumbs: \(crumbs(s))")
        }
        flow.step("back; double-click it again (already mounted)") { s.window?.goBack(nil) }
        flow.wait("", until: { s.names() == ["disc.iso"] }) { _ in open(s, "disc.iso") }
        flow.wait("the same volume", timeout: 20, until: { s.window?.selectedTab.url.path.hasPrefix("/Volumes/" + name) == true }) { _ in
            let mounted = ((try? FileManager.default.contentsOfDirectory(atPath: "/Volumes")) ?? []).filter { $0.hasPrefix(name) }
            s.note("  at \(s.window?.selectedTab.url.path ?? "-"), volumes of it: \(mounted)  expect one")
        }
        flow.step("eject («Извлечь»)") {
            s.window?.navigate(to: box)
            if let volume { Places.unmount(volume) }
        }
        flow.wait("ejected", timeout: 15, until: { volume.map { !FileManager.default.fileExists(atPath: $0.path) } ?? true }) { gone in
            s.note("  ejected: \(gone)")
        }
        flow.start()
    }

    // MARK: filters

    /// Column filters: Type then Size from the header's «⌄» (checkbox lines; the menu stays open
    /// while the list follows), every view, the status bar, the tab's own; leaving resets them.
    /// Search filters: `ext:`, `size:`, Russian keys, filters only; the command bar's «Тип ▾»
    /// and «Размер ▾» buttons writing into the field.
    static func filters(_ s: Scenario) {
        let folder = s.makeFiles(["a.pdf", "c.png", "d.txt", "e.txt"], in: "f")
        FileManager.default.createFile(atPath: folder.appendingPathComponent("big.pdf").path, contents: Data(count: 3 * 1_048_576))
        let other = s.makeFiles(["x.txt"], in: "other")
        s.window?.window?.setFrame(NSRect(x: 120, y: 120, width: 1200, height: 620), display: true)
        s.window?.navigate(to: folder)
        s.setViewMode(.details)
        let all = ["a.pdf", "big.pdf", "c.png", "d.txt", "e.txt"]
        let flow = ScenarioFlow(s)
        var menuOpen = false
        var observers: [NSObjectProtocol] = []
        observers.append(NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { _ in menuOpen = true })
        observers.append(NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: nil) { _ in menuOpen = false })
        flow.cleanup = { observers.forEach(NotificationCenter.default.removeObserver) }
        func status() -> String {
            guard let view = s.find(FilterStatusView.self, in: s.window?.window?.contentView), !view.isHidden else { return "(none)" }
            return s.findAll(NSTextField.self, in: view).map(\.stringValue).joined(separator: " ")
        }
        func header() -> FileHeaderView? { s.table?.headerView as? FileHeaderView }

        /// Opens a column's filter menu by a click on its «⌄»; while it is open, `inside(menu, close)` acts.
        func columnMenu(_ id: String, _ inside: @escaping @MainActor (NSMenu, @escaping () -> Void) -> Void) -> (@escaping ScenarioFlow.Done) -> Void {
            { done in
                guard let table = s.table, let header = header(), let window = header.window else { s.note("  (no header)"); return done() }
                let column = table.column(withIdentifier: .init(id))
                guard column >= 0 else { s.note("  (no column \(id))"); return done() }
                let chevron = header.chevronRect(ofColumn: column)
                var observer: NSObjectProtocol?
                observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
                    if let observer { NotificationCenter.default.removeObserver(observer) }
                    guard let menu = note.object as? NSMenu else { return }
                    let timer = Timer(timeInterval: 0.3, repeats: false) { _ in
                        MainActor.assumeIsolated { inside(menu) { menu.cancelTracking() } }
                    }
                    RunLoop.main.add(timer, forMode: .common)
                }
                guard let event = NSEvent.mouseEvent(with: .leftMouseDown, location: header.convert(NSPoint(x: chevron.midX, y: chevron.midY), to: nil),
                                                     modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                     context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return done() }
                // (Blocks while the menu is open)
                header.mouseDown(with: event)
                if let observer { NotificationCenter.default.removeObserver(observer) }
                done()
            }
        }
        func rows(_ menu: NSMenu) -> [FilterCheckboxView] { menu.items.compactMap { $0.view as? FilterCheckboxView } }
        func check(_ menu: NSMenu, _ title: (String) -> Bool) {
            guard let row = rows(menu).first(where: { title($0.checkbox.title) }) else { return s.note("  (no such line)") }
            row.checkbox.performClick(nil)
        }

        flow.wait("the folder", until: { s.names() == all })
        flow.custom("Type ▾: check PDF, then Изображения — the menu stays open") { done in
            columnMenu("type") { menu, close in
                s.note("  lines: \(rows(menu).map(\.checkbox.title)), then: \(menu.items.filter { $0.view == nil && !$0.isSeparatorItem }.map(\.title))")
                menuPicture(s, menu, "type-menu")
                check(menu) { $0.localizedCaseInsensitiveContains("PDF") }
                let later = Timer(timeInterval: 0.4, repeats: false) { _ in
                    MainActor.assumeIsolated {
                        s.note("  behind the open menu: \(s.names()), menu open: \(menuOpen)  expect [a.pdf, big.pdf], true")
                        check(menu) { $0.hasPrefix(L("Изображения")) }
                        let last = Timer(timeInterval: 0.4, repeats: false) { _ in
                            MainActor.assumeIsolated {
                                s.note("  then: \(s.names()), menu open: \(menuOpen)  expect [a.pdf, big.pdf, c.png], true")
                                menuPicture(s, menu, "type-menu-checked")
                                close()
                            }
                        }
                        RunLoop.main.add(last, forMode: .common)
                    }
                }
                RunLoop.main.add(later, forMode: .common)
            }(done)
        }
        flow.step("filtered by type", after: 0.4) {
            s.note("  \(s.names()), status «\(status())»  expect [a.pdf, big.pdf, c.png], «Фильтр: Тип · Сбросить»")
            picture(s, header(), "header-filtered")
            picture(s, s.find(FilterStatusView.self, in: s.window?.window?.contentView)?.superview, "statusbar-filtered")
        }
        flow.custom("Size ▾: the biggest group") { done in
            columnMenu("size") { menu, close in
                let titles = rows(menu).map(\.checkbox.title)
                s.note("  lines: \(titles)")
                menuPicture(s, menu, "size-menu")
                if let last = rows(menu).last { last.checkbox.performClick(nil) }
                let later = Timer(timeInterval: 0.4, repeats: false) { _ in MainActor.assumeIsolated { close() } }
                RunLoop.main.add(later, forMode: .common)
            }(done)
        }
        flow.step("Type AND Size", after: 0.4) {
            s.note("  \(s.names()), status «\(status())»  expect [big.pdf], «Фильтр: Тип, Размер · Сбросить»")
            picture(s, header(), "header-filtered-2")
        }
        flow.step("in large icons") { s.setViewMode(.largeIcons) }
        flow.step("", after: 0.6) {
            s.note("  icons: \(s.grid?.count ?? -1)  expect 1")
            s.setViewMode(.details)
        }
        flow.step("another tab, then back to this one", after: 0.5) { s.window?.addTab(url: other) }
        flow.step("", after: 0.8) {
            s.note("  the new tab: \(s.names()), status «\(status())»  expect [x.txt], (none)")
            s.window?.selectTab(at: 0)
        }
        flow.step("", after: 0.8) {
            s.note("  this tab again: \(s.names()), status «\(status())»  expect [big.pdf], filtered")
            s.window?.closeTab(at: 1)
        }
        flow.step("elsewhere, then Back", after: 0.5) { s.window?.navigate(to: other) }
        flow.step("", after: 0.8) { s.window?.goBack(nil) }
        flow.wait("unfiltered", until: { s.names() == all }) { _ in s.note("  \(s.names()), status «\(status())»  expect all, (none)") }

        // Search filters
        func field() -> NSSearchField? { s.find(NSSearchField.self, in: s.window?.window?.contentView) }
        func type(_ text: String) {
            guard let field = field(), let action = field.action else { return s.note("  (no search field)") }
            field.stringValue = text
            NSApp.sendAction(action, to: field.target, from: field)
        }
        flow.step("search «ext:pdf» (filters only)") { type("ext:pdf") }
        flow.wait("results", until: { s.names() == ["a.pdf", "big.pdf"] }) { _ in
            s.note("  \(s.names()), \(s.window?.selectedTab.title ?? "?")  expect [a.pdf, big.pdf]")
            s.note("  contextual commands: \(contextualTitles(s))  expect [Дата изменения, Дата создания, Тип, Расширение, Размер]")
            picture(s, commandBar(s), "commandbar-search")
        }
        flow.step("«ext:pdf size:>1MB»") { type("ext:pdf size:>1MB") }
        flow.wait("results", until: { s.names() == ["big.pdf"] }) { _ in s.note("  \(s.names())  expect [big.pdf]") }
        flow.step("«расширение:txt»") { type("расширение:txt") }
        flow.wait("results", until: { s.names() == ["d.txt", "e.txt"] }) { _ in s.note("  \(s.names())  expect [d.txt, e.txt]") }
        flow.step("«размер:<1KB тип:изображение»") { type("размер:<1KB тип:изображение") }
        flow.wait("results", until: { s.names() == ["c.png"] }) { _ in s.note("  \(s.names())  expect [c.png]") }

        /// Opens a contextual button's menu, pictures it, chooses the item `pick` finds (after closing it).
        func barMenu(_ command: ContextualCommand, picture name: String, pick: @escaping @MainActor (NSMenu) -> NSMenuItem?) -> (@escaping ScenarioFlow.Done) -> Void {
            { done in
                guard let button = commandBar(s)?.contextualButtons.first(where: { $0.contextual == command }) else { s.note("  (no \(command.title) button)"); return done() }
                var chosen: NSMenuItem?
                var observer: NSObjectProtocol?
                observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
                    if let observer { NotificationCenter.default.removeObserver(observer) }
                    guard let menu = note.object as? NSMenu else { return }
                    let timer = Timer(timeInterval: 0.3, repeats: false) { _ in
                        MainActor.assumeIsolated {
                            s.note("  menu: \(menu.items.map { $0.isSeparatorItem ? "—" : ($0.state == .on ? "✓" : "") + $0.title })")
                            menuPicture(s, menu, name)
                            chosen = pick(menu)
                            menu.cancelTracking()
                        }
                    }
                    RunLoop.main.add(timer, forMode: .common)
                }
                button.perform()
                if let observer { NotificationCenter.default.removeObserver(observer) }
                if let chosen, let action = chosen.action {
                    s.note("  chose «\(chosen.title)»")
                    NSApp.sendAction(action, to: chosen.target, from: chosen)
                }
                done()
            }
        }
        // «Расширение ▾»: the results' extensions; picking one keeps the others to add
        flow.step("«date:today» (everything here)") { type("date:today") }
        flow.wait("results", until: { s.names().contains("a.pdf") && s.names().contains("d.txt") }) { _ in s.note("  \(s.names())") }
        flow.custom("«Расширение ▾»: txt") { done in
            barMenu(.extFilter, picture: "search-ext-menu") { menu in menu.items.first { $0.title.contains("txt (") } }(done)
        }
        flow.wait("only txt", until: { s.names() == ["d.txt", "e.txt"] }) { _ in
            s.note("  field «\(field()?.stringValue ?? "")», \(s.names())  expect …расширение:txt, [d.txt, e.txt]")
        }
        flow.custom("«Расширение ▾» again: pdf added") { done in
            barMenu(.extFilter, picture: "search-ext-menu-2") { menu in menu.items.first { $0.title.contains("pdf (") } }(done)
        }
        flow.wait("txt and pdf", until: { s.names() == ["a.pdf", "big.pdf", "d.txt", "e.txt"] }) { _ in
            s.note("  field «\(field()?.stringValue ?? "")», \(s.names())  expect txt,pdf, [a.pdf, big.pdf, d.txt, e.txt]")
        }
        flow.custom("«Дата создания ▾»: Сегодня") { done in
            barMenu(.createdFilter, picture: "search-created-menu") { menu in menu.items.first { $0.title.hasSuffix(L("Сегодня")) } }(done)
        }
        flow.wait("created today", until: { field()?.stringValue.contains(SearchSyntax.Key.created.text + ":") == true && s.names().count == 4 }) { _ in
            s.note("  field «\(field()?.stringValue ?? "")», \(s.names())  expect создан:сегодня, same 4")
        }
        flow.step("«ext:pdf» again") { type("ext:pdf") }
        flow.wait("", until: { s.names() == ["a.pdf", "big.pdf"] })
        flow.custom("«Размер ▾»: the group of big.pdf") { done in
            barMenu(.sizeFilter, picture: "search-size-menu") { menu in
                let group = FileGrouping.group(of: FileItem(url: folder.appendingPathComponent("big.pdf")), by: "size").title
                return menu.items.first { $0.title.hasSuffix(group) }
            }(done)
        }
        flow.wait("refined", until: { s.names() == ["big.pdf"] }) { _ in
            s.note("  field «\(field()?.stringValue ?? "")», \(s.names())  expect «ext:pdf размер:…», [big.pdf]")
        }
        flow.custom("«Тип ▾»: Изображения (replaces nothing, adds тип:)") { done in
            barMenu(.kindFilter, picture: "search-kind-menu") { menu in
                menu.items.first { $0.title.hasSuffix(L("Изображения")) }
            }(done)
        }
        flow.wait("refined", until: { s.names().isEmpty && field()?.stringValue.contains(":") == true }) { _ in
            s.note("  field «\(field()?.stringValue ?? "")», \(s.names())  expect ext:pdf, size, kind images → []")
        }
        flow.custom("«Размер ▾»: «Любой» removes size:") { done in
            barMenu(.sizeFilter, picture: "search-size-menu-2") { menu in menu.items.first }(done)
        }
        flow.step("", after: 1.0) {
            s.note("  field «\(field()?.stringValue ?? "")»  expect no размер:")
            type("")
        }
        flow.wait("back in the folder", until: { s.names() == all }) { _ in s.note("  contextual commands: \(contextualTitles(s))  expect []") }
        // The magnifier's «Фильтры»: submenus of values and of what to type («Больше…» → `размер:>`)
        flow.step("magnifier ▸ Фильтры ▸ Размер ▸ Больше…") {
            let menu = s.window?.debugSearchOptionsMenu()
            s.note("  filters: \(menu?.items.filter { $0.submenu != nil }.map(\.title) ?? [])  expect no «Тип»")
            let size = menu?.items.first { $0.title.hasSuffix(L("Размер")) }?.submenu
            guard let item = size?.items.first(where: { $0.title.hasSuffix(L("Больше… (например, 10МБ)")) }), let action = item.action else {
                return s.note("  (no «Больше…»)")
            }
            NSApp.sendAction(action, to: item.target, from: item)
            let editor = field()?.currentEditor()
            s.note("  field «\(field()?.stringValue ?? "")», cursor \(editor?.selectedRange.location ?? -1)  expect «\(SearchSyntax.Key.size.text):>», at its end")
        }
        flow.step("type «1MB»", after: 0.3) { type(SearchSyntax.Key.size.text + ":>1MB") }
        flow.wait("big ones", until: { s.names() == ["big.pdf"] }) { _ in s.note("  \(s.names())  expect [big.pdf]") }
        flow.step("clear") { type("") }
        flow.wait("back in the folder", until: { s.names() == all })
        flow.start()
    }
}
#endif

import AppKit
import Testing
@testable import WinEx

/// A throwaway folder per test.
func tempFolder() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("winex-tests-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

struct NamingTests {
    @Test func copyNamesCountUp() throws {
        let dir = tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(FileOps.uniqueDestination(for: "a.txt", in: dir).lastPathComponent == "a.txt")
        FileManager.default.createFile(atPath: dir.appendingPathComponent("a.txt").path, contents: nil)
        #expect(FileOps.uniqueDestination(for: "a.txt", in: dir).lastPathComponent == "a - копия.txt")
        FileManager.default.createFile(atPath: dir.appendingPathComponent("a - копия.txt").path, contents: nil)
        #expect(FileOps.uniqueDestination(for: "a.txt", in: dir).lastPathComponent == "a - копия (2).txt")
    }

    @Test func newItemNamesKeepExtension() {
        let dir = tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(FileOps.newFolderURL(in: dir).lastPathComponent == "Новая папка")
        try? FileManager.default.createDirectory(at: dir.appendingPathComponent("Новая папка"), withIntermediateDirectories: false)
        #expect(FileOps.newFolderURL(in: dir).lastPathComponent == "Новая папка (2)")
        FileManager.default.createFile(atPath: dir.appendingPathComponent("Документ.txt").path, contents: nil)
        #expect(FileOps.newItemURL(named: "Документ.txt", in: dir).lastPathComponent == "Документ (2).txt")
    }

    @Test func renameSelectsNameWithoutExtension() {
        #expect(FileOps.baseNameRange(of: "report.final.docx", isFolder: false) == NSRange(location: 0, length: 12))
        #expect(FileOps.baseNameRange(of: "archive.zip", isFolder: true) == NSRange(location: 0, length: 11))
        #expect(FileOps.baseNameRange(of: "README", isFolder: false) == NSRange(location: 0, length: 6))
    }

    @Test func f2AgainGoesRoundTheNameParts() {
        let name = "report.final.docx"
        let base = NSRange(location: 0, length: 12), whole = NSRange(location: 0, length: 17), ext = NSRange(location: 13, length: 4)
        #expect(FileOps.nextRenameSelection(after: base, in: name, isFolder: false) == whole)
        #expect(FileOps.nextRenameSelection(after: whole, in: name, isFolder: false) == ext)
        #expect(FileOps.nextRenameSelection(after: ext, in: name, isFolder: false) == base)
        // A caret somewhere (typed, clicked): back to the name
        #expect(FileOps.nextRenameSelection(after: NSRange(location: 3, length: 0), in: name, isFolder: false) == base)
        // No extension to select apart: the whole name each time
        #expect(FileOps.nextRenameSelection(after: whole, in: name, isFolder: true) == whole)
        #expect(FileOps.nextRenameSelection(after: NSRange(location: 0, length: 6), in: "README", isFolder: false) == NSRange(location: 0, length: 6))
    }

    @Test(arguments: [(1, "элемент"), (2, "элемента"), (5, "элементов"), (11, "элементов"), (21, "элемент"), (104, "элемента"), (112, "элементов")])
    func russianPlural(_ n: Int, _ expected: String) {
        #expect(plural(n, "элемент", "элемента", "элементов") == expected)
    }
}

struct TabHistoryTests {
    @Test func backForwardUp() {
        let tab = ExplorerTab(url: URL(fileURLWithPath: "/Users"))
        tab.navigate(to: URL(fileURLWithPath: "/Users/Shared"))
        #expect(tab.canGoBack && !tab.canGoForward)
        tab.goBack()
        #expect(tab.url.path == "/Users" && tab.canGoForward)
        tab.goForward()
        tab.goUp()
        #expect(tab.url.path == "/Users")
        #expect(tab.pendingSelection.map(\.path) == ["/Users/Shared"])
    }

    @Test func tagLocationsAreNotFolders() {
        let url = Location.tagURL("Лиловый")
        #expect(Location(url) == .tag("Лиловый"))
        let tab = ExplorerTab(url: url)
        #expect(tab.title == "Лиловый" && !tab.canGoUp)
        // A folder whose path looks like the tag is still a different place
        tab.navigate(to: URL(fileURLWithPath: "/Лиловый"))
        #expect(tab.canGoBack)
    }

    @Test func locationsDecodeFromURLs() {
        #expect(Location(Places.networkURL) == .network)
        #expect(Location(Places.trashURL) == .trash)
        #expect(Location(Places.trashURL.appendingPathComponent("x")) != .trash)
        #expect(Location(URL(fileURLWithPath: "/Users/")) == Location(URL(fileURLWithPath: "/Users")))
        #expect(Location(Location.tagURL("Проект")).addressText == "Теги: Проект")
        #expect(Location(URL(fileURLWithPath: "/Users")).directory?.path == "/Users")
        #expect(Location(Places.networkURL).directory == nil)
    }
}

@MainActor
struct TagTests {
    @Test func tagsRoundTripWithColors() throws {
        let dir = tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("f.txt")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        try FileTags.setTags([.init(name: "Лиловый", color: 3), .init(name: "Проект", color: 0)], on: file)
        #expect(FileTags.tags(of: file) == [.init(name: "Лиловый", color: 3), .init(name: "Проект", color: 0)])
        // Readable by the system too
        #expect((try file.resourceValues(forKeys: [.tagNamesKey])).tagNames == ["Лиловый", "Проект"])
        try FileTags.setTags([], on: file)
        #expect(FileTags.tags(of: file).isEmpty)
    }

    @Test func folderCustomizationUsesFindersFormat() throws {
        let dir = tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FolderCustomization.write(.symbol("star.fill"), to: dir)
        #expect(FolderCustomization.read(dir) == .symbol("star.fill"))
        try FolderCustomization.write(.emoji("🐱"), to: dir)
        #expect(FolderCustomization.read(dir) == .emoji("🐱"))
        try FolderCustomization.write(nil, to: dir)
        #expect(FolderCustomization.read(dir) == nil)
    }
}

@MainActor
struct UndoTests {
    /// Registers inside an explicit group (there's no event loop in tests).
    func step(_ body: () -> Void) {
        FileUndo.manager.groupsByEvent = false
        FileUndo.manager.beginUndoGrouping()
        body()
        FileUndo.manager.endUndoGrouping()
    }

    @Test func renameUndoRedo() throws {
        let dir = tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let old = dir.appendingPathComponent("a.txt"), new = dir.appendingPathComponent("b.txt")
        FileManager.default.createFile(atPath: old.path, contents: nil)
        try FileManager.default.moveItem(at: old, to: new)
        step { FileUndo.recordRename(from: old, to: new) }
        #expect(FileUndo.manager.undoActionName == "Переименование")
        FileUndo.manager.undo(); FileUndo.waitForFileWork()
        #expect(FileManager.default.fileExists(atPath: old.path) && !FileManager.default.fileExists(atPath: new.path))
        FileUndo.manager.redo(); FileUndo.waitForFileWork()
        #expect(FileManager.default.fileExists(atPath: new.path))
    }

    @Test func moveUndo() throws {
        let dir = tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let sub = dir.appendingPathComponent("sub")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let from = dir.appendingPathComponent("x.txt"), to = sub.appendingPathComponent("x.txt")
        FileManager.default.createFile(atPath: from.path, contents: nil)
        try FileManager.default.moveItem(at: from, to: to)
        step { FileUndo.recordMove([(from, to)]) }
        FileUndo.manager.undo(); FileUndo.waitForFileWork()
        #expect(FileManager.default.fileExists(atPath: from.path))
    }
}

@MainActor
struct ShortcutTests {
    /// A real keyboard sends ⇧⌘N as "N": every Shift chord must be written with the shifted character.
    @Test func shiftChordsUseShiftedCharacters() {
        _ = NSApplication.shared  // the menu builder registers the Window menu with NSApp
        let menu = MainMenu.build()
        let items = menu.items.compactMap(\.submenu).flatMap(\.items).filter { !$0.keyEquivalent.isEmpty }
        for item in items where item.keyEquivalentModifierMask.contains(.shift) {
            Issue.record("«\(item.title)» still uses \(item.keyEquivalent) + Shift")
        }
        #expect(items.contains { $0.title == "Новая папка" && $0.keyEquivalent == "N" })
        #expect(items.contains { $0.title == "Повторить" && $0.keyEquivalent == "Z" })
    }
}

@MainActor
struct ContextMenuTests {
    final class Actions: NSObject, FileMenuActions {
        func openSelected(_ sender: Any?) {}
        func quickLook(_ sender: Any?) {}
        func cut(_ sender: Any?) {}
        func copy(_ sender: Any?) {}
        func copyPath(_ sender: Any?) {}
        func renameSelected(_ sender: Any?) {}
        func moveToTrash(_ sender: Any?) {}
        func share(_ sender: Any?) {}
        func toggleTag(_ sender: NSMenuItem) {}
        func customizeFolder(_ sender: Any?) {}
        func assignTags(_ sender: Any?) {}
        func showProperties(_ sender: Any?) {}
        func duplicate(_ sender: Any?) {}
        func compress(_ sender: Any?) {}
        func extractArchive(_ sender: Any?) {}
        func extractArchiveTo(_ sender: Any?) {}
        func extractArchiveIntoFolder(_ sender: Any?) {}
        func makeAlias(_ sender: Any?) {}
        func showOriginal(_ sender: Any?) {}
        func showPackageContents(_ sender: Any?) {}
    }

    /// Folder windows and the desktop build the file menu the same way; every action reaches the target.
    @Test func fileMenuItemsAreWiredToTheTarget() {
        let target = Actions()
        let menu = NSMenu()
        FileContextMenu.addItems(to: menu, for: [URL(fileURLWithPath: "/Users")], target: target, folderTabs: true, customizableFolder: true)
        // Titles carry their icon (an attachment) in front
        // …and the shortcut after a tab
        let titles = menu.items.map { ($0.title.components(separatedBy: "\t").first ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "\u{FFFC} ")) }
        for title in ["Открыть", "Открыть в новой вкладке", "Копировать путь", "Настроить папку…", "Свойства"] {
            #expect(titles.contains(title))
        }
        // Cut / copy / rename / share / delete are the row of buttons on top
        #expect(menu.items.first?.view != nil && !titles.contains("Вырезать"))
        #expect(menu.items.first { $0.title.contains("Свойства") }?.title.hasSuffix("\t⌘I") == true)
        #expect(menu.items.first { $0.title.contains("Дублировать") }?.attributedTitle?.containsAttachments == true)
        // («Добавить в Dock» is the stacks' own, whoever shows the menu; «Анализ места…» too)
        for item in menu.items where item.action != nil && item.submenu == nil && item.target !== StackOptions.shared
            && item.target !== SpaceAnalysisWindowController.menuTarget {
            #expect(item.target === target, "«\(item.title)»")
        }
        let desktop = NSMenu()
        FileContextMenu.addItems(to: desktop, for: [URL(fileURLWithPath: "/Users")], target: target, folderTabs: false, customizableFolder: false)
        #expect(!desktop.items.contains { $0.title.contains("Открыть в новой вкладке") || $0.title.contains("Настроить папку…") })
    }
}

struct WindowPlacementTests {
    let left = WindowPlacement.Screen(id: "L", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                      visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1050))
    let right = WindowPlacement.Screen(id: "R", frame: CGRect(x: 1920, y: 0, width: 2560, height: 1440),
                                       visibleFrame: CGRect(x: 1920, y: 0, width: 2560, height: 1410))
    let onRight = WindowPlacement.Saved(frame: CGRect(x: 2100, y: 200, width: 1000, height: 640), screenID: "R",
                                        screenFrame: CGRect(x: 1920, y: 0, width: 2560, height: 1440))

    @Test func sameMonitorSameSpot() {
        #expect(WindowPlacement.frame(for: onRight, screens: [left, right]) == onRight.frame)
    }

    @Test func followsTheMonitorWhenRearranged() {
        var moved = right
        moved.frame.origin.x = -2560
        moved.visibleFrame.origin.x = -2560
        #expect(WindowPlacement.frame(for: onRight, screens: [left, moved]) == CGRect(x: -2380, y: 200, width: 1000, height: 640))
    }

    @Test func missingMonitorFallsBackToMainAndFits() {
        var big = onRight
        big.frame = CGRect(x: 1920 + 2000, y: 100, width: 2400, height: 1300)
        let frame = WindowPlacement.frame(for: big, screens: [left])
        #expect(frame == CGRect(x: 0, y: 0, width: 1920, height: 1050))
    }
}

struct FinderDesktopOptionsTests {
    @Test func mapsFindersViewOptions() {
        func options(_ size: Int, _ arrange: String) -> FinderDesktopLayout.ViewOptions {
            FinderDesktopLayout.viewOptions(["IconViewSettings": ["iconSize": size, "arrangeBy": arrange]])
        }
        #expect(options(64, "grid") == .init(iconSize: .medium, alignToGrid: true, autoArrange: false, sortKey: .name))
        #expect(options(100, "none") == .init(iconSize: .large, alignToGrid: false, autoArrange: false, sortKey: .name))
        #expect(options(36, "kind") == .init(iconSize: .small, alignToGrid: true, autoArrange: true, sortKey: .type))
        #expect(options(64, "dateAdded").sortKey == .date)
        #expect(FinderDesktopLayout.viewOptions(nil) == .init())
    }
}

@MainActor
struct WindowConstrainTests {
    /// Shown while another monitor is "current", a window must stay on its own monitor.
    @Test func staysOnItsOwnMonitor() {
        let screens = NSScreen.screens
        guard screens.count > 1 else { return }  // needs two monitors
        let second = screens[1].visibleFrame
        let frame = NSRect(x: second.minX + 100, y: second.minY + 100, width: 800, height: 500)
        let window = ExplorerWindow(contentRect: .zero, styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        #expect(window.constrainFrameRect(frame, to: screens[0]) == frame)
    }
}

struct KeepOnScreenTests {
    let laptop = CGRect(x: 0, y: 0, width: 1512, height: 944)

    /// The external monitor (on the left) was unplugged: only a sliver is left on the laptop.
    @Test func windowLeftOnAGoneMonitorComesBack() {
        let frame = CGRect(x: -1400, y: 200, width: 1500, height: 700)
        let fitted = WindowPlacement.fitted(frame, visibleFrames: [laptop])
        #expect(fitted.map { laptop.contains($0) } == true)
        #expect(fitted?.size == CGSize(width: 1500, height: 700))
    }

    @Test func aWindowOnScreenStays() {
        #expect(WindowPlacement.fitted(CGRect(x: 100, y: 100, width: 900, height: 600), visibleFrames: [laptop]) == nil)
        // A bit over the edge is the user's choice
        #expect(WindowPlacement.fitted(CGRect(x: 800, y: 100, width: 900, height: 600), visibleFrames: [laptop]) == nil)
    }

    @Test func tooBigIsShrunk() {
        let fitted = WindowPlacement.fitted(CGRect(x: -3000, y: 0, width: 2500, height: 1400), visibleFrames: [laptop])
        #expect(fitted == laptop)
    }
}

struct DesktopLabelTests {
    let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .bold)]
    func lines(_ name: String, width: CGFloat = 96) -> [String] {
        DesktopLabel.lines(NSAttributedString(string: name, attributes: attributes), width: width).map(\.string)
    }

    @Test func shortNamesStayOnOneLine() {
        #expect(lines("mafia") == ["mafia"])
    }

    @Test func breaksAfterAWord() {
        #expect(lines("Tabletop Simulator.docx") == ["Tabletop", "Simulator.docx"])
    }

    @Test func longWordsBreakInside() {
        let result = lines("account_confirmation.pdf")
        #expect(result.count == 2 && result.joined() == "account_confirmation.pdf")
    }

    /// The rest goes to the second line whole; drawing shortens it in the middle.
    @Test func secondLineIsMiddleTruncated() {
        let text = DesktopLabel.lines(NSAttributedString(string: "Снимок экрана — 2026-08-18 в 12.34.56.png", attributes: attributes), width: 96)
        #expect(text.count == 2)
        let style = text.last?.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        #expect(style?.lineBreakMode == .byTruncatingMiddle)
        #expect(text.last?.string.hasSuffix(".png") == true)
    }

    /// As many characters per line as Finder's desktop (usual 64 pt icons).
    @Test func finderWidthOfDesktopLabels() {
        let width = DesktopIconSize.medium.cellSize.width - 4
        #expect(lines("TorrServerMacInstaller", width: width) == ["TorrServerMacInst", "aller"])
        let tagged = NSMutableAttributedString(attributedString: FileTags.dots(for: [FileTags.Tag(name: "Зелёный", color: 2)], attributes: attributes))
        tagged.append(NSAttributedString(string: "Lugsy_icon.png", attributes: attributes))
        #expect(DesktopLabel.lines(tagged, width: width).count == 1)
    }

    /// Finder keeps the tag dots (one picture) in front of the name, not alone on the line above it.
    @Test func tagDotStaysWithTheName() {
        let text = NSMutableAttributedString(attributedString: FileTags.dots(for: [FileTags.Tag(name: "Зелёный", color: 2)], attributes: attributes))
        text.append(NSAttributedString(string: "Lugsy_icon.png", attributes: attributes))
        for name in ["Lugsy_icon.png", "Tabletop Simulator.docx"] {
            text.replaceCharacters(in: NSRange(location: 2, length: text.length - 2), with: name)
            let result = DesktopLabel.lines(text, width: 96).map(\.string)
            #expect(result.first?.hasPrefix("\u{FFFC}\u{00A0}") == true && (result.first?.count ?? 0) > 2)
        }
    }
}

struct SearchRequestTests {
    @Test func survivesTheTabURL() {
        let request = SearchRequest(text: "отчёт 2024", folder: URL(fileURLWithPath: "/Users/me/Документы"), wholeMac: false, contents: false)
        #expect(SearchRequest(url: request.url) == request)
        #expect(Location(request.url) == .search(request))
        #expect(Location(request.url).title == "Поиск «отчёт 2024»")
        #expect(Location(request.url).directory == nil)
    }

    @Test func folderOnlyScope() {
        let folder = URL(fileURLWithPath: "/Users/me/Документы")
        let request = SearchRequest(text: "план", folder: folder, subfolders: false)
        #expect(SearchRequest(url: request.url) == request)
        #expect(request.folderOnly == folder && request.scope == folder)
        #expect(SearchRequest(text: "план", folder: folder).folderOnly == nil)
        #expect(SearchRequest(text: "план", folder: folder, wholeMac: true, subfolders: false).folderOnly == nil)
        // Tabs saved before the option still search the subfolders
        let old = URL(string: "x-winex-search://search?q=a&in=/tmp&all=0&content=1")
        #expect(old.flatMap { SearchRequest(url: $0) }?.subfolders == true)
    }

    @MainActor @Test func folderOnlySearchSkipsSubfolders() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("winex-folderonly-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base.appendingPathComponent("sub"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try Data().write(to: base.appendingPathComponent("plan top.txt"))
        try Data().write(to: base.appendingPathComponent("sub/plan deep.txt"))
        let search = FileSearch(SearchRequest(text: "plan", folder: base, contents: false, subfolders: false))
        search.start()
        defer { search.stop() }
        for _ in 0..<100 where search.state.walking || search.state.gathering { try await Task.sleep(for: .milliseconds(50)) }
        #expect(search.state.results.map(\.lastPathComponent) == ["plan top.txt"])
    }

    @Test func everyWordMustBeInTheName() {
        let request = SearchRequest(text: "отчет 2024", folder: nil)
        #expect(request.nameMatches("Годовой ОТЧЁТ за 2024.pdf"))  // case and diacritics don't matter
        #expect(!request.nameMatches("Отчёт 2023.pdf"))
    }

    @Test func predicateMatchesNamesAndOptionallyContents() {
        let names = SearchRequest(text: "a*b", folder: nil, contents: false).predicate.predicateFormat
        #expect(names.contains("kMDItemFSName LIKE[cd]") && names.contains("a\\\\*b"))
        let both = SearchRequest(text: "план", folder: nil).predicate.predicateFormat
        #expect(both.contains("kMDItemTextContent CONTAINS[cd]"))
    }

    @Test func tooShortForTheWholeMac() {
        #expect(SearchRequest(text: "a", folder: nil, wholeMac: true).isTooShort)
        #expect(!SearchRequest(text: "a", folder: URL(fileURLWithPath: "/tmp")).isTooShort)
    }
}

/// NSMetadataQuery throws (and takes the app down) on predicates it can't translate to Spotlight:
/// start real queries with every shape of request.
@MainActor
struct SpotlightPredicateTests {
    @Test(arguments: ["отчёт", "годовой отчёт 2024", "a*b?c"], [true, false])
    func spotlightAcceptsThePredicate(_ text: String, _ contents: Bool) async {
        let dir = tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let query = NSMetadataQuery()
        query.predicate = SearchRequest(text: text, folder: dir, contents: contents).predicate
        query.searchScopes = [dir]
        #expect(query.start())
        query.stop()
    }
}

@MainActor
struct UpdaterTests {
    @Test func versionOrder() {
        #expect(Updater.isVersion("1.10.0", newerThan: "1.9.2"))
        #expect(Updater.isVersion("1.0.1", newerThan: "1.0"))
        #expect(!Updater.isVersion("1.0", newerThan: "1.0.0"))
        #expect(!Updater.isVersion("0.9", newerThan: "1.0"))
    }

    @Test func readsGitHubReleases() throws {
        let json = """
            {"tag_name": "v1.2.0", "body": "Поиск", "html_url": "https://github.com/dancheskus/WinEx/releases/tag/v1.2.0",
             "assets": [{"name": "WinEx-1.2.0.zip", "browser_download_url": "https://example.com/WinEx-1.2.0.zip"},
                        {"name": "notes.txt", "browser_download_url": "https://example.com/notes.txt"}]}
            """
        let release = try JSONDecoder().decode(Updater.Release.self, from: Data(json.utf8))
        #expect(release.version == "1.2.0" && release.archive?.name == "WinEx-1.2.0.zip")
    }
}

struct FenceSnapTests {
    let area = NSRect(x: 0, y: 30, width: 1500, height: 900)
    let other = NSRect(x: 100, y: 100, width: 300, height: 200)

    @Test func movedFenceClingsNextToAnother() {
        let (rect, guides) = FenceSnap.snap(NSRect(x: 413, y: 104, width: 300, height: 200), edges: [.minX, .maxX, .minY, .maxY], area: area, others: [other])
        #expect(rect.origin == CGPoint(x: 408, y: 100))
        #expect(guides.count == 2)
    }

    @Test func farAwayStaysPut() {
        let start = NSRect(x: 700, y: 500, width: 300, height: 200)
        #expect(FenceSnap.snap(start, edges: [.minX, .maxX, .minY, .maxY], area: area, others: [other]).0 == start)
    }

    @Test func resizedEdgeLinesUp() {
        let (rect, _) = FenceSnap.snap(NSRect(x: 100, y: 400, width: 295, height: 200), edges: [.maxX], area: area, others: [other])
        #expect(rect.width == 300 && rect.minX == 100)
    }

    @Test func screenEdgeKeepsAGap() {
        let (rect, _) = FenceSnap.snap(NSRect(x: 3, y: 500, width: 300, height: 200), edges: [.minX, .maxX, .minY, .maxY], area: area, others: [])
        #expect(rect.minX == FenceSnap.gap)
    }
}

struct FenceGapTests {
    /// Two fences 24 pt apart: a third one brought near keeps the same 24 pt.
    @Test func newFenceTakesTheGapInUse() {
        let area = NSRect(x: 0, y: 30, width: 2000, height: 1000)
        let a = NSRect(x: 100, y: 100, width: 300, height: 200)
        let b = NSRect(x: 424, y: 100, width: 300, height: 200)
        let (rect, _) = FenceSnap.snap(NSRect(x: 745, y: 103, width: 300, height: 200), edges: [.minX, .maxX, .minY, .maxY], area: area, others: [a, b])
        #expect(rect.minX == 748)
        #expect(rect.minY == 100)
    }
}

extension FenceGapTests {
    /// Side by side 24 pt apart: a fence brought under one of them keeps 24 pt vertically too.
    @Test func gapWorksAlongTheOtherAxis() {
        let area = NSRect(x: 0, y: 30, width: 2000, height: 1000)
        let a = NSRect(x: 100, y: 100, width: 300, height: 200)
        let b = NSRect(x: 424, y: 100, width: 300, height: 200)
        let (rect, _) = FenceSnap.snap(NSRect(x: 102, y: 327, width: 300, height: 200), edges: [.minX, .maxX, .minY, .maxY], area: area, others: [a, b])
        #expect(rect.minY == 324)
        #expect(rect.minX == 100)
    }
}

struct ServerTests {
    @Test func onlyDiskSharesAreListed() {
        let list: [String: Any] = [
            "homes": ["NetShareTypeStr": "Disk"],
            "Общее": ["NetShareTypeStr": "Disk"],
            "IPC$": ["NetShareTypeStr": "Pipe"],
            "admin$": ["NetShareTypeStr": "Disk"],
            "printer": ["NetShareTypeStr": "Printer"],
            "AFP share": [String: Any](),
        ]
        #expect(Set(ServerShares.diskShares(list)) == ["homes", "Общее", "AFP share"])
    }

    @Test func oneServerHoweverItIsReached() throws {
        let bonjour = try #require(URL(string: "smb://dancheskus@NAS._smb._tcp.local/Daniel"))
        let host = try #require(URL(string: "smb://NAS.local/video"))
        #expect(Places.serverName(of: bonjour) == "NAS")
        #expect(Places.sameServer(bonjour, host))
        #expect(Places.serverRoot(bonjour)?.absoluteString == "smb://NAS._smb._tcp.local")
        #expect(Places.isServerRoot(try #require(URL(string: "smb://NAS._smb._tcp.local"))))
        #expect(!Places.isServerRoot(host))
        #expect(Location(bonjour) != Location(try #require(URL(string: "smb://nas.local"))))
        #expect(Location(try #require(URL(string: "smb://nas.local/"))) == Location(try #require(URL(string: "smb://NAS._smb._tcp.local"))))
        #expect(Places.serverName(of: try #require(URL(string: "smb://192.168.1.10/share"))) == "192.168.1.10")
    }
}

struct ReleaseNotesTests {
    @Test func notesAreStyledCompactly() {
        let notes = ReleaseNotes.styled("""
        ## What's new

        ### Windows
        - **⇧⌘T** reopens the `tab`.

        **Full Changelog**: https://example.com/compare
        """)
        #expect(notes.string == "Windows\n•\t⇧⌘T reopens the tab.")
    }
}

struct GroupingTests {
    // (A key twice in the literal crashes the app in English)
    @Test func englishTextsLoad() {
        #expect(English.strings["Группировать по"] == "Group By")
    }

    @Test func kindsLikeFinder() {
        let dir = tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        func kind(_ name: String) -> String {
            let url = dir.appendingPathComponent(name)
            FileManager.default.createFile(atPath: url.path, contents: nil)
            return FileGrouping.kindGroup(FileItem(url: url)).title
        }
        #expect(kind("a.doc") == "Документы" && kind("b.docx") == "Документы")
        #expect(kind("run.sh") == "Текст")
        #expect(kind("logo.svg") == "Изображения")
        #expect(kind("x.dmg") == "Образы дисков")
        #expect(kind("y.zip") == "Архивы")
        #expect(kind("z.unknownext") == "Другие")
    }
    @Test func dateGroupsLikeFinder() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Riga"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 17, hour: 12)))
        func title(daysAgo: Int) -> String {
            FileGrouping.dateGroup(calendar.date(byAdding: .day, value: -daysAgo, to: now), now: now, calendar: calendar).title
        }
        #expect(title(daysAgo: 0) == "Сегодня")
        #expect(title(daysAgo: 1) == "Вчера")
        #expect(title(daysAgo: 5) == "Предыдущие 7 дней")
        #expect(title(daysAgo: 20) == "Предыдущие 30 дней")
        #expect(title(daysAgo: 100) == "Июль")
        #expect(title(daysAgo: 400) == "2025")
        #expect(FileGrouping.dateGroup(nil, now: now, calendar: calendar).title == "Неизвестно")
        // Newest first
        let ranks = [0, 1, 5, 20, 100, 200, 400].map {
            FileGrouping.dateGroup(calendar.date(byAdding: .day, value: -$0, to: now), now: now, calendar: calendar).rank
        }
        #expect(ranks == ranks.sorted())
    }

    @Test func sizeGroupsSmallToBigFoldersLast() {
        #expect(FileGrouping.sizeGroup(0).title == "Пустые")
        #expect(FileGrouping.sizeGroup(10_000).title == "Крошечные (до 16 КБ)")
        #expect(FileGrouping.sizeGroup(5 << 30).title == "Гигантские (больше 4 ГБ)")
        #expect(FileGrouping.sizeGroup(nil).rank > FileGrouping.sizeGroup(5 << 30).rank)
    }

    @Test func groupedFolderSortsByGroupThenOrder() throws {
        let dir = tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        for (name, size) in [("b.txt", 100), ("a.txt", 0), ("c.txt", 50), ("d.txt", 0)] {
            FileManager.default.createFile(atPath: dir.appendingPathComponent(name).path, contents: Data(count: size))
        }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("z"), withIntermediateDirectories: false)
        let urls = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: FileItem.keys)
        let order = FileItem.SortOrder(key: "name", ascending: false, group: "size")
        let items = FileItem.sorted(urls.map(FileItem.init), by: order)
        #expect(items.map(\.name) == ["d.txt", "a.txt", "c.txt", "b.txt", "z"])
        let groups = FileGroups(items, by: "size")
        #expect(groups.starts == [0, 2, 4])
        #expect(groups.titles == ["Пустые", "Крошечные (до 16 КБ)", "Папки"])
    }

    @Test func rowsAndSectionsMapToItems() {
        let dir = tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        for (name, size) in [("a", 0), ("b", 0), ("c", 1), ("d", 1), ("e", 1)] {
            FileManager.default.createFile(atPath: dir.appendingPathComponent(name).path, contents: Data(count: size))
        }
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: FileItem.keys)) ?? []
        let items = FileItem.sorted(urls.map(FileItem.init), by: FileItem.SortOrder(key: "name", ascending: true, group: "size"))
        let groups = FileGroups(items, by: "size")
        // Rows: [Пустые] a b [Крошечные] c d e
        #expect(groups.rowCount == 7)
        #expect((0..<7).map(groups.index(forRow:)) == [nil, 0, 1, nil, 2, 3, 4])
        #expect((0..<5).map(groups.row(for:)) == [1, 2, 4, 5, 6])
        #expect(groups.title(forRow: 3) == "Крошечные (до 16 КБ)")
        #expect(groups.sectionCount == 2 && groups.itemCount(inSection: 1) == 3)
        #expect(groups.indexPath(for: 3) == IndexPath(item: 1, section: 1))
        #expect(groups.index(of: IndexPath(item: 1, section: 1)) == 3)
        // Not grouped: rows are items
        let flat = FileGroups(items, by: "")
        #expect(flat.rowCount == 5 && flat.index(forRow: 2) == 2 && flat.row(for: 2) == 2 && flat.sectionCount == 1)
    }

    @Test func groupIsRememberedPerFolder() {
        let folder = URL(fileURLWithPath: "/tmp/winex-group-test-\(UUID().uuidString)")
        ViewMode.rememberSortOrder(FileItem.SortOrder(key: "date", ascending: false, group: "type"), for: folder)
        #expect(ViewMode.sortOrder(for: folder) == FileItem.SortOrder(key: "date", ascending: false, group: "type"))
        ViewMode.rememberSortOrder(FileItem.SortOrder(key: "name", ascending: true), for: folder)
        #expect(ViewMode.sortOrder(for: folder).group == "")
    }
}

struct RecentsAndSharingTests {
    @Test func virtualPlacesRoundTrip() {
        #expect(Location(Places.recentsURL) == .recents)
        #expect(Location(Places.sharedURL) == .shared)
        #expect(Location(Places.recentsURL).directory == nil)
        // A favourite is stored as a path, or as a place's address
        let folder = URL(fileURLWithPath: "/Users/someone/Projects/")
        #expect(SidebarConfig.key(folder) == "/Users/someone/Projects")
        #expect(SidebarConfig.url(forKey: SidebarConfig.key(folder)).path == "/Users/someone/Projects")
        #expect(SidebarConfig.url(forKey: SidebarConfig.key(Places.recentsURL)) == Places.recentsURL)
    }

    @Test func sharedListKeepsTopLevel() {
        let urls = ["/a/Shared", "/a/Shared/inside.txt", "/a/Shared/sub/deep.txt", "/b/file.txt", "/a/SharedOther"].map { URL(fileURLWithPath: $0) }
        #expect(FileSearch.topLevel(urls).map(\.path) == ["/a/Shared", "/b/file.txt", "/a/SharedOther"])
    }

    @Test func sharesParsed() {
        let json = """
        {"Папка «Общие»": {"path": "/Users/me/Public", "smb_guest_access": 1, "smb_name": "Папка «Общие»", "smb_read_only": 0, "smb_shared": 1},
         "Work": {"path": "/Users/me/Work", "smb_guest_access": 0, "smb_name": "Work", "smb_read_only": 1, "smb_shared": 1}}
        """
        let shares = FolderSharing.parse(Data(json.utf8))
        #expect(shares == [FolderSharing.Share(name: "Work", path: "/Users/me/Work", guestAccess: false, readOnly: true),
                           FolderSharing.Share(name: "Папка «Общие»", path: "/Users/me/Public", guestAccess: true, readOnly: false)])
        #expect(FolderSharing.addArguments(URL(fileURLWithPath: "/Users/me/Work"), name: "Work", guestAccess: false)
                == ["-a", "/Users/me/Work", "-S", "Work", "-s", "001", "-g", "000"])
    }

    @Test func ownSharesOnly() {
        let dir = tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let shares = [FolderSharing.Share(name: "Mine", path: dir.path, guestAccess: false, readOnly: false),
                      FolderSharing.Share(name: "Other's", path: "/Users/someone-else/Public", guestAccess: true, readOnly: false),
                      FolderSharing.Share(name: "Gone", path: dir.appendingPathComponent("nope").path, guestAccess: false, readOnly: false)]
        #expect(FolderSharing.ownShares(shares, home: "/Users/me").map(\.name) == ["Mine"])
        #expect(FolderSharing.adminCommand([["/bin/launchctl", "load"], ["/usr/sbin/sharing", "-a", "/a b"]])
                == "'/bin/launchctl' 'load' && '/usr/sbin/sharing' '-a' '/a b'")
    }

    @Test func commandsQuoted() {
        #expect(FolderSharing.shellQuoted("it's a \"name\"") == #"'it'\''s a "name"'"#)
        #expect(FolderSharing.parseOutput("oops\nwinex-exit:1\n") == ("oops", 1))
        #expect(FolderSharing.parseOutput("winex-exit:0\n") == ("", 0))
        #expect(FolderSharing.parseOutput("cut off").exitCode == nil)
    }

    @Test func permissionLevels() {
        #expect(PermissionLevel(bits: 7, isFolder: true) == .readWrite)
        #expect(PermissionLevel(bits: 5, isFolder: true) == .readOnly)
        #expect(PermissionLevel(bits: 4, isFolder: true) == nil)  // readable, can't be opened
        #expect(PermissionLevel(bits: 6, isFolder: false) == .readWrite)
        #expect(PermissionLevel(bits: 2, isFolder: false) == nil)  // write only
        #expect(PermissionLevel(bits: 0, isFolder: false) == PermissionLevel.none)
        // Folders get «open» with «read»; a file keeps its «run» bit
        #expect(PermissionLevel.readOnly.bits(replacing: 7, isFolder: true) == 5)
        #expect(PermissionLevel.readOnly.bits(replacing: 7, isFolder: false) == 5)
        #expect(PermissionLevel.readWrite.bits(replacing: 4, isFolder: false) == 6)
        #expect(PermissionLevel.none.bits(replacing: 7, isFolder: true) == 0)
    }
}

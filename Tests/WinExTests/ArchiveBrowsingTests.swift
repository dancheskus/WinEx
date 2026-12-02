import AppKit
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import WinEx

/// An archive opened as a folder: its place's URL (tabs, history, the session), Up and Back
/// through it, its entries as list items, the double-click setting, and the list being read-only.
@MainActor @Suite(.serialized)
struct ArchiveBrowsingTests {
    // MARK: The place's URL

    @Test func placeURLsRoundTrip() {
        let archives = ["/Users/me/Загрузки/Фото 2026.zip", "/tmp/a&b=c #1+2%.tar.gz", "/tmp/plain.7z", "/tmp/вопрос?.rar"]
        let paths = ["", "dir", "dir/sub folder", "Папка/файл & ещё #1?.txt", "100%/a+b"]
        for archive in archives {
            for path in paths {
                let place = ArchivePlace(archive: URL(fileURLWithPath: archive), path: path)
                let url = place.url
                #expect(url.scheme == ArchivePlace.scheme)
                #expect(!url.isFileURL)
                #expect(ArchivePlace(url: url) == place)
                // Through its string, as the session and history keep it
                #expect(URL(string: url.absoluteString).flatMap(ArchivePlace.init(url:)) == place)
                #expect(Location(url) == .archive(URL(fileURLWithPath: archive), path: path))
                #expect(Location(url).url == url)
                #expect(Location(url).isArchive)
                #expect(Location(url).directory == nil)
            }
        }
    }

    @Test func otherURLsAreNoPlaces() throws {
        #expect(ArchivePlace(url: URL(fileURLWithPath: "/tmp/a.zip")) == nil)
        #expect(ArchivePlace(url: Places.networkURL) == nil)
        #expect(ArchivePlace(url: try #require(URL(string: "x-winex-archive://archive/dir"))) == nil)  // no archive
        #expect(Location(URL(fileURLWithPath: "/tmp/a.zip")) == .folder(URL(fileURLWithPath: "/tmp/a.zip")))
        #expect(!Location(URL(fileURLWithPath: "/tmp")).isArchive)
    }

    @Test func pathsAreCleaned() {
        let archive = URL(fileURLWithPath: "/tmp/a.zip")
        #expect(ArchivePlace(archive: archive, path: "/dir//sub/").path == "dir/sub")
        #expect(ArchivePlace(archive: archive, path: "./dir").path == "dir")
        #expect(ArchivePlace(archive: archive, path: "dir") == ArchivePlace(archive: URL(fileURLWithPath: "/tmp/../tmp/a.zip"), path: "dir/"))
    }

    @Test func titlesAndAddress() {
        let archive = URL(fileURLWithPath: "/Users/me/Downloads/file.zip")
        #expect(Location.archive(archive, path: "").title == "file.zip")
        #expect(Location.archive(archive, path: "docs/2026").title == "2026")
        #expect(Location.archive(archive, path: "").addressText == "/Users/me/Downloads/file.zip")
        #expect(Location.archive(archive, path: "docs/2026").addressText == "/Users/me/Downloads/file.zip/docs/2026")
        #expect(Location.archive(archive, path: "docs") != Location.archive(archive, path: "docs/2026"))
        #expect(Location.archive(archive, path: "docs") != Location.folder(archive))
    }

    @Test func breadcrumbsGoThroughTheArchive() {
        let archive = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("file.zip")
        let crumbs = BreadcrumbBar.path(for: .archive(archive, path: "docs/2026")).crumbs
        #expect(crumbs.suffix(3).map(\.title) == ["file.zip", "docs", "2026"])
        #expect(crumbs.suffix(3).map { ArchivePlace(url: $0.url)?.path } == ["", "docs", "docs/2026"])
        // Before them, the archive's folder (a folder on disk)
        #expect(crumbs.dropLast(3).last?.url.standardizedFileURL.path == archive.deletingLastPathComponent().standardizedFileURL.path)
    }

    // MARK: Up, Back

    @Test func upGoesThroughTheArchiveThenOutWithItSelected() {
        let folder = URL(fileURLWithPath: "/Users/me/Downloads")
        let archive = folder.appendingPathComponent("file.zip")
        let place = ArchivePlace(archive: archive, path: "a/b")
        #expect(place.parent == ArchivePlace(archive: archive, path: "a"))
        #expect(place.parent?.parent == ArchivePlace(archive: archive))
        #expect(place.parent?.parent?.parent == nil)
        #expect(place.up.url == ArchivePlace(archive: archive, path: "a").url)
        #expect(ArchivePlace(archive: archive).up.url.path == folder.path)
        #expect(ArchivePlace(archive: archive).up.select == archive)
        #expect(ArchivePlace(archive: archive, path: "a").child("b") == place)
    }

    @Test func aTabGoesInUpAndBack() {
        let folder = FileManager.default.temporaryDirectory.standardizedFileURL
        let archive = folder.appendingPathComponent("file.zip")
        let tab = ExplorerTab(url: folder)
        tab.navigate(to: ArchivePlace(archive: archive).url)
        tab.navigate(to: ArchivePlace(archive: archive, path: "docs").url)
        #expect(tab.location == .archive(archive, path: "docs"))
        #expect(tab.title == "docs")
        #expect(tab.canGoUp)
        tab.goUp()
        #expect(tab.location == .archive(archive, path: ""))
        #expect(tab.pendingSelection.compactMap(ArchivePlace.init(url:)) == [ArchivePlace(archive: archive, path: "docs")])
        tab.goUp()
        #expect(tab.location == .folder(folder))
        #expect(tab.pendingSelection == [archive])
        tab.goBack()
        #expect(tab.location == .archive(archive, path: ""))
        tab.goBack()
        #expect(tab.location == .archive(archive, path: "docs"))
    }

    @Test func aTypedPathGoesIntoTheArchive() {
        let isArchive: (String) -> Bool = { $0 == "/Users/me/file.zip" }
        #expect(ArchivePlace.typed("/Users/me/file.zip/docs/2026", isArchive: isArchive)
                == ArchivePlace(archive: URL(fileURLWithPath: "/Users/me/file.zip"), path: "docs/2026"))
        #expect(ArchivePlace.typed("/Users/me/file.zip", isArchive: isArchive) == ArchivePlace(archive: URL(fileURLWithPath: "/Users/me/file.zip")))
        #expect(ArchivePlace.typed("/Users/me/other/x", isArchive: isArchive) == nil)
    }

    // MARK: Items

    @Test func entriesBecomeItems() {
        let archive = URL(fileURLWithPath: "/tmp/file.zip")
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let index = ArchiveIndex([
            ArchiveEntry(path: "docs/report.pdf", isFolder: false, size: 2048, modified: date, isEncrypted: false),
            ArchiveEntry(path: "docs/photos", isFolder: true, size: 0, modified: date, isEncrypted: false),
            ArchiveEntry(path: "readme", isFolder: false, size: 5, modified: nil, isEncrypted: false),
        ])
        let top = ArchiveBrowser.items(in: "", of: index, archive: archive) ?? []
        #expect(top.map(\.name).sorted() == ["docs", "readme"])
        let docs = ArchiveBrowser.items(in: "docs", of: index, archive: archive) ?? []
        let pdf = docs.first { $0.name == "report.pdf" }
        #expect(pdf?.isFolder == false)
        #expect(pdf?.size == 2048)
        #expect(pdf?.modified == date)
        #expect(pdf?.typeDescription == ArchiveBrowser.kind(of: .pdf))
        #expect(pdf.flatMap { ArchivePlace(url: $0.url) } == ArchivePlace(archive: archive, path: "docs/report.pdf"))
        let photos = docs.first { $0.name == "photos" }
        #expect(photos?.isFolder == true)
        #expect(photos?.size == nil)
        #expect(photos?.typeDescription == ArchiveBrowser.kind(of: .folder))
        // A file and a missing path aren't folders to list
        #expect(ArchiveBrowser.items(in: "readme", of: index, archive: archive) == nil)
        #expect(ArchiveBrowser.items(in: "nowhere", of: index, archive: archive) == nil)
    }

    // MARK: Which files, the setting

    @Test func whichFilesOpenAsFolders() throws {
        let folder = try Self.tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["a.zip", "b.7z", "c.rar", "d.tar", "e.tar.gz", "f.tgz", "g.tar.bz2", "h.tar.xz", "i.gz", "j.docx", "k.txt"] {
            try Data().write(to: folder.appendingPathComponent(name))
        }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("folder.zip"), withIntermediateDirectories: false)
        let browsable = ["a.zip", "b.7z", "c.rar", "d.tar", "e.tar.gz", "f.tgz", "g.tar.bz2", "h.tar.xz"]
        for name in browsable {
            #expect(ArchiveBrowser.canBrowse(folder.appendingPathComponent(name)), "\(name)")
            #expect(ArchiveBrowser.opensAsFolder(folder.appendingPathComponent(name), setting: .openAsFolder))
            #expect(!ArchiveBrowser.opensAsFolder(folder.appendingPathComponent(name), setting: .extract))
        }
        for name in ["i.gz", "j.docx", "k.txt", "folder.zip"] {
            #expect(!ArchiveBrowser.canBrowse(folder.appendingPathComponent(name)), "\(name)")
        }
        #expect(!ArchiveBrowser.canBrowse(ArchivePlace(archive: folder.appendingPathComponent("a.zip"), path: "inner.zip").url))
    }

    @Test func doubleClickOpensAsFolderByDefault() throws {
        let suite = "winex-archive-setting-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(ArchiveDoubleClick.stored(in: defaults) == .openAsFolder)
        defaults.set(ArchiveDoubleClick.extract.rawValue, forKey: ArchiveDoubleClick.key)
        #expect(ArchiveDoubleClick.stored(in: defaults) == .extract)
        defaults.set("nonsense", forKey: ArchiveDoubleClick.key)
        #expect(ArchiveDoubleClick.stored(in: defaults) == .openAsFolder)
        #expect(ArchiveDoubleClick.allCases.map(\.title) == [L("открыть как папку"), L("распаковать")])
    }

    // MARK: The list

    /// A tar.gz (bsdtar: no 7zz needed) with a folder and two files.
    static func sampleArchive(in folder: URL) throws -> URL {
        let source = folder.appendingPathComponent("src")
        try FileManager.default.createDirectory(at: source.appendingPathComponent("docs/inner"), withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: source.appendingPathComponent("readme.txt"))
        try Data(repeating: 1, count: 3000).write(to: source.appendingPathComponent("docs/report.pdf"))
        let archive = folder.appendingPathComponent("sample.tar.gz")
        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/bsdtar")
        tar.arguments = ["-czf", archive.path, "-C", source.path, "readme.txt", "docs"]
        try tar.run()
        tar.waitUntilExit()
        #expect(tar.terminationStatus == 0)
        return archive
    }

    static func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    @Test func theListShowsTheArchivesFoldersReadOnly() async throws {
        let folder = try Self.tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = try Self.sampleArchive(in: folder)
        defer { Self.forget(archive) }
        let list = FileListViewController()
        _ = list.view
        list.load(ArchivePlace(archive: archive).url, select: [])
        #expect(list.isInArchive)
        await Self.waitUntil { list.debugShownNames.count == 2 }
        #expect(list.debugShownNames.sorted() == ["docs", "readme.txt"])
        #expect(list.debugArchiveError == nil)
        #expect(ArchiveBrowser.existing(for: archive)?.index?.entry(at: "docs/report.pdf")?.size == 3000)

        // A folder of it, with an item selected (as Up selects the folder it came from)
        list.load(ArchivePlace(archive: archive, path: "docs").url, select: [ArchivePlace(archive: archive, path: "docs/inner").url])
        await Self.waitUntil { list.debugShownNames.sorted() == ["inner", "report.pdf"] }
        #expect(list.debugShownNames.sorted() == ["inner", "report.pdf"])
        #expect(list.debugSelectedNames == ["inner"])

        // Nothing that changes it
        func enabled(_ action: Selector) -> Bool {
            list.validateMenuItem(NSMenuItem(title: "", action: action, keyEquivalent: ""))
        }
        for action in [#selector(FileListViewController.cut(_:)), #selector(FileListViewController.paste(_:)),
                       #selector(FileListViewController.moveToTrash(_:)), #selector(FileListViewController.renameSelected(_:)),
                       #selector(FileListViewController.newFolder(_:)), #selector(FileListViewController.duplicate(_:)),
                       #selector(FileListViewController.deleteForever(_:)), #selector(FileListViewController.compress(_:)),
                       #selector(FileListViewController.extractArchive(_:)), #selector(FileListViewController.showProperties(_:))] {
            #expect(!enabled(action), "\(action)")
        }
        #expect(enabled(#selector(FileListViewController.openSelected(_:))))
        #expect(enabled(#selector(FileListViewController.selectAllItems(_:))))
        #expect(!list.canCreateItems)

        // A path that isn't in it
        list.load(ArchivePlace(archive: archive, path: "nowhere").url, select: [])
        await Self.waitUntil { list.debugArchiveError != nil }
        #expect(list.debugArchiveError == L("В архиве нет «%@»", "nowhere"))
        #expect(list.debugShownNames.isEmpty)

        // Back to a folder on disk: writable again
        list.load(folder, select: [])
        #expect(!list.isInArchive)
        #expect(list.debugArchiveError == nil)
        list.stopWatching()
    }

    @Test func aDamagedArchiveSaysSo() async throws {
        let folder = try Self.tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = folder.appendingPathComponent("broken.tar.gz")
        try Data("not an archive at all".utf8).write(to: archive)
        defer { Self.forget(archive) }
        let list = FileListViewController()
        _ = list.view
        list.load(ArchivePlace(archive: archive).url, select: [])
        await Self.waitUntil { list.debugArchiveError != nil }
        #expect(list.debugArchiveError != nil)
        #expect(list.debugShownNames.isEmpty)
        list.stopWatching()
    }

    @Test func aChangedArchiveIsReadAgainAndForgottenWhenNoTabShowsIt() async throws {
        let folder = try Self.tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = try Self.sampleArchive(in: folder)
        defer { Self.forget(archive) }
        let browser = try #require(ArchiveBrowser.browser(for: archive))
        #expect(ArchiveBrowser.browser(for: archive) === browser)
        func load() async -> ArchiveIndex? {
            await withCheckedContinuation { continuation in
                browser.load(in: nil) { outcome in
                    if case .loaded(let index) = outcome { continuation.resume(returning: index) } else { continuation.resume(returning: nil) }
                }
            }
        }
        #expect(await load()?.entry(at: "readme.txt") != nil)
        // Written again with one more file (and a later date): read again
        try Data("new".utf8).write(to: folder.appendingPathComponent("src/added.txt"))
        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/bsdtar")
        tar.arguments = ["-czf", archive.path, "-C", folder.appendingPathComponent("src").path, "readme.txt", "docs", "added.txt"]
        try tar.run()
        tar.waitUntilExit()
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: archive.path)
        #expect(await load()?.entry(at: "added.txt") != nil)

        // Kept while a tab shows it, forgotten (password and all) once none does
        ArchiveBrowser.keepOnly(ArchiveBrowser.archives(shownBy: [ArchivePlace(archive: archive, path: "docs").url, folder]))
        #expect(ArchiveBrowser.existing(for: archive) === browser)
        ArchiveBrowser.keepOnly(ArchiveBrowser.archives(shownBy: [folder]))
        #expect(ArchiveBrowser.existing(for: archive) == nil)
    }

    /// Forgets only this test's archive (other suites' archives stay open).
    static func forget(_ archive: URL) {
        ArchiveBrowser.keepOnly(Set(ArchiveBrowser.debugOpenArchives).subtracting([archive.standardizedFileURL.path]))
    }

    static func tempFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("winex-archive-browse-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.standardizedFileURL
    }
}

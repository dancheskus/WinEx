import AppKit
import Foundation
import Testing
@testable import WinEx

/// Out of an archive: items extracted into a folder (paste, drop) and into the cache (open,
/// Quick Look, the preview pane), the cache's folders and their cleanup, and ⌘C's pasteboard.
@MainActor @Suite(.serialized)
struct ArchiveExtractOutTests {
    static let engine = ArchiveEngineTests.engine

    /// readme.txt, docs/report.pdf, docs/inner/ (bsdtar: no 7zz needed).
    static func sample(in folder: URL) throws -> URL {
        try ArchiveBrowsingTests.sampleArchive(in: folder)
    }

    static func leftovers(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix(".winex-extract-") }
    }

    // MARK: Paste and drop

    @Test func pastedItemsLandUnderTheirNamesWithFoldersWhole() async throws {
        let folder = try ArchiveBrowsingTests.tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = try Self.sample(in: folder)
        let destination = folder.appendingPathComponent("dest")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        // A name already taken gets a free one
        try Data("old".utf8).write(to: destination.appendingPathComponent("readme.txt"))

        let made = try await ArchiveBrowser.extractItems(["readme.txt", "docs"], of: archive, format: .tarGzip, into: destination,
                                                         password: nil, engine: Self.engine)
        #expect(made.map(\.lastPathComponent) == ["readme (2).txt", "docs"])
        #expect(try String(contentsOf: destination.appendingPathComponent("readme (2).txt"), encoding: .utf8) == "hello")
        #expect(try String(contentsOf: destination.appendingPathComponent("readme.txt"), encoding: .utf8) == "old")
        #expect(FileManager.default.fileExists(atPath: destination.appendingPathComponent("docs/report.pdf").path))
        #expect(FileManager.default.fileExists(atPath: destination.appendingPathComponent("docs/inner").path))
        #expect(Self.leftovers(in: destination).isEmpty)
    }

    @Test func anItemInsideAFolderLandsAloneNotInItsFolders() async throws {
        let folder = try ArchiveBrowsingTests.tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = try Self.sample(in: folder)
        let made = try await ArchiveBrowser.extractItems(["docs/report.pdf"], of: archive, format: .tarGzip, into: folder,
                                                         password: nil, engine: Self.engine)
        #expect(made == [folder.appendingPathComponent("report.pdf")])
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("docs").path))
        #expect((try? Data(contentsOf: folder.appendingPathComponent("report.pdf")))?.count == 3000)
    }

    @Test func aDroppedPromiseIsWrittenWhereAsked() async throws {
        let folder = try ArchiveBrowsingTests.tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = try Self.sample(in: folder)
        let target = folder.appendingPathComponent("drop/docs")
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let first = try await ArchiveBrowser.extractItem("docs", of: archive, format: .tarGzip, to: target, password: nil, engine: Self.engine)
        #expect(first == target)
        #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent("report.pdf").path))
        // Dropped again: next to it, nothing replaced
        let second = try await ArchiveBrowser.extractItem("docs", of: archive, format: .tarGzip, to: target, password: nil, engine: Self.engine)
        #expect(second.lastPathComponent == "docs (2)")
        #expect(Self.leftovers(in: target.deletingLastPathComponent()).isEmpty)
    }

    @Test func failingOrCancelledLeavesNothing() async throws {
        let folder = try ArchiveBrowsingTests.tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = try Self.sample(in: folder)
        let destination = folder.appendingPathComponent("dest")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        await #expect(throws: (any Error).self) {
            try await ArchiveBrowser.extractItems(["missing.txt"], of: archive, format: .tarGzip, into: destination, password: nil, engine: Self.engine)
        }
        let job = Task {
            try await ArchiveBrowser.extractItems(["readme.txt", "docs"], of: archive, format: .tarGzip, into: destination,
                                                  password: nil, engine: Self.engine)
        }
        job.cancel()
        _ = try? await job.value
        #expect((try FileManager.default.contentsOfDirectory(atPath: destination.path)).isEmpty)
    }

    @Test(.enabled(if: ArchiveEngineTests.sevenZip != nil)) func encryptedItemsNeedThePassword() async throws {
        let source = try ArchiveEngineTests.makeSource()
        let root = source.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try await ArchiveEngineTests.make7z("secret.7z", from: source, password: "пароль")
        let destination = root.appendingPathComponent("dest")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        await #expect(throws: ArchiveError.needsPassword) {
            try await ArchiveBrowser.extractItems(["dir"], of: archive, format: .sevenZip, into: destination, password: nil, engine: Self.engine)
        }
        #expect((try FileManager.default.contentsOfDirectory(atPath: destination.path)).isEmpty)
        let made = try await ArchiveBrowser.extractItems(["a.txt", "dir"], of: archive, format: .sevenZip, into: destination,
                                                         password: "пароль", engine: Self.engine)
        #expect(made.map(\.lastPathComponent) == ["a.txt", "dir"])
        #expect(FileManager.default.fileExists(atPath: destination.appendingPathComponent("dir/sub/c с пробелом.txt").path))
    }

    // MARK: The cache

    @Test func filesOpenedAreExtractedIntoTheArchivesCacheFolderReadOnly() async throws {
        let folder = try ArchiveBrowsingTests.tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = try Self.sample(in: folder)
        let cacheRoot = folder.appendingPathComponent("cache")
        let archiveFolder = try ArchiveCache.url(of: "", in: archive, root: cacheRoot)
        #expect(archiveFolder.deletingLastPathComponent().path == cacheRoot.path)
        #expect(try ArchiveCache.url(of: "docs/report.pdf", in: archive, root: cacheRoot) == archiveFolder.appendingPathComponent("docs/report.pdf"))

        let file = try await ArchiveBrowser.extract("docs/report.pdf", of: archive, format: .tarGzip, intoCache: archiveFolder,
                                                    password: nil, engine: Self.engine)
        #expect(file == archiveFolder.appendingPathComponent("docs/report.pdf"))
        #expect(!FileManager.default.isWritableFile(atPath: file.path))
        // Extracted again over it (the archive read again): fine
        _ = try await ArchiveBrowser.extract("docs/report.pdf", of: archive, format: .tarGzip, intoCache: archiveFolder,
                                             password: nil, engine: Self.engine)
        #expect(Self.leftovers(in: archiveFolder).isEmpty)

        // Another archive, or this one changed: another folder
        let other = folder.appendingPathComponent("other.tar.gz")
        try FileManager.default.copyItem(at: archive, to: other)
        #expect(try ArchiveCache.url(of: "", in: other, root: cacheRoot) != archiveFolder)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: archive.path)
        #expect(try ArchiveCache.url(of: "", in: archive, root: cacheRoot) != archiveFolder)

        // A folder stands in for a folder of the archive (nothing extracted)
        let standIn = try ArchiveCache.folderStandIn(for: "docs/inner", in: archive, root: cacheRoot)
        #expect(standIn.lastPathComponent == "inner")
        #expect((try FileManager.default.contentsOfDirectory(atPath: standIn.path)).isEmpty)

        ArchiveCache.removeSession(cacheRoot)
        #expect(!FileManager.default.fileExists(atPath: cacheRoot.path))
    }

    @Test func staleCacheFoldersGoAtLaunch() throws {
        let root = try ArchiveBrowsingTests.tempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["session-111", "session-222", "session-333", "0123456789abcdef", "session-x"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        // 111: this WinEx; 222: another one running; 333: gone
        ArchiveCache.removeStale(in: root, own: "session-111", isRunning: { $0 == 222 })
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: root.path)) == ["session-111", "session-222"])
        #expect(ArchiveCache.session.lastPathComponent == "session-\(getpid())")
        #expect(ArchiveCache.session.deletingLastPathComponent() == ArchiveCache.root)
    }

    // MARK: ⌘C

    @Test func copiedItemsAreOneArchivesInnerPaths() {
        let archive = URL(fileURLWithPath: "/tmp/a b.zip")
        let urls = [ArchivePlace(archive: archive, path: "dir/x.txt").url, ArchivePlace(archive: archive, path: "dir/sub").url,
                    ArchivePlace(archive: URL(fileURLWithPath: "/tmp/other.7z"), path: "y").url,
                    ArchivePlace(archive: archive).url, URL(fileURLWithPath: "/tmp/plain.txt")]
        let copied = ArchiveClipboardItems(urls: urls)
        #expect(copied == ArchiveClipboardItems(archive: archive, paths: ["dir/x.txt", "dir/sub"]))
        #expect(ArchiveClipboardItems(urls: [URL(fileURLWithPath: "/tmp/plain.txt")]) == nil)
    }

    @Test func onlySmallItemsGoToOtherAppsAsFiles() {
        let mb: Int64 = 1024 * 1024
        let index = ArchiveIndex([
            ArchiveEntry(path: "small.txt", isFolder: false, size: 10 * mb, modified: nil, isEncrypted: false),
            ArchiveEntry(path: "Original.gv", isFolder: false, size: 2400 * mb, modified: nil, isEncrypted: false),
            ArchiveEntry(path: "docs/a.txt", isFolder: false, size: 60 * mb, modified: nil, isEncrypted: false),
            ArchiveEntry(path: "docs/b.txt", isFolder: false, size: 60 * mb, modified: nil, isEncrypted: false),
            ArchiveEntry(path: "secret.txt", isFolder: false, size: 1, modified: nil, isEncrypted: true),
        ])
        #expect(ArchiveClipboardItems.fit(["small.txt"], in: index, passwordKnown: false))
        #expect(ArchiveClipboardItems.fit(["small.txt", "docs/a.txt"], in: index, passwordKnown: false))
        // Too big: one huge file, or a folder adding up past the limit
        #expect(!ArchiveClipboardItems.fit(["Original.gv"], in: index, passwordKnown: false))
        #expect(!ArchiveClipboardItems.fit(["docs"], in: index, passwordKnown: false))
        // A password not given yet: it couldn't be asked for while another app waits
        #expect(!ArchiveClipboardItems.fit(["secret.txt"], in: index, passwordKnown: false))
        #expect(ArchiveClipboardItems.fit(["secret.txt"], in: index, passwordKnown: true))
        #expect(!ArchiveClipboardItems.fit(["missing"], in: index, passwordKnown: true))
    }

    @Test func thePasteboardKeepsThemAndOtherAppsGetFiles() throws {
        let folder = try ArchiveBrowsingTests.tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = try Self.sample(in: folder)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("winex-test-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let copied = ArchiveClipboardItems(archive: archive, paths: ["readme.txt", "docs"])

        // WinEx's own type only
        copied.write(to: pasteboard, provider: nil)
        #expect(ArchiveClipboardItems.isOn(pasteboard))
        #expect(ArchiveClipboardItems.read(from: pasteboard) == copied)
        #expect(pasteboard.pasteboardItems?.count == 1)

        // With file URLs for other apps: extracted (into the cache) when they're asked for
        let files = ArchiveClipboardFiles(copied)
        copied.write(to: pasteboard, provider: files)
        #expect(pasteboard.pasteboardItems?.count == 2)
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        // (The test runner's own part of the cache)
        defer { ArchiveCache.removeSession() }
        #expect(urls.map(\.lastPathComponent) == ["readme.txt", "docs"])
        #expect(urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        #expect(urls.first?.path.hasPrefix(ArchiveCache.session.path) == true)
        #expect(ArchiveClipboardItems.read(from: pasteboard) == copied)
    }
}

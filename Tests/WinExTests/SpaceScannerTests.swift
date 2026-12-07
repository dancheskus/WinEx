import Foundation
import Testing
@testable import WinEx

struct SpaceScannerTests {
    let fm = FileManager.default

    /// A temporary folder with `files` (path → bytes; a trailing "/" makes an empty folder).
    func tree(_ files: [String: Int]) throws -> URL {
        let root = fm.temporaryDirectory.appendingPathComponent("space-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        for (file, bytes) in files {
            let url = root.appendingPathComponent(file)
            if file.hasSuffix("/") {
                try fm.createDirectory(at: url, withIntermediateDirectories: true)
            } else {
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(repeating: 7, count: bytes).write(to: url)
            }
        }
        return root.resolvingSymlinksInPath()
    }

    func allocated(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
    }

    func scanned(_ root: URL) throws -> SpaceScan {
        let scan = SpaceScan(url: root)
        scan.start()
        let deadline = Date().addingTimeInterval(20)
        while scan.progress.state == .scanning, Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
        try #require(scan.progress.state == .done)
        scan.stopWatching()
        return scan
    }

    @Test func sizesAreWhatTheFilesTakeOnTheDisk() throws {
        let root = try tree(["a.bin": 10_000, "sub/b.bin": 50_000, "sub/deeper/c.bin": 3_000, "empty/": 0])
        defer { try? fm.removeItem(at: root) }
        let scan = try scanned(root)
        let expected = ["a.bin", "sub/b.bin", "sub/deeper/c.bin"].map { allocated(root.appendingPathComponent($0)) }.reduce(0, +)
        #expect(scan.root.size == expected)
        // a.bin, sub, b.bin, deeper, c.bin, empty
        #expect(scan.root.items == 6)
        let sub = try #require(scan.node(at: root.appendingPathComponent("sub")))
        #expect(sub.size == allocated(root.appendingPathComponent("sub/b.bin")) + allocated(root.appendingPathComponent("sub/deeper/c.bin")))
        #expect(sub.kind == .folder)
        #expect(scan.node(at: root.appendingPathComponent("empty"))?.size == 0)
    }

    @Test func aHardLinkedFileCountsOnce() throws {
        let root = try tree(["one/big.bin": 100_000])
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root.appendingPathComponent("two"), withIntermediateDirectories: true)
        try fm.linkItem(at: root.appendingPathComponent("one/big.bin"), to: root.appendingPathComponent("two/big.bin"))
        let scan = try scanned(root)
        #expect(scan.root.size == allocated(root.appendingPathComponent("one/big.bin")))
        #expect(scan.root.items == 4)
    }

    @Test func aSymlinkIsNotFollowed() throws {
        let root = try tree(["real/big.bin": 200_000])
        defer { try? fm.removeItem(at: root) }
        try fm.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: root.appendingPathComponent("real"))
        let scan = try scanned(root)
        #expect(scan.root.size == allocated(root.appendingPathComponent("real/big.bin")))
        #expect(scan.node(at: root.appendingPathComponent("link"))?.kind == .file)
    }

    @Test func aPackageIsOnePieceWithItsContentsKept() throws {
        let root = try tree(["Foo.app/Contents/MacOS/Foo": 30_000, "Foo.app/Contents/Info.plist": 500])
        defer { try? fm.removeItem(at: root) }
        let scan = try scanned(root)
        let app = try #require(scan.node(at: root.appendingPathComponent("Foo.app")))
        #expect(app.kind == .package)
        #expect(app.size == scan.root.size)
        #expect(scan.node(at: root.appendingPathComponent("Foo.app/Contents/MacOS/Foo")) != nil)
    }

    @Test func aReadAgainFolderFollowsTheDisk() throws {
        let root = try tree(["keep/a.bin": 40_000, "gone.bin": 20_000])
        defer { try? fm.removeItem(at: root) }
        let scan = try scanned(root)
        try fm.removeItem(at: root.appendingPathComponent("gone.bin"))
        try Data(repeating: 1, count: 80_000).write(to: root.appendingPathComponent("keep/new.bin"))
        scan.refresh(path: root.appendingPathComponent("keep").path, recursive: false)
        scan.refresh(path: root.path, recursive: false)
        let expected = allocated(root.appendingPathComponent("keep/a.bin")) + allocated(root.appendingPathComponent("keep/new.bin"))
        #expect(scan.root.size == expected)
        #expect(scan.node(at: root.appendingPathComponent("gone.bin")) == nil)
        #expect(scan.node(at: root.appendingPathComponent("keep"))?.items == 2)
        #expect(scan.root.items == 3)
    }

    @Test func aRemovedFolderTakesItsSizeAlong() throws {
        let root = try tree(["a/x.bin": 40_000, "b/y.bin": 20_000])
        defer { try? fm.removeItem(at: root) }
        let scan = try scanned(root)
        scan.remove([root.appendingPathComponent("a")])
        #expect(scan.root.size == allocated(root.appendingPathComponent("b/y.bin")))
        #expect(scan.root.items == 2)
        #expect(scan.node(at: root.appendingPathComponent("a")) == nil)
    }

    @Test func aMissingFolderFails() {
        let scan = SpaceScan(url: URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)"))
        scan.start()
        if case .failed = scan.progress.state {} else { Issue.record("expected a failure, got \(scan.progress.state)") }
    }

    @Test func stoppingKeepsWhatWasRead() throws {
        var files: [String: Int] = [:]
        for i in 0..<300 { files["f\(i % 30)/g\(i)/file.bin"] = 100 }
        let root = try tree(files)
        defer { try? fm.removeItem(at: root) }
        let scan = SpaceScan(url: root)
        scan.start()
        scan.stop()
        #expect(scan.progress.state == .stopped)
        #expect(scan.progress.finished != nil)
    }

    @Test func snapshotGathersSmallItems() throws {
        let root = try tree(["big.bin": 4_000_000, "small1.bin": 10, "small2.bin": 10])
        defer { try? fm.removeItem(at: root) }
        let scan = try scanned(root)
        let entry = scan.snapshot(of: scan.root, depth: 3, minSize: scan.root.size / 100)
        #expect(entry.children.count == 2)
        #expect(entry.children.first?.name == "big.bin")
        #expect(entry.children.last?.isOther == true)
        #expect(entry.children.last?.otherCount == 2)
        let all = scan.snapshot(of: scan.root, depth: 1)
        #expect(all.children.count == 3)
    }

    @Test func listGroupsSmallRowsOnlyWhenThereAreMany() {
        let node = SpaceNode(name: "/x", kind: .folder, parent: nil)
        func entry(_ size: Int64) -> SpaceEntry {
            SpaceEntry(node: node, name: "\(size)", kind: .file, size: size, items: 0, modified: .distantPast, denied: false, isOther: false)
        }
        let few = (0..<5).map { entry(Int64(5 - $0)) }
        #expect(SpaceTree.groupSmall(few, total: 1000).others.isEmpty)
        let many = [entry(900)] + (0..<20).map { _ in entry(1) }
        let grouped = SpaceTree.groupSmall(many, total: 920)
        #expect(grouped.kept.count == 8)
        #expect(grouped.others.count == 13)
    }

    @Test func aMarkedFolderTakesItsMarkedItemsAlong() {
        let urls = ["/a/b", "/a/b/c.txt", "/a/d", "/a/b/e/f", "/a/d"].map { URL(fileURLWithPath: $0) }
        #expect(SpaceTree.outermost(urls).map(\.path) == ["/a/b", "/a/d"])
    }

    @MainActor @Test func aFolderInsideAScannedOneIsShownFromIt() throws {
        let root = try tree(["inner/a.bin": 1000])
        defer { try? fm.removeItem(at: root) }
        let scan = SpaceScans.start(root)
        let deadline = Date().addingTimeInterval(20)
        while scan.progress.state == .scanning, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        #expect(SpaceScans.existing(for: root.appendingPathComponent("inner")) === scan)
        #expect(SpaceScans.existing(for: root.appendingPathComponent("inner/a.bin")) == nil)
        scan.stopWatching()
    }
}

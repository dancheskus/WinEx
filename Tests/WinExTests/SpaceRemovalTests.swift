import Foundation
import Testing
@testable import WinEx

@MainActor
struct SpaceRemovalTests {
    @Test func markedItemsInsideAMarkedFolderGoWithIt() {
        let marked: [URL: (size: Int64, items: Int)] = [
            URL(fileURLWithPath: "/x/a"): (100, 3),
            URL(fileURLWithPath: "/x/a/b.txt"): (10, 0),
            URL(fileURLWithPath: "/x/c.bin"): (500, 0),
        ]
        let items = SpaceRemoval.items(from: marked)
        #expect(items.map(\.url.path) == ["/x/c.bin", "/x/a"])
        let total = SpaceRemoval.total(items)
        #expect(total.count == 2)
        #expect(total.size == 600)
        #expect(total.objects == 5)
        var some = items
        some[0].checked = false
        #expect(SpaceRemoval.total(some).size == 100)
    }

    @Test func deletingForeverTouchesOnlyTheGivenItems() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("space-removal-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root.appendingPathComponent("folder"), withIntermediateDirectories: true)
        try Data([1]).write(to: root.appendingPathComponent("folder/inside.txt"))
        try Data([1]).write(to: root.appendingPathComponent("keep.txt"))
        defer { try? fm.removeItem(at: root) }
        let failed = SpaceRemoval.deletePermanently([root.appendingPathComponent("folder"), root.appendingPathComponent("missing")])
        #expect(failed.isEmpty)
        #expect(!fm.fileExists(atPath: root.appendingPathComponent("folder").path))
        #expect(fm.fileExists(atPath: root.appendingPathComponent("keep.txt").path))
    }
}

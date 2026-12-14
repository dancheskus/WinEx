import Foundation
import Testing
@testable import WinEx

/// «Пора очистить Корзину»: when the corner card comes, and how big the Trash is.
@Suite struct TrashReminderTests {
    let gb: Int64 = 1_000_000_000

    @Test func remindsOnlyOverTheLimit() {
        #expect(!TrashReminder.shouldRemind(size: 2 * gb, limit: 2 * gb, ignoredAt: nil))
        #expect(TrashReminder.shouldRemind(size: 2_480_000_000, limit: 2 * gb, ignoredAt: nil))
        #expect(!TrashReminder.shouldRemind(size: 10 * gb, limit: 0, ignoredAt: nil))
    }

    @Test func ignoredComesBackAfterAnotherLimitsWorth() {
        let ignored: Int64 = 2_500_000_000
        #expect(!TrashReminder.shouldRemind(size: 3 * gb, limit: 2 * gb, ignoredAt: ignored))
        #expect(!TrashReminder.shouldRemind(size: 4_400_000_000, limit: 2 * gb, ignoredAt: ignored))
        #expect(TrashReminder.shouldRemind(size: 4_500_000_000, limit: 2 * gb, ignoredAt: ignored))
    }

    @Test func sizeCountsNestedAndHiddenFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("trash-size-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("a/b"), withIntermediateDirectories: true)
        try Data(count: 100_000).write(to: folder.appendingPathComponent("one.bin"))
        try Data(count: 200_000).write(to: folder.appendingPathComponent("a/b/.two.bin"))
        let size = try #require(TrashReminder.size(of: folder))
        #expect(size >= 300_000 && size < 400_000)
        #expect(TrashReminder.size(of: folder.appendingPathComponent("missing")) == nil)
    }
}

import AppKit
import Testing
@testable import WinEx

/// Column filters of the Details view: checked values, OR within a column, AND across them.
struct FileFiltersTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Riga") ?? .current
        return calendar
    }()

    /// Files with the given sizes, modification dates and tags, in a throwaway folder.
    struct Sample {
        let dir = tempFolder()
        var now = Date()

        func file(_ name: String, size: Int = 0, daysAgo: Int = 0, tags: [String] = []) throws -> FileItem {
            let url = dir.appendingPathComponent(name)
            try Data(count: size).write(to: url)
            let date = FileFiltersTests.calendar.date(byAdding: .day, value: -daysAgo, to: now) ?? now
            try FileManager.default.setAttributes([.modificationDate: date, .creationDate: date], ofItemAtPath: url.path)
            if !tags.isEmpty { try (url as NSURL).setResourceValue(tags, forKey: .tagNamesKey) }
            return FileItem(url: url)
        }

        func folder(_ name: String) throws -> FileItem {
            let url = dir.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.modificationDate: now, .creationDate: now], ofItemAtPath: url.path)
            return FileItem(url: url)
        }

        func remove() { try? FileManager.default.removeItem(at: dir) }
    }

    func names(_ items: [FileItem]) -> [String] { items.map(\.name) }

    @Test func nameRanges() {
        #expect(FileGrouping.nameGroup("apple").title == "A–H")
        #expect(FileGrouping.nameGroup("Émile").title == "A–H")
        #expect(FileGrouping.nameGroup("Invoice").title == "I–P")
        #expect(FileGrouping.nameGroup("zebra").title == "Q–Z")
        #expect(FileGrouping.nameGroup("2024 отчёт").title == "0–9")
        #expect(FileGrouping.nameGroup("Отчёт").title == "Другие")
        #expect(FileGrouping.nameGroup("_tmp").title == "Другие")
        #expect(FileGrouping.nameGroup("").title == "Другие")
        let ranks = ["a", "j", "x", "1", "я"].map { FileGrouping.nameGroup($0).rank }
        #expect(ranks == ranks.sorted())
    }

    @Test func orWithinAColumnAndAcrossColumns() throws {
        let sample = Sample()
        defer { sample.remove() }
        let photo = try sample.file("beach.jpg", size: 100)
        let empty = try sample.file("notes.txt")
        let movie = try sample.file("trip.mov", size: 50_000)
        let folder = try sample.folder("Archive")
        let items = [photo, empty, movie, folder]
        var filters = FileFilters()
        #expect(filters.isEmpty && filters.filter(items).count == 4)

        // One column: any checked value
        filters.toggle(FileGrouping.Group(rank: 0, title: "Изображения"), in: .type)
        filters.toggle(FileGrouping.Group(rank: 0, title: "Фильмы"), in: .type)
        #expect(names(filters.filter(items)) == ["beach.jpg", "trip.mov"])
        #expect(filters.activeColumns == [.type])

        // Two columns: both
        filters.set([FileGrouping.sizeGroup(100)], for: .size)
        #expect(names(filters.filter(items)) == ["beach.jpg"])
        #expect(filters.activeColumns == [.type, .size])

        // Unchecking the last value of a column stops filtering by it
        filters.toggle(FileGrouping.sizeGroup(100), in: .size)
        #expect(filters.activeColumns == [.type])
        filters.reset(.type)
        #expect(filters.isEmpty)

        filters.set([FileGrouping.Group(rank: 0, title: "Папки")], for: .type)
        filters.set([FileGrouping.nameGroup("A")], for: .name)
        #expect(names(filters.filter(items)) == ["Archive"])
        filters.reset()
        #expect(filters.isEmpty)
        // A column that can't be filtered isn't
        filters.set([FileGrouping.Group(rank: 0, title: "x")], for: .folder)
        #expect(filters.isEmpty)
    }

    @Test func sizeAndDateColumns() throws {
        var sample = Sample()
        sample.now = try #require(Self.calendar.date(from: DateComponents(year: 2026, month: 10, day: 17, hour: 12)))
        defer { sample.remove() }
        let today = try sample.file("today.txt", size: 10)
        let old = try sample.file("old.txt", size: 2 << 20, daysAgo: 400)
        let folder = try sample.folder("Folder")
        let items = [today, old, folder]
        let now = sample.now

        var filters = FileFilters()
        filters.set([FileGrouping.Group(rank: 0, title: "Сегодня")], for: .date)
        #expect(names(filters.filter(items, now: now, calendar: Self.calendar)) == ["today.txt", "Folder"])
        filters.set([FileGrouping.dateGroup(old.created, now: now, calendar: Self.calendar)], for: .created)
        #expect(filters.filter(items, now: now, calendar: Self.calendar).isEmpty)
        filters.reset()
        filters.set([FileGrouping.Group(rank: 10_000 - 2025, title: "2025")], for: .created)
        #expect(names(filters.filter(items, now: now, calendar: Self.calendar)) == ["old.txt"])

        filters.reset()
        filters.set([FileGrouping.sizeGroup(2 << 20), FileGrouping.sizeGroup(nil)], for: .size)
        #expect(names(filters.filter(items, now: now, calendar: Self.calendar)) == ["old.txt", "Folder"])

        // Added and opened dates bucket like the others (one value each)
        for column in [FileColumn.added, .opened] {
            #expect(FileFilters.values(of: today, in: column, now: now, calendar: Self.calendar).count == 1)
        }
    }

    @Test func tagsAnyOfTheItemsTagsOrNone() throws {
        let sample = Sample()
        defer { sample.remove() }
        let both = try sample.file("both.txt", tags: ["Работа", "Важное"])
        let work = try sample.file("work.txt", tags: ["Работа"])
        let none = try sample.file("none.txt")
        let items = [both, work, none]
        #expect(FileFilters.values(of: both, in: .tags).map(\.title).sorted() == ["Важное", "Работа"])

        var filters = FileFilters()
        filters.set([FileGrouping.tagGroup("Важное")], for: .tags)
        #expect(names(filters.filter(items)) == ["both.txt"])
        filters.toggle(FileGrouping.untaggedGroup, in: .tags)
        #expect(names(filters.filter(items)) == ["both.txt", "none.txt"])
        #expect(filters.isChecked(FileGrouping.untaggedGroup, in: .tags))
    }

    @Test func presentValuesForTheMenu() throws {
        let sample = Sample()
        defer { sample.remove() }
        let items = [try sample.file("b.jpg"), try sample.file("a.png"), try sample.file("song.mp3", tags: ["Музыка"]), try sample.folder("Docs")]
        #expect(FileFilters.presentValues(in: .type, of: items).map(\.title) == ["Изображения", "Музыка", "Папки"])
        #expect(FileFilters.presentValues(in: .name, of: items).map(\.title) == ["A–H", "Q–Z"])
        #expect(FileFilters.presentValues(in: .tags, of: items).map(\.title) == ["Музыка", "Без тегов"])
        #expect(FileFilters.presentValues(in: .folder, of: items).isEmpty)

        // A checked value no item has any more stays in the menu
        var filters = FileFilters()
        filters.set([FileGrouping.Group(rank: 0, title: "Шрифты")], for: .type)
        #expect(filters.menuValues(for: .type, of: items).map(\.title) == ["Изображения", "Музыка", "Папки", "Шрифты"])
        #expect(filters.filter(items).isEmpty)
    }

    /// Grouping and filters use the same buckets: an item's filter value is its group.
    @Test func sameBucketsAsGrouping() throws {
        let sample = Sample()
        defer { sample.remove() }
        let items = [try sample.file("x.pdf", size: 5000, daysAgo: 3), try sample.folder("Q")]
        let now = Date()
        for item in items {
            for column in [FileColumn.type, .size, .date, .created, .name] {
                #expect(FileFilters.values(of: item, in: column, now: now) == [FileGrouping.group(of: item, by: column.rawValue, now: now)])
            }
        }
    }
}

/// Search filters reach Spotlight and the walk of unindexed folders.
struct SearchFilteringTests {
    @Test func filtersAloneAreASearch() {
        #expect(!SearchRequest(text: "ext:pdf", folder: nil, wholeMac: true).isTooShort)
        #expect(!SearchRequest(text: "kind:image", folder: URL(fileURLWithPath: "/tmp")).isTooShort)
        #expect(SearchRequest(text: "  ", folder: URL(fileURLWithPath: "/tmp")).isTooShort)
        #expect(SearchRequest(text: "a", folder: nil, wholeMac: true).isTooShort)
        #expect(SearchRequest(text: "отчёт ext:pdf", folder: nil).words == ["отчёт"])
    }

    @Test func predicateCarriesTheFilters() {
        let format = SearchRequest(text: "отчёт kind:image ext:pdf size:>1KB date:>2026-01-01 created:<2025-01-01", folder: nil)
            .predicate.predicateFormat
        #expect(format.contains("kMDItemFSName LIKE[cd]") && format.contains("kMDItemTextContent CONTAINS[cd] \"отчёт\""))
        #expect(format.contains("kMDItemContentTypeTree == \"public.image\""))
        #expect(format.contains("kMDItemFSName LIKE[c] \"*.pdf\""))
        #expect(format.contains("kMDItemFSSize >= 1025"))
        #expect(format.contains("kMDItemFSContentChangeDate >= CAST("))
        #expect(format.contains("kMDItemFSCreationDate < CAST("))
        // The content text is the words, not the filters
        #expect(!format.contains("CONTAINS[cd] \"отчёт kind"))

        let only = SearchRequest(text: "kind:folder", folder: nil, contents: true).predicate.predicateFormat
        #expect(only == "kMDItemContentType == \"public.folder\"")
    }

    @MainActor @Test(arguments: ["ext:pdf", "kind:image,video size:10MB..1GB", "план kind:документ date:на этой неделе created:2025",
                                 "size:пустые", "kind:архив ext:zip"])
    func spotlightAcceptsTheFilters(_ text: String) {
        let dir = tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let query = NSMetadataQuery()
        query.predicate = SearchRequest(text: text, folder: dir).predicate
        query.searchScopes = [dir]
        #expect(query.start())
        query.stop()
    }

    @Test func walkedItemsAreFiltered() throws {
        let dir = tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data(count: 10).write(to: dir.appendingPathComponent("plan.pdf"))
        try Data(count: 10).write(to: dir.appendingPathComponent("plan.txt"))
        try Data(count: 5000).write(to: dir.appendingPathComponent("big plan.pdf"))
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("plan folder"), withIntermediateDirectories: true)
        func matches(_ text: String) -> [String] {
            let query = SearchSyntax.parse(text)
            return ["plan.pdf", "plan.txt", "big plan.pdf", "plan folder"].filter {
                SearchRequest.matches(dir.appendingPathComponent($0), query: query)
            }
        }
        #expect(matches("plan") == ["plan.pdf", "plan.txt", "big plan.pdf", "plan folder"])
        #expect(matches("ext:pdf") == ["plan.pdf", "big plan.pdf"])
        #expect(matches("big ext:pdf") == ["big plan.pdf"])
        #expect(matches("size:<1KB") == ["plan.pdf", "plan.txt"])
        #expect(matches("kind:папка") == ["plan folder"])
        #expect(matches("date:сегодня ext:txt") == ["plan.txt"])
        #expect(matches("date:2001") == [])
        #expect(matches("") == [])
    }

    @MainActor @Test func filterOnlySearchWalksAFolder() async throws {
        let dir = tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data().write(to: dir.appendingPathComponent("a.pdf"))
        try Data().write(to: dir.appendingPathComponent("b.txt"))
        // Names in one folder are listed, not asked of Spotlight: the walk alone answers
        let search = FileSearch(SearchRequest(text: "ext:pdf", folder: dir, contents: false, subfolders: false))
        search.start()
        defer { search.stop() }
        for _ in 0..<100 where search.state.walking || search.state.gathering { try await Task.sleep(for: .milliseconds(50)) }
        #expect(search.state.results.map(\.lastPathComponent) == ["a.pdf"])
    }
}

import AppKit
import Testing
@testable import WinEx

/// Filters typed into the search field (`kind:`, `ext:`, `size:`, `date:`, `created:`).
struct SearchSyntaxTests {
    typealias Range = SearchSyntax.ByteRange

    /// Thursday 2026-11-19, noon in Riga; weeks start on Monday.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Riga") ?? .current
        calendar.firstWeekday = 2
        return calendar
    }()
    static let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 19, hour: 12)) ?? Date()

    static func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    func parse(_ text: String) -> SearchQuery { SearchSyntax.parse(text, now: Self.now, calendar: Self.calendar) }

    @Test func wordsWithoutFilters() {
        let query = parse("годовой  отчёт 2024")
        #expect(query.words == ["годовой", "отчёт", "2024"] && query.filters.isEmpty)
    }

    @Test func everyKeyInEnglishAndRussian() {
        #expect(parse("kind:image").filters.kinds == [.image])
        #expect(parse("тип:изображение").filters.kinds == [.image])
        #expect(parse("ext:pdf").filters.extensions == ["pdf"])
        #expect(parse("расширение:.PDF").filters.extensions == ["pdf"])
        #expect(parse("size:большие").filters.sizes == [SearchSyntax.SizeGroup.large.range])
        #expect(parse("размер:large").filters.sizes == [SearchSyntax.SizeGroup.large.range])
        #expect(parse("date:today").filters.modified.count == 1)
        #expect(parse("дата:сегодня").filters.modified.count == 1)
        #expect(parse("created:вчера").filters.created.count == 1)
        #expect(parse("создан:yesterday").filters.created.count == 1)
        #expect(parse("Создан:Вчера").filters.created.count == 1)  // case doesn't matter
        #expect(parse("изменён:today").filters.modified.count == 1)  // «ё» as «е»
    }

    @Test func kindsInBothLanguages() {
        let pairs: [(String, SearchSyntax.Kind)] = [
            ("папка", .folder), ("folder", .folder), ("документ", .document), ("document", .document),
            ("музыка", .music), ("audio", .music), ("видео", .video), ("movie", .video), ("архив", .archive),
            ("archive", .archive), ("программа", .application), ("app", .application), ("pdf", .pdf),
            ("текст", .text), ("презентация", .presentation), ("таблица", .spreadsheet), ("образ", .diskImage),
            ("шрифт", .font), ("картинки", .image),
        ]
        for (word, kind) in pairs { #expect(parse("kind:\(word)").filters.kinds == [kind], "\(word)") }
        #expect(parse("kind:image,video").filters.kinds == [.image, .video])
        // The same key twice: either
        #expect(parse("тип:видео тип:музыка").filters.kinds == [.video, .music])
    }

    @Test func kindsMatchFiles() {
        #expect(SearchSyntax.Kind.image.matches(name: "a.JPG", isFolder: false))
        #expect(SearchSyntax.Kind.document.matches(name: "b.docx", isFolder: false))
        #expect(SearchSyntax.Kind.archive.matches(name: "c.7z", isFolder: false))
        #expect(SearchSyntax.Kind.folder.matches(name: "Фото", isFolder: true))
        #expect(!SearchSyntax.Kind.image.matches(name: "x.jpg", isFolder: true))
        #expect(!SearchSyntax.Kind.folder.matches(name: "a.jpg", isFolder: false))
        #expect(!SearchSyntax.Kind.music.matches(name: "README", isFolder: false))
    }

    @Test func sizesWithUnitsAndRanges() {
        let kb = 1024, mb = 1024 * kb, gb = 1024 * mb
        #expect(SearchSyntax.sizeRange(">10MB") == Range(lower: 10 * mb + 1, upper: nil))
        #expect(SearchSyntax.sizeRange(">=10mb") == Range(lower: 10 * mb, upper: nil))
        #expect(SearchSyntax.sizeRange("<1ГБ") == Range(lower: 0, upper: gb - 1))
        #expect(SearchSyntax.sizeRange("<=500КБ") == Range(lower: 0, upper: 500 * kb))
        #expect(SearchSyntax.sizeRange("10MB..1GB") == Range(lower: 10 * mb, upper: gb))
        #expect(SearchSyntax.sizeRange("1,5мб..") == Range(lower: 3 * mb / 2, upper: nil))
        #expect(SearchSyntax.sizeRange("..2K") == Range(lower: 0, upper: 2 * kb))
        #expect(SearchSyntax.sizeRange(">512") == Range(lower: 513, upper: nil))
        #expect(SearchSyntax.sizeRange("пустые") == Range(lower: 0, upper: 0))
        #expect(SearchSyntax.sizeRange("гигантские") == Range(lower: 4 * gb + 1, upper: nil))
        // Not sizes
        for value in ["10MB", "1GB..10MB", ">", ">много", "10XB", "..", "a..b"] {
            #expect(SearchSyntax.sizeRange(value) == nil, "\(value)")
        }
    }

    /// The size words are the groups of «Группировать по ▸ Размер», line for line.
    @Test func sizeGroupsAgreeWithGrouping() {
        let titles: [(SearchSyntax.SizeGroup, String)] = [
            (.empty, "Пустые"), (.tiny, "Крошечные (до 16 КБ)"), (.small, "Маленькие (16 КБ – 1 МБ)"),
            (.medium, "Средние (1 – 128 МБ)"), (.large, "Большие (128 МБ – 1 ГБ)"), (.huge, "Огромные (1 – 4 ГБ)"),
            (.gigantic, "Гигантские (больше 4 ГБ)"),
        ]
        for (group, title) in titles {
            let range = group.range
            #expect(FileGrouping.sizeGroup(range.lower ?? 0).title == title)
            if let upper = range.upper {
                #expect(FileGrouping.sizeGroup(upper).title == title)
                #expect(FileGrouping.sizeGroup(upper + 1).title != title)
            }
        }
    }

    @Test func relativeDates() {
        func range(_ value: String) -> SearchSyntax.DateRange? {
            SearchSyntax.dateRange(value, now: Self.now, calendar: Self.calendar)
        }
        let tomorrow = Self.day(2026, 11, 20)
        #expect(range("сегодня") == .init(start: Self.day(2026, 11, 19), end: tomorrow))
        #expect(range("yesterday") == .init(start: Self.day(2026, 11, 18), end: Self.day(2026, 11, 19)))
        #expect(range("на этой неделе") == .init(start: Self.day(2026, 11, 16), end: tomorrow))  // since Monday
        #expect(range("this month") == .init(start: Self.day(2026, 11, 1), end: tomorrow))
        #expect(range("в этом году") == .init(start: Self.day(2026, 1, 1), end: tomorrow))
    }

    @Test func absoluteDatesAndRanges() {
        func range(_ value: String) -> SearchSyntax.DateRange? {
            SearchSyntax.dateRange(value, now: Self.now, calendar: Self.calendar)
        }
        #expect(range("2026-11-01..2026-11-30") == .init(start: Self.day(2026, 11, 1), end: Self.day(2026, 12, 1)))
        #expect(range(">2026-01-01") == .init(start: Self.day(2026, 1, 2), end: nil))
        #expect(range(">=2026-01-01") == .init(start: Self.day(2026, 1, 1), end: nil))
        #expect(range("<2026-01-01") == .init(start: nil, end: Self.day(2026, 1, 1)))
        #expect(range("<=2026-01-01") == .init(start: nil, end: Self.day(2026, 1, 2)))
        #expect(range("2025") == .init(start: Self.day(2025, 1, 1), end: Self.day(2026, 1, 1)))
        #expect(range("2026-02") == .init(start: Self.day(2026, 2, 1), end: Self.day(2026, 3, 1)))
        #expect(range("01.11.2026") == .init(start: Self.day(2026, 11, 1), end: Self.day(2026, 11, 2)))
        #expect(range("03.12.26") == .init(start: Self.day(2026, 12, 3), end: Self.day(2026, 12, 4)))
        #expect(range("31.12.99") == .init(start: Self.day(1999, 12, 31), end: Self.day(2000, 1, 1)))
        #expect(range("01.11.26..30.11.26") == .init(start: Self.day(2026, 11, 1), end: Self.day(2026, 12, 1)))
        #expect(range("03.12.026") == nil)
        #expect(range("2026-03..") == .init(start: Self.day(2026, 3, 1), end: nil))
        for value in ["2026-13-01", "2026-02-30", "26-01-01", "2026-xx", "2026-11-30..2026-11-01", "завтра", "..", "2026--1"] {
            #expect(range(value) == nil, "\(value)")
        }
    }

    @Test func phrasesWithSpaces() {
        let query = parse("дата:на этой неделе отчёт")
        #expect(query.words == ["отчёт"])
        #expect(query.filters.modified == [SearchSyntax.DatePreset.thisWeek.range(now: Self.now, calendar: Self.calendar)])
        let quoted = parse("created:\"this month\" план")
        #expect(quoted.words == ["план"] && quoted.filters.created.count == 1)
        // A phrase that isn't one: the first word is the value (not a date), the rest words
        #expect(parse("date:на прошлой неделе").words == ["date:на", "прошлой", "неделе"])
    }

    @Test func unknownsAreWords() {
        let query = parse("foo:bar kind:слон size:10MB ext: дата:завтра http://example.com размер:\"много\" отчёт")
        #expect(query.filters.isEmpty)
        // (`ext:` with nothing after it is a filter still being typed: not a word either)
        #expect(query.words == ["foo:bar", "kind:слон", "size:10MB", "дата:завтра", "http://example.com", "размер:\"много\"", "отчёт"])
        // Quotes in plain words stay as typed
        #expect(parse("\"a b\"").words == ["\"a", "b\""])
    }

    @Test func wordsAndFiltersTogether() {
        let query = parse("отчёт ext:pdf size:>1MB 2024")
        #expect(query.words == ["отчёт", "2024"])
        #expect(query.filters.extensions == ["pdf"] && query.filters.sizes == [Range(lower: 1024 * 1024 + 1, upper: nil)])
    }

    @Test func settingAnExpression() {
        // Added at the end
        #expect(SearchSyntax.setting(.size, to: "большие", in: "отчёт") == "отчёт размер:большие")
        // Replaced, whatever the language it was typed in, even an invalid one
        #expect(SearchSyntax.setting(.size, to: "маленькие", in: "size:huge отчёт") == "отчёт размер:маленькие")
        #expect(SearchSyntax.setting(.kind, to: "видео", in: "тип:слон a") == "a тип:видео")
        // A phrase is replaced whole and written unquoted
        let week = SearchSyntax.setting(.date, to: "на этой неделе", in: "дата:в этом году план")
        #expect(week == "план дата:на этой неделе")
        #expect(parse(week).words == ["план"] && parse(week).filters.modified.count == 1)
        // Removed
        #expect(SearchSyntax.setting(.date, to: nil, in: "дата:на этой неделе план") == "план")
        #expect(SearchSyntax.setting(.ext, to: nil, in: "ext:pdf ext:doc") == "")
        // Other keys are left alone
        #expect(SearchSyntax.setting(.created, to: "сегодня", in: "дата:вчера") == "дата:вчера создан:сегодня")
        // Values with spaces that aren't phrases are quoted
        let quoted = SearchSyntax.setting(.date, to: "this  week", in: "")
        #expect(parse(quoted).filters.modified.count == 1)
    }

    @Test func readingAValue() {
        #expect(SearchSyntax.value(of: .date, in: "план дата:на этой неделе") == "на этой неделе")
        #expect(SearchSyntax.value(of: .kind, in: "kind:image,video") == "image,video")
        #expect(SearchSyntax.value(of: .size, in: "size:много") == nil)
        #expect(SearchSyntax.value(of: .ext, in: "план") == nil)
    }

    /// What the buttons write (in either language) reads back as the same filter.
    @Test func buttonTextsReadBack() {
        for key in SearchSyntax.Key.allCases {
            #expect(SearchSyntax.Key.named(key.text) == key)
            #expect(SearchSyntax.Key.named(English.all[key.text] ?? key.text) == key)
        }
        for kind in SearchSyntax.Kind.allCases {
            #expect(SearchSyntax.Kind.named(kind.text) == kind)
            #expect(SearchSyntax.Kind.named(English.all[kind.text] ?? kind.text) == kind, "\(kind)")
        }
        for group in SearchSyntax.SizeGroup.allCases {
            #expect(SearchSyntax.SizeGroup.named(group.text) == group)
            #expect(SearchSyntax.SizeGroup.named(English.all[group.text] ?? group.text) == group)
        }
        for preset in SearchSyntax.DatePreset.allCases {
            #expect(SearchSyntax.DatePreset.named(preset.text) == preset)
            #expect(SearchSyntax.DatePreset.named(English.all[preset.text] ?? preset.text) == preset)
            let text = SearchSyntax.setting(.date, to: English.all[preset.text], in: "")
            #expect(parse(text).filters.modified.count == 1 && parse(text).words.isEmpty, "\(text)")
        }
    }

    @Test func filtersMatchFiles() {
        let filters = parse("kind:image ext:jpg,png size:<1MB date:2026").filters
        let inYear = Self.day(2026, 5, 1)
        #expect(filters.matches(name: "a.JPG", isFolder: false, size: 1000, modified: inYear, created: nil))
        #expect(!filters.matches(name: "a.gif", isFolder: false, size: 1000, modified: inYear, created: nil))
        #expect(!filters.matches(name: "a.png", isFolder: false, size: 2 << 20, modified: inYear, created: nil))
        #expect(!filters.matches(name: "a.png", isFolder: false, size: 1000, modified: Self.day(2025, 5, 1), created: nil))
        #expect(!filters.matches(name: "a.png", isFolder: false, size: 1000, modified: nil, created: nil))
        // Folders have no size
        #expect(!parse("size:<1MB").filters.matches(name: "x", isFolder: true, size: nil, modified: nil, created: nil))
        #expect(parse("ext:tar.gz").filters.matches(name: "a.TAR.GZ", isFolder: false, size: nil, modified: nil, created: nil))
    }
}

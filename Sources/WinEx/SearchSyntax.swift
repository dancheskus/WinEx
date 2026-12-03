import Foundation
import UniformTypeIdentifiers

/// Filters typed into the search field, as Explorer's `kind:` and `size:`: `kind:`/`тип:`,
/// `ext:`/`расширение:`, `size:`/`размер:`, `date:`/`дата:` (modified) and `created:`/`создан:`,
/// in English or Russian whatever the interface language. The rest of the text is the words
/// looked for in names. An expression that doesn't make sense (unknown key or value) is a word,
/// so nothing typed is lost. The filters are part of the search text: tabs, recent searches and
/// the `x-winex-search://` URL keep them as they are.
///
/// Values: `kind:изображение` (several: `kind:image,video`; the same key twice is either one too),
/// `ext:pdf` or `ext:.pdf`, `size:большие` / `size:>10MB` / `size:<1ГБ` / `size:10MB..1GB`,
/// `date:сегодня` / `date:на этой неделе` / `date:2026-11-01..2026-11-30` / `date:>2026-01-01`
/// (also `2026`, `2026-11`, `01.11.2026`). A value with spaces may be quoted: `date:"this week"`.
enum SearchSyntax {
    enum Key: String, CaseIterable, Sendable {
        case kind, ext, size, date, created

        /// What may be typed (lowercase, «ё» as «е»).
        var aliases: [String] {
            switch self {
            case .kind: ["kind", "тип"]
            case .ext: ["ext", "расширение"]
            case .size: ["size", "размер"]
            case .date: ["date", "дата", "modified", "изменен"]
            case .created: ["created", "создан", "создано"]
            }
        }

        /// What the filter buttons write, in the interface's language.
        var text: String {
            switch self {
            case .kind: L("тип")
            case .ext: L("расширение")
            case .size: L("размер")
            case .date: L("дата")
            case .created: L("создан")
            }
        }

        static func named(_ name: String) -> Key? {
            let name = normalized(name)
            return allCases.first { $0.aliases.contains(name) }
        }
    }

    /// `kind:` values: broad kinds, as «Группировать по ▸ Тип».
    enum Kind: String, CaseIterable, Sendable {
        case folder, document, image, music, video, archive, application, pdf, text, presentation, spreadsheet, diskImage, font

        var aliases: [String] {
            switch self {
            case .folder: ["папка", "папки", "каталог", "folder", "folders", "directory"]
            case .document: ["документ", "документы", "document", "documents"]
            case .image: ["изображение", "изображения", "картинка", "картинки", "фото", "image", "images", "picture", "pictures", "photo", "photos"]
            case .music: ["музыка", "аудио", "music", "audio"]
            case .video: ["видео", "фильм", "фильмы", "video", "videos", "movie", "movies"]
            case .archive: ["архив", "архивы", "archive", "archives"]
            case .application: ["программа", "программы", "приложение", "приложения", "application", "applications", "app", "apps"]
            case .pdf: ["pdf"]
            case .text: ["текст", "text"]
            case .presentation: ["презентация", "презентации", "presentation", "presentations"]
            case .spreadsheet: ["таблица", "таблицы", "spreadsheet", "spreadsheets"]
            case .diskImage: ["образ", "образы", "diskimage", "disk-image"]
            case .font: ["шрифт", "шрифты", "font", "fonts"]
            }
        }

        /// What the «Тип» button writes, in the interface's language.
        var text: String {
            switch self {
            case .folder: L("папка")
            case .document: L("документ")
            case .image: L("изображение")
            case .music: L("музыка")
            case .video: L("видео")
            case .archive: L("архив")
            case .application: L("программа")
            case .pdf: "pdf"
            case .text: L("текст")
            case .presentation: L("презентация")
            case .spreadsheet: L("таблица")
            case .diskImage: L("образ")
            case .font: L("шрифт")
            }
        }

        static func named(_ name: String) -> Kind? {
            let name = normalized(name)
            return allCases.first { $0.aliases.contains(name) }
        }

        /// The types it stands for (a file of a type conforming to one is of this kind).
        var types: [UTType] {
            switch self {
            case .folder: []
            case .document: [.compositeContent, .presentation, .spreadsheet]
            case .image: [.image]
            case .music: [.audio]
            case .video: [.movie]
            case .archive: [.archive]
            case .application: [.application]
            case .pdf: [.pdf]
            case .text: [.text]
            case .presentation: [.presentation]
            case .spreadsheet: [.spreadsheet]
            case .diskImage: [.diskImage]
            case .font: [.font]
            }
        }

        /// Extensions of this kind whose types don't say so (Word's, as grouping knows them; archive
        /// formats the system has no type for).
        var extensions: [String] {
            switch self {
            case .document: ["doc", "docx", "pages", "odt", "rtf", "rtfd", "epub"]
            case .archive: ["zip", "7z", "rar", "tar", "gz", "tgz", "bz2", "tbz2", "xz", "txz"]
            case .diskImage: ["iso", "dmg", "img", "cdr"]
            default: []
            }
        }

        /// Whether a file (or folder) of this name is of the kind.
        func matches(name: String, isFolder: Bool) -> Bool {
            if self == .folder || isFolder { return self == .folder && isFolder }
            let ext = (name as NSString).pathExtension.lowercased()
            guard !ext.isEmpty else { return false }
            if extensions.contains(ext) { return true }
            guard let type = UTType(filenameExtension: ext) else { return false }
            return types.contains { type.conforms(to: $0) }
        }

        /// The same as Spotlight asks it.
        var predicate: NSPredicate {
            if self == .folder { return NSPredicate(format: "kMDItemContentType == %@", UTType.folder.identifier) }
            let byType = types.map { NSPredicate(format: "kMDItemContentTypeTree == %@", $0.identifier) }
            return SearchSyntax.any(byType + extensions.map(SearchSyntax.extensionPredicate))
        }
    }

    /// `size:` group names: the size groups of grouping (`FileGrouping.sizeGroup`).
    enum SizeGroup: String, CaseIterable, Sendable {
        case empty, tiny, small, medium, large, huge, gigantic

        var aliases: [String] {
            switch self {
            case .empty: ["пустые", "пустой", "empty"]
            case .tiny: ["крошечные", "крошечный", "tiny"]
            case .small: ["маленькие", "маленький", "small"]
            case .medium: ["средние", "средний", "medium"]
            case .large: ["большие", "большой", "large", "big"]
            case .huge: ["огромные", "огромный", "huge"]
            case .gigantic: ["гигантские", "гигантский", "gigantic"]
            }
        }

        /// What the «Размер» button writes, in the interface's language.
        var text: String {
            switch self {
            case .empty: L("пустые")
            case .tiny: L("крошечные")
            case .small: L("маленькие")
            case .medium: L("средние")
            case .large: L("большие")
            case .huge: L("огромные")
            case .gigantic: L("гигантские")
            }
        }

        static func named(_ name: String) -> SizeGroup? {
            let name = normalized(name)
            return allCases.first { $0.aliases.contains(name) }
        }

        /// The sizes of the group, as `FileGrouping.sizeGroup` draws the lines.
        var range: ByteRange {
            let kb = 1024, mb = 1024 * kb, gb = 1024 * mb
            switch self {
            case .empty: return ByteRange(lower: 0, upper: 0)
            case .tiny: return ByteRange(lower: 1, upper: 16 * kb)
            case .small: return ByteRange(lower: 16 * kb + 1, upper: mb)
            case .medium: return ByteRange(lower: mb + 1, upper: 128 * mb)
            case .large: return ByteRange(lower: 128 * mb + 1, upper: gb)
            case .huge: return ByteRange(lower: gb + 1, upper: 4 * gb)
            case .gigantic: return ByteRange(lower: 4 * gb + 1, upper: nil)
            }
        }
    }

    /// `date:`/`created:` words: periods up to now.
    enum DatePreset: String, CaseIterable, Sendable {
        case today, yesterday, thisWeek, thisMonth, thisYear

        var aliases: [String] {
            switch self {
            case .today: ["сегодня", "today"]
            case .yesterday: ["вчера", "yesterday"]
            case .thisWeek: ["на этой неделе", "эта неделя", "неделя", "this week", "week"]
            case .thisMonth: ["в этом месяце", "этот месяц", "месяц", "this month", "month"]
            case .thisYear: ["в этом году", "этот год", "год", "this year", "year"]
            }
        }

        /// What the «Дата изменения» button writes, in the interface's language.
        var text: String {
            switch self {
            case .today: L("сегодня")
            case .yesterday: L("вчера")
            case .thisWeek: L("на этой неделе")
            case .thisMonth: L("в этом месяце")
            case .thisYear: L("в этом году")
            }
        }

        static func named(_ name: String) -> DatePreset? {
            let name = normalized(name).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return allCases.first { $0.aliases.contains(name) }
        }

        func range(now: Date, calendar: Calendar) -> DateRange {
            let today = calendar.startOfDay(for: now)
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)
            func start(of component: Calendar.Component) -> Date? { calendar.dateInterval(of: component, for: now)?.start }
            switch self {
            case .today: return DateRange(start: today, end: tomorrow)
            case .yesterday: return DateRange(start: calendar.date(byAdding: .day, value: -1, to: today), end: today)
            case .thisWeek: return DateRange(start: start(of: .weekOfYear), end: tomorrow)
            case .thisMonth: return DateRange(start: start(of: .month), end: tomorrow)
            case .thisYear: return DateRange(start: start(of: .year), end: tomorrow)
            }
        }

        /// The longest preset phrase in words.
        static let longestPhrase = allCases.flatMap(\.aliases).map { $0.split(separator: " ").count }.max() ?? 1
    }

    /// Sizes from `lower` to `upper` bytes, both included (nil: no limit).
    struct ByteRange: Equatable, Sendable {
        var lower: Int?
        var upper: Int?

        func contains(_ size: Int) -> Bool { size >= (lower ?? .min) && size <= (upper ?? .max) }
    }

    /// From `start` (included) to `end` (not included); nil: no limit.
    struct DateRange: Equatable, Sendable {
        var start: Date?
        var end: Date?

        func contains(_ date: Date) -> Bool {
            if let start, date < start { return false }
            if let end, date >= end { return false }
            return true
        }
    }

    // MARK: Parsing

    /// One `key:value` of the text: where it is, and what it means (nil: not a valid filter,
    /// it's a word).
    struct Expression {
        var key: Key
        var value: String
        var range: Range<String.Index>
        var filter: Filters?
    }

    /// The text's words and filters. Dates are relative to `now`.
    static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> SearchQuery {
        var query = SearchQuery()
        for token in tokens(of: text, now: now, calendar: calendar) {
            switch token {
            case .word(let word): query.words.append(word)
            case .expression(let expression):
                if let filter = expression.filter {
                    query.filters.add(filter)
                } else if isUnfinished(expression.value) {
                    // `размер:>` while the value is being typed: nothing yet, not a word to look for
                    continue
                } else {
                    query.words.append(String(text[expression.range]))
                }
            }
        }
        return query
    }

    /// A value not typed yet: empty or only a comparison (`>`, `<=`), a range's start (`10МБ..`
    /// is a valid "from"; `..` alone isn't) or a list's comma.
    static func isUnfinished(_ value: String) -> Bool {
        let rest = value.trimmingCharacters(in: CharacterSet(charactersIn: "<>=").union(.whitespaces))
        return rest.isEmpty || rest == ".." || rest == ","
    }

    /// `text` without its unfinished expressions (`размер: создан:` → ""): what a filter menu
    /// writes into, so keys clicked without a value don't pile up.
    static func withoutUnfinished(_ text: String) -> String {
        var result = text
        for expression in expressions(in: text).reversed() where expression.filter == nil && isUnfinished(expression.value) {
            result.replaceSubrange(expression.range, with: "")
        }
        return result.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The value written for `key` (the first one), as typed — to show which button value is chosen.
    static func value(of key: Key, in text: String) -> String? {
        expressions(in: text).first { $0.key == key && $0.filter != nil }?.value
    }

    /// `text` with `key`'s expressions (valid or not) replaced by `key:value` at the end, in the
    /// interface's language (`value` nil: just removed). The filter buttons write this way.
    static func setting(_ key: Key, to value: String?, in text: String) -> String {
        var kept = ""
        var index = text.startIndex
        for expression in expressions(in: text) where expression.key == key {
            kept += text[index..<expression.range.lowerBound] + " "
            index = expression.range.upperBound
        }
        kept += text[index...]
        var parts = kept.split(whereSeparator: \.isWhitespace).map(String.init)
        if let value, !value.isEmpty {
            // Phrases (`на этой неделе`) read back unquoted; anything else with spaces is quoted
            let quoted = value.contains(where: \.isWhitespace) && DatePreset.named(value) == nil
            parts.append(key.text + ":" + (quoted ? "\"\(value)\"" : value))
        }
        return parts.joined(separator: " ")
    }

    static func expressions(in text: String, now: Date = Date(), calendar: Calendar = .current) -> [Expression] {
        tokens(of: text, now: now, calendar: calendar).compactMap {
            if case .expression(let expression) = $0 { return expression }
            return nil
        }
    }

    private enum Token {
        case word(String)
        case expression(Expression)
    }

    private static func tokens(of text: String, now: Date, calendar: Calendar) -> [Token] {
        // Whitespace-separated pieces; a `key:"…"` piece runs to the closing quote
        var pieces: [Range<String.Index>] = []
        var index = text.startIndex
        while index < text.endIndex {
            guard !text[index].isWhitespace else { index = text.index(after: index); continue }
            let start = index
            var end = text[start...].firstIndex(where: \.isWhitespace) ?? text.endIndex
            if let colon = text[start..<end].firstIndex(of: ":"), Key.named(String(text[start..<colon])) != nil {
                let valueStart = text.index(after: colon)
                if valueStart < text.endIndex, text[valueStart] == "\"",
                   let close = text[text.index(after: valueStart)...].firstIndex(of: "\"") {
                    end = text.index(after: close)
                }
            }
            pieces.append(start..<end)
            index = end
        }
        var tokens: [Token] = []
        var next = 0
        while next < pieces.count {
            let piece = pieces[next]
            next += 1
            let string = text[piece]
            guard let colon = string.firstIndex(of: ":"), let key = Key.named(String(string[..<colon])) else {
                tokens.append(.word(String(string)))
                continue
            }
            var value = String(string[string.index(after: colon)...])
            var range = piece
            if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                value = String(value.dropFirst().dropLast())
            } else if key == .date || key == .created, !value.isEmpty {
                // An unquoted phrase: `date:на этой неделе` — the longest one that is a preset
                for count in stride(from: min(DatePreset.longestPhrase - 1, pieces.count - next), to: 0, by: -1) {
                    let phrase = ([value] + pieces[next..<next + count].map { String(text[$0]) }).joined(separator: " ")
                    if DatePreset.named(phrase) != nil {
                        value = phrase
                        range = piece.lowerBound..<pieces[next + count - 1].upperBound
                        next += count
                        break
                    }
                }
            }
            tokens.append(.expression(Expression(key: key, value: value, range: range,
                                                 filter: filter(key, value, now: now, calendar: calendar))))
        }
        return tokens
    }

    /// What `key:value` filters by (nil: the value makes no sense).
    static func filter(_ key: Key, _ value: String, now: Date = Date(), calendar: Calendar = .current) -> Filters? {
        let value = value.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return nil }
        var filters = Filters()
        switch key {
        case .kind:
            let kinds = value.split(separator: ",").map { Kind.named(String($0)) }
            guard !kinds.isEmpty, kinds.allSatisfy({ $0 != nil }) else { return nil }
            filters.kinds = kinds.compactMap { $0 }
        case .ext:
            let extensions = value.split(separator: ",").map { normalized(String($0)).trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
            guard !extensions.isEmpty, extensions.allSatisfy({ !$0.isEmpty && !$0.contains(where: { $0.isWhitespace || $0 == "/" }) }) else { return nil }
            filters.extensions = extensions
        case .size:
            guard let range = sizeRange(value) else { return nil }
            filters.sizes = [range]
        case .date, .created:
            guard let range = dateRange(value, now: now, calendar: calendar) else { return nil }
            if key == .date { filters.modified = [range] } else { filters.created = [range] }
        }
        return filters
    }

    // MARK: Sizes

    static func sizeRange(_ value: String) -> ByteRange? {
        if let group = SizeGroup.named(value) { return group.range }
        if let (operation, rest) = comparison(value) {
            guard let size = bytes(rest) else { return nil }
            switch operation {
            case ">": return ByteRange(lower: size + 1, upper: nil)
            case ">=": return ByteRange(lower: size, upper: nil)
            case "<": return size > 0 ? ByteRange(lower: 0, upper: size - 1) : nil
            default: return ByteRange(lower: 0, upper: size)
            }
        }
        let ends = value.components(separatedBy: "..")
        guard ends.count == 2, ends != ["", ""] else { return nil }
        let lower = ends[0].isEmpty ? 0 : bytes(ends[0]), upper = ends[1].isEmpty ? nil : bytes(ends[1])
        guard let lower, ends[1].isEmpty || upper != nil else { return nil }
        if let upper, upper < lower { return nil }
        return ByteRange(lower: lower, upper: upper)
    }

    /// `10MB`, `1,5 ГБ`, `512` (bytes) — 1024-based, as sizes are shown.
    static func bytes(_ text: String) -> Int? {
        let text = normalized(text).replacingOccurrences(of: " ", with: "")
        let number = text.prefix { $0.isNumber || $0 == "." || $0 == "," }
        guard let amount = Double(number.replacingOccurrences(of: ",", with: ".")), amount >= 0 else { return nil }
        let kb = 1024.0, mb = kb * 1024, gb = mb * 1024, tb = gb * 1024
        let units: [String: Double] = [
            "": 1, "b": 1, "byte": 1, "bytes": 1, "б": 1, "байт": 1, "байта": 1, "байтов": 1,
            "k": kb, "kb": kb, "к": kb, "кб": kb,
            "m": mb, "mb": mb, "м": mb, "мб": mb,
            "g": gb, "gb": gb, "г": gb, "гб": gb,
            "t": tb, "tb": tb, "т": tb, "тб": tb,
        ]
        guard !number.isEmpty, let unit = units[String(text.dropFirst(number.count))] else { return nil }
        let size = (amount * unit).rounded()
        return size < Double(Int.max / 2) ? Int(size) : nil
    }

    // MARK: Dates

    static func dateRange(_ value: String, now: Date = Date(), calendar: Calendar = .current) -> DateRange? {
        if let preset = DatePreset.named(value) { return preset.range(now: now, calendar: calendar) }
        if let (operation, rest) = comparison(value) {
            guard let period = period(rest, calendar: calendar) else { return nil }
            switch operation {
            case ">": return DateRange(start: period.end, end: nil)
            case ">=": return DateRange(start: period.start, end: nil)
            case "<": return DateRange(start: nil, end: period.start)
            default: return DateRange(start: nil, end: period.end)
            }
        }
        let ends = value.components(separatedBy: "..")
        if ends.count == 2 {
            let from = ends[0].isEmpty ? nil : period(ends[0], calendar: calendar)
            let to = ends[1].isEmpty ? nil : period(ends[1], calendar: calendar)
            guard ends[0].isEmpty || from != nil, ends[1].isEmpty || to != nil, from != nil || to != nil else { return nil }
            if let from, let to, to.end <= from.start { return nil }
            return DateRange(start: from?.start, end: to?.end)
        }
        return period(value, calendar: calendar).map { DateRange(start: $0.start, end: $0.end) }
    }

    /// A year (`2026`), a month (`2026-11`) or a day (`2026-11-01`, `01.11.2026`, `01.11.26`).
    static func period(_ text: String, calendar: Calendar) -> DateInterval? {
        let text = text.trimmingCharacters(in: .whitespaces)
        let dotted = text.contains(".")
        let parts = text.split(separator: dotted ? "." : "-", omittingEmptySubsequences: false).map { part in
            part.allSatisfy(\.isASCII) ? Int(part) : nil
        }
        guard parts.allSatisfy({ $0 != nil }) else { return nil }
        var numbers: [Int] = dotted ? Array(parts.compactMap { $0 }.reversed()) : parts.compactMap { $0 }
        // `03.12.26`: a two-digit year, as Windows reads it — 00–49 are 2000–2049, 50–99 are 1950–1999
        if dotted, numbers.count == 3, text.split(separator: ".").last?.count == 2, (0...99).contains(numbers[0]) {
            numbers[0] += numbers[0] < 50 ? 2000 : 1900
        }
        guard dotted ? numbers.count == 3 : (1...3).contains(numbers.count), (1000...9999).contains(numbers[0]) else { return nil }
        let components = DateComponents(year: numbers[0], month: numbers.count > 1 ? numbers[1] : 1, day: numbers.count > 2 ? numbers[2] : 1)
        guard let month = components.month, (1...12).contains(month), let day = components.day, day >= 1,
              let start = calendar.date(from: components),
              calendar.component(.day, from: start) == day, calendar.component(.month, from: start) == month else { return nil }
        let unit: Calendar.Component = numbers.count == 1 ? .year : numbers.count == 2 ? .month : .day
        guard let end = calendar.date(byAdding: unit, value: 1, to: start) else { return nil }
        return DateInterval(start: start, end: end)
    }

    // MARK: Helpers

    /// `>`, `>=`, `<`, `<=` in front of a value.
    private static func comparison(_ value: String) -> (String, String)? {
        for operation in [">=", "<=", ">", "<"] where value.hasPrefix(operation) {
            return (operation, String(value.dropFirst(operation.count)))
        }
        return nil
    }

    static func normalized(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "ё", with: "е")
    }

    /// Spotlight: a name ending in `.ext` (any case).
    static func extensionPredicate(_ ext: String) -> NSPredicate {
        let escaped = ext.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "*", with: "\\*").replacingOccurrences(of: "?", with: "\\?")
        return NSPredicate(format: "%K LIKE[c] %@", NSMetadataItemFSNameKey, "*.\(escaped)")
    }

    /// NSMetadataQuery rejects (throws on) AND / OR groups of a single predicate.
    static func all(_ predicates: [NSPredicate]) -> NSPredicate {
        predicates.count == 1 ? predicates[0] : NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
    }

    static func any(_ predicates: [NSPredicate]) -> NSPredicate {
        predicates.count == 1 ? predicates[0] : NSCompoundPredicate(orPredicateWithSubpredicates: predicates)
    }
}

/// A search text read by `SearchSyntax`: words for the name, and filters.
struct SearchQuery: Equatable {
    var words: [String] = []
    var filters = SearchSyntax.Filters()
}

extension SearchSyntax {
    /// What a search's results must be: of one of the kinds, one of the extensions, in one of the
    /// size ranges, modified and created in one of the date ranges — those given (empty: any).
    struct Filters: Equatable {
        var kinds: [Kind] = []
        var extensions: [String] = []
        var sizes: [ByteRange] = []
        var modified: [DateRange] = []
        var created: [DateRange] = []

        var isEmpty: Bool { kinds.isEmpty && extensions.isEmpty && sizes.isEmpty && modified.isEmpty && created.isEmpty }

        /// The same key twice: either value.
        mutating func add(_ other: Filters) {
            kinds += other.kinds.filter { !kinds.contains($0) }
            extensions += other.extensions.filter { !extensions.contains($0) }
            sizes += other.sizes
            modified += other.modified
            created += other.created
        }

        /// Spotlight's form (nil: no filters).
        var predicate: NSPredicate? {
            var parts: [NSPredicate] = []
            if !kinds.isEmpty { parts.append(SearchSyntax.any(kinds.map(\.predicate))) }
            if !extensions.isEmpty { parts.append(SearchSyntax.any(extensions.map(SearchSyntax.extensionPredicate))) }
            if !sizes.isEmpty {
                parts.append(SearchSyntax.any(sizes.map { range in
                    var bounds: [NSPredicate] = []
                    bounds.append(NSPredicate(format: "kMDItemFSSize >= %@", NSNumber(value: range.lower ?? 0)))
                    if let upper = range.upper { bounds.append(NSPredicate(format: "kMDItemFSSize <= %@", NSNumber(value: upper))) }
                    return SearchSyntax.all(bounds)
                }))
            }
            for (attribute, ranges) in [("kMDItemFSContentChangeDate", modified), ("kMDItemFSCreationDate", created)] where !ranges.isEmpty {
                parts.append(SearchSyntax.any(ranges.map { range in
                    var bounds: [NSPredicate] = []
                    if let start = range.start { bounds.append(NSPredicate(format: "%K >= %@", attribute, start as NSDate)) }
                    if let end = range.end { bounds.append(NSPredicate(format: "%K < %@", attribute, end as NSDate)) }
                    return SearchSyntax.all(bounds)
                }))
            }
            return parts.isEmpty ? nil : SearchSyntax.all(parts)
        }

        /// What the walk of unindexed folders reads of each item (prefetched by the enumerator).
        static let resourceKeys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey]

        /// The same test for a file found by walking (folders have no size: a size filter leaves them out).
        func matches(_ url: URL) -> Bool {
            guard !isEmpty else { return true }
            let values = try? url.resourceValues(forKeys: Set(Self.resourceKeys))
            let isDirectory = values?.isDirectory ?? false
            return matches(name: url.lastPathComponent, isFolder: isDirectory && values?.isPackage != true,
                           size: isDirectory ? nil : values?.fileSize, modified: values?.contentModificationDate, created: values?.creationDate)
        }

        func matches(name: String, isFolder: Bool, size: Int?, modified: Date?, created: Date?) -> Bool {
            if !kinds.isEmpty, !kinds.contains(where: { $0.matches(name: name, isFolder: isFolder) }) { return false }
            // (As Spotlight's `*.ext`: `ext:tar.gz` works too)
            let lowercased = SearchSyntax.normalized(name)
            if !extensions.isEmpty, !extensions.contains(where: { lowercased.hasSuffix("." + $0) }) { return false }
            if !sizes.isEmpty { guard let size, sizes.contains(where: { $0.contains(size) }) else { return false } }
            if !self.modified.isEmpty { guard let modified, self.modified.contains(where: { $0.contains(modified) }) else { return false } }
            if !self.created.isEmpty { guard let created, self.created.contains(where: { $0.contains(created) }) else { return false } }
            return true
        }
    }
}

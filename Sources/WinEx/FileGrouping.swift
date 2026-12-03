import AppKit
import UniformTypeIdentifiers

/// «Группировать по» — files in groups with a heading each, like Finder's «Использовать группы»
/// and Explorer's «Группировка». Each folder's own (kept with its sorting, see `FileItem.SortOrder`).
enum FileGrouping {
    /// What files can be grouped by (`FileColumn` raw values), in the sort menu's order.
    static let keys: [FileColumn] = [.type, .opened, .added, .date, .created, .size, .tags]

    /// The group `item` falls in: groups come in `rank` order, then by `title`. Also a column
    /// filter's value (see `FileFilters`): filters and groups share these buckets.
    struct Group: Hashable {
        var rank: Int
        var title: String
    }

    static func group(of item: FileItem, by key: String, now: Date = Date(), calendar: Calendar = .current) -> Group {
        switch key {
        case "type": return kindGroup(item)
        case "date": return dateGroup(item.modified, now: now, calendar: calendar)
        case "created": return dateGroup(item.created, now: now, calendar: calendar)
        case "added": return dateGroup(item.added, now: now, calendar: calendar)
        case "opened": return dateGroup(item.lastOpened, now: now, calendar: calendar)
        case "tags":
            // By the first tag, as sorting by tags; untagged last
            return item.tags.first.map { tagGroup($0.name) } ?? untaggedGroup
        case "size": return sizeGroup(item.isFolder ? nil : item.size ?? 0)
        case "name": return nameGroup(item.name)
        default: return Group(rank: 0, title: "")
        }
    }

    /// Every group `item` is in: one, except by tags, where it's in each of its tags' groups
    /// (column filters; grouping uses the first, see `group(of:by:)`).
    static func groups(of item: FileItem, by key: String, now: Date = Date(), calendar: Calendar = .current) -> [Group] {
        guard key == "tags" else { return [group(of: item, by: key, now: now, calendar: calendar)] }
        return item.tagNames.isEmpty ? [untaggedGroup] : item.tagNames.map(tagGroup)
    }

    static func tagGroup(_ name: String) -> Group { Group(rank: 0, title: name) }
    static var untaggedGroup: Group { Group(rank: 1, title: L("Без тегов")) }

    /// The column filter's name groups by the first character, as Explorer's alphabet index:
    /// Latin A–H, I–P, Q–Z and Cyrillic А–Е, Ж–Н, О–Ф, Х–Я (the interface language's alphabet
    /// first), one group for each of Greek, Armenian, Georgian, Hebrew, Arabic, Devanagari and Thai,
    /// Japanese kana by gojūon rows (あ か さ … わ; hiragana and katakana together), CJK ideographs
    /// together, Korean hangul by the syllable's first consonant (ㄱ ㄴ ㄷ … ㅎ), then digits of any
    /// script and «Другие» (symbols, emoji, "_", ".", letters of other scripts).
    /// Accents don't matter (É is in A–H, Ё in А–Е); ß, Æ, Ø, Ł… go with the letter they sort as,
    /// Ukrainian, Belarusian, Serbian and Kazakh letters with the Russian letter they sort by.
    static func nameGroup(_ name: String, cyrillicFirst: Bool = !Localization.isEnglish) -> Group {
        guard let first = name.first else { return otherNameGroup }
        // Decimal digits of any script (٣, ３…), not numbers like 一 or ½
        if first.unicodeScalars.first?.properties.numericType == .decimal { return Group(rank: 90, title: "0–9") }
        guard let scalar = String(first).precomposedStringWithCanonicalMapping.unicodeScalars.first else { return otherNameGroup }
        let v = scalar.value
        let latinBase = cyrillicFirst ? 10 : 0, cyrillicBase = cyrillicFirst ? 0 : 10

        if let letter = latinLetter(scalar) {
            switch letter {
            case "a"..."h": return Group(rank: latinBase, title: "A–H")
            case "i"..."p": return Group(rank: latinBase + 1, title: "I–P")
            default: return Group(rank: latinBase + 2, title: "Q–Z")
            }
        }
        if (0x0400...0x052F).contains(v) {
            let letter = cyrillicLetter(scalar)
            switch letter {
            case "а"..."е": return Group(rank: cyrillicBase, title: "А–Е")
            case "ж"..."н": return Group(rank: cyrillicBase + 1, title: "Ж–Н")
            case "о"..."ф": return Group(rank: cyrillicBase + 2, title: "О–Ф")
            default: return Group(rank: cyrillicBase + 3, title: "Х–Я")
            }
        }
        let scripts: [(ClosedRange<UInt32>, Int, String)] = [
            (0x0370...0x03FF, 20, L("Греческий")), (0x1F00...0x1FFF, 20, L("Греческий")),
            (0x0530...0x058F, 21, L("Армянский")),
            (0x10A0...0x10FF, 22, L("Грузинский")), (0x1C90...0x1CBF, 22, L("Грузинский")),
            (0x0590...0x05FF, 23, L("Иврит")), (0xFB1D...0xFB4F, 23, L("Иврит")),
            (0x0600...0x06FF, 24, L("Арабский")), (0x0750...0x077F, 24, L("Арабский")), (0x08A0...0x08FF, 24, L("Арабский")),
            (0xFB50...0xFDFF, 24, L("Арабский")), (0xFE70...0xFEFF, 24, L("Арабский")),
            (0x0900...0x097F, 25, L("Деванагари")),
            (0x0E00...0x0E7F, 26, L("Тайский")),
            (0x3400...0x4DBF, 40, L("Иероглифы")), (0x4E00...0x9FFF, 40, L("Иероглифы")),
            (0xF900...0xFAFF, 40, L("Иероглифы")), (0x20000...0x3FFFF, 40, L("Иероглифы")),
        ]
        if let script = scripts.first(where: { $0.0.contains(v) }) { return Group(rank: script.1, title: script.2) }
        if let row = kanaRow(scalar) { return Group(rank: 30 + row, title: String(kanaRows[row])) }
        if let consonant = hangulConsonant(scalar) { return Group(rank: 50 + consonant, title: String(hangulConsonants[consonant])) }
        return otherNameGroup
    }

    private static var otherNameGroup: Group { Group(rank: 99, title: L("Другие")) }

    /// A Latin letter (fullwidth too) as the plain a–z it sorts with, nil for anything else.
    private static func latinLetter(_ scalar: Unicode.Scalar) -> Character? {
        var v = scalar.value
        if (0xFF21...0xFF3A).contains(v) || (0xFF41...0xFF5A).contains(v) { v -= 0xFEE0 }  // Ａ → A
        guard let plain = Unicode.Scalar(v), plain.properties.isAlphabetic,
              v < 0x0250 || (0x1E00...0x1EFF).contains(v) else { return nil }
        let lower = String(plain).lowercased()
        // Letters that don't take apart into a letter and an accent
        let special: [String: Character] = ["ß": "s", "æ": "a", "œ": "o", "ø": "o", "ł": "l", "đ": "d", "ð": "d",
                                            "þ": "z", "ı": "i", "ħ": "h", "ŧ": "t", "ŋ": "n", "ĸ": "k", "ſ": "s"]
        if let letter = lower.first.flatMap({ special[String($0)] }) { return letter }
        let folded = lower.folding(options: [.diacriticInsensitive], locale: nil)
        guard let letter = folded.first, ("a"..."z").contains(letter) else { return nil }
        return letter
    }

    /// A Cyrillic letter as the Russian letter it sorts with (Ё → е, Ї → и, Ў → у, Қ → к…).
    private static func cyrillicLetter(_ scalar: Unicode.Scalar) -> Character {
        let lower = String(scalar).lowercased()
        let special: [String: Character] = [
            "ё": "е", "є": "е", "ґ": "г", "ѓ": "г", "ғ": "г", "і": "и", "ї": "и", "й": "й", "ў": "у", "ү": "у", "ұ": "у",
            "ђ": "д", "ѕ": "з", "ј": "й", "љ": "л", "њ": "н", "ң": "н", "ћ": "т", "џ": "ч", "ә": "а", "қ": "к", "ө": "о", "һ": "х",
        ]
        if let letter = lower.first.flatMap({ special[String($0)] }) { return letter }
        // (Other letters with marks — ӑ, ӧ… — as the letter under the mark)
        return lower.folding(options: [.diacriticInsensitive], locale: nil).first ?? "я"
    }

    private static let kanaRows: [Character] = ["あ", "か", "さ", "た", "な", "は", "ま", "や", "ら", "わ"]

    /// The gojūon row of a hiragana or katakana (half-width too) letter.
    private static func kanaRow(_ scalar: Unicode.Scalar) -> Int? {
        var v = scalar.value
        if (0xFF66...0xFF9D).contains(v),
           let full = String(scalar).applyingTransform(.fullwidthToHalfwidth, reverse: true)?.unicodeScalars.first {
            v = full.value  // ｶ → カ
        }
        if (0x30F7...0x30FA).contains(v) { return 9 }  // ヷ ヸ ヹ ヺ
        if (0x30A1...0x30F6).contains(v) { v -= 0x60 }  // katakana → hiragana
        guard (0x3041...0x3096).contains(v) else { return nil }
        // Where each row starts (ぁ か さ た な は ま ゃ ら ゎ); ゔ is a "u", ゕ ゖ small "ka" "ke"
        if v == 0x3094 { return 0 }
        if v >= 0x3095 { return 1 }
        let starts: [UInt32] = [0x3041, 0x304B, 0x3055, 0x305F, 0x306A, 0x306F, 0x307E, 0x3083, 0x3089, 0x308E]
        return starts.lastIndex { $0 <= v }
    }

    private static let hangulConsonants: [Character] = ["ㄱ", "ㄴ", "ㄷ", "ㄹ", "ㅁ", "ㅂ", "ㅅ", "ㅇ", "ㅈ", "ㅊ", "ㅋ", "ㅌ", "ㅍ", "ㅎ"]

    /// The first consonant of a hangul syllable (or a lone consonant jamo); doubled ones (ㄲ ㄸ ㅃ ㅆ ㅉ)
    /// with their single one, as Korean indexes do.
    private static func hangulConsonant(_ scalar: Unicode.Scalar) -> Int? {
        let v = scalar.value
        // The 19 initial consonants in syllable order → the 14 groups
        let initials = [0, 0, 1, 2, 2, 3, 4, 5, 5, 6, 6, 7, 8, 8, 9, 10, 11, 12, 13]
        if (0xAC00...0xD7A3).contains(v) { return initials[Int((v - 0xAC00) / 588)] }
        let jamo = ["ㄱ", "ㄲ", "ㄴ", "ㄷ", "ㄸ", "ㄹ", "ㅁ", "ㅂ", "ㅃ", "ㅅ", "ㅆ", "ㅇ", "ㅈ", "ㅉ", "ㅊ", "ㅋ", "ㅌ", "ㅍ", "ㅎ"]
        return jamo.firstIndex(of: String(scalar)).map { initials[$0] }
    }

    /// Finder's kinds (as its «Группировать по ▸ Тип»): broad ones — Word's .doc and .docx are both
    /// documents, a shell script is text; alphabetical, the rest last.
    static func kindGroup(_ item: FileItem) -> Group {
        if item.isFolder { return Group(rank: 0, title: L("Папки")) }
        // Word, Pages and the like (some don't say they're documents, RTF says it's text)
        let documents = ["doc", "docx", "pages", "odt", "rtf", "rtfd", "epub"]
        if documents.contains(item.url.pathExtension.lowercased()) { return Group(rank: 0, title: L("Документы")) }
        guard let type = UTType(filenameExtension: item.url.pathExtension) else { return Group(rank: 1, title: L("Другие")) }
        let kinds: [(UTType, String)] = [
            (.application, L("Программы")), (.pdf, L("PDF-документы")), (.image, L("Изображения")),
            (.movie, L("Фильмы")), (.audio, L("Музыка")), (.presentation, L("Презентации")),
            (.spreadsheet, L("Таблицы")), (.diskImage, L("Образы дисков")), (.archive, L("Архивы")),
            (.font, L("Шрифты")), (.text, L("Текст")), (.compositeContent, L("Документы")),
        ]
        if let kind = kinds.first(where: { type.conforms(to: $0.0) }) { return Group(rank: 0, title: kind.1) }
        return Group(rank: 1, title: L("Другие"))
    }

    /// Finder's date groups, newest first: today, yesterday, the last 7 and 30 days, the months
    /// of this year, then earlier years.
    static func dateGroup(_ date: Date?, now: Date, calendar: Calendar) -> Group {
        guard let date else { return Group(rank: Int.max, title: L("Неизвестно")) }
        let today = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: today).day ?? 0
        if days <= 0 { return Group(rank: 0, title: L("Сегодня")) }
        if days == 1 { return Group(rank: 1, title: L("Вчера")) }
        if days < 7 { return Group(rank: 2, title: L("Предыдущие 7 дней")) }
        if days < 30 { return Group(rank: 3, title: L("Предыдущие 30 дней")) }
        let year = calendar.component(.year, from: date), month = calendar.component(.month, from: date)
        if year == calendar.component(.year, from: now) {
            let names = Localization.isEnglish ? englishMonths : russianMonths
            return Group(rank: 100 - month, title: names.indices.contains(month - 1) ? names[month - 1] : String(month))
        }
        return Group(rank: 10_000 - year, title: String(year))
    }

    /// Month names for `dateGroup` (made once: a filter asks for every item of a big folder).
    private static let englishMonths = monthNames("en_US")
    private static let russianMonths = monthNames("ru_RU")
    private static func monthNames(_ identifier: String) -> [String] {
        let locale = Locale(identifier: identifier)
        let formatter = DateFormatter()
        formatter.locale = locale
        return formatter.standaloneMonthSymbols.map { $0.capitalized(with: locale) }
    }

    /// Explorer's size groups, small to big; folders last.
    static func sizeGroup(_ size: Int?) -> Group {
        guard let size else { return Group(rank: 100, title: L("Папки")) }
        let kb = 1024, mb = 1024 * kb, gb = 1024 * mb
        let groups: [(limit: Int, title: String)] = [
            (0, L("Пустые")), (16 * kb, L("Крошечные (до 16 КБ)")), (mb, L("Маленькие (16 КБ – 1 МБ)")),
            (128 * mb, L("Средние (1 – 128 МБ)")), (gb, L("Большие (128 МБ – 1 ГБ)")), (4 * gb, L("Огромные (1 – 4 ГБ)")),
        ]
        for (rank, group) in groups.enumerated() where size <= group.limit { return Group(rank: rank, title: group.title) }
        return Group(rank: groups.count, title: L("Гигантские (больше 4 ГБ)"))
    }

    /// Whether `a`'s group comes before `b`'s (nil: the same group).
    static func precedes(_ a: Group, _ b: Group) -> Bool? {
        if a.rank != b.rank { return a.rank < b.rank }
        let titles = a.title.localizedStandardCompare(b.title)
        return titles == .orderedSame ? nil : titles == .orderedAscending
    }
}

/// Where the groups of a sorted list start, and the table rows / grid sections that follow:
/// a table has a heading row before each group, a grid a section per group. Item indexes stay
/// those of the flat list everywhere else.
struct FileGroups {
    /// Item index each group starts at, ascending (empty: not grouped).
    private(set) var starts: [Int] = []
    private(set) var titles: [String] = []
    private var count = 0

    var isGrouped: Bool { !starts.isEmpty }

    init() {}

    /// The groups of `items`, sorted by `key` already (see `FileItem.sort`).
    init(_ items: [FileItem], by key: String, now: Date = Date()) {
        count = items.count
        guard !key.isEmpty else { return }
        var last: FileGrouping.Group?
        for (index, item) in items.enumerated() {
            let group = FileGrouping.group(of: item, by: key, now: now)
            guard group != last else { continue }
            starts.append(index)
            titles.append(group.title)
            last = group
        }
    }

    // MARK: Table: a heading row before each group

    var rowCount: Int { count + starts.count }

    /// The row an item is shown in.
    func row(for index: Int) -> Int { index + groupIndex(of: index) + (isGrouped ? 1 : 0) }

    /// The item shown in `row` (nil for a heading or past the end).
    func index(forRow row: Int) -> Int? {
        guard row >= 0, row < rowCount else { return nil }
        guard isGrouped else { return row }
        // The heading of group g is at row starts[g] + g
        var group = 0
        while group + 1 < starts.count && starts[group + 1] + group + 1 <= row { group += 1 }
        let index = row - group - 1
        return index >= starts[group] ? index : nil
    }

    /// The heading shown in `row`, if it's one.
    func title(forRow row: Int) -> String? {
        guard let group = starts.indices.first(where: { starts[$0] + $0 == row }) else { return nil }
        return titles[group]
    }

    func rows(for indexes: IndexSet) -> IndexSet { IndexSet(indexes.map(row(for:))) }
    func indexes(forRows rows: IndexSet) -> IndexSet { IndexSet(rows.compactMap(index(forRow:))) }

    // MARK: Grid: a section per group

    var sectionCount: Int { max(starts.count, 1) }

    func itemCount(inSection section: Int) -> Int {
        guard isGrouped else { return count }
        return (section + 1 < starts.count ? starts[section + 1] : count) - starts[section]
    }

    func indexPath(for index: Int) -> IndexPath {
        guard isGrouped else { return IndexPath(item: index, section: 0) }
        let group = groupIndex(of: index)
        return IndexPath(item: index - starts[group], section: group)
    }

    func index(of path: IndexPath) -> Int {
        isGrouped && starts.indices.contains(path.section) ? starts[path.section] + path.item : path.item
    }

    /// The group `index` is in.
    private func groupIndex(of index: Int) -> Int {
        guard isGrouped else { return 0 }
        // The last start at or before `index` (binary search: large folders)
        var low = 0, high = starts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if starts[mid] <= index { low = mid } else { high = mid - 1 }
        }
        return low
    }
}

/// A group's heading, as in Finder: its name in bold over a hairline. A table's heading row and a
/// grid's section header.
final class GroupHeaderView: NSView, NSCollectionViewElement {
    static let identifier = NSUserInterfaceItemIdentifier("GroupHeader")
    static let height: CGFloat = 26

    private let label = NSTextField(labelWithString: "")
    private let line = NSBox()

    var title: String {
        get { label.stringValue }
        set { label.stringValue = newValue }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        identifier = Self.identifier
        label.font = .boldSystemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        addSubview(line)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
            label.bottomAnchor.constraint(equalTo: line.topAnchor, constant: -3),
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
        ])
    }

    required init?(coder: NSCoder) { nil }

    /// A heading row of `tableView`, reused.
    @MainActor static func make(in tableView: NSTableView, title: String) -> GroupHeaderView {
        let view = tableView.makeView(withIdentifier: identifier, owner: nil) as? GroupHeaderView ?? GroupHeaderView(frame: .zero)
        view.title = title
        return view
    }
}

import AppKit

/// A command the command bar can show. Which ones and in what order is the user's choice
/// (`CommandBarConfig`); "…" is always there, last.
enum BarCommand: String, CaseIterable {
    case new, newFolder, cut, copy, paste, rename, duplicate, share, airDrop, delete
    case compress, copyPath, addToFavorites, terminal, quickLook, properties, analyseSpace
    case selectAll, selectNone, invertSelection, undo, redo
    case sort, group, view, preview, hiddenFiles, newTab, settings

    /// What the command is called in the "…" menu and in the set to choose from.
    var title: String {
        switch self {
        case .new: L("Создать")
        case .newFolder: L("Новая папка")
        case .cut: L("Вырезать")
        case .copy: L("Копировать")
        case .paste: L("Вставить")
        case .rename: L("Переименовать")
        case .duplicate: L("Дублировать")
        case .share: L("Поделиться")
        case .airDrop: L("Отправить через AirDrop")
        case .delete: L("Удалить")
        case .compress: L("Сжать в ZIP-файл")
        case .copyPath: L("Скопировать путь")
        case .addToFavorites: L("Добавить в избранное")
        case .terminal: L("Открыть в терминале")
        case .quickLook: L("Быстрый просмотр")
        case .properties: L("Свойства")
        case .analyseSpace: L("Анализ места")
        case .selectAll: L("Выделить всё")
        case .selectNone: L("Снять выделение")
        case .invertSelection: L("Обратить выделение")
        case .undo: L("Отменить действие")
        case .redo: L("Повторить")
        case .sort: L("Сортировать")
        case .group: L("Группировать")
        case .view: L("Просмотреть")
        case .preview: L("Панель предпросмотра")
        case .hiddenFiles: L("Скрытые файлы")
        case .newTab: L("Новая вкладка")
        case .settings: L("Параметры")
        }
    }

    /// The explanation under the mouse (with the shortcut, where there is one).
    var tip: String {
        switch self {
        case .new: L("Создать папку или документ")
        case .cut: L("Вырезать (⌘X)")
        case .copy: L("Копировать (⌘C)")
        case .paste: L("Вставить (⌘V)")
        case .delete: L("Удалить (⌘⌫)")
        case .sort: L("Порядок файлов")
        case .group: L("Группы файлов")
        case .view: L("Вид")
        case .undo: L("Отменить (⌘Z)")
        case .redo: L("Повторить (⇧⌘Z)")
        case .preview: L("Панель предпросмотра (⇧⌘P)")
        case .hiddenFiles: L("Показывать скрытые файлы (⇧⌘.)")
        case .newTab: L("Новая вкладка (⌘T)")
        case .analyseSpace: L("Чем занято место в папке или на диске (⌥⌘A)")
        default: title
        }
    }

    var symbol: String {
        switch self {
        case .new: "plus.circle"
        case .newFolder: "folder.badge.plus"
        case .cut: "scissors"
        case .copy: "doc.on.doc"
        case .paste: "doc.on.clipboard"
        case .rename: "character.cursor.ibeam"
        case .duplicate: "plus.square.on.square"
        case .share: "square.and.arrow.up"
        case .airDrop: "finder:SidebarAirDrop"
        case .delete: "trash"
        case .compress: "archivebox"
        case .copyPath: "link"
        case .addToFavorites: "star"
        case .terminal: "terminal"
        case .quickLook: "eye"
        case .properties: "info.circle"
        case .analyseSpace: "chart.pie"
        case .selectAll: "checkmark.circle"
        case .selectNone: "circle"
        case .invertSelection: "circle.lefthalf.filled"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .sort: "arrow.up.arrow.down"
        case .group: "square.grid.3x1.below.line.grid.1x2"
        case .view: "square.grid.2x2"
        case .preview: "sidebar.right"
        case .hiddenFiles: "eye.slash"
        case .newTab: "macwindow.badge.plus"
        case .settings: "gearshape"
        }
    }

    /// A pull-down (its menu is built when it opens); shown with its title, the rest as icons.
    var isMenu: Bool { [.new, .sort, .group, .view].contains(self) }
}

/// The command bar's contents: commands and dividers, in the user's order (dragged in
/// «Настроить панель команд…», or ⌘-dragged on the bar itself).
enum CommandBarConfig {
    static let didChange = Notification.Name("WinExCommandBarItemsChanged")
    /// A divider between commands (there may be several).
    static let divider = "divider"

    /// The bar as it comes: Explorer's commands.
    static let defaultItems = [
        BarCommand.new.rawValue, divider,
        BarCommand.cut.rawValue, BarCommand.copy.rawValue, BarCommand.paste.rawValue, BarCommand.rename.rawValue,
        BarCommand.share.rawValue, BarCommand.airDrop.rawValue, BarCommand.delete.rawValue, divider,
        BarCommand.sort.rawValue, BarCommand.group.rawValue, BarCommand.view.rawValue,
    ]

    private static var defaults: UserDefaults { AppDefaults.store }

    static var items: [String] {
        get { (defaults.stringArray(forKey: "commandBarItems")).map(sanitized) ?? defaultItems }
        set {
            let items = sanitized(newValue)
            if items == defaultItems { defaults.removeObject(forKey: "commandBarItems") } else { defaults.set(items, forKey: "commandBarItems") }
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static var commands: [BarCommand] { items.compactMap(BarCommand.init(rawValue:)) }

    /// Known commands once each (a newer version's commands dropped), no divider at an end or
    /// next to another.
    static func sanitized(_ items: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in items {
            if item == divider {
                if let last = result.last, last != divider { result.append(item) }
            } else if BarCommand(rawValue: item) != nil, seen.insert(item).inserted {
                result.append(item)
            }
        }
        if result.last == divider { result.removeLast() }
        return result
    }

    /// `item` dropped at `index` (a position in `items`): moved there from `source` (its index,
    /// when it comes from the bar itself) or added; a command already on the bar moves.
    static func dropping(_ item: String, from source: Int?, at index: Int, into items: [String]) -> [String] {
        var items = items
        var index = min(max(index, 0), items.count)
        if let source, items.indices.contains(source), items[source] == item {
            items.remove(at: source)
            if source < index { index -= 1 }
        } else if item != divider, let current = items.firstIndex(of: item) {
            items.remove(at: current)
            if current < index { index -= 1 }
        }
        items.insert(item, at: index)
        return items
    }

    static func removing(at index: Int, from items: [String]) -> [String] {
        var items = items
        if items.indices.contains(index) { items.remove(at: index) }
        return items
    }
}

/// A command the bar shows only where it means something, after the user's commands (as
/// Explorer's search and archive commands): «Дата изменения ▾», «Дата создания ▾», «Тип ▾»,
/// «Расширение ▾», «Размер ▾» over search results, «Распаковать всё» inside an archive. Not the user's to arrange — the customizer
/// doesn't offer them and `CommandBarConfig` doesn't keep them.
enum ContextualCommand: String, CaseIterable {
    case dateFilter, createdFilter, kindFilter, extFilter, sizeFilter, extractAll

    /// The ones `location` gets.
    static func commands(for location: Location?) -> [ContextualCommand] {
        switch location {
        case .search: [.dateFilter, .createdFilter, .kindFilter, .extFilter, .sizeFilter]
        case .archive: [.extractAll]
        default: []
        }
    }

    var title: String {
        switch self {
        case .dateFilter: L("Дата изменения")
        case .createdFilter: L("Дата создания")
        case .kindFilter: L("Тип")
        case .extFilter: L("Расширение")
        case .sizeFilter: L("Размер")
        case .extractAll: L("Распаковать всё")
        }
    }

    var symbol: String {
        switch self {
        case .dateFilter: "calendar"
        case .createdFilter: "calendar.badge.plus"
        case .kindFilter: "doc.text"
        case .extFilter: "textformat.abc"
        case .sizeFilter: "ruler"
        case .extractAll: "archivebox"
        }
    }

    /// A pull-down of search filter values; «Распаковать всё» acts at once.
    var isMenu: Bool { filterKey != nil }

    /// The search field's expression the menu writes.
    var filterKey: SearchSyntax.Key? {
        switch self {
        case .dateFilter: .date
        case .createdFilter: .created
        case .kindFilter: .kind
        case .extFilter: .ext
        case .sizeFilter: .size
        case .extractAll: nil
        }
    }

    /// One value of a filter menu: what it's called, what it writes (nil: «Любой», removes the
    /// expression).
    struct Choice: Equatable {
        var title: String
        var value: String?
        /// «Больше…» and the like: `value` is what goes after the key (`>`), the user types the rest.
        var typed = false
    }

    /// The values the user types: «Больше…», «Меньше…», «Позже…», «Раньше…», a period or range,
    /// another extension — after the fixed ones, the title saying what to type.
    var typedChoices: [Choice] {
        switch self {
        case .dateFilter, .createdFilter:
            [Choice(title: L("Позже… (например, 01.11.26)"), value: ">", typed: true),
             Choice(title: L("Раньше… (например, 01.11.26)"), value: "<", typed: true),
             Choice(title: L("Дата или период… (01.11.26..30.11.26)"), value: "", typed: true)]
        case .sizeFilter:
            [Choice(title: L("Больше… (например, 10МБ)"), value: ">", typed: true),
             Choice(title: L("Меньше… (например, 1ГБ)"), value: "<", typed: true),
             Choice(title: L("От и до… (10МБ..1ГБ)"), value: "", typed: true)]
        case .extFilter: [Choice(title: L("Другое… (например, pdf)"), value: "", typed: true)]
        case .kindFilter, .extractAll: []
        }
    }

    /// The search text after a typed choice: unfinished expressions dropped, then `key:>` at the
    /// end for the user to go on (the key's own expression replaced; a new extension added after
    /// the chosen ones, `расширение:pdf,`).
    func text(typing choice: Choice, in text: String) -> String {
        guard let key = filterKey else { return text }
        let clean = SearchSyntax.withoutUnfinished(text)
        let chosen = self == .extFilter ? Self.checkedExtensions(in: clean) : []
        let rest = SearchSyntax.setting(key, to: nil, in: clean)
        let value = chosen.isEmpty ? (choice.value ?? "") : chosen.joined(separator: ",") + ","
        return (rest.isEmpty ? "" : rest + " ") + key.text + ":" + value
    }

    /// The menu's values, «Любая»/«Любой» first (empty for «Распаковать всё»).
    var choices: [Choice] { choices(extensions: []) }

    /// The same; «Расширение ▾» lists `extensions` (the results' ones, most frequent first, with
    /// how many there are).
    func choices(extensions: [(name: String, count: Int)]) -> [Choice] {
        switch self {
        case .dateFilter, .createdFilter:
            [Choice(title: L("Любая"), value: nil)] + SearchSyntax.DatePreset.allCases.map { Choice(title: Self.title(of: $0), value: $0.text) }
        case .extFilter:
            [Choice(title: L("Любое"), value: nil)]
                + extensions.map { Choice(title: $0.count > 0 ? "\($0.name) (\($0.count))" : $0.name, value: $0.name) }
        case .kindFilter:
            [Choice(title: L("Любой"), value: nil)] + SearchSyntax.Kind.allCases.map { Choice(title: Self.title(of: $0), value: $0.text) }
        case .sizeFilter:
            [Choice(title: L("Любой"), value: nil)] + SearchSyntax.SizeGroup.allCases.map { Choice(title: Self.title(of: $0), value: $0.text) }
        case .extractAll: []
        }
    }

    /// Whether `choice` is what `text` filters by now — typed by hand too, in either language
    /// (`date:today` checks «Сегодня»); «Любой» when there's no valid expression of the key.
    func isChecked(_ choice: Choice, in text: String) -> Bool {
        guard let key = filterKey else { return false }
        // (The same key twice is either value: each one is checked)
        let values = SearchSyntax.expressions(in: text).filter { $0.key == key && $0.filter != nil }.map(\.value)
        guard let value = choice.value else { return values.isEmpty }
        return values.contains { typed in
            switch self {
            case .dateFilter, .createdFilter: SearchSyntax.DatePreset.named(typed).map { $0.text == value } ?? false
            case .extFilter: Self.extensions(in: typed).contains(value)
            case .kindFilter: typed.split(separator: ",").contains { SearchSyntax.Kind.named(String($0))?.text == value }
            case .sizeFilter: SearchSyntax.SizeGroup.named(typed).map { $0.text == value } ?? false
            case .extractAll: false
            }
        }
    }

    /// The search text after `choice` is picked: the key's expressions replaced by it (or removed).
    /// «Расширение ▾» adds or removes one extension (`ext:pdf,docx`), «Любое» removes them all.
    func text(choosing choice: Choice, in text: String) -> String {
        guard let key = filterKey else { return text }
        let text = SearchSyntax.withoutUnfinished(text)
        guard self == .extFilter, let value = choice.value else { return SearchSyntax.setting(key, to: choice.value, in: text) }
        var chosen = Self.checkedExtensions(in: text)
        if let index = chosen.firstIndex(of: value) { chosen.remove(at: index) } else { chosen.append(value) }
        return SearchSyntax.setting(key, to: chosen.isEmpty ? nil : chosen.joined(separator: ","), in: text)
    }

    /// The extensions `text` filters by now (`ext:.PDF,docx` → pdf, docx).
    static func checkedExtensions(in text: String) -> [String] {
        let typed = SearchSyntax.expressions(in: text).filter { $0.key == .ext && $0.filter != nil }.flatMap { extensions(in: $0.value) }
        return typed.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    private static func extensions(in value: String) -> [String] {
        value.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased() }.filter { !$0.isEmpty }
    }

    /// «Расширение ▾»'s list: the extensions of `urls` (folders have none), most frequent first,
    /// at most `limit`, then the checked ones not among them (with no count).
    static func extensionChoices(of urls: [URL], checked: [String], limit: Int = 30) -> [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for url in urls where !url.hasDirectoryPath {
            let ext = url.pathExtension.lowercased()
            if !ext.isEmpty { counts[ext, default: 0] += 1 }
        }
        let frequent = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(limit).map { (name: $0.key, count: $0.value) }
        return frequent + checked.filter { name in !frequent.contains { $0.name == name } }.map { (name: $0, count: 0) }
    }

    private static func title(of preset: SearchSyntax.DatePreset) -> String {
        switch preset {
        case .today: L("Сегодня")
        case .yesterday: L("Вчера")
        case .thisWeek: L("На этой неделе")
        case .thisMonth: L("В этом месяце")
        case .thisYear: L("В этом году")
        }
    }

    private static func title(of kind: SearchSyntax.Kind) -> String {
        switch kind {
        case .folder: L("Папки")
        case .document: L("Документы")
        case .image: L("Изображения")
        case .music: L("Музыка")
        case .video: L("Видео")
        case .archive: L("Архивы")
        case .application: L("Программы")
        case .pdf: L("PDF-документы")
        case .text: L("Текст")
        case .presentation: L("Презентации")
        case .spreadsheet: L("Таблицы")
        case .diskImage: L("Образы дисков")
        case .font: L("Шрифты")
        }
    }

    /// As «Группировать по ▸ Размер» names the groups.
    private static func title(of group: SearchSyntax.SizeGroup) -> String {
        switch group {
        case .empty: L("Пустые")
        case .tiny: L("Крошечные (до 16 КБ)")
        case .small: L("Маленькие (16 КБ – 1 МБ)")
        case .medium: L("Средние (1 – 128 МБ)")
        case .large: L("Большие (128 МБ – 1 ГБ)")
        case .huge: L("Огромные (1 – 4 ГБ)")
        case .gigantic: L("Гигантские (больше 4 ГБ)")
        }
    }
}

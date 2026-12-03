/// English texts for column filters and search filters — a part of the dictionary kept in its own file
/// so separate pieces of work don't all edit English.swift. Merged into `English.all`;
/// a key must be in one file only (scripts/check-translations.py checks).
extension English {
    static let filters: [String: String] = [
        "Греческий": "Greek",
        "Армянский": "Armenian",
        "Грузинский": "Georgian",
        "Иврит": "Hebrew",
        "Арабский": "Arabic",
        "Деванагари": "Devanagari",
        "Тайский": "Thai",
        "Иероглифы": "Ideographs",
        // Search filter keys and values as the filter buttons write them (SearchSyntax)
        "тип": "kind",
        "расширение": "ext",
        "размер": "size",
        "дата": "date",
        "создан": "created",
        "документ": "document",
        "изображение": "image",
        "музыка": "music",
        "видео": "video",
        "архив": "archive",
        "текст": "text",
        "презентация": "presentation",
        "таблица": "spreadsheet",
        "образ": "diskimage",
        "шрифт": "font",
        "пустые": "empty",
        "крошечные": "tiny",
        "маленькие": "small",
        "средние": "medium",
        "большие": "large",
        "огромные": "huge",
        "гигантские": "gigantic",
        "сегодня": "today",
        "вчера": "yesterday",
        "на этой неделе": "this week",
        "в этом месяце": "this month",
        "в этом году": "this year",
        // Column filters in the Details view's header (ColumnFilterHeader, FileListViewController)
        "Фильтр": "Filter",
        "Фильтр: %@": "Filter: %@",
        "Нет значений": "No values",
        "Сбросить фильтр": "Clear filter",
        "Сбросить все фильтры": "Clear all filters",
        "Нет элементов, соответствующих фильтру": "No items match the filter",
        "Показать все элементы папки": "Show all items in the folder",
        // Search results' command bar buttons (ContextualCommand)
        "Любая": "Any",
        "Любой": "Any",
        "На этой неделе": "This Week",
        "В этом месяце": "This Month",
        "В этом году": "This Year",
        // Inside an archive (ContextualCommand)
        "Распаковать всё": "Extract All",
    ]
}

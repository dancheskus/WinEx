/// English texts for the Trash reminder («Пора очистить Корзину») — a part of the dictionary kept in
/// its own file so separate pieces of work don't all edit English.swift. Merged into `English.all`;
/// a key must be in one file only (scripts/check-translations.py checks).
extension English {
    static let trash: [String: String] = [
        "Пора очистить Корзину": "It’s time to empty your Trash",
        "Файлы в Корзине занимают %@.": "Files in the Trash take up %@.",
        "Игнорировать": "Ignore",
        "Напоминать очистить Корзину, когда в ней больше": "Remind me to empty the Trash when it’s over",
        "Корзина:": "Trash:",
        "После удаления из WinEx: в углу экрана появится карточка с размером Корзины и кнопкой «Очистить Корзину».": "After you delete from WinEx: a card in the screen’s corner shows the Trash’s size, with “Empty Trash”.",
    ]
}

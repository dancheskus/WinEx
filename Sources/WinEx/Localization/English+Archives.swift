/// English texts for archives (browsing, compressing, extracting, passwords) — a part of the dictionary kept in its own file
/// so separate pieces of work don't all edit English.swift. Merged into `English.all`;
/// a key must be in one file only (scripts/check-translations.py checks).
extension English {
    static let archives: [String: String] = [
        "Архив защищён паролем": "The archive is password-protected",
        "Неверный пароль": "Wrong password",
        "Архив повреждён или его формат не поддерживается": "The archive is damaged or its format isn’t supported",
        "Архив повреждён или его формат не поддерживается: %@": "The archive is damaged or its format isn’t supported: %@",
        "Не найдена программа %@": "Couldn’t find the program %@",
        "Не удалось обработать архив": "Couldn’t process the archive",
        "В архиве нет «%@»": "“%@” isn’t in the archive",
        "Сжать в": "Compress to",
        "Распаковать в…": "Extract To…",
        "Куда распаковать «%@»?": "Where to extract “%@”?",
        "Куда распаковать архивы?": "Where to extract the archives?",
        "Не удалось сжать в «%@»": "Couldn’t compress to “%@”",
        "Не удалось распаковать «%@»": "Couldn’t extract “%@”",
        "Введите пароль для «%@»": "Enter the password for “%@”",
        "Архив защищён паролем.": "The archive is password-protected.",
        "Двойной щелчок по архиву:": "Double-click on an archive:",
        "открыть как папку": "open as a folder",
        "распаковать": "extract",
        "ZIP, 7z, RAR, TAR: открыть как папку только для чтения или распаковать рядом. «Распаковать» есть и в контекстном меню.": "ZIP, 7z, RAR, TAR: open as a read-only folder or extract next to it. “Extract” is in the context menu too.",
        "Архив открыт только для чтения — распакуйте его, чтобы изменить": "The archive is open read-only — extract it to change it",
        "Файл «%@» не найден": "File “%@” not found",
        "Не удалось открыть архив": "Couldn’t open the archive",
        "Не удалось открыть архив: %@": "Couldn’t open the archive: %@",
        "Открыть в другой программе…": "Open in Another App…",
        "Поиск в архиве недоступен": "Search isn’t available in an archive",
        "Извлечение «%@» из архива": "Extracting “%@” from the archive",
        "Извлечение из архива…": "Extracting from the archive…",
        "Копирование из «%@» в ": "Copying from “%@” to ",
        "Не удалось открыть «%@»": "Couldn’t open “%@”",
        "Не удалось скопировать из «%@»": "Couldn’t copy from “%@”",
        "Нужен пароль архива": "The archive’s password is needed",
    ]
}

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
    ]
}

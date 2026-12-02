/// English texts for disk images (ISO, CDR, IMG) — a part of the dictionary kept in its own file
/// so separate pieces of work don't all edit English.swift. Merged into `English.all`;
/// a key must be in one file only (scripts/check-translations.py checks).
extension English {
    static let diskImages: [String: String] = [:]
}

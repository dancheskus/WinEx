import Foundation

// The archives WinEx understands, what's inside them, and reading the tools' listings. No UI and
// no processes here (ArchiveEngine.swift runs the tools), so everything can be tested on text.

/// An archive format, told by the file's name.
enum ArchiveFormat: String, CaseIterable, Sendable {
    case zip, sevenZip, rar, tar, tarGzip, tarBzip2, tarXz
    /// One compressed file, not an archive of several: extracted, never browsed.
    case gzip, bzip2, xz

    /// Documents and bundles that are ZIPs inside, opened with their apps as before (never as
    /// archives). Their extensions aren't archive ones anyway; the list keeps that decision explicit.
    static let zipBasedDocumentExtensions: Set<String> = [
        "ipa", "jar", "war", "ear", "apk", "aab", "xpi", "crx", "epub", "cbz", "cbr",
        "docx", "docm", "dotx", "xlsx", "xlsm", "xltx", "pptx", "pptm", "potx", "ppsx",
        "odt", "ods", "odp", "odg", "pages", "numbers", "key", "sketch", "kmz", "usdz",
        "vsix", "nupkg", "whl", "appx", "msix", "xps", "oxps", "3mf", "idml",
    ]

    /// The format of a file named `name` (nil for anything else, zip-based documents included).
    static func detect(name: String) -> ArchiveFormat? {
        let parts = name.lowercased().split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        // "archive" or ".zip" alone have no extension
        guard parts.count >= 2, let last = parts.last, !(parts.count == 2 && parts[0].isEmpty) else { return nil }
        if zipBasedDocumentExtensions.contains(last) { return nil }
        let tarInside = parts.count >= 3 && parts[parts.count - 2] == "tar"
        switch last {
        case "zip": return .zip
        case "7z": return .sevenZip
        case "rar": return .rar
        case "tar": return .tar
        case "tgz", "taz": return .tarGzip
        case "tbz", "tbz2", "tb2": return .tarBzip2
        case "txz": return .tarXz
        case "gz": return tarInside ? .tarGzip : .gzip
        case "bz2": return tarInside ? .tarBzip2 : .bzip2
        case "xz": return tarInside ? .tarXz : .xz
        default: return nil
        }
    }

    static func detect(_ url: URL) -> ArchiveFormat? { detect(name: url.lastPathComponent) }

    /// Opened like a folder (spec: zip, 7z, rar, tar and tar.gz/bz2/xz).
    var isBrowsable: Bool { !isSingleFile }

    /// .gz/.bz2/.xz without a tar inside: one file, extracted on double-click.
    var isSingleFile: Bool { self == .gzip || self == .bzip2 || self == .xz }

    var isTar: Bool { [.tar, .tarGzip, .tarBzip2, .tarXz].contains(self) }

    /// The name without the archive's extension(s): "Фото.tar.gz" → "Фото".
    static func baseName(of name: String) -> String {
        guard let format = detect(name: name) else { return (name as NSString).deletingPathExtension }
        var base = (name as NSString).deletingPathExtension
        if format.isTar && (base as NSString).pathExtension.lowercased() == "tar" {
            base = (base as NSString).deletingPathExtension
        }
        return base.isEmpty ? name : base
    }

    /// What lists the archive's contents.
    var listingTool: ArchiveTool { isTar ? .bsdtar : .sevenZip }

    /// What extracts it: ditto for a whole plain ZIP (it keeps Mac attributes and resource forks,
    /// like Finder), 7-Zip for single entries of a ZIP and for encrypted ones, 7z, RAR and the
    /// single compressed files (bsdtar can't read a bare .gz/.bz2/.xz), bsdtar for tar.*.
    func extractionTool(whole: Bool, encrypted: Bool) -> ArchiveTool {
        switch self {
        case .zip: whole && !encrypted ? .ditto : .sevenZip
        case .sevenZip, .rar, .gzip, .bzip2, .xz: .sevenZip
        case .tar, .tarGzip, .tarBzip2, .tarXz: .bsdtar
        }
    }

    /// Whether the format can hold a password (7z, RAR and ZIP).
    var canBeEncrypted: Bool { self == .zip || self == .sevenZip || self == .rar }
}

/// The programs archives are handled with.
enum ArchiveTool: Sendable {
    /// 7-Zip, inside WinEx (Contents/Helpers/7zz, scripts/build-7zz.sh).
    case sevenZip
    /// The system's /usr/bin/bsdtar (libarchive).
    case bsdtar
    /// The system's /usr/bin/ditto.
    case ditto
}

/// One item of an archive's listing.
struct ArchiveEntry: Equatable, Sendable {
    /// The path inside the archive: "folder/file.txt" (no "./", no slash at either end).
    var path: String
    var isFolder: Bool
    var size: Int64
    var modified: Date?
    /// Needs the password to be extracted.
    var isEncrypted: Bool
    /// For a symbolic link: where it points.
    var linkTarget: String? = nil

    var name: String { (path as NSString).lastPathComponent }

    /// The folder holding it ("" at the archive's top level).
    var parent: String { (path as NSString).deletingLastPathComponent }

    /// "./a//b/" → "a/b"; nil for the top level itself and for paths that leave it ("..").
    static func clean(_ raw: String) -> String? {
        let parts = raw.split(separator: "/").filter { $0 != "." }
        guard !parts.isEmpty, !parts.contains("..") else { return nil }
        return parts.joined(separator: "/")
    }
}

/// Why an archive couldn't be read or extracted.
enum ArchiveError: Error, Equatable, LocalizedError {
    /// Encrypted, and no password was given.
    case needsPassword
    /// The password given isn't the archive's.
    case wrongPassword
    /// Not an archive WinEx can read, or a damaged one; the tool's message.
    case unsupportedOrDamaged(String)
    /// The tool isn't there (7zz missing from WinEx.app).
    case toolMissing(String)
    /// Anything else (disk full, no permission…): the tool's message.
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .needsPassword: L("Архив защищён паролем")
        case .wrongPassword: L("Неверный пароль")
        case .unsupportedOrDamaged(let message):
            message.isEmpty ? L("Архив повреждён или его формат не поддерживается") : L("Архив повреждён или его формат не поддерживается: %@", message)
        case .toolMissing(let tool): L("Не найдена программа %@", tool)
        case .failed(let message): message.isEmpty ? L("Не удалось обработать архив") : message
        }
    }

    /// Reads a failed run of 7zz: `output` is what it printed (both streams), `passwordGiven`
    /// whether a password was passed (else "Wrong password?" means one is needed).
    static func fromSevenZip(output: String, passwordGiven: Bool) -> ArchiveError {
        if output.contains("Wrong password") || output.contains("Can not open encrypted archive")
            || output.contains("Cannot open encrypted archive") {
            return passwordGiven ? .wrongPassword : .needsPassword
        }
        let message = errorLines(output)
        if output.contains("Cannot open the file as") || output.contains("Can not open the file as")
            || output.contains("Is not archive") || output.contains("Unexpected end of archive")
            || output.contains("Headers Error") || output.contains("Data Error") || output.contains("CRC Failed")
            || output.contains("Unsupported Method") {
            return .unsupportedOrDamaged(message)
        }
        return .failed(message)
    }

    /// Reads a failed run of bsdtar (its stderr).
    static func fromBsdtar(output: String) -> ArchiveError {
        let message = errorLines(output)
        let lower = output.lowercased()
        if lower.contains("unrecognized archive format") || lower.contains("truncated") || lower.contains("damaged")
            || lower.contains("checksum") || lower.contains("corrupt") || lower.contains("not in gzip format")
            || lower.contains("missing type keyword") || lower.contains("invalid") {
            return .unsupportedOrDamaged(message)
        }
        if lower.contains("encrypt") { return .unsupportedOrDamaged(message) }
        return .failed(message)
    }

    /// The lines worth showing: errors, not the tool's banner and statistics.
    static func errorLines(_ output: String) -> String {
        let lines = output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let useful = lines.filter { line in
            let lower = line.lowercased()
            return lower.hasPrefix("error") || lower.contains("error:") || lower.hasPrefix("bsdtar:") || lower.hasPrefix("ditto:")
                || lower.hasPrefix("open error") || lower.hasPrefix("is not archive") || lower.hasPrefix("can not") || lower.hasPrefix("cannot")
        }
        .map { $0.hasPrefix("bsdtar: ") ? String($0.dropFirst(8)) : $0 }
        .filter { $0 != "ERRORS:" && $0 != "Errors: 1" }
        return (useful.isEmpty ? Array(lines.suffix(2)) : useful).joined(separator: "\n")
    }
}

// MARK: - Reading listings

enum ArchiveListing {
    /// `7zz l -slt` output → entries. Only the part after the "----------" line lists items (the
    /// part before describes the archive itself). Dates are the archive's local times.
    static func parseSevenZip(_ output: String, timeZone: TimeZone = .current) -> [ArchiveEntry] {
        guard let start = output.range(of: "\n----------\n") else { return [] }
        var entries: [ArchiveEntry] = []
        var fields: [String: String] = [:]
        func flush() {
            defer { fields = [:] }
            guard let raw = fields["Path"], let path = ArchiveEntry.clean(raw) else { return }
            // An "anti-item" marks a deletion in an update archive, not a file
            if fields["Anti"] == "+" { return }
            let attributes = fields["Attributes"] ?? ""
            let isFolder = fields["Folder"] == "+" || attributes.hasPrefix("D")
            let isLink = attributes.split(separator: " ").last?.hasPrefix("l") == true
            entries.append(ArchiveEntry(path: path, isFolder: isFolder,
                                        size: Int64(fields["Size"] ?? "") ?? 0,
                                        modified: sevenZipDate(fields["Modified"] ?? "", timeZone: timeZone),
                                        isEncrypted: fields["Encrypted"] == "+",
                                        linkTarget: isLink ? fields["Symbolic Link"].flatMap { $0.isEmpty ? nil : $0 } : nil))
        }
        for line in output[start.upperBound...].split(separator: "\n", omittingEmptySubsequences: false) {
            if line.isEmpty {
                flush()
                continue
            }
            guard let equals = line.range(of: " = ") ?? (line.hasSuffix(" =") ? line.range(of: " =", options: .backwards) : nil) else { continue }
            let key = String(line[..<equals.lowerBound])
            // (A new "Path" without the empty line between: the previous item ends)
            if key == "Path" && fields["Path"] != nil { flush() }
            fields[key] = String(line[equals.upperBound...])
        }
        flush()
        return entries
    }

    /// "2026-12-02 20:59:26.6864633" (fraction optional) in `timeZone`.
    static func sevenZipDate(_ text: String, timeZone: TimeZone) -> Date? {
        let halves = text.split(separator: " ")
        guard halves.count == 2 else { return nil }
        let day = halves[0].split(separator: "-").compactMap { Int($0) }
        let timeAndFraction = halves[1].split(separator: ".", maxSplits: 1)
        let time = timeAndFraction[0].split(separator: ":").compactMap { Int($0) }
        guard day.count == 3, time.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let date = calendar.date(from: DateComponents(year: day[0], month: day[1], day: day[2],
                                                            hour: time[0], minute: time[1], second: time[2])) else { return nil }
        let fraction = timeAndFraction.count == 2 ? Double("0." + timeAndFraction[1]) ?? 0 : 0
        return date.addingTimeInterval(fraction)
    }

    /// `LC_ALL=C bsdtar -tv` output → entries ("drwxr-xr-x  0 user group  0 Dec  2 20:59 ./dir/").
    /// Names are C-escaped (other bytes as \ooo); a date with a time is in the last 6 months, so
    /// the year is `now`'s or the one before.
    static func parseBsdtar(_ output: String, now: Date = Date(), timeZone: TimeZone = .current) -> [ArchiveEntry] {
        var entries: [ArchiveEntry] = []
        for line in output.split(separator: "\n") {
            // mode, links, owner, group, size, month, day, time or year, then the name
            var rest = Substring(line)
            var fields: [Substring] = []
            while fields.count < 8 {
                rest = rest.drop(while: { $0 == " " })
                guard let end = rest.firstIndex(of: " ") else { break }
                fields.append(rest[..<end])
                rest = rest[rest.index(after: end)...]
            }
            guard fields.count == 8, let mode = fields[0].first, !rest.isEmpty else { continue }
            var name = String(rest)
            var target: String?
            if mode == "l", let arrow = name.range(of: " -> ") {
                target = unescape(String(name[arrow.upperBound...]))
                name = String(name[..<arrow.lowerBound])
            } else if mode != "d", let link = name.range(of: " link to ") {
                // A hard link: the same file again
                name = String(name[..<link.lowerBound])
            }
            guard let path = ArchiveEntry.clean(unescape(name)) else { continue }
            entries.append(ArchiveEntry(path: path, isFolder: mode == "d", size: Int64(fields[4]) ?? 0,
                                        modified: bsdtarDate(month: String(fields[5]), day: String(fields[6]), timeOrYear: String(fields[7]),
                                                             now: now, timeZone: timeZone),
                                        isEncrypted: false, linkTarget: target))
        }
        return entries
    }

    static func bsdtarDate(month: String, day: String, timeOrYear: String, now: Date, timeZone: TimeZone) -> Date? {
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        guard let monthIndex = months.firstIndex(of: month), let dayNumber = Int(day) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var components = DateComponents(month: monthIndex + 1, day: dayNumber)
        let time = timeOrYear.split(separator: ":").compactMap { Int($0) }
        if time.count == 2 {
            components.hour = time[0]
            components.minute = time[1]
            components.year = calendar.component(.year, from: now)
            guard let date = calendar.date(from: components) else { return nil }
            // (Shown with a time: within the last half year — "Dec 30" seen in January is last year's)
            if date > now.addingTimeInterval(2 * 86400) {
                components.year = (components.year ?? 0) - 1
                return calendar.date(from: components)
            }
            return date
        }
        guard let year = Int(timeOrYear) else { return nil }
        components.year = year
        return calendar.date(from: components)
    }

    /// bsdtar's C escapes back: "\\" "\n" "\t"… and "\321\201" (bytes, read as UTF-8).
    static func unescape(_ text: String) -> String {
        guard text.contains("\\") else { return text }
        var bytes: [UInt8] = []
        let source = Array(text.utf8)
        var index = 0
        func isOctal(_ byte: UInt8) -> Bool { byte >= 0x30 && byte <= 0x37 }
        while index < source.count {
            let byte = source[index]
            guard byte == 0x5C, index + 1 < source.count else {
                bytes.append(byte)
                index += 1
                continue
            }
            let next = source[index + 1]
            if index + 3 < source.count, isOctal(next), isOctal(source[index + 2]), isOctal(source[index + 3]) {
                let value = Int(next - 0x30) * 64 + Int(source[index + 2] - 0x30) * 8 + Int(source[index + 3] - 0x30)
                bytes.append(UInt8(truncatingIfNeeded: value))
                index += 4
                continue
            }
            let escapes: [UInt8: UInt8] = [0x5C: 0x5C, 0x6E: 0x0A, 0x74: 0x09, 0x72: 0x0D, 0x61: 0x07, 0x62: 0x08, 0x66: 0x0C, 0x76: 0x0B]
            if let replacement = escapes[next] {
                bytes.append(replacement)
            } else {
                bytes.append(byte)
                bytes.append(next)
            }
            index += 2
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// A progress line of an extracting tool → the item's path (nil for other lines): 7zz -bb1
    /// prints "- dir/file", bsdtar -v "x ./dir/file" (escaped), ditto -V "copying file 12 … dir/file".
    static func progressItem(_ line: String, tool: ArchiveTool) -> String? {
        switch tool {
        case .sevenZip:
            return line.hasPrefix("- ") ? String(line.dropFirst(2)) : nil
        case .bsdtar:
            return line.hasPrefix("x ") ? unescape(String(line.dropFirst(2))) : nil
        case .ditto:
            guard line.hasPrefix("copying file ") else { return nil }
            let name = line.dropFirst("copying file ".count).replacingOccurrences(of: " ... ", with: "")
            return (name.components(separatedBy: " (").first ?? name).trimmingCharacters(in: .whitespaces)
        }
    }
}

// MARK: - The tree

/// An archive's listing as folders: folders that only appear in paths ("a/b.txt" without "a/")
/// are added, macOS's "__MACOSX" copies of resource forks are left out, and so are the
/// "._name" AppleDouble files (a Mac's extended attributes) stored next to "name" by `ditto`
/// without --sequesterRsrc and by `tar` on a Mac — Finder doesn't show them either.
struct ArchiveIndex: Sendable {
    private(set) var entries: [String: ArchiveEntry] = [:]
    private var children: [String: [String]] = [:]

    init(_ list: [ArchiveEntry]) {
        let paths = Set(list.map(\.path))
        for entry in list where !Self.isHidden(entry.path) && !Self.isAppleDouble(entry, among: paths) {
            add(entry)
        }
        for key in children.keys { children[key]?.sort() }
    }

    private mutating func add(_ entry: ArchiveEntry) {
        // The folders on the way, unless listed themselves
        var parent = entry.parent
        var path = entry.path
        if let existing = entries[path] {
            // A folder listed after its contents gets the listing's details; a file listed twice
            // (an appended tar) is the later one
            if existing.isFolder == entry.isFolder { entries[path] = entry }
            return
        }
        entries[path] = entry
        while true {
            children[parent, default: []].append(path)
            guard !parent.isEmpty, entries[parent] == nil else { break }
            entries[parent] = ArchiveEntry(path: parent, isFolder: true, size: 0, modified: nil, isEncrypted: false)
            path = parent
            parent = (parent as NSString).deletingLastPathComponent
        }
    }

    static func isHidden(_ path: String) -> Bool {
        path == "__MACOSX" || path.hasPrefix("__MACOSX/")
    }

    /// "dir/._name" when "dir/name" is in the archive too: the attributes of that item.
    static func isAppleDouble(_ entry: ArchiveEntry, among paths: Set<String>) -> Bool {
        let name = entry.name
        guard !entry.isFolder, name.hasPrefix("._"), name.count > 2 else { return false }
        let parent = entry.parent
        let original = String(name.dropFirst(2))
        return paths.contains(parent.isEmpty ? original : parent + "/" + original)
    }

    /// What's directly in `folder` ("" for the archive's top level), sorted by path.
    func items(in folder: String) -> [ArchiveEntry] {
        (children[folder] ?? []).compactMap { entries[$0] }
    }

    func entry(at path: String) -> ArchiveEntry? { entries[path] }

    /// Whether `path` is a folder of the archive ("" — its top level — is one).
    func isFolder(_ path: String) -> Bool { path.isEmpty || entries[path]?.isFolder == true }

    /// The files (not folders) at `path` and under it.
    func files(under path: String) -> [ArchiveEntry] {
        guard let entry = entries[path] ?? (path.isEmpty ? ArchiveEntry(path: "", isFolder: true, size: 0, modified: nil, isEncrypted: false) : nil) else { return [] }
        guard entry.isFolder else { return [entry] }
        return items(in: path).flatMap { files(under: $0.path) }
    }

    /// Whether any file needs a password.
    var hasEncryptedEntries: Bool { entries.values.contains { $0.isEncrypted } }

    var count: Int { entries.count }
}

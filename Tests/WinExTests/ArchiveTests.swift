import Foundation
import Testing
@testable import WinEx

struct ArchiveFormatTests {
    @Test func detectsFormatsByName() {
        #expect(ArchiveFormat.detect(name: "Фото.zip") == .zip)
        #expect(ArchiveFormat.detect(name: "a.ZIP") == .zip)
        #expect(ArchiveFormat.detect(name: "a.7z") == .sevenZip)
        #expect(ArchiveFormat.detect(name: "a.part1.rar") == .rar)
        #expect(ArchiveFormat.detect(name: "a.tar") == .tar)
        // Double extensions and their short forms
        #expect(ArchiveFormat.detect(name: "src-1.0.tar.gz") == .tarGzip)
        #expect(ArchiveFormat.detect(name: "a.TGZ") == .tarGzip)
        #expect(ArchiveFormat.detect(name: "a.tar.bz2") == .tarBzip2)
        #expect(ArchiveFormat.detect(name: "a.tbz2") == .tarBzip2)
        #expect(ArchiveFormat.detect(name: "a.tar.xz") == .tarXz)
        #expect(ArchiveFormat.detect(name: "a.txz") == .tarXz)
        // One compressed file
        #expect(ArchiveFormat.detect(name: "log.txt.gz") == .gzip)
        #expect(ArchiveFormat.detect(name: "dump.bz2") == .bzip2)
        #expect(ArchiveFormat.detect(name: "image.xz") == .xz)
        // ZIPs inside, opened with their apps
        for name in ["App.ipa", "lib.jar", "Отчёт.docx", "t.xlsx", "s.pptx", "ext.xpi", "app.apk", "book.epub"] {
            #expect(ArchiveFormat.detect(name: name) == nil, "\(name)")
        }
        for name in ["zip", ".zip", "a.txt", "a.tar.txt", "a.gz.txt", "a.dmg", "a.iso"] {
            #expect(ArchiveFormat.detect(name: name) == nil, "\(name)")
        }
        #expect(ArchiveFormat.detect(URL(fileURLWithPath: "/tmp/x/a.tar.gz")) == .tarGzip)
    }

    @Test func browsableAndSingleFiles() {
        for format in [ArchiveFormat.zip, .sevenZip, .rar, .tar, .tarGzip, .tarBzip2, .tarXz] {
            #expect(format.isBrowsable && !format.isSingleFile)
        }
        for format in [ArchiveFormat.gzip, .bzip2, .xz] {
            #expect(!format.isBrowsable && format.isSingleFile)
        }
        #expect(ArchiveFormat.zip.canBeEncrypted && ArchiveFormat.rar.canBeEncrypted && ArchiveFormat.sevenZip.canBeEncrypted)
        #expect(!ArchiveFormat.tarGzip.canBeEncrypted)
    }

    @Test func toolsForEachFormat() {
        #expect(ArchiveFormat.zip.listingTool == .sevenZip)
        #expect(ArchiveFormat.rar.listingTool == .sevenZip)
        #expect(ArchiveFormat.tarXz.listingTool == .bsdtar)
        #expect(ArchiveFormat.zip.extractionTool(whole: true, encrypted: false) == .ditto)
        #expect(ArchiveFormat.zip.extractionTool(whole: true, encrypted: true) == .sevenZip)
        #expect(ArchiveFormat.zip.extractionTool(whole: false, encrypted: false) == .sevenZip)
        #expect(ArchiveFormat.sevenZip.extractionTool(whole: true, encrypted: false) == .sevenZip)
        #expect(ArchiveFormat.rar.extractionTool(whole: false, encrypted: true) == .sevenZip)
        #expect(ArchiveFormat.tarGzip.extractionTool(whole: false, encrypted: false) == .bsdtar)
        #expect(ArchiveFormat.gzip.extractionTool(whole: true, encrypted: false) == .sevenZip)
    }

    @Test func baseNames() {
        #expect(ArchiveFormat.baseName(of: "Фото.tar.gz") == "Фото")
        #expect(ArchiveFormat.baseName(of: "Фото.tgz") == "Фото")
        #expect(ArchiveFormat.baseName(of: "a.b.zip") == "a.b")
        #expect(ArchiveFormat.baseName(of: "log.txt.gz") == "log.txt")
    }
}

struct ArchiveListingTests {
    static let utc = TimeZone(identifier: "UTC") ?? .current

    /// `7zz l -slt` of a 7z made by 7-Zip 26.06 (an encrypted file, Cyrillic names, folders).
    static let sevenZipListing = """
    7-Zip (z) 26.06 (arm64) : Copyright (c) 1999-2026 Igor Pavlov : 2026-11-06
     64-bit arm_v:8.5-A locale=en_US.UTF-8 Threads:10 OPEN_MAX:1048576, ASM

    Scanning the drive for archives:
    1 file, 278 bytes (1 KiB)

    Listing archive: enc.7z

    --
    Path = enc.7z
    Type = 7z
    Physical Size = 278
    Headers Size = 246
    Method = LZMA2:12 7zAES
    Solid = +
    Blocks = 1

    ----------
    Path = dir
    Size = 0
    Packed Size = 0
    Modified = 2026-12-02 20:59:26.6864633
    Attributes = D drwxr-xr-x
    CRC =
    Encrypted = -
    Method =
    Block =

    Path = a.txt
    Size = 6
    Packed Size = 32
    Modified = 2026-12-02 20:59:26.5
    Attributes = A -rw-r--r--
    CRC = 363A3020
    Encrypted = +
    Method = LZMA2:12 7zAES:19
    Block = 0

    Path = dir/sub/c с пробелом.txt
    Size = 4
    Packed Size =
    Modified = 2026-12-02 20:59:26
    Attributes = A -rw-r--r--
    CRC = A9AA3A2E
    Encrypted = +
    Method = LZMA2:12 7zAES:19
    Block = 0

    """

    /// `7zz l -slt` of a ZIP (folders have "Folder = +", no D attribute on files).
    static let zipListing = """
    Listing archive: enc.zip

    --
    Path = enc.zip
    Type = zip
    Physical Size = 752

    ----------
    Path = a.txt
    Folder = -
    Size = 6
    Packed Size = 18
    Modified = 2026-12-02 20:59:26.6864280
    Created =
    Accessed =
    Attributes =  -rw-r--r--
    Encrypted = +
    Comment =
    CRC = 363A3020
    Method = ZipCrypto Store
    Characteristics = NTFS : Encrypt
    Host OS = Unix
    Version = 20
    Volume Index = 0
    Offset = 0

    Path = dir
    Folder = +
    Size = 0
    Packed Size = 0
    Modified = 2026-12-02 20:59:26.6864633
    Created =
    Accessed =
    Attributes = D drwxr-xr-x
    Encrypted = -
    Comment =
    CRC =
    Method = Store
    Characteristics = NTFS
    Host OS = Unix
    Version = 20
    Volume Index = 0
    Offset = 53

    Path = __MACOSX/._a.txt
    Folder = -
    Size = 120
    Packed Size = 80
    Modified = 2026-12-02 20:59:26
    Attributes =  -rw-r--r--
    Encrypted = -

    """

    /// `7zz l -slt` of a RAR5 made by WinRAR (captured text): Windows attributes, an encrypted file.
    static let rarListing = """
    Listing archive: Документы.rar

    --
    Path = Документы.rar
    Type = Rar5
    Physical Size = 2104
    Solid = -
    Blocks = 3
    Encrypted = -
    Multivolume = -
    Volumes = 1

    ----------
    Path = Отчёт
    Folder = +
    Size = 0
    Packed Size = 0
    Modified = 2024-03-01 10:15:30.1234567
    Created =
    Accessed =
    Attributes = D
    Encrypted = -
    Solid = -
    Commented = -
    Split Before = -
    Split After = -
    CRC =
    Host OS = Windows
    Method =
    Characteristics =
    Version = 0
    Volume Index = 0
    Offset =

    Path = Отчёт/итоги 2024.xlsx
    Folder = -
    Size = 18234
    Packed Size = 1760
    Modified = 2024-03-01 10:15:30.1234567
    Created =
    Accessed =
    Attributes = A
    Encrypted = +
    Solid = -
    Commented = -
    Split Before = -
    Split After = -
    CRC =
    Host OS = Windows
    Method = v5:m3:128K
    Characteristics = Crypto
    Version = 0
    Volume Index = 0
    Offset =

    """

    @Test func readsSevenZipListing() throws {
        let entries = ArchiveListing.parseSevenZip(Self.sevenZipListing, timeZone: Self.utc)
        #expect(entries.map(\.path) == ["dir", "a.txt", "dir/sub/c с пробелом.txt"])
        #expect(entries.map(\.isFolder) == [true, false, false])
        #expect(entries.map(\.isEncrypted) == [false, true, true])
        #expect(entries.map(\.size) == [0, 6, 4])
        let date = try #require(entries[1].modified)
        #expect(date.timeIntervalSince1970 == 1_796_245_166.5)
        #expect(entries[2].modified?.timeIntervalSince1970 == 1_796_245_166)
        #expect(entries[2].name == "c с пробелом.txt" && entries[2].parent == "dir/sub")
    }

    @Test func readsZipListing() {
        let entries = ArchiveListing.parseSevenZip(Self.zipListing, timeZone: Self.utc)
        #expect(entries.map(\.path) == ["a.txt", "dir", "__MACOSX/._a.txt"])
        #expect(entries.map(\.isFolder) == [false, true, false])
        #expect(entries[0].isEncrypted && !entries[1].isEncrypted)
        // The archive's own "Path = enc.zip" (before "----------") isn't an item
        #expect(!entries.contains { $0.path == "enc.zip" })
    }

    @Test func readsRarListing() {
        let entries = ArchiveListing.parseSevenZip(Self.rarListing, timeZone: Self.utc)
        #expect(entries.map(\.path) == ["Отчёт", "Отчёт/итоги 2024.xlsx"])
        #expect(entries.map(\.isFolder) == [true, false])
        #expect(entries.map(\.isEncrypted) == [false, true])
        #expect(entries[1].size == 18234)
    }

    @Test func emptyOrBrokenListings() {
        #expect(ArchiveListing.parseSevenZip("").isEmpty)
        #expect(ArchiveListing.parseSevenZip("ERROR: x.7z : Cannot open encrypted archive. Wrong password?\n").isEmpty)
        #expect(ArchiveListing.sevenZipDate("", timeZone: Self.utc) == nil)
        #expect(ArchiveListing.sevenZipDate("2026-13-xx 1:2", timeZone: Self.utc) == nil)
    }

    /// `LC_ALL=C bsdtar -tv` of a tar.gz: "./" names, Cyrillic as octal escapes, a link, a new line.
    static let bsdtarListing = #"""
    drwxr-xr-x  0 user  staff       0 Dec  2 20:59 ./
    -rw-r--r--  0 user  staff       6 Dec  2 20:59 ./a.txt
    drwxr-xr-x  0 user  staff       0 Dec  2 20:59 ./dir/
    -rw-r--r--  0 user  staff  123456 Mar 15  2024 ./dir/b  two  spaces.txt
    -rw-r--r--  0 user  staff       4 Dec  2 20:59 ./dir/sub/c \321\201 \320\277\321\200\320\276\320\261\320\265\320\273\320\276\320\274.txt
    -rw-r--r--  0 user  staff       0 Dec 30 10:00 ./new\nline\\x
    lrwxr-xr-x  0 user  staff       0 Dec  2 20:59 ./link -> ../outside
    -rw-r--r--  0 1000  1000        9 Jan  1  2020 ../escape.txt
    """#

    @Test func readsBsdtarListing() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.utc
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 3)))
        let entries = ArchiveListing.parseBsdtar(Self.bsdtarListing, now: now, timeZone: Self.utc)
        #expect(entries.map(\.path) == ["a.txt", "dir", "dir/b  two  spaces.txt", "dir/sub/c с пробелом.txt", "new\nline\\x", "link"])
        #expect(entries.map(\.isFolder) == [false, true, false, false, false, false])
        #expect(entries[2].size == 123456)
        #expect(entries[5].linkTarget == "../outside")
        #expect(entries.allSatisfy { !$0.isEncrypted })
        #expect(entries[0].modified == calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 20, minute: 59)))
        #expect(entries[2].modified == calendar.date(from: DateComponents(year: 2024, month: 3, day: 15)))
        // "Dec 30" with a time, seen on Dec 3: last year's
        #expect(entries[4].modified == calendar.date(from: DateComponents(year: 2025, month: 12, day: 30, hour: 10)))
    }

    @Test func unescapesBsdtarNames() {
        #expect(ArchiveListing.unescape("plain") == "plain")
        #expect(ArchiveListing.unescape(#"\320\244\320\276\321\202\320\276"#) == "Фото")
        #expect(ArchiveListing.unescape(#"a\tb\\c\nd"#) == "a\tb\\c\nd")
        #expect(ArchiveListing.unescape(#"trailing\"#) == #"trailing\"#)
    }

    @Test func cleansPaths() {
        #expect(ArchiveEntry.clean("./a//b/") == "a/b")
        #expect(ArchiveEntry.clean("/abs/x") == "abs/x")
        #expect(ArchiveEntry.clean("./") == nil)
        #expect(ArchiveEntry.clean("a/../../b") == nil)
    }

    @Test func readsProgressLines() {
        #expect(ArchiveListing.progressItem("- dir/b.txt", tool: .sevenZip) == "dir/b.txt")
        #expect(ArchiveListing.progressItem("Everything is Ok", tool: .sevenZip) == nil)
        #expect(ArchiveListing.progressItem("6 bytes for dir/b.txt", tool: .ditto) == nil)
        #expect(ArchiveListing.progressItem(#"x ./dir/\320\244.txt"#, tool: .bsdtar) == "./dir/Ф.txt")
        #expect(ArchiveListing.progressItem("copying file dir/b.txt ... ", tool: .ditto) == "dir/b.txt")
    }

    @Test func tellsErrorsApart() {
        let header = "ERROR: henc.7z : Cannot open encrypted archive. Wrong password?\n\nErrors: 1"
        #expect(ArchiveError.fromSevenZip(output: header, passwordGiven: false) == .needsPassword)
        #expect(ArchiveError.fromSevenZip(output: header, passwordGiven: true) == .wrongPassword)
        #expect(ArchiveError.fromSevenZip(output: "ERROR: Wrong password : a.txt", passwordGiven: true) == .wrongPassword)
        #expect(ArchiveError.fromSevenZip(output: "ERROR: Data Error in encrypted file. Wrong password? : a.txt", passwordGiven: true) == .wrongPassword)
        let broken = "ERROR: bad.7z : bad.7z\nOpen ERROR: Cannot open the file as [7z] archive\n\n\nERRORS:\nIs not archive\n\nErrors: 1"
        guard case .unsupportedOrDamaged(let message) = ArchiveError.fromSevenZip(output: broken, passwordGiven: false) else {
            Issue.record("a broken 7z is damaged")
            return
        }
        #expect(message.contains("Cannot open the file as [7z] archive"))
        #expect(!message.contains("Errors: 1"))
        guard case .unsupportedOrDamaged = ArchiveError.fromBsdtar(output: "bsdtar: Error opening archive: Unrecognized archive format\n") else {
            Issue.record("bsdtar's unknown format is unsupported")
            return
        }
        guard case .failed = ArchiveError.fromBsdtar(output: "bsdtar: dir/x: Can't create 'dir/x': Permission denied\n") else {
            Issue.record("other bsdtar errors are failures")
            return
        }
        #expect(ArchiveError.needsPassword.errorDescription == "Архив защищён паролем")
    }
}

struct ArchiveIndexTests {
    static func entry(_ path: String, folder: Bool = false, encrypted: Bool = false) -> ArchiveEntry {
        ArchiveEntry(path: path, isFolder: folder, size: folder ? 0 : 10, modified: nil, isEncrypted: encrypted)
    }

    @Test func makesFolders() {
        // No entries for "a" and "a/b": they come from the paths
        let index = ArchiveIndex([Self.entry("a/b/c.txt"), Self.entry("top.txt"), Self.entry("a/d.txt", encrypted: true),
                                  Self.entry("__MACOSX/a/._d.txt"), Self.entry("__MACOSX", folder: true)])
        #expect(index.items(in: "").map(\.path) == ["a", "top.txt"])
        #expect(index.items(in: "a").map(\.path) == ["a/b", "a/d.txt"])
        #expect(index.items(in: "a/b").map(\.path) == ["a/b/c.txt"])
        #expect(index.isFolder("") && index.isFolder("a") && index.isFolder("a/b") && !index.isFolder("top.txt"))
        #expect(index.entry(at: "__MACOSX") == nil && index.entry(at: "__MACOSX/a/._d.txt") == nil)
        #expect(Set(index.files(under: "a").map(\.path)) == ["a/b/c.txt", "a/d.txt"])
        #expect(index.files(under: "").count == 3)
        #expect(index.files(under: "top.txt").map(\.path) == ["top.txt"])
        #expect(index.files(under: "missing").isEmpty)
        #expect(index.hasEncryptedEntries)
        #expect(index.count == 5)
    }

    @Test func folderListedAfterItsContentsKeepsItsDetails() {
        let date = Date(timeIntervalSince1970: 1000)
        let index = ArchiveIndex([Self.entry("a/x.txt"), ArchiveEntry(path: "a", isFolder: true, size: 0, modified: date, isEncrypted: false)])
        #expect(index.entry(at: "a")?.modified == date)
        #expect(index.items(in: "").map(\.path) == ["a"])
        #expect(!index.hasEncryptedEntries)
    }
}

/// Real archives in a temporary folder: 7zz (the one in Resources/7zz, or WinEx.app's in build/;
/// skipped if neither is there), the system's bsdtar and ditto.
struct ArchiveEngineTests {
    static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static var sevenZip: URL? {
        [repository.appendingPathComponent("Resources/7zz/7zz"), repository.appendingPathComponent("build/WinEx.app/Contents/Helpers/7zz")]
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static var engine: ArchiveEngine { ArchiveEngine(sevenZip: sevenZip) }

    /// A folder with a.txt, dir/b.txt and dir/sub/«c с пробелом».txt.
    static func makeSource() throws -> URL {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("winex-archive-test-\(UUID().uuidString)")
        let source = root.appendingPathComponent("source")
        try fm.createDirectory(at: source.appendingPathComponent("dir/sub"), withIntermediateDirectories: true)
        try Data("hello\n".utf8).write(to: source.appendingPathComponent("a.txt"))
        try Data("world\n".utf8).write(to: source.appendingPathComponent("dir/b.txt"))
        try Data("x y\n".utf8).write(to: source.appendingPathComponent("dir/sub/c с пробелом.txt"))
        return source
    }

    static func make7z(_ name: String, from source: URL, password: String? = nil, encryptNames: Bool = false) async throws -> URL {
        let archive = source.deletingLastPathComponent().appendingPathComponent(name)
        let tool = try #require(sevenZip)
        let arguments = ["a", "-bd", "-sccUTF-8"] + (encryptNames ? ["-mhe=on"] : []) + (password == nil ? [] : ["-p" + (password ?? "")])
            + ["--", archive.path, "a.txt", "dir"]
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        process.currentDirectoryURL = source
        process.environment = ArchiveEngine.sevenZipEnvironment
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return archive
    }

    @Test(.enabled(if: sevenZip != nil)) func listsAndExtracts7z() async throws {
        let source = try Self.makeSource()
        defer { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
        let archive = try await Self.make7z("plain.7z", from: source)

        let index = try await Self.engine.index(archive)
        #expect(index.items(in: "").map(\.path) == ["a.txt", "dir"])
        #expect(index.items(in: "dir/sub").map(\.name) == ["c с пробелом.txt"])
        #expect(index.entry(at: "a.txt")?.size == 6)
        #expect(!index.hasEncryptedEntries)

        // One file, with progress
        let out = source.deletingLastPathComponent().appendingPathComponent("out")
        let seen = ProgressLog()
        let urls = try await Self.engine.extract(archive, paths: ["dir/sub/c с пробелом.txt"], to: out) { seen.add($0) }
        #expect(urls == [out.appendingPathComponent("dir/sub/c с пробелом.txt")])
        #expect(try String(contentsOf: urls[0], encoding: .utf8) == "x y\n")
        #expect(seen.last == ArchiveExtractionProgress(done: 1, total: 1, item: "dir/sub/c с пробелом.txt"))
        // Another one next to it: merged with what's there, no staging folder left
        try await Self.engine.extract(archive, paths: ["dir/b.txt"], to: out)
        let fm = FileManager.default
        #expect(fm.fileExists(atPath: out.appendingPathComponent("dir/b.txt").path))
        #expect(fm.fileExists(atPath: out.appendingPathComponent("dir/sub/c с пробелом.txt").path))
        #expect(try fm.contentsOfDirectory(atPath: out.path) == ["dir"])

        // The whole archive
        let all = source.deletingLastPathComponent().appendingPathComponent("all")
        let top = try await Self.engine.extract(archive, to: all)
        #expect(Set(top.map(\.lastPathComponent)) == ["a.txt", "dir"])
        #expect(try String(contentsOf: all.appendingPathComponent("a.txt"), encoding: .utf8) == "hello\n")

        // Something not in it
        await #expect(throws: ArchiveError.self) { try await Self.engine.extract(archive, paths: ["nope.txt"], to: all) }
    }

    @Test(.enabled(if: sevenZip != nil)) func passwords() async throws {
        let source = try Self.makeSource()
        defer { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
        let password = "секрет 1"
        let files = try await Self.make7z("files.7z", from: source, password: password)
        let names = try await Self.make7z("names.7z", from: source, password: password, encryptNames: true)
        let out = source.deletingLastPathComponent().appendingPathComponent("out")
        let fm = FileManager.default

        // Encrypted files: listed without the password, extracted with it
        let index = try await Self.engine.index(files)
        #expect(index.entry(at: "a.txt")?.isEncrypted == true)
        await #expect(throws: ArchiveError.needsPassword) { try await Self.engine.extract(files, paths: ["a.txt"], to: out) }
        await #expect(throws: ArchiveError.wrongPassword) { try await Self.engine.extract(files, paths: ["a.txt"], to: out, password: "нет") }
        // (A wrong password leaves nothing behind)
        #expect(((try? fm.contentsOfDirectory(atPath: out.path)) ?? []).isEmpty)
        try await Self.engine.extract(files, paths: ["a.txt"], to: out, password: password)
        #expect(try String(contentsOf: out.appendingPathComponent("a.txt"), encoding: .utf8) == "hello\n")

        // Encrypted names: even the listing needs it
        await #expect(throws: ArchiveError.needsPassword) { try await Self.engine.list(names) }
        await #expect(throws: ArchiveError.wrongPassword) { try await Self.engine.list(names, password: "нет") }
        let listed = try await Self.engine.index(names, password: password)
        #expect(listed.items(in: "").map(\.path) == ["a.txt", "dir"])
        try await Self.engine.extract(names, paths: ["dir"], to: out, password: password)
        #expect(try String(contentsOf: out.appendingPathComponent("dir/b.txt"), encoding: .utf8) == "world\n")
    }

    @Test(.enabled(if: sevenZip != nil)) func damagedArchive() async throws {
        let source = try Self.makeSource()
        defer { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
        let broken = source.deletingLastPathComponent().appendingPathComponent("broken.7z")
        try Data("not an archive".utf8).write(to: broken)
        do {
            _ = try await Self.engine.list(broken)
            Issue.record("a broken archive was listed")
        } catch let error as ArchiveError {
            guard case .unsupportedOrDamaged = error else {
                Issue.record("expected unsupportedOrDamaged, got \(error)")
                return
            }
        }
    }

    @Test func tarGzWithBsdtar() async throws {
        let source = try Self.makeSource()
        let root = source.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = root.appendingPathComponent("Архив.tar.gz")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/bsdtar")
        process.arguments = ["-czf", archive.path, "-C", source.path, "."]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)

        // (No 7zz needed for tar)
        let engine = ArchiveEngine(sevenZip: nil)
        let index = try await engine.index(archive)
        #expect(index.items(in: "").map(\.path) == ["a.txt", "dir"])
        #expect(index.items(in: "dir/sub").map(\.name) == ["c с пробелом.txt"])
        #expect(index.entry(at: "dir/b.txt")?.size == 6)

        let out = root.appendingPathComponent("out")
        let seen = ProgressLog()
        try await engine.extract(archive, paths: ["dir/sub"], to: out) { seen.add($0) }
        #expect(try String(contentsOf: out.appendingPathComponent("dir/sub/c с пробелом.txt"), encoding: .utf8) == "x y\n")
        #expect(!FileManager.default.fileExists(atPath: out.appendingPathComponent("a.txt").path))
        #expect(seen.last?.done == 1 && seen.last?.total == 1)
        try await engine.extract(archive, paths: ["a.txt"], to: out)
        #expect(try String(contentsOf: out.appendingPathComponent("a.txt"), encoding: .utf8) == "hello\n")

        // A ZIP needs 7zz to be listed: said so
        await #expect(throws: ArchiveError.toolMissing("7zz")) { try await engine.list(root.appendingPathComponent("x.zip")) }
    }

    @Test(.enabled(if: sevenZip != nil)) func zipWholeWithDittoAndEntriesWith7zz() async throws {
        let source = try Self.makeSource()
        let root = source.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = root.appendingPathComponent("a.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", source.path, archive.path]
        try process.run()
        process.waitUntilExit()

        let index = try await Self.engine.index(archive)
        #expect(index.items(in: "").map(\.path) == ["source"])
        let out = root.appendingPathComponent("out")
        let top = try await Self.engine.extract(archive, to: out)
        #expect(top.map(\.lastPathComponent) == ["source"])
        #expect(try String(contentsOf: out.appendingPathComponent("source/dir/b.txt"), encoding: .utf8) == "world\n")
        let one = root.appendingPathComponent("one")
        try await Self.engine.extract(archive, paths: ["source/a.txt"], to: one)
        #expect(try FileManager.default.contentsOfDirectory(atPath: one.appendingPathComponent("source").path) == ["a.txt"])
    }

    @Test(.enabled(if: sevenZip != nil)) func cancellingLeavesNothing() async throws {
        let source = try Self.makeSource()
        let root = source.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try await Self.make7z("c.7z", from: source)
        let out = root.appendingPathComponent("out")
        let task = Task { try await Self.engine.extract(archive, to: out) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(((try? FileManager.default.contentsOfDirectory(atPath: out.path)) ?? []).isEmpty)
    }

    @Test func bsdtarPatterns() {
        #expect(ArchiveEngine.bsdtarPattern("a*b?[c]\\d") == #"a\*b\?\[c]\\d"#)
    }

    @Test func mergesFolders() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("winex-merge-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root.appendingPathComponent("new/dir"), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("old/dir"), withIntermediateDirectories: true)
        try Data("new".utf8).write(to: root.appendingPathComponent("new/dir/same.txt"))
        try Data("old".utf8).write(to: root.appendingPathComponent("old/dir/same.txt"))
        try Data("kept".utf8).write(to: root.appendingPathComponent("old/dir/other.txt"))
        try ArchiveEngine.merge(root.appendingPathComponent("new/dir"), into: root.appendingPathComponent("old/dir"))
        #expect(try String(contentsOf: root.appendingPathComponent("old/dir/same.txt"), encoding: .utf8) == "new")
        #expect(try String(contentsOf: root.appendingPathComponent("old/dir/other.txt"), encoding: .utf8) == "kept")
    }

    @Test func cacheFolders() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("winex-cache-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let archive = root.appendingPathComponent("a.zip")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("one".utf8).write(to: archive)
        let cache = root.appendingPathComponent("Caches/Archives")
        let first = try ArchiveCache.folder(for: archive, in: cache)
        #expect(first.deletingLastPathComponent().path == cache.path && fm.fileExists(atPath: first.path))
        #expect(try ArchiveCache.folder(for: archive, in: cache) == first)
        // A changed archive gets another folder
        try Data("changed".utf8).write(to: archive)
        #expect(try ArchiveCache.folder(for: archive, in: cache) != first)
        ArchiveCache.removeAll(in: cache)
        #expect(!fm.fileExists(atPath: cache.path))
        #expect(ArchiveCache.root.path.hasSuffix("Library/Caches/WinEx/Archives"))
    }
}

/// Progress reports collected from the tools' threads.
private final class ProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var reports: [ArchiveExtractionProgress] = []

    func add(_ report: ArchiveExtractionProgress) { lock.withLock { reports.append(report) } }

    var last: ArchiveExtractionProgress? { lock.withLock { reports.last } }
}

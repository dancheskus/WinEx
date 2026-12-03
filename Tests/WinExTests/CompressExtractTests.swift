import AppKit
import Foundation
import Testing
@testable import WinEx

/// «Сжать в ▸» and «Распаковать (в…)»: names, the tools and their arguments, and real round trips
/// in a temporary folder (7zz from Resources/7zz or build/, as in ArchiveEngineTests).
struct CompressExtractTests {
    static let sevenZip = ArchiveEngineTests.sevenZip
    static let engine = ArchiveEngineTests.engine

    // MARK: Names

    @Test func archiveNames() {
        #expect(CompressionFormat.archiveName(for: ["Фото"], format: .zip) == "Фото.zip")
        #expect(CompressionFormat.archiveName(for: ["a.txt"], format: .sevenZip) == "a.txt.7z")
        #expect(CompressionFormat.archiveName(for: ["a", "b"], format: .tar) == L("Архив") + ".tar")
        #expect(CompressionFormat.archiveName(for: ["a", "b"], format: .tarGzip) == L("Архив") + ".tar.gz")
    }

    @Test func takenArchiveNamesGetANumberBeforeTheWholeExtension() throws {
        let folder = try Self.tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = CompressionFormat.archiveURL(for: ["a", "b"], format: .tarGzip, in: folder)
        #expect(first.lastPathComponent == L("Архив") + ".tar.gz")
        try Data().write(to: first)
        #expect(CompressionFormat.archiveURL(for: ["a", "b"], format: .tarGzip, in: folder).lastPathComponent == L("Архив") + " (2).tar.gz")
        try Data().write(to: folder.appendingPathComponent("x.7z"))
        #expect(CompressionFormat.archiveURL(for: ["x"], format: .sevenZip, in: folder).lastPathComponent == "x (2).7z")
    }

    @MainActor
    @Test func theMenuItemTellsTheFormat() {
        let menu = CompressionFormat.menu(target: nil)
        #expect(menu.items.map(\.title) == ["ZIP", "7z", "TAR", "TAR.GZ"])
        #expect(menu.items.allSatisfy { $0.action == #selector(FileMenuActions.compress(_:)) })
        #expect(menu.items.map { CompressionFormat.chosen(by: $0) } == CompressionFormat.allCases)
        // The command bar's button and anything else: ZIP
        #expect(CompressionFormat.chosen(by: nil) == .zip)
        #expect(CompressionFormat.chosen(by: NSMenuItem(title: "x", action: nil, keyEquivalent: "")) == .zip)
        #expect(CompressionFormat.chosen(by: NSButton()) == .zip)
    }

    // MARK: Tools and arguments

    @Test func toolsAndArgumentsPerFormat() throws {
        let folder = URL(fileURLWithPath: "/tmp/f")
        let a = folder.appendingPathComponent("a.txt"), b = folder.appendingPathComponent("@b")
        let sevenZip = URL(fileURLWithPath: "/x/7zz")

        let zipOne = try #require(CompressionJob(items: [a], into: folder.appendingPathComponent("a.txt.zip"), format: .zip, sevenZip: nil))
        #expect(zipOne.tool.path == "/usr/bin/ditto")
        #expect(zipOne.arguments == ["-V", "-c", "-k", "--sequesterRsrc", a.path, "/tmp/f/a.txt.zip"])

        let zipMany = try #require(CompressionJob(items: [a, b], into: folder.appendingPathComponent("A.zip"), format: .zip, sevenZip: nil))
        #expect(zipMany.tool.path == "/usr/bin/zip")
        #expect(zipMany.arguments == ["-r", "-y", "/tmp/f/A.zip", "a.txt", "@b"])

        // 7z needs 7zz
        #expect(CompressionJob(items: [a], into: folder.appendingPathComponent("a.7z"), format: .sevenZip, sevenZip: nil) == nil)
        let seven = try #require(CompressionJob(items: [a, b], into: folder.appendingPathComponent("A.7z"), format: .sevenZip, sevenZip: sevenZip))
        #expect(seven.tool == sevenZip)
        #expect(seven.arguments == ["a", "-t7z", "-bd", "-bb1", "-y", "-snl", "-sccUTF-8", "--", "/tmp/f/A.7z", "a.txt", "@b"])
        #expect(seven.marker == "+ ")
        #expect(seven.environment == ArchiveEngine.sevenZipEnvironment)

        // bsdtar: "@name" would be an archive to read from
        let tar = try #require(CompressionJob(items: [a, b], into: folder.appendingPathComponent("A.tar"), format: .tar, sevenZip: nil))
        #expect(tar.tool.path == "/usr/bin/bsdtar")
        #expect(tar.arguments == ["-cvf", "/tmp/f/A.tar", "--", "a.txt", "./@b"])
        #expect(tar.marker == "a ")
        let tgz = try #require(CompressionJob(items: [a], into: folder.appendingPathComponent("a.txt.tar.gz"), format: .tarGzip, sevenZip: nil))
        #expect(tgz.arguments == ["-czvf", "/tmp/f/a.txt.tar.gz", "--", "a.txt"])
    }

    @Test func whatCanBeExtracted() throws {
        for name in ["a.zip", "a.7z", "a.rar", "a.tar", "a.tgz", "a.tar.bz2", "a.txz", "log.gz", "a.bz2", "a.xz"] {
            #expect(FileCommands.canExtract(URL(fileURLWithPath: "/tmp/nothing-here/" + name)), "\(name)")
        }
        for name in ["a.docx", "a.ipa", "a.txt", "a.dmg", "a.iso"] {
            #expect(!FileCommands.canExtract(URL(fileURLWithPath: "/tmp/nothing-here/" + name)), "\(name)")
        }
        // A folder named like an archive isn't one
        let folder = try Self.tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = folder.appendingPathComponent("folder.zip")
        try FileManager.default.createDirectory(at: fake, withIntermediateDirectories: false)
        #expect(!FileCommands.canExtract(fake))
    }

    @MainActor
    @Test func theContextMenuOffersCompressToAndExtractTo() throws {
        func menu(for name: String) -> NSMenu {
            let menu = NSMenu()
            FileContextMenu.addItems(to: menu, for: [URL(fileURLWithPath: "/tmp/nothing-here/" + name)], target: CompressMenuActions(),
                                     folderTabs: false, customizableFolder: false)
            return menu
        }
        let archive = menu(for: "a.7z")
        let compress = try #require(archive.items.first { $0.submenu?.items.first?.action == #selector(FileMenuActions.compress(_:)) })
        #expect(compress.title.hasSuffix(L("Сжать в")))
        #expect(compress.submenu?.items.count == 4)
        #expect(archive.items.contains { $0.action == #selector(FileMenuActions.extractArchive(_:)) })
        #expect(archive.items.contains { $0.action == #selector(FileMenuActions.extractArchiveTo(_:)) })
        let text = menu(for: "a.txt")
        #expect(text.items.contains { $0.submenu?.items.first?.action == #selector(FileMenuActions.compress(_:)) })
        #expect(!text.items.contains { $0.action == #selector(FileMenuActions.extractArchive(_:)) || $0.action == #selector(FileMenuActions.extractArchiveTo(_:)) })
    }

    @MainActor
    @Test func extractToTheArchivesFolderNamesItAndStaysNarrow() throws {
        func menu(for names: [String]) -> NSMenu {
            let menu = NSMenu()
            FileContextMenu.addItems(to: menu, for: names.map { URL(fileURLWithPath: "/tmp/nothing-here/" + $0) }, target: CompressMenuActions(),
                                     folderTabs: false, customizableFolder: false)
            return menu
        }
        let action = #selector(FileMenuActions.extractArchiveIntoFolder(_:))
        let short = try #require(menu(for: ["Фото.tar.gz"]).items.first { $0.action == action })
        // (Titles carry MenuStyle's icon padding in front)
        #expect(short.title.hasSuffix(L("Распаковать в «%@»", "Фото")))
        #expect(short.toolTip == nil)

        // A long name is cut in the middle; the full one is the tooltip
        let name = "Очень длинное название архива с отчётами за ноябрь 2026 года финал"
        let long = try #require(menu(for: [name + ".zip"]).items.first { $0.action == action })
        let shown = try #require(long.title.components(separatedBy: "«").last?.dropLast())
        #expect(shown.count <= FileCommands.extractTitleNameLimit)  // (spaces at the cut are dropped)
        #expect(shown.hasPrefix("Очень") && shown.contains("…") && shown.hasSuffix("финал"))
        #expect(long.toolTip == name)

        // Several archives: each into its own folder; no archive: no item
        #expect(menu(for: ["a.zip", "b.7z"]).items.first { $0.action == action }?.title.hasSuffix(L("Распаковать каждый в свою папку")) == true)
        #expect(!menu(for: ["a.txt"]).items.contains { $0.action == action })
    }

    @Test func middleTruncationKeepsShortTextsAndTheLimit() {
        #expect(FileCommands.middleTruncated("Фото", to: 24) == "Фото")
        let cut = FileCommands.middleTruncated(String(repeating: "а", count: 40), to: 24)
        #expect(cut.count == 24)
        #expect(cut.contains("…"))
    }

    // MARK: Placing what was extracted

    @Test func extractingIntoItsOwnFolderWrapsEvenASingleItem() throws {
        let fm = FileManager.default
        let folder = try Self.tempFolder()
        defer { try? fm.removeItem(at: folder) }
        let staging = folder.appendingPathComponent("staging")
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        try fm.createDirectory(at: folder.appendingPathComponent("Отчёт"), withIntermediateDirectories: false)
        try Data("x".utf8).write(to: staging.appendingPathComponent("a.txt"))
        let result = try FileCommands.placeExtracted([staging.appendingPathComponent("a.txt")], archiveName: "Отчёт.zip", in: folder, ownFolder: true)
        #expect(result.lastPathComponent == "Отчёт (2)")
        #expect(try fm.contentsOfDirectory(atPath: result.path) == ["a.txt"])
    }

    @Test func oneItemKeepsItsNameSeveralGoIntoAFolderNamedAfterTheArchive() throws {
        let fm = FileManager.default
        let folder = try Self.tempFolder()
        defer { try? fm.removeItem(at: folder) }
        let staging = folder.appendingPathComponent("staging")
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)

        // One item; its name taken → " (2)"
        try Data("old".utf8).write(to: folder.appendingPathComponent("a.txt"))
        try Data("new".utf8).write(to: staging.appendingPathComponent("a.txt"))
        let one = try FileCommands.placeExtracted([staging.appendingPathComponent("a.txt")], archiveName: "a.txt.gz", in: folder)
        #expect(one.lastPathComponent == "a (2).txt")
        #expect(try String(contentsOf: one, encoding: .utf8) == "new")

        // Several: a folder named after the archive without "tar.gz"
        let items = ["x", "y"].map { staging.appendingPathComponent($0) }
        for item in items { try Data(item.lastPathComponent.utf8).write(to: item) }
        let several = try FileCommands.placeExtracted(items, archiveName: "Фото.tar.gz", in: folder)
        #expect(several.lastPathComponent == "Фото")
        #expect(Set(try fm.contentsOfDirectory(atPath: several.path)) == ["x", "y"])

        // None (an empty archive): an empty folder
        let none = try FileCommands.placeExtracted([], archiveName: "Пусто.7z", in: folder)
        #expect(none.lastPathComponent == "Пусто")
        #expect(try fm.contentsOfDirectory(atPath: none.path).isEmpty)
    }

    // MARK: Round trips

    @Test func tarAndTarGzRoundTrip() async throws {
        for format in [CompressionFormat.tar, .tarGzip] {
            try await Self.roundTrip(format)
        }
    }

    @Test(.enabled(if: sevenZip != nil)) func zipAnd7zRoundTrip() async throws {
        for format in [CompressionFormat.zip, .sevenZip] {
            try await Self.roundTrip(format)
        }
    }

    @Test(.enabled(if: sevenZip != nil)) func oneFolderCompressedAndExtractedKeepsItsName() async throws {
        for format in CompressionFormat.allCases {
            let source = try ArchiveEngineTests.makeSource()
            let root = source.deletingLastPathComponent()
            defer { try? FileManager.default.removeItem(at: root) }
            let dir = source.appendingPathComponent("dir")
            let archive = CompressionFormat.archiveURL(for: ["dir"], format: format, in: source)
            #expect(archive.lastPathComponent == "dir." + format.fileExtension)
            try Self.run(try #require(CompressionJob(items: [dir], into: archive, format: format, sevenZip: Self.sevenZip)), in: source)
            let out = root.appendingPathComponent("out-\(format.rawValue)")
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: false)
            let result = try await FileCommands.extractPlacing(archive, format: try #require(ArchiveFormat.detect(archive)), into: out,
                                                               password: nil, engine: Self.engine)
            #expect(result.lastPathComponent == "dir", "\(format)")
            #expect(try String(contentsOf: result.appendingPathComponent("b.txt"), encoding: .utf8) == "world\n", "\(format)")
            #expect(try FileManager.default.contentsOfDirectory(atPath: out.path) == ["dir"], "\(format)")
        }
    }

    @Test func tarBzip2AndXzExtract() async throws {
        for (flag, name) in [("-cjf", "s.tbz2"), ("-cJf", "s.tar.xz")] {
            let source = try ArchiveEngineTests.makeSource()
            let root = source.deletingLastPathComponent()
            defer { try? FileManager.default.removeItem(at: root) }
            let archive = root.appendingPathComponent(name)
            #expect(Self.shell("/usr/bin/bsdtar", [flag, archive.path, "a.txt", "dir"], in: source) == 0)
            let result = try await FileCommands.extractPlacing(archive, format: try #require(ArchiveFormat.detect(archive)), into: root,
                                                               password: nil, engine: Self.engine)
            #expect(result.lastPathComponent == "s", "\(name)")
            #expect(try String(contentsOf: result.appendingPathComponent("dir/sub/c с пробелом.txt"), encoding: .utf8) == "x y\n")
        }
    }

    @Test(.enabled(if: sevenZip != nil)) func singleGzipExtractsItsFile() async throws {
        let source = try ArchiveEngineTests.makeSource()
        let root = source.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(Self.shell("/usr/bin/gzip", ["-k", "a.txt"], in: source) == 0)
        let archive = root.appendingPathComponent("a.txt.gz")
        try FileManager.default.moveItem(at: source.appendingPathComponent("a.txt.gz"), to: archive)
        let result = try await FileCommands.extractPlacing(archive, format: .gzip, into: root, password: nil, engine: Self.engine)
        #expect(result.lastPathComponent == "a.txt")
        #expect(try String(contentsOf: result, encoding: .utf8) == "hello\n")
    }

    @Test(.enabled(if: sevenZip != nil)) func encryptedArchivesNeedTheRightPasswordAndLeaveNothingBehind() async throws {
        let fm = FileManager.default
        for encryptNames in [false, true] {
            let source = try ArchiveEngineTests.makeSource()
            let root = source.deletingLastPathComponent()
            defer { try? fm.removeItem(at: root) }
            let archive = try await ArchiveEngineTests.make7z("secret.7z", from: source, password: "пароль", encryptNames: encryptNames)
            let out = root.appendingPathComponent("out")
            try fm.createDirectory(at: out, withIntermediateDirectories: false)
            await #expect(throws: ArchiveError.needsPassword) {
                try await FileCommands.extractPlacing(archive, format: .sevenZip, into: out, password: nil, engine: Self.engine)
            }
            await #expect(throws: ArchiveError.wrongPassword) {
                try await FileCommands.extractPlacing(archive, format: .sevenZip, into: out, password: "нет", engine: Self.engine)
            }
            #expect(try fm.contentsOfDirectory(atPath: out.path).isEmpty)
            let result = try await FileCommands.extractPlacing(archive, format: .sevenZip, into: out, password: "пароль", engine: Self.engine)
            #expect(result.lastPathComponent == "secret")
            #expect(try String(contentsOf: result.appendingPathComponent("a.txt"), encoding: .utf8) == "hello\n")
            #expect(try fm.contentsOfDirectory(atPath: out.path) == ["secret"])
        }
    }

    @Test(.enabled(if: sevenZip != nil)) func encryptedZipAsksAndExtractsWith7zz() async throws {
        let source = try ArchiveEngineTests.makeSource()
        let root = source.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = root.appendingPathComponent("secret.zip")
        #expect(Self.shell(try #require(Self.sevenZip).path, ["a", "-tzip", "-bd", "-psecret", "--", archive.path, "a.txt"], in: source) == 0)
        await #expect(throws: ArchiveError.needsPassword) {
            try await FileCommands.extractPlacing(archive, format: .zip, into: root, password: nil, engine: Self.engine)
        }
        let result = try await FileCommands.extractPlacing(archive, format: .zip, into: root, password: "secret", engine: Self.engine)
        #expect(result.lastPathComponent == "a.txt")
        #expect(try String(contentsOf: result, encoding: .utf8) == "hello\n")
    }

    // MARK: The password question

    @MainActor
    @Test func passwordsAreAskedUntilRightOrCancelled() async throws {
        var asked: [Bool] = []
        var answers = ["нет", "да"]
        let outcome = try await ArchivePassword.retrying(nil, ask: { wrong in
            asked.append(wrong)
            return answers.isEmpty ? nil : answers.removeFirst()
        }) { password -> String in
            switch password {
            case nil: throw ArchiveError.needsPassword
            case "да": return "открыт"
            default: throw ArchiveError.wrongPassword
            }
        }
        #expect(asked == [false, true])
        #expect(outcome?.value == "открыт")
        #expect(outcome?.password == "да")

        // A password given up front isn't asked for
        asked = []
        let given = try await ArchivePassword.retrying("да", ask: { _ in asked.append(true); return nil }) { $0 ?? "" }
        #expect(asked.isEmpty && given?.password == "да")

        // Cancelled: nil, nothing more run
        var runs = 0
        let cancelled = try await ArchivePassword.retrying(nil, ask: { _ in nil }) { _ -> Int in
            runs += 1
            throw ArchiveError.needsPassword
        }
        #expect(cancelled == nil && runs == 1)

        // Other errors go through
        await #expect(throws: ArchiveError.unsupportedOrDamaged("x")) {
            _ = try await ArchivePassword.retrying(nil, ask: { _ in "p" }) { _ -> Int in throw ArchiveError.unsupportedOrDamaged("x") }
        }
    }

    // MARK: Helpers

    /// Compresses `source`'s a.txt and dir to `format`, lists the archive, extracts it elsewhere.
    static func roundTrip(_ format: CompressionFormat) async throws {
        let fm = FileManager.default
        let source = try ArchiveEngineTests.makeSource()
        let root = source.deletingLastPathComponent()
        defer { try? fm.removeItem(at: root) }
        let items = ["a.txt", "dir"].map { source.appendingPathComponent($0) }
        let archive = CompressionFormat.archiveURL(for: items.map(\.lastPathComponent), format: format, in: root)
        let job = try #require(CompressionJob(items: items, into: archive, format: format, sevenZip: sevenZip))
        try run(job, in: source)
        let detected = try #require(ArchiveFormat.detect(archive))

        let index = try await engine.index(archive, format: detected)
        #expect(Set(index.items(in: "").map(\.name)) == ["a.txt", "dir"], "\(format)")
        #expect(Set(index.items(in: "dir/sub").map(\.name)) == ["c с пробелом.txt"], "\(format)")
        #expect(index.entry(at: "dir/b.txt")?.size == 6, "\(format)")

        let out = root.appendingPathComponent("out")
        try fm.createDirectory(at: out, withIntermediateDirectories: false)
        let result = try await FileCommands.extractPlacing(archive, format: detected, into: out, password: nil, engine: engine)
        // Several items: a folder named after the archive ("Архив")
        #expect(result.lastPathComponent == L("Архив"), "\(format)")
        #expect(try String(contentsOf: result.appendingPathComponent("dir/sub/c с пробелом.txt"), encoding: .utf8) == "x y\n", "\(format)")
        #expect(try fm.contentsOfDirectory(atPath: out.path) == [L("Архив")], "\(format)")
    }

    static func run(_ job: CompressionJob, in folder: URL) throws {
        let process = Process()
        process.executableURL = job.tool
        process.arguments = job.arguments
        process.currentDirectoryURL = folder
        process.environment = ProcessInfo.processInfo.environment.merging(job.environment) { _, new in new }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0, "\(job.tool.lastPathComponent) \(job.arguments)")
    }

    static func shell(_ tool: String, _ arguments: [String], in folder: URL) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }

    static func tempFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("winex-compress-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}

@MainActor
private final class CompressMenuActions: NSObject, FileMenuActions {
    func openSelected(_ sender: Any?) {}
    func quickLook(_ sender: Any?) {}
    func cut(_ sender: Any?) {}
    func copy(_ sender: Any?) {}
    func copyPath(_ sender: Any?) {}
    func renameSelected(_ sender: Any?) {}
    func moveToTrash(_ sender: Any?) {}
    func share(_ sender: Any?) {}
    func toggleTag(_ sender: NSMenuItem) {}
    func customizeFolder(_ sender: Any?) {}
    func assignTags(_ sender: Any?) {}
    func showProperties(_ sender: Any?) {}
    func duplicate(_ sender: Any?) {}
    func compress(_ sender: Any?) {}
    func extractArchive(_ sender: Any?) {}
    func extractArchiveTo(_ sender: Any?) {}
    func extractArchiveIntoFolder(_ sender: Any?) {}
    func makeAlias(_ sender: Any?) {}
    func showOriginal(_ sender: Any?) {}
    func showPackageContents(_ sender: Any?) {}
}

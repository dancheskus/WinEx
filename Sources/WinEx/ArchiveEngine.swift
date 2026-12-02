import CryptoKit
import Foundation

/// How far an extraction got: files done of `total` (from the listing), the last one's path.
struct ArchiveExtractionProgress: Sendable, Equatable {
    var done: Int
    var total: Int
    var item: String
}

/// Lists and extracts archives with 7-Zip (inside WinEx), bsdtar and ditto, off the main thread.
/// Passwords are passed to 7-Zip on its input (never in its arguments, which other programs can
/// see) and are kept by the caller, in memory only.
struct ArchiveEngine: Sendable {
    /// 7zz; nil when WinEx runs without its helpers (`swift run`): 7z/RAR/ZIP then fail with
    /// `ArchiveError.toolMissing`.
    var sevenZip: URL?
    var bsdtar = URL(fileURLWithPath: "/usr/bin/bsdtar")
    var ditto = URL(fileURLWithPath: "/usr/bin/ditto")

    static let shared = ArchiveEngine(sevenZip: bundledSevenZip)

    /// WinEx.app/Contents/Helpers/7zz (put there by build.sh).
    static var bundledSevenZip: URL? {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/7zz")
        return FileManager.default.isExecutableFile(atPath: helper.path) ? helper : nil
    }

    // MARK: Listing

    /// Everything in the archive (as the tool lists it; `ArchiveIndex` makes folders of it).
    /// Throws `ArchiveError.needsPassword` / `.wrongPassword` when the names themselves are
    /// encrypted (RAR5 and 7z with encrypted headers); otherwise encrypted files are listed with
    /// `isEncrypted` and the password is needed only to extract them.
    func list(_ archive: URL, format: ArchiveFormat? = nil, password: String? = nil) async throws -> [ArchiveEntry] {
        guard let format = format ?? ArchiveFormat.detect(archive) else { throw ArchiveError.unsupportedOrDamaged("") }
        switch format.listingTool {
        case .bsdtar:
            let run = try await Self.run(bsdtar, ["-tvf", archive.path], environment: ["LC_ALL": "C"])
            guard run.status == 0 else { throw ArchiveError.fromBsdtar(output: run.errors) }
            return ArchiveListing.parseBsdtar(run.output)
        case .sevenZip, .ditto:
            let tool = try sevenZipTool()
            let run = try await Self.run(tool, ["l", "-slt", "-sccUTF-8"] + Self.passwordArguments(password) + ["--", archive.path],
                                         input: Self.passwordInput(password), environment: Self.sevenZipEnvironment)
            // (Errors, "Wrong password?" among them, exit with 2; warnings with 1)
            guard run.status == 0 || run.status == 1 else {
                throw ArchiveError.fromSevenZip(output: run.all, passwordGiven: password != nil)
            }
            return ArchiveListing.parseSevenZip(run.output)
        }
    }

    /// The listing as folders.
    func index(_ archive: URL, format: ArchiveFormat? = nil, password: String? = nil) async throws -> ArchiveIndex {
        ArchiveIndex(try await list(archive, format: format, password: password))
    }

    // MARK: Extracting

    /// Extracts `paths` (inner paths: files or whole folders; empty = the whole archive) into
    /// `destination`, where each lands at its path inside the archive ("dir/a.txt" →
    /// destination/dir/a.txt), merged with what's there (same names replaced). Works in a hidden
    /// folder inside `destination` first, so a failure or cancelling (the task's) leaves nothing
    /// behind. Returns where the requested items are (for the whole archive: its top-level items;
    /// macOS's "__MACOSX" leftovers are dropped).
    @discardableResult
    func extract(_ archive: URL, format: ArchiveFormat? = nil, paths: [String] = [], to destination: URL, password: String? = nil,
                 progress: (@Sendable (ArchiveExtractionProgress) -> Void)? = nil) async throws -> [URL] {
        guard let format = format ?? ArchiveFormat.detect(archive) else { throw ArchiveError.unsupportedOrDamaged("") }
        let whole = paths.isEmpty
        // The listing first: what to count for progress, and whether a password is missing
        var total = 0
        var encrypted = false
        if !format.isSingleFile {
            let index = try await index(archive, format: format, password: password)
            let files = whole ? index.files(under: "") : paths.flatMap { index.files(under: $0) }
            guard whole || paths.allSatisfy({ index.entry(at: $0) != nil }) else {
                throw ArchiveError.failed(L("В архиве нет «%@»", paths.first { index.entry(at: $0) == nil } ?? ""))
            }
            total = files.count
            encrypted = files.contains { $0.isEncrypted }
            if encrypted && password == nil { throw ArchiveError.needsPassword }
        } else {
            total = 1
        }
        try Task.checkCancellation()

        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let staging = destination.appendingPathComponent(".winex-extract-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }

        let tool = format.extractionTool(whole: whole, encrypted: encrypted)
        let counter = ProgressCounter(total: total, report: progress)
        let onLine: @Sendable (String) -> Void = { line in
            if let item = ArchiveListing.progressItem(line, tool: tool) { counter.add(item) }
        }
        switch tool {
        case .sevenZip:
            let run = try await Self.run(try sevenZipTool(),
                                         ["x", "-bd", "-bb1", "-y", "-sccUTF-8", "-spd", "-o" + staging.path]
                                            + Self.passwordArguments(password) + ["--", archive.path] + paths,
                                         input: Self.passwordInput(password), environment: Self.sevenZipEnvironment, onLine: onLine)
            guard run.status == 0 else { throw ArchiveError.fromSevenZip(output: run.all, passwordGiven: password != nil) }
        case .bsdtar:
            let run = try await Self.run(bsdtar, ["-xvf", archive.path, "-C", staging.path] + paths.map(Self.bsdtarPattern),
                                         environment: ["LC_ALL": "C"], onLine: onLine)
            guard run.status == 0 else { throw ArchiveError.fromBsdtar(output: run.errors) }
        case .ditto:
            let run = try await Self.run(ditto, ["-V", "-x", "-k", archive.path, staging.path], onLine: onLine)
            guard run.status == 0 else {
                let message = ArchiveError.errorLines(run.errors)
                throw message.contains("PKZip") || message.contains("signature") ? ArchiveError.unsupportedOrDamaged(message) : ArchiveError.failed(message)
            }
        }
        try Task.checkCancellation()

        let extracted = try fm.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent != "__MACOSX" }
        for item in extracted {
            try Self.merge(item, into: destination.appendingPathComponent(item.lastPathComponent))
        }
        if whole { return extracted.map { destination.appendingPathComponent($0.lastPathComponent) } }
        return paths.map { destination.appendingPathComponent($0) }
    }

    /// Moves `item` to `target`; a folder already there gets the item's contents (recursively),
    /// anything else there is replaced.
    static func merge(_ item: URL, into target: URL) throws {
        let fm = FileManager.default
        // (A link to a folder is a link here, not the folder)
        func type(_ url: URL) -> FileAttributeType? { (try? fm.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType }
        let targetType = type(target)
        if targetType == .typeDirectory && type(item) == .typeDirectory {
            for child in try fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil) {
                try merge(child, into: target.appendingPathComponent(child.lastPathComponent))
            }
            return
        }
        if targetType != nil { try fm.removeItem(at: target) }
        try fm.moveItem(at: item, to: target)
    }

    /// An inner path as a bsdtar pattern (its operands are wildcards).
    static func bsdtarPattern(_ path: String) -> String {
        var pattern = ""
        for character in path {
            if "\\*?[".contains(character) { pattern.append("\\") }
            pattern.append(character)
        }
        return pattern
    }

    // MARK: Running the tools

    private func sevenZipTool() throws -> URL {
        guard let sevenZip, FileManager.default.isExecutableFile(atPath: sevenZip.path) else { throw ArchiveError.toolMissing("7zz") }
        return sevenZip
    }

    /// Names and passwords in UTF-8 whatever the user's region is.
    static let sevenZipEnvironment = ["LC_ALL": "en_US.UTF-8", "LANG": "en_US.UTF-8"]

    /// No password: an empty one ("-p"), so 7zz never stops to ask; one: given on its input.
    static func passwordArguments(_ password: String?) -> [String] { password == nil ? ["-p"] : [] }

    static func passwordInput(_ password: String?) -> String? { password.map { $0 + "\n" } }

    struct ToolRun: Sendable {
        var status: Int32
        /// Standard output
        var output: String
        /// Standard error
        var errors: String
        var all: String { output + "\n" + errors }
    }

    /// Runs `tool` off the main thread; `onLine` gets each line of either output as it comes.
    /// Cancelling the calling task stops the tool and throws `CancellationError`.
    static func run(_ tool: URL, _ arguments: [String], input: String? = nil, environment: [String: String] = [:],
                    onLine: (@Sendable (String) -> Void)? = nil) async throws -> ToolRun {
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        if !environment.isEmpty {
            process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
        }
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        let inputPipe = input == nil ? nil : Pipe()
        process.standardInput = inputPipe ?? FileHandle.nullDevice
        let box = ProcessBox(process)
        let result: ToolRun = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                // The password goes into the pipe before the tool starts (the read end is still
                // ours then, so a tool that never reads it can't make the write fail)
                if let inputPipe, let input { try? inputPipe.fileHandleForWriting.write(contentsOf: Data(input.utf8)) }
                let outText = LineCollector(onLine: onLine)
                let errText = LineCollector(onLine: onLine)
                // Both outputs read to their end, and the tool gone (waitUntilExit would need a run loop)
                let group = DispatchGroup()
                group.enter()
                process.terminationHandler = { _ in group.leave() }
                do {
                    try process.run()
                } catch {
                    try? inputPipe?.fileHandleForWriting.close()
                    continuation.resume(throwing: ArchiveError.toolMissing(tool.lastPathComponent))
                    return
                }
                box.started()
                try? inputPipe?.fileHandleForWriting.close()
                for (pipe, collector) in [(output, outText), (errors, errText)] {
                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        let handle = pipe.fileHandleForReading
                        while true {
                            let chunk = handle.availableData
                            if chunk.isEmpty { break }
                            collector.add(chunk)
                        }
                        collector.finish()
                        group.leave()
                    }
                }
                group.notify(queue: .global(qos: .userInitiated)) {
                    continuation.resume(returning: ToolRun(status: process.terminationStatus, output: outText.text, errors: errText.text))
                }
            }
        } onCancel: {
            box.terminate()
        }
        if Task.isCancelled { throw CancellationError() }
        return result
    }
}

/// The running process, for stopping it from the cancellation handler (another thread).
private final class ProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private let process: Process
    private var running = false
    private var stopRequested = false

    init(_ process: Process) { self.process = process }

    func started() {
        let stop = lock.withLock { () -> Bool in
            running = true
            return stopRequested
        }
        if stop { process.terminate() }
    }

    func terminate() {
        let stop = lock.withLock { () -> Bool in
            stopRequested = true
            return running
        }
        if stop && process.isRunning { process.terminate() }
    }
}

/// One output of a tool: the whole text, and its lines as they come.
private final class LineCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private var pending = Data()
    private let onLine: (@Sendable (String) -> Void)?

    init(onLine: (@Sendable (String) -> Void)?) { self.onLine = onLine }

    func add(_ chunk: Data) {
        var lines: [String] = []
        lock.withLock {
            data.append(chunk)
            guard onLine != nil else { return }
            pending.append(chunk)
            while let newline = pending.firstIndex(of: 0x0A) {
                lines.append(String(decoding: pending[pending.startIndex..<newline], as: UTF8.self))
                pending = Data(pending[pending.index(after: newline)...])
            }
        }
        for line in lines { onLine?(line.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))) }
    }

    func finish() {
        let last: String? = lock.withLock {
            defer { pending = Data() }
            return pending.isEmpty ? nil : String(decoding: pending, as: UTF8.self)
        }
        if let last { onLine?(last) }
    }

    var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }
}

/// Counts extracted files for the progress callback (lines come from the tools' threads).
private final class ProgressCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var done = 0
    private let total: Int
    private let report: (@Sendable (ArchiveExtractionProgress) -> Void)?

    init(total: Int, report: (@Sendable (ArchiveExtractionProgress) -> Void)?) {
        self.total = total
        self.report = report
    }

    func add(_ item: String) {
        guard let report else { return }
        // Folders ("dir/") aren't counted: the total is of files
        guard !item.hasSuffix("/") else { return }
        let count = lock.withLock { () -> Int in
            done += 1
            return done
        }
        report(ArchiveExtractionProgress(done: min(count, max(total, count)), total: max(total, count), item: item))
    }
}

// MARK: - Cache

/// Where items opened from archives are extracted (spec: ~/Library/Caches/WinEx/Archives/<id>/),
/// one folder per archive and version; everything is removed when WinEx quits.
enum ArchiveCache {
    static var root: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches")
        return caches.appendingPathComponent("WinEx/Archives")
    }

    /// The archive's folder in the cache (created): named after its path, size and modification
    /// date, so a changed archive gets a fresh one.
    static func folder(for archive: URL, in root: URL = root) throws -> URL {
        let folder = root.appendingPathComponent(id(for: archive), isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func id(for archive: URL) -> String {
        // (Read from the disk each time: a URL keeps the resource values it read once)
        let attributes = try? FileManager.default.attributesOfItem(atPath: archive.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let modified = (attributes?[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
        let key = [archive.standardizedFileURL.path, String(size), String(modified)].joined(separator: "\n")
        return SHA256.hash(data: Data(key.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
    }

    /// Removes everything extracted (called when WinEx quits).
    static func removeAll(in root: URL = root) {
        try? FileManager.default.removeItem(at: root)
    }
}

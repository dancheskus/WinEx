import AppKit

/// Finder's everyday file commands: duplicate, compress / extract archives, aliases, package contents.
/// Shared by folder windows and the desktop; every result can be undone with ⌘Z.
@MainActor
enum FileCommands {
    // MARK: Duplicate

    /// A copy next to each item ("имя - копия"), with the usual progress window if it's big.
    static func duplicate(_ urls: [URL]) {
        for (folder, items) in Dictionary(grouping: urls, by: { $0.deletingLastPathComponent() }) {
            FileOperations.start(.copy, items, to: folder)
        }
    }

    // MARK: Compressing

    /// One item → "имя.7z", several → "Архив.7z" (like Finder's ZIP), next to them. The archive
    /// holds exactly what was selected (a single file isn't wrapped into its parent folder).
    static func compress(_ urls: [URL], as format: CompressionFormat = .zip) {
        guard let first = urls.first else { return }
        let folder = first.deletingLastPathComponent()
        let items = urls.filter { $0.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL }
        let archive = CompressionFormat.archiveURL(for: items.map(\.lastPathComponent), format: format, in: folder)
        guard let job = CompressionJob(items: items, into: archive, format: format, sevenZip: ArchiveEngine.shared.sevenZip) else {
            let alert = NSAlert()
            alert.messageText = L("Не удалось сжать в «%@»", archive.lastPathComponent)
            alert.informativeText = ArchiveError.toolMissing("7zz").localizedDescription
            alert.runModal()
            return
        }
        // Progress: the tools name every file they add
        var total = 0
        for item in items {
            total += FileOperation.size(of: item).files
            if item.hasDirectoryPath || (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { total += 1 }
        }
        let headline: [(text: String, link: URL?)] = [(L("Сжатие %@ %@ в «%@»", items.count, plural(items.count, L("элемента"), L("элементов"), L("элементов")), archive.lastPathComponent), nil)]
        run(job.tool.path, job.arguments, in: folder, environment: job.environment, headline: headline, total: total, marker: job.marker) { ok in
            if ok {
                FileUndo.recordCreate(archive)
            } else {
                try? FileManager.default.removeItem(at: archive)
            }
        }
    }

    // MARK: Extracting

    /// Whether «Распаковать» can handle the file: every archive WinEx knows (zip, 7z, rar, tar.*,
    /// a single .gz/.bz2/.xz); zip-based documents (.docx, .ipa…) and folders aren't.
    nonisolated static func canExtract(_ url: URL) -> Bool {
        guard ArchiveFormat.detect(url) != nil else { return false }
        return (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true
    }

    /// «Распаковать» for each archive among `urls` (the rest are left alone).
    static func extract(_ urls: [URL]) {
        urls.filter(canExtract).forEach { extract($0) }
    }

    /// «Распаковать в «Имя»» (7-Zip's "Extract to"): each archive among `urls` goes into a folder of
    /// its own named after it, next to it — even when it holds a single item.
    static func extractIntoOwnFolders(_ urls: [URL]) {
        urls.filter(canExtract).forEach { extract($0, ownFolder: true) }
    }

    /// The title of «Распаковать в «Имя»» for `urls` (nil when there is no archive among them) and,
    /// when the name had to be shortened, the full folder name for the tooltip. A long name is cut in
    /// the middle so it doesn't widen the menu; several archives get «Распаковать каждый в свою папку».
    nonisolated static func extractIntoOwnFolderTitle(for urls: [URL]) -> (title: String, toolTip: String?)? {
        let archives = urls.filter(canExtract)
        guard let only = archives.first else { return nil }
        guard archives.count == 1 else { return (L("Распаковать каждый в свою папку"), nil) }
        let name = ArchiveFormat.baseName(of: only.lastPathComponent)
        let short = middleTruncated(name, to: extractTitleNameLimit)
        return (L("Распаковать в «%@»", short), short == name ? nil : name)
    }

    /// The File menu's «Распаковать в «Имя»»: names the selected archive's folder; disabled (generic
    /// title) without an archive.
    static func validateExtractIntoFolder(_ item: NSMenuItem, for urls: [URL]) -> Bool {
        let title = extractIntoOwnFolderTitle(for: urls)
        item.title = title?.title ?? L("Распаковать в папку")
        item.toolTip = title?.toolTip
        return title != nil
    }

    /// How many characters of the folder name the menu title shows.
    nonisolated static let extractTitleNameLimit = 24

    /// `text` cut to `limit` characters with "…" in the middle (the end keeps a bit more, where
    /// names usually differ: "Отчёт за ноябрь… финал").
    nonisolated static func middleTruncated(_ text: String, to limit: Int) -> String {
        guard text.count > limit, limit > 1 else { return text }
        let tail = (limit - 1) / 2
        let head = limit - 1 - tail
        return String(text.prefix(head)).trimmingCharacters(in: .whitespaces) + "…" + String(text.suffix(tail)).trimmingCharacters(in: .whitespaces)
    }

    /// «Распаковать в…»: asks for a folder (a sheet on `window`, if given), then extracts each
    /// archive among `urls` into it.
    static func extract(_ urls: [URL], askingForFolderIn window: NSWindow?) {
        let archives = urls.filter(canExtract)
        guard let first = archives.first else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = first.deletingLastPathComponent()
        panel.prompt = L("Распаковать")
        panel.message = archives.count == 1 ? L("Куда распаковать «%@»?", first.lastPathComponent) : L("Куда распаковать архивы?")
        let done: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let folder = panel.url else { return }
            MainActor.assumeIsolated { archives.forEach { extract($0, to: folder, window: window) } }
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: done) } else { panel.begin(completionHandler: done) }
    }

    /// Extracts `archive` into `destination` (next to the archive when nil): a single top-level
    /// item keeps its name, several go into a folder named after the archive (what Archive
    /// Utility does); names already taken get " (2)". An encrypted archive asks for its password
    /// (again after a wrong one) unless `password` is right; cancelling leaves nothing behind. A
    /// progress window appears when it takes more than a moment; ⌘Z removes the result.
    /// (Browsing an archive passes the password the user already gave.)
    /// With `ownFolder`, everything goes into a folder named after the archive («Распаковать в «Имя»»).
    static func extract(_ archive: URL, to destination: URL? = nil, ownFolder: Bool = false, password: String? = nil, window: NSWindow? = nil) {
        guard let format = ArchiveFormat.detect(archive) else { return }
        let folder = destination ?? archive.deletingLastPathComponent()
        let headline: [(text: String, link: URL?)] = [(L("Распаковка «%@» в ", archive.lastPathComponent), nil), (folder.displayName, folder)]
        let engine = ArchiveEngine.shared
        Task { @MainActor in
            do {
                let outcome = try await ArchivePassword.retrying(password, ask: { wrong in
                    await ArchivePassword.ask(for: archive, wrong: wrong, in: window)
                }) { password -> URL? in
                    let progress = ProgressRelay()
                    let job = Task {
                        try await extractPlacing(archive, format: format, into: folder, ownFolder: ownFolder, password: password, engine: engine) { progress.send($0) }
                    }
                    let panel = ArchiveProgress(headline: headline, total: 0) { job.cancel() }
                    progress.panel = panel
                    defer { panel.close() }
                    do {
                        return try await job.value
                    } catch {
                        // ✕ in the progress window: stopped, nothing left, nothing to say
                        if panel.cancelled || error is CancellationError { return nil }
                        throw error
                    }
                }
                if let outcome, let result = outcome.value { FileUndo.recordCreate(result) }
            } catch {
                let alert = NSAlert()
                alert.messageText = L("Не удалось распаковать «%@»", archive.lastPathComponent)
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }

    /// The extraction itself (no windows): into a hidden folder in `folder` first, then placed by
    /// the naming rule (`placeExtracted`). Returns what was created; nothing is left on failure.
    nonisolated static func extractPlacing(_ archive: URL, format: ArchiveFormat, into folder: URL, ownFolder: Bool = false, password: String?, engine: ArchiveEngine,
                                           progress: (@Sendable (ArchiveExtractionProgress) -> Void)? = nil) async throws -> URL {
        let fm = FileManager.default
        let staging = folder.appendingPathComponent(".winex-extract-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: staging) }
        let items = try await engine.extract(archive, format: format, to: staging, password: password, progress: progress)
        try Task.checkCancellation()
        return try placeExtracted(items, archiveName: archive.lastPathComponent, in: folder, ownFolder: ownFolder)
    }

    /// A single top-level item keeps its name; several (or none) go into a folder named after the
    /// archive without its extension(s) ("Фото.tar.gz" → "Фото"); with `ownFolder`, a single item
    /// too. Free names via `FileOps.newItemURL`.
    nonisolated static func placeExtracted(_ items: [URL], archiveName: String, in folder: URL, ownFolder: Bool = false) throws -> URL {
        let fm = FileManager.default
        if !ownFolder, items.count == 1, let only = items.first {
            let result = FileOps.newItemURL(named: only.lastPathComponent, in: folder)
            try fm.moveItem(at: only, to: result)
            return result
        }
        let result = FileOps.newItemURL(named: ArchiveFormat.baseName(of: archiveName), in: folder)
        try fm.createDirectory(at: result, withIntermediateDirectories: false)
        for item in items { try fm.moveItem(at: item, to: result.appendingPathComponent(item.lastPathComponent)) }
        return result
    }

    /// Runs an archiving tool off the main thread. Lines starting with `marker` (one per file) drive
    /// the progress window, which appears if the job takes more than a moment.
    private static func run(_ tool: String, _ arguments: [String], in folder: URL, environment: [String: String] = [:],
                            headline: [(text: String, link: URL?)], total: Int, marker: String, then done: @escaping @MainActor (Bool) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        if !environment.isEmpty {
            process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
        }
        // (Nothing to answer if a tool asks something)
        process.standardInput = FileHandle.nullDevice
        process.currentDirectoryURL = folder
        let output = Pipe()
        process.standardError = output
        process.standardOutput = output
        let panel = ArchiveProgress(headline: headline, total: total) { process.terminate() }
        let collected = ArchiveOutput()
        output.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            let (count, last) = collected.add(chunk, marker: marker)
            DispatchQueue.main.async { MainActor.assumeIsolated { panel.update(done: count, name: last) } }
        }
        process.terminationHandler = { finished in
            output.fileHandleForReading.readabilityHandler = nil
            let ok = finished.terminationStatus == 0 && finished.terminationReason == .exit
            let message = collected.otherLines
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    panel.close()
                    if !ok && !panel.cancelled {
                        let alert = NSAlert()
                        alert.messageText = (headline.first?.text ?? L("Архив")) + L(" — не удалось")
                        alert.informativeText = message.suffix(600).trimmingCharacters(in: .whitespacesAndNewlines)
                        alert.runModal()
                    }
                    done(ok)
                }
            }
        }
        do {
            try process.run()
        } catch {
            panel.close()
            NSAlert(error: error).runModal()
        }
    }

    // MARK: Aliases

    static func isAlias(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isAliasFileKey]))?.isAliasFile == true
    }

    /// Finder aliases (they follow the original when it's moved) in `folder`, or next to each item.
    static func makeAliases(_ urls: [URL], in folder: URL? = nil) {
        for url in urls {
            let target = folder ?? url.deletingLastPathComponent()
            let alias = FileOps.newItemURL(named: L("%@ псевдоним", url.lastPathComponent), in: target)
            do {
                let data = try url.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
                try URL.writeBookmarkData(data, to: alias)
                FileUndo.recordCreate(alias)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    /// Where an alias points (nil for other files or a broken alias).
    static func original(of url: URL) -> URL? {
        guard isAlias(url) else { return nil }
        return try? URL(resolvingAliasFileAt: url, options: [.withoutUI])
    }

    /// Resolves an alias for opening; other files as they are.
    static func resolved(_ url: URL) -> URL {
        original(of: url) ?? url
    }

    /// "Показать оригинал": the original in its folder, selected; a broken alias says so.
    static func showOriginal(of url: URL, reveal: (URL) -> Void) {
        guard let original = original(of: url) else {
            let alert = NSAlert()
            alert.messageText = L("Не удалось найти оригинал «%@»", url.lastPathComponent)
            alert.informativeText = L("Возможно, он удалён или находится на отключённом диске.")
            alert.runModal()
            return
        }
        reveal(original)
    }

    // MARK: Packages

    /// Apps, bundles and other folders shown as a single file.
    static func isPackage(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true
    }
}

// MARK: - Compressing to a format

/// What «Сжать в ▸» makes.
enum CompressionFormat: String, CaseIterable, Sendable {
    case zip, sevenZip, tar, tarGzip

    var fileExtension: String {
        switch self {
        case .zip: "zip"
        case .sevenZip: "7z"
        case .tar: "tar"
        case .tarGzip: "tar.gz"
        }
    }

    /// The menu item: the format's own name, the same in every language.
    var title: String {
        switch self {
        case .zip: "ZIP"
        case .sevenZip: "7z"
        case .tar: "TAR"
        case .tarGzip: "TAR.GZ"
        }
    }

    /// The format a «Сжать в ▸» item stands for (its `representedObject`); ZIP for anything else
    /// (the command bar's «Сжать в ZIP-файл», a menu item without a format).
    static func chosen(by sender: Any?) -> CompressionFormat {
        ((sender as? NSMenuItem)?.representedObject as? String).flatMap(CompressionFormat.init(rawValue:)) ?? .zip
    }

    /// One item → "имя.7z" (a file keeps its extension: "a.txt.7z"), several → "Архив.7z".
    static func archiveName(for names: [String], format: CompressionFormat) -> String {
        let base = names.count == 1 ? names[0] : L("Архив")
        return base + "." + format.fileExtension
    }

    /// `archiveName` in `folder`, or "имя (2).tar.gz", "имя (3).tar.gz"… when taken (the number
    /// before the whole extension, which `FileOps.newItemURL` would split at "tar.gz").
    static func archiveURL(for names: [String], format: CompressionFormat, in folder: URL) -> URL {
        let base = names.count == 1 ? names[0] : L("Архив")
        var candidate = folder.appendingPathComponent(base + "." + format.fileExtension)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(base) (\(n))." + format.fileExtension)
            n += 1
        }
        return candidate
    }

    /// The «Сжать в ▸» submenu: an item per format, sent to `target` (nil: the responder chain)
    /// as `compress(_:)` with the format as `representedObject`.
    static func menu(target: AnyObject?) -> NSMenu {
        let menu = NSMenu(title: L("Сжать в"))
        for format in allCases {
            let item = menu.addItem(withTitle: format.title, action: #selector(FileMenuActions.compress(_:)), keyEquivalent: "")
            item.target = target
            item.representedObject = format.rawValue
        }
        return menu
    }

    /// «Сжать в ▸» as an item of a menu.
    static func menuItem(target: AnyObject?) -> NSMenuItem {
        let item = NSMenuItem(title: L("Сжать в"), action: nil, keyEquivalent: "")
        item.submenu = menu(target: target)
        return item
    }
}

/// How one compression runs: which tool, with what, and how its output names each file added.
/// Items are given by name, the tool working in their folder, so the archive holds just them.
struct CompressionJob: Equatable {
    var tool: URL
    var arguments: [String]
    /// What a line of output naming a file starts with (for the progress window).
    var marker: String
    var environment: [String: String] = [:]

    /// nil for 7z when there's no 7zz (WinEx run without its helpers).
    init?(items: [URL], into archive: URL, format: CompressionFormat, sevenZip: URL?,
          bsdtar: URL = URL(fileURLWithPath: "/usr/bin/bsdtar")) {
        let names = items.map(\.lastPathComponent)
        switch format {
        case .zip:
            if items.count == 1, let first = items.first {
                // ditto keeps extended attributes and resource forks, like Finder's "Compress";
                // --keepParent keeps a folder's own name, but would wrap a file into its parent
                tool = URL(fileURLWithPath: "/usr/bin/ditto")
                let isFolder = (try? first.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
                arguments = ["-V", "-c", "-k", "--sequesterRsrc"] + (isFolder ? ["--keepParent"] : []) + [first.path, archive.path]
                marker = "copying file "
            } else {
                tool = URL(fileURLWithPath: "/usr/bin/zip")
                arguments = ["-r", "-y", archive.path] + names
                marker = "  adding: "
            }
        case .sevenZip:
            guard let sevenZip else { return nil }
            tool = sevenZip
            // -snl: links stay links; -bb1: a "+ name" line per file
            arguments = ["a", "-t7z", "-bd", "-bb1", "-y", "-snl", "-sccUTF-8", "--", archive.path] + names
            marker = "+ "
            environment = ArchiveEngine.sevenZipEnvironment
        case .tar, .tarGzip:
            tool = bsdtar
            // ("@name" would be read as an archive to copy from)
            arguments = [format == .tarGzip ? "-czvf" : "-cvf", archive.path, "--"] + names.map { $0.hasPrefix("@") ? "./" + $0 : $0 }
            marker = "a "
            // (Names in UTF-8, not escaped, in the progress window)
            environment = ArchiveEngine.sevenZipEnvironment
        }
    }
}

// MARK: - Archive passwords

/// Asking for an encrypted archive's password (extracting it, opening it as a folder). The
/// password is only handed back, never stored.
@MainActor
enum ArchivePassword {
    /// The password window for `archive`, as a sheet on `window` (or on its own); `wrong` says the
    /// last one didn't fit. nil when cancelled.
    static func ask(for archive: URL, wrong: Bool, in window: NSWindow? = nil, button: String = L("Открыть"),
                    completion: @escaping @MainActor (String?) -> Void) {
        let alert = NSAlert()
        alert.messageText = L("Введите пароль для «%@»", archive.lastPathComponent)
        alert.informativeText = wrong ? L("Неверный пароль. Попробуйте ещё раз.") : L("Архив защищён паролем.")
        if wrong { alert.alertStyle = .warning }
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = L("Пароль")
        alert.accessoryView = field
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: L("Отменить"))
        alert.window.initialFirstResponder = field
        let answer: (NSApplication.ModalResponse) -> Void = { response in
            MainActor.assumeIsolated { completion(response == .alertFirstButtonReturn ? field.stringValue : nil) }
        }
        if let window, window.isVisible {
            alert.beginSheetModal(for: window, completionHandler: answer)
        } else {
            answer(alert.runModal())
        }
    }

    static func ask(for archive: URL, wrong: Bool, in window: NSWindow? = nil, button: String = L("Открыть")) async -> String? {
        await withCheckedContinuation { continuation in
            ask(for: archive, wrong: wrong, in: window, button: button) { continuation.resume(returning: $0) }
        }
    }

    /// Runs `operation` with `password`; when the archive turns out to need one
    /// (`ArchiveError.needsPassword`) or it was wrong (`.wrongPassword`), asks (`ask(wrong)`) and
    /// runs it again. Returns the result and the password that worked, nil when the user cancelled
    /// the question; other errors are thrown.
    static func retrying<T>(_ password: String?, ask: (_ wrong: Bool) async -> String?,
                            _ operation: (String?) async throws -> T) async throws -> (value: T, password: String?)? {
        var password = password
        while true {
            do {
                return (try await operation(password), password)
            } catch ArchiveError.needsPassword {
                guard let given = await ask(false) else { return nil }
                password = given
            } catch ArchiveError.wrongPassword {
                guard let given = await ask(true) else { return nil }
                password = given
            }
        }
    }
}

/// Hands an extraction's progress (from the tools' threads) to its window.
private final class ProgressRelay: @unchecked Sendable {
    @MainActor weak var panel: ArchiveProgress?

    func send(_ progress: ArchiveExtractionProgress) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.panel?.update(done: progress.done, total: progress.total, name: (progress.item as NSString).lastPathComponent)
            }
        }
    }
}

/// Counts the per-file lines of an archiving tool's output (from its background thread).
final class ArchiveOutput: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = ""
    private var count = 0
    private var last = ""
    private var others = ""

    func add(_ data: Data, marker: String) -> (Int, String) {
        lock.withLock {
            pending += String(decoding: data, as: UTF8.self)
            var lines = pending.components(separatedBy: "\n")
            pending = lines.removeLast()
            for line in lines {
                if line.hasPrefix(marker) {
                    count += 1
                    let name = line.dropFirst(marker.count).replacingOccurrences(of: " ... ", with: "")
                    let file = (name.components(separatedBy: " (").first ?? name).trimmingCharacters(in: .whitespaces)
                    // Resource-fork copies ("__MACOSX/…/._name") aren't worth showing
                    if !(file as NSString).lastPathComponent.hasPrefix("._") { last = file }
                } else if !line.hasPrefix(">>>") && !line.contains(" bytes for ") && !line.isEmpty {
                    others += line + "\n"
                }
            }
            return (count, (last as NSString).lastPathComponent)
        }
    }

    var otherLines: String { lock.withLock { others } }
}

/// The window of a long archiving job (and of an update download): what's going on, the
/// percentage, a bar, the current file and ✕ to stop. Quick jobs never show it.
@MainActor
final class ArchiveProgress {
    private var window: NSWindow?
    private(set) var cancelled = false
    private var closed = false
    private var total: Int
    private let percent = NSTextField(labelWithString: L("Подготовка…"))
    private let bar = NSProgressIndicator()
    private let name = NSTextField(labelWithString: "")

    init(headline: [(text: String, link: URL?)], total: Int, cancel: @escaping () -> Void) {
        self.total = total
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            MainActor.assumeIsolated { self?.show(headline, cancel) }
        }
    }

    func update(done: Int, name current: String) {
        guard total > 0 else { return }
        let fraction = min(0.99, Double(done) / Double(total))
        bar.doubleValue = fraction * 100
        percent.stringValue = L("%@% выполнено", Int(fraction * 100))
        window?.title = percent.stringValue
        name.stringValue = current
    }

    /// Progress of a job whose size is learnt as it goes (an extraction lists the archive first).
    func update(done: Int, total: Int, name current: String) {
        if total != self.total, total > 0 {
            self.total = total
            if bar.isIndeterminate {
                bar.stopAnimation(nil)
                bar.isIndeterminate = false
            }
        }
        update(done: done, name: current)
    }

    private func show(_ headline: [(text: String, link: URL?)], _ cancel: @escaping () -> Void) {
        guard !closed else { return }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 150), styleMask: [.titled, .closable],
                              backing: .buffered, defer: true)
        window.title = percent.stringValue
        window.isReleasedWhenClosed = false
        percent.font = .systemFont(ofSize: 18)
        bar.isIndeterminate = total == 0
        bar.minValue = 0
        bar.maxValue = 100
        if total == 0 { bar.startAnimation(nil) }
        name.textColor = .secondaryLabelColor
        name.lineBreakMode = .byTruncatingMiddle
        let stop = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: L("Отмена")) ?? NSImage(), target: nil, action: nil)
        stop.isBordered = false
        stop.toolTip = L("Отмена")
        let handler = ButtonHandler { [weak self] in
            self?.cancelled = true
            cancel()
        }
        stop.target = handler
        stop.action = #selector(ButtonHandler.fire)
        objc_setAssociatedObject(stop, "handler", handler, .OBJC_ASSOCIATION_RETAIN)
        let titleRow = NSStackView(views: [percent, NSView(), stop])
        let stack = NSStackView(views: [FileOperationUI.headlineView(headline), titleRow, bar, name])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 18, right: 20)
        for view in [titleRow, bar, name] { view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true }
        stack.widthAnchor.constraint(equalToConstant: 440).isActive = true
        window.contentView = stack
        window.setContentSize(stack.fittingSize)
        window.center()
        window.makeKeyAndOrderFront(nil)
        self.window = window
    }

    func close() {
        closed = true
        window?.orderOut(nil)
        window = nil
    }
}

/// Old name kept for the updater's download window.
typealias BusyIndicator = ArchiveProgress

extension ArchiveProgress {
    convenience init(title: String, cancel: @escaping () -> Void) {
        self.init(headline: [(title, nil)], total: 0, cancel: cancel)
    }
}

private final class ButtonHandler: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func fire() { action() }
}

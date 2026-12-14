import AppKit

/// Copy / cut / paste of files, shared by every window and the desktop.
///
/// Cut works like in Explorer: ⌘X puts the files on the pasteboard and remembers them as
/// "cut" (shown dimmed); pasting moves them. The cut mark disappears as soon as anything else
/// lands on the pasteboard — another ⌘X / ⌘C here, or a copy in any other app.
@MainActor
final class FileClipboard {
    static let shared = FileClipboard()
    /// Posted when the set of cut files changes, so views can update their dimming.
    static let didChange = Notification.Name("WinExFileClipboardDidChange")

    private(set) var cutPaths: Set<String> = []
    private var cutChangeCount = -1
    private var watchTimer: Timer?

    private var pasteboard: NSPasteboard { .general }

    var canPaste: Bool {
        // (Items copied in an archive first: asking for their file URLs would extract them)
        ArchiveClipboardItems.isOn(pasteboard)
            || pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    /// Gives other apps the files of items copied in an archive (kept while the pasteboard has them).
    private var archiveFiles: ArchiveClipboardFiles?

    func isCut(_ url: URL) -> Bool {
        !cutPaths.isEmpty && cutPaths.contains(url.path)
    }

    func copy(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        write(urls)
        setCut([])
    }

    /// ⌘C inside an archive: pasting extracts the items (in WinEx with its progress window).
    /// Other apps (Finder) get them as files only when they're small: those are extracted, at
    /// once, the first time anything asks — clipboard history and Universal Clipboard read the
    /// pasteboard too, and the extraction holds WinEx until it's done.
    func copy(fromArchive items: ArchiveClipboardItems) {
        guard !items.paths.isEmpty else { return }
        archiveFiles = nil
        if items.isSmallEnoughForOtherApps {
            let files = ArchiveClipboardFiles(items)
            files.onFinished = { [weak self, weak files] in
                if let self, self.archiveFiles === files { self.archiveFiles = nil }
            }
            archiveFiles = files
        }
        items.write(to: pasteboard, provider: archiveFiles)
        setCut([])
    }

    /// Quitting: items copied in an archive leave the pasteboard (their files would be gone with
    /// the cache, and the pasteboard would ask to extract them all first).
    func forgetArchiveItems() {
        guard archiveFiles != nil, ArchiveClipboardItems.isOn(pasteboard) else { return }
        pasteboard.clearContents()
        archiveFiles = nil
    }

    func cut(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        write(urls)
        cutChangeCount = pasteboard.changeCount
        setCut(Set(urls.map(\.path)))
    }

    /// Pastes into `directory`: moves if the pasteboard holds our cut files, copies otherwise;
    /// items copied in an archive are extracted there (a sheet on `window` for its password).
    func paste(into directory: URL, window: NSWindow? = nil) {
        if let items = ArchiveClipboardItems.read(from: pasteboard) {
            return ArchiveBrowser.paste(items, into: directory, window: window)
        }
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else {
            NSSound.beep()
            return
        }
        let move = pasteboard.changeCount == cutChangeCount && Set(urls.map(\.path)) == cutPaths
        if move {
            // A cut can be pasted only once, like in Explorer
            pasteboard.clearContents()
            setCut([])
        }
        FileOps.transfer(urls, to: directory, copy: !move)
    }

    private func write(_ urls: [URL]) {
        pasteboard.clearContents()
        pasteboard.writeObjects(urls as [NSURL])
    }

    private func setCut(_ paths: Set<String>) {
        guard paths != cutPaths else { return }
        cutPaths = paths
        watchTimer?.invalidate()
        watchTimer = nil
        if !paths.isEmpty {
            // Other apps don't notify about pasteboard changes; poll while something is cut
            watchTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
                MainActor.assumeIsolated { FileClipboard.shared.checkPasteboard() }
            }
        }
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    private func checkPasteboard() {
        if pasteboard.changeCount != cutChangeCount { setCut([]) }
    }
}

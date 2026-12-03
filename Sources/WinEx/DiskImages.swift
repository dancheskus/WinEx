import AppKit

/// ISO, CDR and IMG images: WinEx mounts them itself (`hdiutil attach`) and shows the volume,
/// as Explorer opens an ISO. An image already mounted just shows its volume. DMG isn't one of
/// them: it stays the system's (DiskImageMounter, licence prompts and all).
enum DiskImages {
    static let mountableExtensions: Set<String> = ["iso", "cdr", "img"]

    static func isMountable(_ url: URL) -> Bool {
        mountableExtensions.contains(url.pathExtension.lowercased())
    }

    /// Mounts `image` (or finds where it's mounted) off the main thread, then hands over the
    /// volume; nil after a failure, which has been shown with hdiutil's message.
    static func mount(_ image: URL, completion: @escaping @MainActor (URL?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = mountNow(image)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    switch result {
                    case .success(let volume): completion(volume)
                    case .failure(let failure):
                        showFailure(failure.message, for: image)
                        completion(nil)
                    }
                }
            }
        }
    }

    struct Failure: Error { let message: String }

    /// Blocks: `hdiutil info`, then `hdiutil attach` if the image isn't mounted yet.
    static func mountNow(_ image: URL) -> Result<URL, Failure> {
        if let info = run(["info", "-plist"]).output, let volume = mountPoint(of: image, inInfo: info) {
            return .success(volume)
        }
        let attached = run(["attach", "-plist", image.path])
        guard attached.status == 0, let output = attached.output else {
            return .failure(Failure(message: attached.errors))
        }
        guard let volume = attachedMountPoints(output).first else {
            return .failure(Failure(message: L("На образе нет томов, которые можно подключить.")))
        }
        return .success(volume)
    }

    // MARK: - hdiutil's plists

    /// The volumes `hdiutil attach -plist` mounted (its "system-entities" with a "mount-point").
    static func attachedMountPoints(_ plist: Data) -> [URL] {
        guard let root = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any] else { return [] }
        return mountPoints(in: root)
    }

    /// Each image `hdiutil info -plist` lists, with its volumes.
    static func mountedImages(_ plist: Data) -> [(image: URL, volumes: [URL])] {
        guard let root = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
              let images = root["images"] as? [[String: Any]] else { return [] }
        return images.compactMap { entry in
            guard let path = entry["image-path"] as? String else { return nil }
            return (URL(fileURLWithPath: path), mountPoints(in: entry))
        }
    }

    /// Where `image` is mounted according to `hdiutil info -plist` (the same file, through any symlinks).
    static func mountPoint(of image: URL, inInfo plist: Data) -> URL? {
        let wanted = canonicalPath(image)
        return mountedImages(plist).first { canonicalPath($0.image) == wanted && !$0.volumes.isEmpty }?.volumes.first
    }

    private static func mountPoints(in dictionary: [String: Any]) -> [URL] {
        let entities = dictionary["system-entities"] as? [[String: Any]] ?? []
        return entities.compactMap { $0["mount-point"] as? String }.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private static func canonicalPath(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    // MARK: - Running hdiutil

    private static func run(_ arguments: [String]) -> (status: Int32, output: Data?, errors: String) {
        let process = Process()
        let output = Pipe()
        let errors = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        do { try process.run() } catch { return (-1, nil, error.localizedDescription) }
        // (Both pipes read before waiting: a full one would stop hdiutil)
        var errorData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            errorData = errors.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()
        return (process.terminationStatus, data, String(decoding: errorData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// «Подключить образ» in a file's context menu: opens the selection through its menu's target,
    /// which mounts the image (a window shows the volume in the same tab). Its own action, so the
    /// menu doesn't give it «Открыть»'s icon and shortcut.
    @MainActor
    final class MountMenuTarget: NSObject {
        private weak var actions: FileMenuActions?

        static func item(opening actions: FileMenuActions) -> NSMenuItem {
            let target = MountMenuTarget()
            target.actions = actions
            let item = NSMenuItem(title: L("Подключить образ"), action: #selector(mount(_:)), keyEquivalent: "")
            item.target = target
            item.representedObject = target   // (a menu item's target isn't kept)
            item.image = MenuStyle.symbol("opticaldiscdrive")
            return item
        }

        @objc func mount(_ sender: Any?) { actions?.openSelected(sender) }
    }

    @MainActor
    private static func showFailure(_ message: String, for image: URL) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Не удалось подключить «%@».", image.lastPathComponent)
        alert.informativeText = message
        alert.runModal()
    }
}

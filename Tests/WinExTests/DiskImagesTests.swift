import AppKit
import Foundation
import Testing
@testable import WinEx

struct DiskImagesTests {
    private static func plist(_ object: Any) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)
    }

    @Test func onlyISOCDRAndIMGAreMountedByWinEx() {
        for name in ["a.iso", "b.ISO", "c.cdr", "d.img"] {
            #expect(DiskImages.isMountable(URL(fileURLWithPath: "/tmp/" + name)))
        }
        for name in ["a.dmg", "b.zip", "c.sparseimage", "iso"] {
            #expect(!DiskImages.isMountable(URL(fileURLWithPath: "/tmp/" + name)))
        }
    }

    @Test func attachOutputGivesTheMountedVolume() throws {
        let data = try Self.plist(["system-entities": [
            ["content-hint": "Apple_partition_scheme", "dev-entry": "/dev/disk9"],
            ["content-hint": "Apple_HFS", "dev-entry": "/dev/disk9s1", "mount-point": "/Volumes/My Disc"],
        ]])
        #expect(DiskImages.attachedMountPoints(data) == [URL(fileURLWithPath: "/Volumes/My Disc", isDirectory: true)])
        #expect(DiskImages.attachedMountPoints(Data("not a plist".utf8)).isEmpty)
    }

    @Test func infoOutputFindsWhereAnImageIsMounted() throws {
        let data = try Self.plist(["images": [
            ["image-path": "/Users/me/other.dmg", "system-entities": [["mount-point": "/Volumes/Other"]]],
            ["image-path": "/Users/me/unmounted.iso", "system-entities": [["dev-entry": "/dev/disk7"]]],
            ["image-path": "/Users/me/Disc.iso", "system-entities": [["dev-entry": "/dev/disk8"], ["mount-point": "/Volumes/Disc"]]],
        ]])
        let images = DiskImages.mountedImages(data)
        #expect(images.count == 3)
        #expect(images.last?.image.path == "/Users/me/Disc.iso")
        #expect(DiskImages.mountPoint(of: URL(fileURLWithPath: "/Users/me/Disc.iso"), inInfo: data)?.path == "/Volumes/Disc")
        #expect(DiskImages.mountPoint(of: URL(fileURLWithPath: "/Users/me/./Disc.iso"), inInfo: data)?.path == "/Volumes/Disc")
        #expect(DiskImages.mountPoint(of: URL(fileURLWithPath: "/Users/me/unmounted.iso"), inInfo: data) == nil)
        #expect(DiskImages.mountPoint(of: URL(fileURLWithPath: "/Users/me/none.iso"), inInfo: data) == nil)
    }

    /// Tests that run `hdiutil attach` on this Mac (a mounted volume shows on the desktop):
    /// only with WINEX_MOUNT_TESTS=1.
    static let mountTests = ProcessInfo.processInfo.environment["WINEX_MOUNT_TESTS"] == "1"

    /// A real ISO (`hdiutil makehybrid`): mounted once, the second open finds the same volume.
    @Test(.enabled(if: mountTests, "set WINEX_MOUNT_TESTS=1 to mount a real ISO"))
    func anISOIsMountedOnceAndFoundTheSecondTime() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("winex-iso-\(UUID().uuidString)")
        let content = folder.appendingPathComponent("content")
        try FileManager.default.createDirectory(at: content, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("hello".utf8).write(to: content.appendingPathComponent("readme.txt"))
        let iso = folder.appendingPathComponent("WinExTest.iso")
        let label = "WINEXTEST\(Int.random(in: 1000...9999))"
        #expect(Self.hdiutil(["makehybrid", "-iso", "-joliet", "-default-volume-name", label, "-o", iso.path, content.path]) == 0)

        guard case .success(let volume) = DiskImages.mountNow(iso) else {
            Issue.record("the ISO wasn't mounted")
            return
        }
        defer { _ = Self.hdiutil(["detach", volume.path, "-force"]) }
        #expect(FileManager.default.fileExists(atPath: volume.appendingPathComponent("readme.txt").path))

        guard case .success(let again) = DiskImages.mountNow(iso) else {
            Issue.record("the second open failed")
            return
        }
        #expect(again.standardizedFileURL.path == volume.standardizedFileURL.path)
        // Still one volume of that name: not mounted twice
        let volumes = (try? FileManager.default.contentsOfDirectory(atPath: "/Volumes")) ?? []
        #expect(volumes.filter { $0.hasPrefix(label) }.count == 1)
    }

    @Test(.enabled(if: mountTests, "set WINEX_MOUNT_TESTS=1 to run hdiutil attach"))
    func aBrokenImageFailsWithHdiutilsMessage() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("winex-iso-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let broken = folder.appendingPathComponent("broken.iso")
        try Data("not an image".utf8).write(to: broken)
        guard case .failure(let failure) = DiskImages.mountNow(broken) else {
            Issue.record("a broken image was mounted")
            return
        }
        #expect(!failure.message.isEmpty)
    }

    @MainActor
    @Test func theContextMenuOffersMountOnlyForISOCDRAndIMG() {
        let actions = MenuActions()
        func mountItem(_ name: String) -> NSMenuItem? {
            let menu = NSMenu()
            FileContextMenu.addItems(to: menu, for: [URL(fileURLWithPath: "/tmp/" + name)], target: actions,
                                     folderTabs: false, customizableFolder: false)
            return menu.items.first { $0.action == #selector(DiskImages.MountMenuTarget.mount(_:)) }
        }
        for name in ["disc.iso", "disc.cdr", "disc.img"] {
            let item = mountItem(name)
            #expect(item?.title.hasSuffix(L("Подключить образ")) == true)
            // (Mounting is opening: in a window the volume opens in the same tab)
            actions.opened = 0
            (item?.target as? DiskImages.MountMenuTarget)?.mount(item)
            #expect(actions.opened == 1)
        }
        for name in ["disc.dmg", "notes.txt", "archive.zip"] {
            #expect(mountItem(name) == nil)
        }
    }

    private static func hdiutil(_ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }
}

@MainActor
private final class MenuActions: NSObject, FileMenuActions {
    var opened = 0
    func openSelected(_ sender: Any?) { opened += 1 }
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

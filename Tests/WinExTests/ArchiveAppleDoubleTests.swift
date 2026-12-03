import Foundation
import Testing
@testable import WinEx

/// "._name" files next to "name" (a Mac's attributes, stored by `ditto -c -k` without
/// --sequesterRsrc or by `tar`) aren't shown inside an archive; a "._name" alone is.
struct ArchiveAppleDoubleTests {
    static func entry(_ path: String, folder: Bool = false) -> ArchiveEntry {
        ArchiveEntry(path: path, isFolder: folder, size: folder ? 0 : 10, modified: nil, isEncrypted: false)
    }

    @Test func attributesNextToTheirItemAreLeftOut() {
        let index = ArchiveIndex([
            Self.entry("._docs"), Self.entry("docs", folder: true), Self.entry("docs/._readme.txt"), Self.entry("docs/readme.txt"),
            Self.entry("._notes.txt"), Self.entry("notes.txt"),
        ])
        #expect(index.items(in: "").map(\.name) == ["docs", "notes.txt"])
        #expect(index.items(in: "docs").map(\.name) == ["readme.txt"])
        #expect(index.files(under: "").map(\.path).sorted() == ["docs/readme.txt", "notes.txt"])
    }

    @Test func aDotUnderscoreFileOfItsOwnStays() {
        let index = ArchiveIndex([Self.entry("._orphan"), Self.entry("a/._"), Self.entry("a/b.txt")])
        #expect(index.items(in: "").map(\.name) == ["._orphan", "a"])
        #expect(index.items(in: "a").map(\.name) == ["._", "b.txt"])
    }
}

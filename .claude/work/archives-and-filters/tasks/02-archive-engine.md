# 02: Archive engine
**Status:** review
**Blocked by:** 01
**Owns files:** scripts/build-7zz.sh (new), Resources/7zz/ (new: binary + licence), build.sh, Sources/WinEx/Archives.swift (new; more new Archive*.swift files allowed), Tests/WinExTests/ArchiveTests.swift (new), Sources/WinEx/Localization/English+Archives.swift
## What to build
The non-UI layer every archive feature uses (spec decisions 3, 4, 5, 7):
- `scripts/build-7zz.sh` builds 7-Zip's `7zz` from the official source (universal arm64+x86_64, like build-rclone.sh);
  the binary and licence go to `Resources/7zz/`; `build.sh` copies it into `Contents/Helpers/7zz` and signs it like rclone.
- Format detection by file name: browsable archives (zip, 7z, rar, tar, tar.gz/tgz, tar.bz2/tbz2, tar.xz/txz), single-file
  compressed (.gz/.bz2/.xz without tar), zip-based documents/bundles that must NOT be treated as archives (.ipa .jar .docx
  .xlsx .pptx .xpi .apk .epub …). Which tool handles which format (7zz: 7z, rar, encrypted zip; bsdtar: tar.*, single
  compressed; ditto: plain zip extract).
- Listing: an async API returning entries (path, isFolder, size, modification date, encrypted flag), parsed from
  `7zz l -slt` and `bsdtar -tv` output; parsers are pure functions with unit tests on captured output.
- Errors distinguish "needs password" / "wrong password" / "unsupported or damaged".
- Extract one entry or a subtree to a given folder (with password), cancellable, with a progress callback; extract
  whole archive to a folder (used by task 05).
- Cache location `~/Library/Caches/WinEx/Archives/<id>/` and its cleanup function (called at quit by task 08).
## Acceptance criteria
- [x] `scripts/build-7zz.sh` produces a working universal `7zz`; `./build.sh` bundles and signs it.
- [x] Format detection unit-tested, including zip-based exceptions and tar.* double extensions.
- [x] Listing parsers unit-tested on 7z, rar (captured text), zip, tar.gz output; encrypted entries detected.
- [x] Integration test (in `swift test`, temp dir): create 7z (7zz from build dir if present, else skip) and tar.gz (bsdtar), list and extract one entry; wrong password reports the right error.
- [x] Tests added for the new behaviour; all verification commands pass
## Worker notes
- 7-Zip 26.06 (latest, github.com/ip7z/7zip release = 7-zip.org's), source pinned by SHA-256 in `scripts/build-7zz.sh`;
  Bundles/Alone2 built with the official `cmpl_mac_arm64.mak` / `cmpl_mac_x64.mak`, `MY_ARCH` overridden to
  `-mmacosx-version-min=13.0` (the x64 makefile's 10.15 is refused by today's libc++), lipo'd + `strip -x`. 5.4 MB universal,
  both slices run (x64 checked under Rosetta). `Resources/7zz/`: 7zz, License.txt, copying.txt (LGPL), unRarLicense.txt, README.md.
  `build.sh` copies 7zz to `Contents/Helpers/7zz` (signed in all three branches like rclone) and the three licences to
  `Contents/Resources/7zz/`.
- Public API (Sources/WinEx/Archives.swift, ArchiveEngine.swift):
  - `ArchiveFormat.detect(_ url: URL)` / `detect(name:)` → `.zip .sevenZip .rar .tar .tarGzip .tarBzip2 .tarXz .gzip .bzip2 .xz` or nil
    (zip-based documents in `ArchiveFormat.zipBasedDocumentExtensions` → nil); `.isBrowsable`, `.isSingleFile`, `.isTar`,
    `.canBeEncrypted`, `ArchiveFormat.baseName(of:)` ("a.tar.gz" → "a"), `.listingTool`, `.extractionTool(whole:encrypted:)`.
  - `ArchiveEntry { path ("dir/f.txt"), isFolder, size: Int64, modified: Date?, isEncrypted, linkTarget, name, parent }`.
  - `ArchiveIndex(entries)`: `items(in: "inner/folder")` ("" = top), `entry(at:)`, `isFolder(_:)`, `files(under:)`,
    `hasEncryptedEntries`; synthesizes folders missing from the listing, hides `__MACOSX`.
  - `ArchiveEngine.shared` (7zz from WinEx.app/Contents/Helpers; `ArchiveEngine(sevenZip:)` for tests):
    `try await list(url, format:password:) -> [ArchiveEntry]`, `try await index(url, format:password:) -> ArchiveIndex`,
    `try await extract(url, format:, paths: [String] = [] (empty = whole), to: destination, password:, progress: @Sendable (ArchiveExtractionProgress{done,total,item}) -> Void) -> [URL]`.
    Items land at destination/<inner path>, merged with what's there (same names replaced); a hidden staging folder in
    destination is removed on failure/cancel (Task cancellation terminates the tool). Whole-archive returns the top-level
    items (`__MACOSX` dropped) — task 05 still has to apply its own "one item keeps its name / several → folder" rule and
    `FileOps.newItemURL` naming (extract into a temp folder, then move).
  - `ArchiveError`: `.needsPassword`, `.wrongPassword`, `.unsupportedOrDamaged(msg)`, `.toolMissing(tool)`, `.failed(msg)`; Russian
    `errorDescription`s (English in English+Archives.swift).
  - `ArchiveCache.root` (~/Library/Caches/WinEx/Archives), `ArchiveCache.folder(for: archive) throws -> URL` (root/<id>, id from
    path+size+mtime so a changed archive gets a new folder), `ArchiveCache.removeAll()` (task 08 calls it at quit).
  - `ArchiveEngine.sevenZipEnvironment` / `ArchiveEngine.run(...)` are internal helpers task 05 may reuse for compressing to 7z.
- Passwords: never in argv — with a password 7zz gets it on stdin (written into the pipe before launch); without one `-p`
  (empty) is passed so 7zz never waits for input. "Wrong password" with no password given → `.needsPassword`.
  Header-encrypted 7z/RAR5: `list` throws needsPassword/wrongPassword; otherwise encrypted files list fine with
  `isEncrypted`, and `extract` throws `.needsPassword` up front if a requested file is encrypted and no password given.
- Deviation from spec decision 3: single .gz/.bz2/.xz are extracted with 7zz, not bsdtar — macOS's bsdtar has no "raw"
  reader (`bsdtar -xf a.txt.gz` fails with "Missing type keyword in mtree specification"), and /usr/bin has no xz.
  ZIP: listing and single-entry extraction via 7zz, whole plain ZIP via ditto (as today), encrypted ZIP via 7zz.
- bsdtar is run with LC_ALL=C (fixed month names) and its C-escaped names (\ooo bytes, \n…) are unescaped. A date shown
  with a time is put in `now`'s year or the previous one.
- 7zz listing dates are parsed as local time (7-Zip prints local times).
- The RAR listing in the tests is hand-written in 7zz's -slt format (no RAR creator here); 7z/zip/tar.gz ones were captured.
- Integration tests use the committed Resources/7zz/7zz (else build/WinEx.app's; skipped if neither), cover 7z (plain,
  encrypted files, encrypted names, Cyrillic password), tar.gz (bsdtar, subtree), zip (ditto whole, 7zz entry), wrong/needed
  password, damaged archive, cancellation, merge, cache.
- Verification: `swift build` clean (no new warnings), `swift test` 166 tests / 41 suites pass (142 + 24 new),
  `check-translations.py` 1138 texts, 0 missing, 0 unused, `./build.sh` builds build/WinEx.app with Helpers/7zz signed (`codesign --verify --deep` passes). Nothing left unfinished for this task.

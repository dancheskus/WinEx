# 02: Archive engine
**Status:** todo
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
- [ ] `scripts/build-7zz.sh` produces a working universal `7zz`; `./build.sh` bundles and signs it.
- [ ] Format detection unit-tested, including zip-based exceptions and tar.* double extensions.
- [ ] Listing parsers unit-tested on 7z, rar (captured text), zip, tar.gz output; encrypted entries detected.
- [ ] Integration test (in `swift test`, temp dir): create 7z (7zz from build dir if present, else skip) and tar.gz (bsdtar), list and extract one entry; wrong password reports the right error.
- [ ] Tests added for the new behaviour; all verification commands pass
## Worker notes

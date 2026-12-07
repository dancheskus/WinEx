# 01: Scanner and tree model
**Status:** done
**Blocked by:** None
**Owns files:** Sources/WinEx/SpaceTree.swift, Sources/WinEx/SpaceScanner.swift, Tests/WinExTests/SpaceScannerTests.swift
## What to build
Tree of nodes (name, URL, allocated size, item count, modified date, kind folder/package/file, children sorted by size, unreadable flag). Background parallel scanner: allocated size (totalFileAllocatedSize), hard links once (inode), no symlink following, stays on the root's volume, packages scanned as one node but their children kept so «Показать содержимое» works (decision 9), hidden files counted, iCloud by allocated size (decision 13). Progress callbacks on the main thread ~4×/s with partial tree; cancel leaves a partial result marked incomplete. Count of permission-denied folders. Rescan of a subtree by path (FSEvents, decision 12) and removing nodes by URL with sizes propagated up (decision 6). In-memory cache by root URL with lookup of a subtree for a nested folder, scan date (decision 11). FSEvents watcher for local roots only, coalesced to a few seconds. Helper that groups children under 1% into «Прочее». Helper that reduces a set of marked URLs so an ancestor absorbs its descendants.
## Acceptance criteria
- [x] Sizes match allocated sizes on a temp tree; hard link counted once; symlink not followed; package is one node with children
- [x] Cancel works and marks result incomplete; denied folders counted
- [x] Subtree rescan and node removal update ancestors' sizes/counts
- [x] Cache returns subtree for nested folder
- [x] «Прочее» grouping and ancestor-absorbs-descendant helpers tested
- [x] Tests added; swift build/test pass
## Worker notes

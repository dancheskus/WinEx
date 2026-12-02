# 05: Compress to / extract all formats
**Status:** todo
**Blocked by:** 02, 04
**Owns files:** Sources/WinEx/FileCommands.swift, Sources/WinEx/ContextMenus.swift, Sources/WinEx/MainMenu.swift, Sources/WinEx/MenuStyle.swift, Sources/WinEx/DesktopController.swift, Sources/WinEx/DesktopPortal.swift, Sources/WinEx/CommandBarConfig.swift, Sources/WinEx/CommandBar.swift, Sources/WinEx/FileListViewController.swift (only the compress/extract action methods + their validation), Tests/WinExTests/ (new test file), Sources/WinEx/Localization/English+Archives.swift
## What to build
Spec decisions 8, 9: «Сжать» → submenu «Сжать в ▸ ZIP · 7z · TAR · TAR.GZ» in the context menu, File menu, command bar
«…», desktop and portals (ZIP keeps today's ditto/zip path; 7z via 7zz; tar/tar.gz via bsdtar; naming «имя.7z» /
«Архив.7z»; progress window and undo as today). «Распаковать» for every supported format and single .gz/.bz2/.xz
(today's naming rule), «Распаковать в…» with a folder picker. Encrypted archives ask for the password (dialog from
task 02's API or a simple NSAlert with a secure field here — keep it reusable for task 07). Replace `isZip` checks by
the format detection from 02. Double-click on archives still extracts at this stage (task 07 changes it).
## Acceptance criteria
- [ ] All four compress formats produce archives that list correctly; undo removes them.
- [ ] Extract works for zip, 7z, rar, tar, tgz, tbz2, txz, single gz; «Распаковать в…» extracts into the chosen folder.
- [ ] Encrypted 7z/zip extraction asks for a password; wrong password asks again; cancel leaves nothing behind.
- [ ] Menus show the new items in RU and EN.
- [ ] Tests added for the new behaviour; all verification commands pass
## Worker notes

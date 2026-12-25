# WinEx

A free file manager and workspace organizer for Mac that can take over from Finder.

[**Website**](https://dancheskus.github.io/WinEx/) · [**Download**](https://github.com/dancheskus/WinEx/releases/latest) · [**Report a problem**](https://github.com/dancheskus/WinEx/issues)

![WinEx](https://dancheskus.github.io/WinEx/og-en.png)

This repository holds WinEx's website and its releases. The source code isn't public.

## Installation

WinEx needs a Mac with Apple silicon and macOS 26 or later. It speaks English and Russian.

1. Download `WinEx-<version>.zip` from [Releases](https://github.com/dancheskus/WinEx/releases/latest),
   unzip it and move `WinEx.app` to Applications.
2. The first time, macOS won't open it with a double-click, because WinEx isn't signed with a paid
   Apple certificate. Open System Settings ▸ Privacy & Security and click “Open Anyway” next to WinEx.
3. The setup assistant takes it from there. After that WinEx updates itself.

## Third-party software

WinEx comes with these programs, each under its own licence:

- [7-Zip](https://www.7-zip.org) 26.06 (`7zz`), unmodified, under the GNU LGPL with the unRAR
  restriction. [Its source](https://github.com/ip7z/7zip/releases/tag/26.06).
- [rclone](https://rclone.org) 1.76.0, modified, under the MIT licence.
- [OpenSSH](https://www.openssh.com/portable.html) 10.6p2 (`sftp-server`), under its BSD-style licence.
- [ntfs-3g](https://github.com/tuxera/ntfs-3g) 2026.12.17 (`winex-ntfs`, `winex-mkntfs`), modified, under the
  GNU GPL, version 2 or later. The complete source is `winex-ntfs-source-<version>.tar.gz` in each release.

# WinEx

A free file manager and workspace organizer for Mac that can replace Finder.

[**Website**](https://dancheskus.github.io/WinEx/) · [**Download**](https://github.com/dancheskus/WinEx/releases/latest) · [**Report a problem**](https://github.com/dancheskus/WinEx/issues)

![WinEx](https://dancheskus.github.io/WinEx/og-en.png)

This repository holds WinEx's website and its releases. The source code isn't public.

## What it does

- Tabs, an address bar, two folders side by side in one window, seven views, filters in every column.
- Takes over from Finder with one switch: “Show in Finder” in other apps, and the desktop with zones for icons.
- Writes to NTFS disks, and formats disks as NTFS, exFAT and FAT32.
- Sends music, films, books and audiobooks to an iPhone or iPad, into Music, TV and Books, and converts
  what the device can't open (MKV, FLAC, FB2, MOBI and others).
- Edits the tags, covers and lyrics of music files.
- Opens SSH servers and shared folders, and archives as if they were folders.
- Arranges the windows of any app, renames files in batches, shows what takes up the disk.
- Finder's keyboard shortcuts or Windows ones.

## Installation

WinEx needs a Mac with Apple silicon and macOS 26 or later. It speaks English and Russian.

1. Download `WinEx-<version>.zip` from [Releases](https://github.com/dancheskus/WinEx/releases/latest),
   unzip it and move `WinEx.app` to Applications.
2. The first time, macOS won't open it with a double-click, because WinEx isn't signed with a paid
   Apple certificate. Open System Settings ▸ Privacy & Security and click “Open Anyway” next to WinEx.
3. The setup assistant takes it from there. After that WinEx updates itself.

## Third-party software

WinEx uses these programs and libraries, each under its own licence. Those marked with * aren't in the app:
WinEx downloads them from its release when they are first needed.

- [7-Zip](https://www.7-zip.org) 26.06 (`7zz`), unmodified, under the GNU LGPL with the unRAR
  restriction. [Its source](https://github.com/ip7z/7zip/releases/tag/26.06).
- [rclone](https://rclone.org)* 1.76.0, modified, under the MIT licence.
- [OpenSSH](https://www.openssh.com/portable.html)* 10.6p2 (`sftp-server`), under its BSD-style licence.
- [ntfs-3g](https://github.com/tuxera/ntfs-3g) 2026.12.17 (`winex-ntfs`, `winex-mkntfs`), modified, under the
  GNU GPL, version 2 or later. The complete source is `winex-ntfs-source-<version>.tar.gz` in each release.
- [FFmpeg](https://ffmpeg.org)* 9.1, modified, under the GNU LGPL, version 2.1 or later, with
  [dav1d](https://code.videolan.org/videolan/dav1d) 1.5.5 inside, under the BSD licence. The complete source of
  both is `winex-ffmpeg-source-<version>.tar.gz` in each release.
- [TagLib](https://taglib.org) 2.3.2, unmodified, under the Mozilla Public License 1.1.
  [Its source](https://github.com/taglib/taglib/releases/download/v2.3.2/taglib-2.3.2.tar.gz).
- Part of the code that sends media to an iPhone is based on [rustunes](https://github.com/fbiba/rustunes), under
  the MIT licence.

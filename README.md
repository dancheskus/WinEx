# WinEx

A Windows Explorer–style file manager for macOS 26+ that can stand in for Finder.

WinEx speaks English and Russian (Settings ▸ General ▸ Language).

## Installation

1. Download `WinEx-<version>.zip` from [Releases](https://github.com/dancheskus/WinEx/releases),
   unzip it and move `WinEx.app` to Applications.
2. First launch: WinEx isn't signed with a paid Apple certificate, so macOS won't open it with a
   double-click. Open System Settings ▸ Privacy & Security and click “Open Anyway” next to WinEx
   (or in Terminal: `xattr -dr com.apple.quarantine /Applications/WinEx.app`). This is needed once.
3. Turn WinEx on in System Settings ▸ Privacy & Security ▸ Full Disk Access — then macOS won't ask
   separately about Desktop, Documents, Downloads and network volumes, and the Trash opens.

After that WinEx updates itself: once a day it checks Releases and offers “Update and Relaunch”
(Settings, or the menu bar icon ▸ “Check for Updates…”). WinEx downloads the update itself, so macOS
doesn't ask about opening it again, and every permission is kept: all versions are signed with the
same certificate, and WinEx installs an update only if its signature matches.

## Releasing a version

```sh
git tag v1.2.0 && git push origin v1.2.0
```

The GitHub Action `.github/workflows/release.yml` builds WinEx with that version, signs it with the
“WinEx Signing” certificate (secrets `SIGNING_P12_BASE64` and `SIGNING_P12_PASSWORD`) and publishes
`WinEx-1.2.0.zip` on Releases. Local builds are marked as “own builds”: releases never replace them
(an own build may be newer), “Check Now” only reports the latest release. A full update check with
the restart, on a copy of the app: `scripts/check-self-update.sh`.

## Building and running

```sh
./build.sh          # builds build/WinEx.app (release)
open build/WinEx.app
```

Only the Command Line Tools (Swift 6.2+) are needed; Xcode is optional.

### Signing and permissions

Run `scripts/setup-signing.sh` once: it creates a self-signed “WinEx Signing” certificate (a copy
and its password go to `~/.winex-signing` — keep them somewhere safe) and puts it into a separate
keychain, `~/.winex-signing/signing.keychain-db`, with its own password — so signing never asks for
your login password — and `build.sh` signs every build with it. On another Mac:
`scripts/setup-signing.sh file.p12`. GitHub Actions sign releases with the same certificate.
macOS then treats new builds as the same app, and permissions (Full Disk Access, Desktop, Documents,
Downloads, network volumes) are granted once instead of after every rebuild. Without the
certificate builds are signed ad hoc, and permissions reset with every build.

## Testing

```sh
swift test                         # unit tests of the logic (names, tags, .DS_Store, undo, shortcuts, placement…)
scripts/run-scenario.sh undo       # a scenario inside the app: undo, newfolder, slowclick, perf, desktop,
                                   # hittest, placement, placement2, desktopreset, monitorgone, fileops, search,
                                   # filecommands, drives, trashaccess, update, addressclick, breadcrumbs, look,
                                   # contextmenu, unzip, paste, sidebar, commandbar, menuswitch, properties,
                                   # terminal, session, archives, iso, filters; mousedrag — with the real
                                   # mouse, together with scripts/mouse-drag-check.swift
scripts/capture-window.sh settings 7   # photographs the windows a scenario shows (build/scenario-<name>/)
scripts/ssh-test-server.sh && scripts/run-scenario.sh ssh 400   # SSH folders against a throwaway
                                   # server in Docker (keys, passwords, host keys); …ssh-test-server.sh stop
```

Archives other than plain ZIP (7z, RAR, encrypted ZIP, single .gz/.bz2/.xz) go through
`Resources/7zz/7zz` — 7-Zip's console version, built from the official source (pinned by its
SHA-256) as a universal binary by `scripts/build-7zz.sh`; `build.sh` puts it into
`Contents/Helpers` and signs it. 7-Zip is free software under the GNU LGPL, with the unRAR
licence restriction for RAR code (RAR archives can be read, not created); the licences
(`License.txt`, `copying.txt`, `unRarLicense.txt`) ship in `Contents/Resources/7zz/`.
tar, tar.gz, tar.bz2 and tar.xz use the system `bsdtar`, ZIP compression and plain ZIP
extraction `ditto` (keeps Mac attributes, like Finder).

SSH folders are mounted by `Resources/rclone/rclone` (rebuilt with `scripts/build-rclone.sh`):
it logs in over SFTP and serves the folder as NFS on 127.0.0.1, which macOS mounts itself.
A server with SFTP turned off: its own sftp-server is started over SSH, or — none there — WinEx
copies OpenSSH's (`Resources/sftp-server`, static Linux builds by `scripts/build-sftp-server.sh`)
into `~/.winex` on the server and starts that. SSH folders are experimental: off by default
(Settings ▸ General ▸ «Папки по SSH (экспериментально)»), not offered by the setup wizard.

Scenarios exist in debug builds only: the app drives itself from the inside (no real mouse or
keyboard), writes a log and quits. A scenario has its own settings — your WinEx settings and the
“instead of Finder” mode are left alone.

### Starting from scratch

```sh
scripts/reset-to-fresh.sh --dry-run            # what would be done
scripts/reset-to-fresh.sh                      # WinEx as if never installed
scripts/reset-to-fresh.sh --install-release    # …and the latest release in /Applications, as a download
```

It quits WinEx, gives the desktop back to Finder, removes the login item, resets every privacy
permission WinEx asked for (`tccutil reset All dev.winex.WinEx`) and deletes all its settings,
caches and saved state. Files, Finder's own settings and the signing certificate are left alone.
With `--install-release` the app is marked as downloaded from the internet, so the first launch
meets Gatekeeper like a new user's. For a truly clean Mac (nothing else installed, a different
macOS language) use a separate user account or a macOS virtual machine.

## Languages

WinEx speaks Russian and English. Settings ▸ General ▸ Language: the system's language (Russian if
macOS is in Russian, English otherwise) or either of the two. Changing it restarts WinEx at once,
with the same windows, tabs and places.

Interface texts are written in Russian in the code and wrapped in `L("…")`; the translations are in
`Sources/WinEx/Localization/English.swift` (the key is the Russian text). After adding texts:

```sh
scripts/check-translations.py   # which texts have no translation yet
```

The English interface in scenarios: `WINEX_LANG=en scripts/capture-window.sh settings 7`.

## Features

- Tabs: drag them around, tear one off into a new window (drag it up or down off the tab strip),
  drop a tab onto another window's tab strip. The middle mouse button closes a tab.
- Back / Forward / Up (⌘[ ⌘] ⌘↑). Keys as in Finder: Return renames, ⌘↓ / ⌘O open.
  The “Windows keys” setting (off by default): Return opens, F2 renames, Backspace goes up.
  Arrows and ⇧+arrows work in the table, in the grid and on the desktop.
- A Windows 11 address bar: the path as buttons (This Mac › Macintosh HD › Users › …; on a network
  volume — Network › server › share); a click on a step goes there, “›” lists that step's
  subfolders (the icon on the left lists the drives), a long path folds into “…” (with a list of the
  hidden steps). A click on the empty part (or ⌘L / F4) switches to typing a path with the whole
  path selected; Esc goes back. `~` and `file://` work. Right-click: copy the address (path or URL),
  edit it, add the folder to Favorites, clear the back/forward history.
- The command bar under the address bar (can be switched off): New ▾, cut / copy / paste /
  rename / share / delete, Sort ▾ (with More ▸ size, date created, date added; ascending /
  descending), View ▾ (every view, Show ▸ hidden files / the command bar, apply to all folders),
  “…” (Compress to ▸, add to Favorites, copy path, select all / none / invert, properties,
  settings). With a menu open, a click on another command opens that one. Some places add their
  own commands after a divider: search results — Date modified ▾, Type ▾, Size ▾; an opened
  archive — Extract All.
- A Windows 11 context menu: a row of buttons on top (cut, copy, rename, share, delete), then items
  with icons and shortcuts; “Open” shows the app's icon. Roomy rows, small quiet checkmarks and
  submenu arrows. Right-clicking a file selects it. Optionally “Open in Terminal” (Settings ▸
  General) with the terminal of your choice — Terminal, iTerm, Warp, Ghostty, kitty, Alacritty,
  WezTerm, Hyper, Tabby, Rio or any app: a folder opens as is, a file — its folder, an empty spot —
  the folder on screen or the desktop.
- Sounds like Finder's: moving to the Trash, deleting, finishing a paste or a move (when user
  interface sound effects are on in Sound settings).
- Archives open like folders, as in Explorer: a double-click on a zip, 7z, rar, tar, tar.gz / tgz,
  tar.bz2 / tbz2 or tar.xz / txz shows its contents in the same tab — nested folders, Back / Up
  (from the archive's top to its folder, the archive selected), the path through it in the address
  bar (… › Downloads › file.zip › folder; typing such a path works too). Only the listing is read;
  a file is extracted when it's needed — opened (a read-only copy), Quick Look, the preview pane,
  copied (⌘C, then ⌘V anywhere — in WinEx, Finder or the desktop) or dragged out — into a cache
  that's removed when WinEx quits. Items show icons by type, no thumbnails. An opened archive is
  read-only: nothing can be dropped, deleted, renamed or pasted into it (it says so); search is off
  inside it, column filters work. Encrypted RAR, 7z and ZIP archives ask for the password when it's
  needed (to list encrypted names or to extract a file), again if it was wrong; it's kept in memory
  only, until no tab shows the archive. A double-click on an archive on the desktop opens it in a
  WinEx window. Settings ▸ General ▸ “Double-click on an archive: open as a folder / extract”.
  Zip-based documents (.docx, .xlsx, .pptx, .epub, .jar, .apk, .ipa…) open in their apps as before.
- Compress to ▸ ZIP · 7z · TAR · TAR.GZ (context menu, File, “…”, the desktop): one item →
  “name.7z”, several → “Archive.7z”; exactly the selection goes into the archive. Extract and
  Extract to… (a folder of your choice) work for every format above plus single .gz, .bz2 and .xz
  files: one item inside keeps its name, several go into a folder named after the archive. Both
  have a progress window (percentage, current file, cancel — nothing is left behind) and ⌘Z.
- Disk images: a double-click on an ISO, CDR or IMG mounts it and shows its volume in the same tab
  (an image already mounted just opens); “Mount Image” in its context menu; Eject unmounts it.
  DMGs stay with macOS (so their own window backgrounds show in Finder).
- Column filters in the Details view, as in Windows 11: a column header shows “⌄” under the mouse;
  it opens the column's values as checkboxes that stay open while you tick several — Name (A–H,
  I–P, Q–Z, 0–9, other), Type (the types in the folder), Size and every date column (the groups
  of “Group by”), Tags (each tag and “No tags”). Values of one column add up, columns narrow each
  other. The folder shows only what matches in every view; a filtered column keeps a funnel, the
  status bar says “Filter: Type, Size · Reset”. Filters belong to the tab (switching tabs keeps
  them) and reset when the tab goes to another folder.
- The sidebar, as in Finder:
  - Favorites: standard folders plus pinned ones; drop folders between them to pin, drag to
    reorder, “Remove from Sidebar” in the right-click menu;
  - Locations: This Mac, iCloud Drive, disks and network shares (⏏ eject), AirDrop (the system
    window), Network (Bonjour servers, connect with the system login), Trash (put back, delete
    immediately, empty; a bar with “Empty” on top; needs Full Disk Access);
  - Tags.
  Files dropped on an entry go into that folder or disk, to the Trash, or get the tag. The sidebar
  keeps its width when the window is resized (170 pt at least). What it shows: Settings ▸ Sidebar.
  “Connect to Server…” — ⌘K; “Share…” (AirDrop and more) — in the context menu.
- Views: extra large / large / medium / small icons, list, details, tiles (the View button,
  ⌘1…⌘7, ⌘+scroll wheel or pinch — like Ctrl+wheel in Windows). Icons show thumbnails of pictures
  and documents. The view is remembered per folder; “View ▸ Apply to All Folders” makes the current
  view the default and forgets the remembered ones.
- Details view columns: right-click the header to size one column or all of them to fit and to
  show or hide columns (Date Modified, Date Created, Date Added, Type, Size, Tags); the order,
  widths and choice are remembered.
- Space — Quick Look of the selected files, in windows and on the desktop; arrows move between
  files while it's open.
- Windows-style selection in every view: ⇧-click selects a range from the anchor, ⌘-click adds or
  removes, ⇧⌘-click adds a range, ⇧+arrows, Home/End, a rubber band on an empty spot, type-to-select.
- Files: sorting, search by name, context menu, rename (F2), new folder (⇧⌘N), copy / cut / paste
  files (⌘C / ⌘X / ⌘V; cut files fade until they're pasted or something else is copied; pasting
  moves them), to the Trash (⌘⌫), drag files to other apps.
- A Dock icon (Explorer's yellow folder with its blue band, on a blue squircle; redraw it with `swift Resources/make-icon.swift`). A click brings
  the windows forward, unminimizes, or opens a new one; right-click lists the open folders (tabs
  grouped by window) and “New Window”. The menu bar icon stays: “Quit” there brings Finder back.
- Undo / Redo (⌘Z / ⇧⌘Z): renaming, moving to the Trash, moving, copying, creating folders and
  files, tag changes — one history for all windows and the desktop; while text is being typed (a
  name, the path), ⌘Z undoes the typing.
- Properties (⌘I or ⌥↩, like Alt+Enter) in WinEx's own look, with tabs:
  - General: type, the app it opens with (can be changed), location (“Show”), size and contents
    (counted in the background), dates created / modified / opened / added;
  - Details — what matters for the kind of file: pictures (dimensions, megapixels, DPI, color,
    camera, lens, exposure, focal length, place with a map link), audio and video (duration,
    frame size and rate, codecs, bit rates, channels), PDF (pages, paper size, title, author,
    producer), text (lines, words, encoding), apps (version, identifier, processors, minimum
    macOS), where a download came from;
  - Access: owner, group, permissions in words and as a code, what you may do; the Read Only and
    Hidden attributes.
- Finder tags: the row of colored circles in the context menu, colored dots by the names, the Tags
  column, Tags ▸ (with “New Tag…”); the sidebar's tags list every file with the tag (Spotlight).
  Settings ▸ Tags: every tag — color, rename and delete (on all files), whether the sidebar shows
  it and whether it's a favorite; favorites are shared with Finder. Folders take their tag's color
  (can be switched off).
- “Customize Folder…” as in macOS 26: a color (tag), a symbol or an emoji on the folder — in
  Finder's format (the `com.apple.icon.folder#S` attribute), so Finder shows the same.
- A Windows context menu: Open With ▸ (the system's apps plus “Choose Another App…”), New ▸ folder
  and files — txt, RTF, Markdown, Word, Excel, PowerPoint (only when some app opens them), Sort By ▸,
  View ▸. Files and folders can be dragged between windows, onto folders and onto the desktop
  (⌥ copies).
- Windows remember their place, size and monitor: a new window opened when no other is open comes
  back where the last moved, resized or closed window was (at quit — the front one; if its monitor
  is gone — on the main one). Further windows cascade from the front one, same size. A window left
  mostly off screen after a monitor change is moved back onto a monitor.
- This Mac (first under Locations): every drive with a usage bar (red above 90%) and “X free of
  Y”, network ones separately; double-click opens, “Eject” in the menu.
- The status bar shows the size of the selection: files at once, folders counted in the background
  (low priority, after a pause in selecting, cancelled when the selection changes).
- An empty list explains itself: “This Folder Is Empty”, “Nothing Found”, “No Access to the Trash”
  (with a button for the Full Disk Access settings; once access is granted, the Trash reloads by
  itself when you come back to WinEx).
- “New windows open in”: the home folder, Desktop, Downloads, Documents, This Mac or any folder —
  for new windows, the Dock icon and the global shortcut.
- Finder's commands (context menu and File): Duplicate (⌘D), Compress to ▸, Extract / Extract
  to… (without Archive Utility), Make Alias (⌃⌘A), Show Original, Show Package Contents. An alias of a folder
  opens in WinEx. Everything can be undone with ⌘Z.
- A global shortcut, like Win+E: opens a WinEx window from any app (⌥⌘E by default; another one or
  off in Settings). Registered with the system — no keyboard monitoring.
- Always: ⌃Tab / ⌃⇧Tab and ⌃1…9 switch tabs; dragging with ⌘ moves (even to another disk), with
  ⌥ copies, with ⌘⌥ makes an alias. With “Windows keys” also F3, F4 / ⌥D, F5, Delete,
  ⇧Delete, ⌥← ⌥→ ⌥↑, ⇧F10 (arrows and Delete don't get in the way of text fields).
- Search (⌘F or the field in the toolbar): in the current folder and its subfolders (or the whole
  Mac — the field's menu), in names (every word, case-insensitive) and in file contents. Results
  behave like a folder: Back returns, a Folder column, “Show in Folder”, live updates. Recent
  searches are in the field's menu. It runs on Spotlight: no index of its own, no background
  scanning — while you don't search, WinEx doesn't use the processor. A query starts 0.35 s after
  typing, shows up to 2000 best matches, live updates at most twice a second, and stops as soon as
  the results are hidden. Folders Spotlight doesn't index (network volumes, some external drives)
  are walked by name once, at low priority and with a limit (⌘R — again).
- Search filters, typed into the field or chosen with the Date modified ▾ / Type ▾ / Size ▾
  buttons over the results (which write them into the field), alone or with words:
  `kind:` (folder, document, image, music, video, archive, app, pdf…; several: `kind:video,music`),
  `ext:` (`ext:pdf`, `ext:.png`), `size:` (a group — `size:large` — or `>10MB`, `<1GB`, `10MB..1GB`),
  `date:` for the date modified and `created:` for the date created (today, yesterday, “this week”,
  “this month”, “this year”, `2026-11-01..2026-11-30`, `>2026-01-01`, `2026-11`). Russian keys and
  values work too: `тип:`, `расширение:`, `размер:` (`>10МБ`), `дата:`, `создан:` (сегодня, на этой
  неделе…). `ext:pdf size:>1MB` alone finds every big PDF, in Spotlight's results and in folders
  it doesn't index. Anything not understood is searched as a word.
- Copy, move, Trash and delete work as in Windows: if the job takes longer than half a second, a
  progress window shows the percentage, pause, cancel, a speed graph, time and items left (“Fewer /
  More Details”). Several at once share one window (“3 operations in progress”), each with its own
  pause and cancel. When names collide — “Replace or Skip Files”: replace (the old files go to the
  Trash), skip, or decide for each file (replace / skip / keep both). On APFS copies are clones
  (instant, no extra space).
- Folders are read in the background: the window doesn't freeze even with tens of thousands of
  files, and a stream of changes (copying thousands of files) updates the list a few times, not
  once per file.

## The WinEx desktop

- A click on an empty spot moves the windows aside, like “Click wallpaper to reveal desktop” in
  Desktop & Dock (follows that setting and “Show items on Desktop / in Stage Manager”).
- File thumbnails (with rounded corners), colored tags, drives as set in Finder (“Show these items
  on the desktop”), “Eject”.
- Labels as in Finder: as wide as Finder's, in its bold weight, up to two lines; a long name loses
  its middle on the second line so the extension stays visible; the tag dot stays in front of the
  name.
- Several monitors: each has its own desktop with its own icons; icons can be dragged between
  them. The arrangement is one, kept in sync: WinEx remembers exactly where things are on the
  monitor where you last changed something (moving an icon or a zone makes everything shown there
  live there), and any other monitor shows it adapted from that. Things up to a cell apart move
  together (an icon a cell left of a zone stays a cell left of it); a group within a quarter of the
  monitor from an edge keeps its distance to that edge (a folder in the bottom-left corner stays
  there, a row at the top stays at the top); one out in the open keeps its place in proportion.
  What finds no room — the monitor's own icons, zones, widgets — moves, whole, beside it for the
  time being. The same happens when a monitor changes resolution — shown adapted, the stored places kept, so a
passing change (monitors waking up through other modes) leaves nothing moved; the desktop is placed
again once the monitors have settled after waking. The size of a monitor WinEx
  never saw (a laptop's screen while it's closed) comes from what macOS remembers of it.
- On first launch it takes the icon layout from Finder (`~/Desktop/.DS_Store`, `dilc` records:
  bytes 0…3 — the monitor), then keeps its own. Icons avoid desktop widgets, as in Finder.
- Icons can be dragged with the mouse (they glide from where they're let go into their cell),
  selected with a rubber band, renamed (F2). An icon that had to give way to another keeps the
  spot it went to, so nothing jumps when a file nearby is deleted.
- Zones, like Stardock Fences: “New Zone” on the desktop, “Put in a Zone” (⌘G) on selected icons,
  or a rubber band over bare wallpaper — it stays outlined and offers “Create a Zone Here”. A zone
  is a translucent, titled area; drag icons in and out, drag it by its title, resize it by its
  edges — both snap to the monitor's edges, the other zones and whole rows of icons (with guide
  lines; ⌘ turns snapping off); click the title's text to rename it; double-click the title bar or
  click the chevron to roll it up (it keeps its place, so nothing else moves). When its icons don't
  fit it scrolls like a portal (icons fade out at an edge with more beyond it) — the system's overlay scroller, momentum, the rubber band at the
  ends. Its own colour and removal are in its menu (its icons stay where they are). Nothing runs in
  the background for them.
- Folder portals: “New Folder Portal…” shows any folder on the desktop in a zone — icons with
  thumbnails, scrolling, selection, open, Quick Look, drag out, drop in, the file context menu;
  it follows the folder's changes (read in the background, no polling). Portals are named after
  their folder; double-click a subfolder to go into it inside the portal (“‹” in the title goes
  back, ⌘↑ or Backspace too); the button at the title's right opens the folder in a WinEx window.
- Zones on the icon grid (Settings ▸ Zones, on by default, with Align to Grid on): zones and
  portals take whole cells of the desktop's grid, the panel a little inside them, so zones and
  icons meet without gaps and without overlapping; zones that would land on the same cells go to
  the nearest free ones. Their stored places stay: switched off, they're back where they were.
- Double-click the wallpaper to hide every icon and zone (and again to bring them back), on all
  monitors. Zones of an unplugged monitor are shown on the remaining one in free spots, never on
  top of its own zones.
- Settings ▸ Zones: zones on or off (off, every icon is loose again and the zones come back when
  switched on), corner radius, colour, opacity, frosted glass, snapping, quick-hide — all shown at
  once on the desktop. Locked (with a way to Settings ▸ Finder) while WinEx doesn't draw the desktop.
- Desktop snapshots (Settings ▸ Zones): the whole arrangement — icons in zones and outside them,
  zones, portals, icon size — with a picture of the desktop (every monitor, wallpaper, icons,
  zones), saved in ~/Library/Application Support/WinEx/Desktop Snapshots, automatically (daily by
  default: hourly, every 6 hours, weekly or off; the 30 newest automatic ones are kept) and by hand.
  They're shown as a strip of pictures (a click shows one larger); before a restore WinEx asks
  whether to save the current arrangement first. Separate from the settings backup.
- Menu: View ▸ large / medium / small icons, Auto Arrange Icons, Align Icons to Grid, Show Desktop
  Icons; Sort By ▸ name / size / type / date; New ▸ — the new file appears where the menu was opened.

## First launch

A setup assistant walks through the essentials, each step can be skipped: language, Full Disk
Access (with a live status), WinEx instead of Finder, Finder or Windows keys and the global shortcut,
the default folder view, the command bar, hidden files, opening at login, updates and where new
windows open. It slides from step to step, comes back after a restart it asked for (a new language,
Full Disk Access), and can be run again from Settings ▸ General or the menu. Steps show a live
picture of what they change (the window with its command bar, view and hidden files; the desktop
with WinEx's zones and its customizable context menu; the key table); with WinEx's desktop on, a
Zones step follows. People who used WinEx
before it existed don't see it after updating.

## Settings

- General: language, where new windows open, the default folder view, what a double-click on an
  archive does (open as a folder / extract), the global shortcut, hidden files, the command bar,
  “Open in Terminal” and the terminal, “Open WinEx at login” (a login item — at login WinEx starts
  without a window); save every setting to a file — with the favourite tags, the login item and the
  sample files of your own New ▸ types — load them back (WinEx restarts with the same
  windows), or restore the defaults (the desktop icon arrangement and the Finder mode stay).
- Sidebar: which favorites, locations and tags it shows.
- Tags: the tag editor (see above).
- Finder: “Use WinEx instead of Finder”; “Reset the Desktop as in Finder…” (after a confirmation)
  forgets WinEx's arrangement and takes Finder's icon places (`~/Desktop/.DS_Store`), icon size and
  sorting (`DesktopViewSettings`).
- Zones: see “The WinEx desktop” (zones and desktop snapshots).
- Keyboard: Finder or Windows keys, with a table of what each key does in either mode (the chosen
  column lit up, keys that don't apply faded; ⌘ shortcuts work in both).
- Access: Full Disk Access status.
- Updates: automatic checks, “Check Now”, the releases page.

## “Instead of Finder” mode (Settings ▸ Finder)

When it's on:
- `defaults write -g NSFileViewer dev.winex.WinEx` — “Show in Finder” in other apps opens WinEx;
- `defaults write com.apple.finder CreateDesktop -bool false` plus a Finder restart — WinEx draws
  the desktop.

WinEx can't become the default app for folders: on macOS 26+ LaunchServices answers `paramErr (-50)`
to a change of the `public.folder` handler. So folders that other apps open directly still open in
Finder. For the Terminal there's a way round: Settings ▸ Finder ▸ “The open command in Terminal opens
folders in WinEx” adds a small `open` function to `~/.zshrc` (and `~/.bash_profile` if there is one)
that sends folders to WinEx and everything else — files, apps, packages, URLs, options — to the real
`open`; unchecking it removes those lines.

For places that always open Finder — the Dock's stacks, apps that talk to Finder directly —
Settings ▸ Finder ▸ “Create the Open in WinEx Button…” makes a small applet in ~/Applications and puts it on
Finder's toolbar (Finder restarts to show it; or ⌘-drag it there yourself): a click closes that Finder window and opens the same folder in WinEx,
with the same items selected (macOS asks once to let it control Finder).

Quitting WinEx undoes all of it — except when the session ends (log out, restart, shut down)
while WinEx opens at login: then Finder's desktop stays hidden, so after the next login WinEx's
desktop is the first one seen (Finder isn't restarted either, so nothing flashes). If WinEx crashes or is killed, a watchdog — a separate process
waiting for WinEx to go away — gives the desktop back to Finder. If the desktop is gone anyway:

```sh
defaults delete com.apple.finder CreateDesktop; defaults delete -g NSFileViewer; killall Finder
```

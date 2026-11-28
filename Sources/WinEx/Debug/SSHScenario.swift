#if DEBUG
import AppKit

/// SSH folders against a test server (scripts/ssh-test-server.sh starts one in Docker:
/// `winex@127.0.0.1:2222`, password `secret1`, the Mac's ~/.ssh key accepted). Each case mounts
/// with WinEx's own code; the dialogs are answered here and logged with what they said.
/// `WINEX_SSH_CASES` picks the cases (comma-separated), all by default.
extension Scenarios {
    static func ssh(_ s: Scenario) {
        let server = ProcessInfo.processInfo.environment["WINEX_SSH_TEST"] ?? "winex@127.0.0.1:2222"
        let container = "winex-sshtest"
        // (Off by default: the scenario's own settings store has it on)
        Settings.sshFolders = true
        let wanted = ProcessInfo.processInfo.environment["WINEX_SSH_CASES"].map { Set($0.split(separator: ",").map(String.init)) }
        func address(_ path: String, user: String? = nil) -> SSHAddress? {
            let hostPart = server.split(separator: "@").last.map(String.init) ?? server
            return SSHAddress("ssh://" + (user.map { $0 + "@" + hostPart } ?? server) + path)
        }
        /// What each dialog is answered with, in order; a dialog with nothing planned is cancelled.
        var answers: [(kind: String, button: Int, text: String?)] = []
        SSHMounter.dialogHook = { kind, title, text in
            let firstLine = text.split(separator: "\n").first.map(String.init) ?? ""
            s.note("    dialog [\(kind)] «\(title)» — \(firstLine)")
            guard let index = answers.firstIndex(where: { $0.kind == kind }) else {
                s.note("    (not expected: cancelled)")
                return (kind == "password" ? 1 : kind == "host-key-changed" ? 0 : 1, nil)
            }
            let answer = answers.remove(at: index)
            return (answer.button, answer.text)
        }
        func docker(_ command: String) {
            let result = SSHTools.run("/usr/local/bin/docker", ["exec", container, "sh", "-c", command], timeout: 20)
            if result.status != 0 { s.note("    docker: \(result.errors.trimmingCharacters(in: .whitespacesAndNewlines))") }
        }
        let keychainHost = "127.0.0.1"
        func savedPassword() -> String { SSHKeychain.password(host: keychainHost, port: 2222, user: "winex") ?? "none" }
        func unmountAll(then next: @escaping () -> Void) {
            for share in Places.mountedShares() where Places.isSSH(share.remount) {
                _ = SSHMounter.unmount(share.volume)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: next)
        }

        typealias Case = (name: String, run: (@escaping () -> Void) -> Void)
        func mountCase(_ name: String, _ path: String, user: String? = nil, plan: [(String, Int, String?)], setup: @escaping () -> Void = {},
                       expect: String, check: @escaping (URL?) -> Void = { _ in }) -> Case {
            (name, { next in
                s.note("[\(name)] expect: \(expect)")
                setup()
                answers = plan.map { (kind: $0.0, button: $0.1, text: $0.2) }
                guard let address = address(path, user: user) else { s.note("    bad address"); return next() }
                let started = Date()
                SSHMounter.mount(address) { volume in
                    s.note("    → \(volume?.path ?? "not mounted") in \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
                    if let volume {
                        let items = (try? FileManager.default.contentsOfDirectory(atPath: volume.path)) ?? []
                        s.note("    contents: \(items.sorted())")
                    }
                    check(volume)
                    if !answers.isEmpty { s.note("    !! dialogs that didn't come: \(answers.map(\.kind))") }
                    next()
                }
            })
        }

        let cases0: [Case] = [
            mountCase("unknown-host", "/config/projects", plan: [("host-key-new", 0, nil)],
                      expect: "first-connection dialog with a fingerprint, then mounted with the key (readme.txt)") { volume in
                if let volume {
                    s.window?.navigate(to: volume)
                    let outline = s.findAll(NSOutlineView.self, in: s.window?.window?.contentView ?? NSView()).first { $0.dataSource is SidebarViewController }
                    let selected = outline.flatMap { $0.item(atRow: $0.selectedRow) as? SidebarViewController.Item }
                    let shown = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
                    s.note("    hidden from Finder: \(!shown.contains { $0.standardizedFileURL.path == volume.standardizedFileURL.path }); WinEx knows it: \(Places.mountedShares().contains { $0.volume.standardizedFileURL.path == volume.standardizedFileURL.path })")
                    s.note("    at the folder: sidebar selects \(selected?.url.absoluteString ?? "nothing") (expect ssh://127.0.0.1:2222); tab «\(s.window?.selectedTab.title ?? "")»")
                }
                s.note("    sidebar servers connected: \(ServerShares.connected.map(\.absoluteString))")
                s.note("    remembered folders: \(SSHFolders.all.map(\.url.absoluteString))")
            },
            ("look", { next in
                guard let server = address("")?.server else { return next() }
                s.note("[look] expect: a name and an icon of the user's, kept apart from SMB")
                func snapshot(_ view: NSView?, _ name: String) {
                    guard let view, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: s.output.appendingPathComponent(name))
                }
                // (Shown in the sidebar as a connected server)
                ServerShares.setConnected(server, true)
                ServerLook.rename(server, to: "Тестовый сервер")
                var look = ServerLook.look(of: server)
                look.symbol = "cpu.fill"
                look.color = 4
                ServerLook.set(look, for: server)
                s.note("    name \(ServerLook.name(of: server)), location title \(Location(server).title), symbol \(ServerLook.symbol(of: server))")
                s.window?.navigate(to: server)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    snapshot(s.window?.window?.contentView, "ssh-server.png")
                    if let content = s.window?.window?.contentView {
                        ServerLookController.show(for: server, relativeTo: NSRect(x: 200, y: 300, width: 10, height: 10), of: content)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        let popover = NSApp.windows.first { $0.className.contains("Popover") && $0.isVisible }
                        snapshot(popover?.contentView, "ssh-look.png")
                        popover?.close()
                        ServerLook.set(ServerLook.Look(), for: server)
                        ServerShares.setConnected(server, false)
                        s.note("    restored: \(ServerLook.name(of: server))")
                        next()
                    }
                }
            }),
            mountCase("host-key-changed", "/config/projects", plan: [("host-key-changed", 1, nil)],
                      expect: "(after scripts/ssh-test-server.sh again) the warning with old and new fingerprints; trusted; mounted"),
            ("unmount", { next in unmountAll(then: next) }),
            mountCase("own-sftp", "/config/projects", plan: [("install-sftp", 0, nil)],
                      setup: {
                          docker("sed -i 's/^Subsystem/#Subsystem/' /config/sshd/sshd_config; kill -HUP $(cat /config/sshd.pid); mv /usr/lib/ssh/sftp-server /usr/lib/ssh/sftp-server.off; rm -rf /config/.winex")
                      },
                      expect: "no SFTP and no sftp-server on the server: WinEx's own copied to ~/.winex, mounted") { _ in
                let check = SSHTools.run("/usr/local/bin/docker", ["exec", container, "sh", "-c", "ls -l /config/.winex/sftp-server; mv /usr/lib/ssh/sftp-server.off /usr/lib/ssh/sftp-server"], timeout: 20)
                s.note("    on the server: \(check.output.trimmingCharacters(in: .whitespacesAndNewlines))")
            },
            ("unmount", { next in unmountAll(then: next) }),
            mountCase("own-sftp-password", "/config/projects", plan: [("password", 0, "secret1"), ("install-sftp", 0, nil)],
                      setup: {
                          docker("sed -i 's/^Subsystem/#Subsystem/' /config/sshd/sshd_config; kill -HUP $(cat /config/sshd.pid); mv /usr/lib/ssh/sftp-server /usr/lib/ssh/sftp-server.off; rm -rf /config/.winex /config/.ssh/authorized_keys")
                      },
                      expect: "the same with a password") { _ in
                let check = SSHTools.run("/usr/local/bin/docker", ["exec", container, "sh", "-c", "ls -l /config/.winex/sftp-server; mv /usr/lib/ssh/sftp-server.off /usr/lib/ssh/sftp-server"], timeout: 20)
                s.note("    on the server: \(check.output.trimmingCharacters(in: .whitespacesAndNewlines))")
            },
            ("unmount", { next in unmountAll(then: next) }),
            mountCase("no-folder", "/nope", plan: [("failure", 0, nil)], expect: "«нет папки»"),
            mountCase("not-a-folder", "/config/projects/readme.txt", plan: [("failure", 0, nil)], expect: "«не папка»"),
            ("refused", { next in
                s.note("[refused] expect: «не принимает подключения по SSH»")
                answers = [("failure", 0, nil)]
                guard let address = SSHAddress("ssh://winex@127.0.0.1:2223/") else { return next() }
                SSHMounter.mount(address) { s.note("    → \($0?.path ?? "not mounted")"); next() }
            }),
            ("unmount", { next in unmountAll(then: next) }),
            mountCase("password", "/config/projects", plan: [("password", 0, "secret1")],
                      setup: { docker("rm -f /config/.ssh/authorized_keys") },
                      expect: "the key isn't taken: password asked, saved in the keychain, mounted") { _ in
                s.note("    keychain: \(savedPassword())  expect secret1")
            },
            ("unmount", { next in unmountAll { s.note("[unmount] mounted SSH now: \(Places.mountedShares().filter { Places.isSSH($0.remount) }.count)"); next() } }),
            mountCase("saved-password", "/config/projects", plan: [],
                      expect: "mounted with the saved password, nothing asked"),
            ("unmount", { next in unmountAll(then: next) }),
            mountCase("password-changed", "/config/projects", plan: [("password", 0, "secret2")],
                      setup: { docker("echo 'winex:secret2' | chpasswd") },
                      expect: "«Сохранённый в Связке ключей пароль не подошёл», new one asked and saved") { _ in
                s.note("    keychain: \(savedPassword())  expect secret2")
            },
            ("unmount", { next in unmountAll(then: next) }),
            mountCase("wrong-password", "/config/projects", plan: [("password", 0, "nope"), ("password", 1, nil)],
                      setup: { SSHKeychain.delete(host: keychainHost, port: 2222, user: "winex") },
                      expect: "asked; «Неверный пароль» asked again; cancelled"),
            ("key-works", { next in
                docker("mkdir -p /config/.ssh && echo \"$PUBLIC_KEY\" > /config/.ssh/authorized_keys && chown -R 1000:1000 /config/.ssh && chmod 600 /config/.ssh/authorized_keys")
                s.note("[key-works] key put back")
                next()
            }),
            mountCase("key", "/config/projects", plan: [], expect: "mounted with the key, nothing asked"),
            // macOS's "._" files stay on the Mac (tags still read back); new names go in NFC
            ("appledouble", { next in
                s.note("[appledouble] expect: no ._ files on the server, the tag read back; «й» in NFC on the server")
                guard let volume = Places.mountedShares().first(where: { Places.isSSH($0.remount) })?.volume else { s.note("    nothing mounted"); return next() }
                let file = volume.appendingPathComponent("tagged.txt")
                FileManager.default.createFile(atPath: file.path, contents: Data("x".utf8))
                try? (file as NSURL).setResourceValue(["Красный"], forKey: .tagNamesKey)
                try? FileManager.default.createDirectory(at: volume.appendingPathComponent("Новая папка й"), withIntermediateDirectories: true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    let tags = (try? file.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
                    let listed = SSHTools.run("/usr/local/bin/docker", ["exec", container, "sh", "-c", "ls -A /config/projects"], timeout: 20).output
                    let names = listed.split(separator: "\n").map(String.init)
                    s.note("    on the server: \(names); ._ files: \(names.filter { $0.hasPrefix("._") }.count); tag back: \(tags)")
                    s.note("    «Новая папка й» in NFC: \(names.contains { $0 == "Новая папка й".precomposedStringWithCanonicalMapping && $0.unicodeScalars.count == "Новая папка й".precomposedStringWithCanonicalMapping.unicodeScalars.count })")
                    docker("rm -rf /config/projects/tagged.txt '/config/projects/Новая папка й' /config/projects/Новая*")
                    next()
                }
            }),
            // A file made on the server by someone else shows without a refresh
            ("server-change", { next in
                s.note("[server-change] expect: a file created on the server shows in the open folder by itself")
                guard let volume = Places.mountedShares().first(where: { Places.isSSH($0.remount) })?.volume else {
                    let table = MountTable.networkMounts().map { "\($0.volume.lastPathComponent)→\($0.remount?.absoluteString ?? "nil")" }
                    s.note("    nothing mounted; table \(table); registry \(SSHFolders.mounts.map { "\(URL(fileURLWithPath: $0.key).lastPathComponent): rclone \(SSHMounter.isOurRclone($0.value.pid))" }); mounted \(MountTable.isMountPoint(SSHMounter.mountRoot.appendingPathComponent("projects")))")
                    return next()
                }
                // (A window whose only tab was in a folder let go earlier closed with it, as in Finder)
                let window = s.window ?? AppDelegate.shared.openWindow(at: volume)
                window.navigate(to: volume)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    docker("echo hi > /config/projects/from-server.txt")
                    let made = Date()
                    @MainActor func look() {
                        if s.names().contains("from-server.txt") || Date().timeIntervalSince(made) > 40 {
                            s.note("    shown: \(s.names().contains("from-server.txt")) after \(String(format: "%.0f", Date().timeIntervalSince(made))) s")
                            docker("rm -f /config/projects/from-server.txt")
                            return next()
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { look() } }
                    }
                    look()
                }
            }),
            // Files written just before ⏏ reach the server before the folder goes
            ("eject-writes", { next in
                s.note("[eject-writes] expect: a 20 MB file written right before ⏏ is all on the server")
                guard let volume = Places.mountedShares().first(where: { Places.isSSH($0.remount) })?.volume else { s.note("    nothing mounted"); return next() }
                FileManager.default.createFile(atPath: volume.appendingPathComponent("big.bin").path, contents: Data(count: 20 << 20))
                DispatchQueue.global().async {
                    let done = SSHMounter.unmount(volume)
                    let size = SSHTools.run("/usr/local/bin/docker", ["exec", container, "sh", "-c", "stat -c %s /config/projects/big.bin; rm -f /config/projects/big.bin"], timeout: 20).output
                    DispatchQueue.main.async {
                        s.note("    unmounted \(done); on the server: \(size.trimmingCharacters(in: .whitespacesAndNewlines)) bytes (expect \(20 << 20))")
                        next()
                    }
                }
            }),
            mountCase("key-again", "/config/projects", plan: [], expect: "mounted again") { volume in
                if volume == nil { s.note("    said: \(SSHMounter.debugLastOutput.trimmingCharacters(in: .whitespacesAndNewlines))") }
            },
            // Another app with a file of the folder open: asked before ⏏
            ("open-files", { next in
                s.note("[open-files] expect: ⏏ says which app has its files open; cancelled: still mounted")
                guard let share = Places.mountedShares().first(where: { Places.isSSH($0.remount) }) else { s.note("    nothing mounted"); return next() }
                let holder = Process()
                holder.executableURL = URL(fileURLWithPath: "/usr/bin/tail")
                holder.arguments = ["-f", share.volume.appendingPathComponent("readme.txt").path]
                try? holder.run()
                answers = [("open-files", 0, nil)]
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    if let server = SSHAddress(url: share.remount)?.server { Places.disconnect(server) }
                    s.note("    still mounted: \(MountTable.isMountPoint(share.volume))")
                    holder.terminate()
                    next()
                }
            }),
            // The server out of reach: the folder unmounted (nothing hangs), the tab waits on the
            // server's page; back when the server is
            ("offline", { next in
                s.note("[offline] expect: server paused → within ~20 s unmounted, tab on the server's page saying so; unpaused → connected again, tab back")
                guard let share = Places.mountedShares().first(where: { Places.isSSH($0.remount) }) else { s.note("    nothing mounted"); return next() }
                let window = s.window ?? AppDelegate.shared.openWindow(at: share.volume)
                window.navigate(to: share.volume)
                _ = SSHTools.run("/usr/local/bin/docker", ["pause", container], timeout: 20)
                let paused = Date()
                @MainActor func bar() -> [String] { s.findAll(NSTextField.self, in: window.window?.contentView ?? NSView()).map(\.stringValue).filter { $0.hasPrefix("Нет связи") || $0.hasPrefix("Подключ") } }
                var noticed: TimeInterval?
                @MainActor func waitGone() {
                    if noticed == nil, !window.selectedTab.url.isFileURL {
                        noticed = Date().timeIntervalSince(paused)
                        s.note("    noticed after \(String(format: "%.0f", noticed ?? 0)) s")
                    }
                    if MountTable.isMountPoint(share.volume), Date().timeIntervalSince(paused) < 60 {
                        return DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { waitGone() } }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 12) { MainActor.assumeIsolated {
                        s.note("    unmounted after \(String(format: "%.0f", Date().timeIntervalSince(paused))) s (+12 s): tab \(window.selectedTab.url.absoluteString), bar \(bar())")
                        _ = SSHTools.run("/usr/local/bin/docker", ["unpause", container], timeout: 20)
                        let back = Date()
                        @MainActor func waitBack() {
                            if !MountTable.isMountPoint(share.volume), Date().timeIntervalSince(back) < 40 {
                                return DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { waitBack() } }
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated {
                                s.note("    back after \(String(format: "%.0f", Date().timeIntervalSince(back))) s: mounted \(MountTable.isMountPoint(share.volume)), tab \(window.selectedTab.url.lastPathComponent)")
                                next()
                            } }
                        }
                        waitBack()
                    } }
                }
                waitGone()
            }),
            ("unmount", { next in unmountAll(then: next) }),
            mountCase("key-gone", "/config/projects", plan: [("password", 1, nil)],
                      setup: { docker("rm -f /config/.ssh/authorized_keys") },
                      expect: "password asked, saying the key that worked before isn't taken any more"),
        ]
        // A real server: WINEX_SSH_CASES=live, WINEX_SSH_LIVE (an address) and WINEX_SSH_LIVE_PASSWORD
        let environment = ProcessInfo.processInfo.environment
        var cases = cases0
        if let live = environment["WINEX_SSH_LIVE"].flatMap(SSHAddress.init) {
            cases.append(("live", { next in
                s.note("[live] \(live.url.absoluteString)")
                answers = [("host-key-new", 0, nil), ("password", 0, environment["WINEX_SSH_LIVE_PASSWORD"])]
                SSHMounter.mount(live) { volume in
                    s.note("    → \(volume?.path ?? "not mounted")")
                    if let volume { s.note("    contents: \(((try? FileManager.default.contentsOfDirectory(atPath: volume.path)) ?? []).sorted().prefix(20))") }
                    next()
                }
            }))
        }
        // ⌘↑ in a server's only folder: its top folder, then "Сеть" — no page of the server's
        cases.append(("goup", { next in
            guard let share = Places.mountedShares().first(where: { Places.isSSH($0.remount) }),
                  let window = s.window else { s.note("[goup] nothing mounted"); return next() }
            let volume = share.volume
            let inner = ((try? FileManager.default.contentsOfDirectory(at: volume, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
                .first { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true } ?? volume
            s.note("[goup] expect: folder → its top → Сеть; crumbs without the server; the server's address opens the folder")
            window.navigate(to: inner)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                @MainActor func crumbs() -> [String] { s.find(BreadcrumbBar.self, in: window.window?.contentView)?.crumbs.map(\.title) ?? [] }
                s.note("    in \(inner.lastPathComponent): \(crumbs())")
                window.goUp(nil)
                s.note("    ⌘↑: \(window.selectedTab.url.absoluteString)  \(crumbs())")
                window.goUp(nil)
                s.note("    ⌘↑: \(window.selectedTab.url.absoluteString)")
                if let server = SSHAddress(url: share.remount)?.server { window.navigate(to: server) }
                s.note("    server's address: \(window.selectedTab.url.absoluteString)")
                next()
            }
        }))
        // rclone gone while WinEx runs (killed, crashed): the folder connected again by itself
        cases.append(("heal", { next in
            guard let volume = Places.mountedShares().first(where: { Places.isSSH($0.remount) })?.volume,
                  let before = SSHFolders.mounts[volume.standardizedFileURL.path]?.pid else { s.note("[heal] nothing mounted"); return next() }
            s.note("[heal] expect: rclone killed → the folder connected again within ~10 s, the tab showing it")
            s.window?.navigate(to: volume)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                let crumbs = s.find(BreadcrumbBar.self, in: s.window?.window?.contentView)?.crumbs.map(\.title) ?? []
                s.note("    crumbs: \(crumbs)")
                kill(before, SIGKILL)
                DispatchQueue.main.asyncAfter(deadline: .now() + 14) {
                    let after = SSHFolders.mounts[volume.standardizedFileURL.path]?.pid
                    s.note("    mounted \(MountTable.isMountPoint(volume)), rclone \(before) → \(after.map(String.init) ?? "none") (alive \(after.map(SSHMounter.isOurRclone) ?? false)), tab \(s.window?.selectedTab.url.absoluteString ?? "no window"), windows \(NSApp.windows.filter(\.isVisible).map(\.title)), items \(s.names().count)")
                    next()
                }
            }
        }))
        // Launched again after "unknown-host"/"password" with WINEX_SSH_KEEP: connected again by itself
        cases.append(("restore", { next in
            s.note("[restore] expect: the folder left connected is connected again, nothing asked")
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                let ssh = Places.mountedShares().filter { Places.isSSH($0.remount) }
                s.note("    connected: \(ssh.map { $0.remount.absoluteString }); tab: \(s.window?.selectedTab.url.path ?? "-")")
                s.note("    silent failures: \(SSHMounter.debugSilentLog)")
                next()
            }
        }))
        cases.append(("eject", { next in
            guard let address = SSHAddress("ssh://" + server + "/config/projects") else { return next() }
            s.note("[eject] expect: ⏏ with a tab in the folder unmounts it; connecting again puts the server back")
            SSHMounter.mount(address) { volume in
                guard let volume else { s.note("    not mounted"); return next() }
                s.window?.navigate(to: volume)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    Places.disconnect(address.server)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                        s.note("    after ⏏: mounted \(MountTable.isMountPoint(volume)), tab \(s.window?.selectedTab.url.absoluteString ?? "-"), connected \(ServerShares.connected.map(\.absoluteString))")
                        SSHMounter.mount(address) { again in
                            s.note("    again: \(again?.path ?? "not mounted"), connected \(ServerShares.connected.map(\.absoluteString)), folders \(SSHFolders.all.map(\.url.absoluteString))")
                            next()
                        }
                    }
                }
            }
        }))
        // How long a folder takes to show: WINEX_TIME_PATH
        cases.append(("timing", { next in
            guard let path = environment["WINEX_TIME_PATH"] else { return next() }
            for round in 0..<2 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(round) * 12) { MainActor.assumeIsolated {
                    let started = Date()
                    s.window?.navigate(to: URL(fileURLWithPath: path))
                    @MainActor func poll() {
                        let count = s.names().count
                        if count > 0 || Date().timeIntervalSince(started) > 30 {
                            s.note("[timing] round \(round): \(count) items after \(String(format: "%.2f", Date().timeIntervalSince(started))) s")
                            if round == 1 { next() } else { s.window?.navigate(to: FileManager.default.homeDirectoryForCurrentUser) }
                            return
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { MainActor.assumeIsolated { poll() } }
                    }
                    poll()
                } }
            }
        }))
        cases.append(("keychain", { next in
            let host = "winex-scenario.invalid"
            SSHKeychain.save("p a\"ss", host: host, port: 22, user: "tester")
            s.note("[keychain] read back: \(SSHKeychain.password(host: host, port: 22, user: "tester") ?? "nil")  expect p a\"ss")
            let raw = SSHTools.run("/usr/bin/security", ["-i"], input: "\"add-internet-password\" \"-U\" \"-s\" \"x.invalid\" \"-a\" \"t\" \"-r\" \"ssh \" \"-P\" \"22\" \"-T\" \"/usr/bin/security\" \"-w\" \"p\"", timeout: 10)
            s.note("    raw add: status \(raw.status) out «\(raw.output)» err «\(raw.errors)»")
            SSHKeychain.delete(host: host, port: 22, user: "tester")
            SSHKeychain.delete(host: "x.invalid", port: 22, user: "t")
            next()
        }))
        // Clicking the SSH server in the sidebar (WINEX_SSH_LIVE with a folder): what happens
        if let live = environment["WINEX_SSH_LIVE"].flatMap(SSHAddress.init) {
            cases.append(("sidebarclick", { next in
                SSHFolders.add(live)
                ServerShares.setConnected(live.server, true)
                answers = []
                let terminals = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == "com.apple.Terminal" }.count
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    guard let outline = s.findAll(NSOutlineView.self, in: s.window?.window?.contentView ?? NSView()).first(where: { $0.dataSource is SidebarViewController }) else { s.note("    no sidebar"); return next() }
                    let row = (0..<outline.numberOfRows).first { (outline.item(atRow: $0) as? SidebarViewController.Item)?.url.scheme == "ssh" }
                    s.note("[sidebarclick] row \(row.map(String.init) ?? "none"): \(row.flatMap { (outline.item(atRow: $0) as? SidebarViewController.Item)?.url.absoluteString } ?? "")")
                    s.note("    only folder: \(SSHFolders.onlyFolder(on: live.server)?.url.absoluteString ?? "none")")
                    if let row { outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        let bar = s.findAll(NSTextField.self, in: s.window?.window?.contentView ?? NSView()).map(\.stringValue).filter { $0.hasPrefix("Подключ") }
                        s.note("    right after the click: tab \(s.window?.selectedTab.url.absoluteString ?? "-"), bar \(bar)")
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                        let now = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == "com.apple.Terminal" }.count
                        s.note("    tab: \(s.window?.selectedTab.url.absoluteString ?? "-"); Terminal launched: \(now > terminals)")
                        next()
                    }
                }
            }))
        }
        let chosen = cases.filter { wanted == nil || wanted?.contains($0.name) == true || ($0.name == "unmount" && environment["WINEX_SSH_KEEP"] == nil) }
        func step(_ index: Int) {
            guard index < chosen.count else {
                // WINEX_SSH_KEEP: left mounted, to see rclone outlive WinEx
                if environment["WINEX_SSH_KEEP"] != nil {
                    SSHMounter.dialogHook = nil
                    s.note("done (kept mounted)")
                    NSApp.terminate(nil)
                    return
                }
                unmountAll {
                    SSHKeychain.delete(host: keychainHost, port: 2222, user: "winex")
                    let usedContainer = chosen.contains { $0.name != "live" && $0.name != "unmount" && $0.name != "look" }
                    if usedContainer { docker("echo 'winex:secret1' | chpasswd") }
                    if usedContainer {
                        docker("mkdir -p /config/.ssh && echo \"$PUBLIC_KEY\" > /config/.ssh/authorized_keys && chown -R 1000:1000 /config/.ssh && chmod 600 /config/.ssh/authorized_keys")
                    }
                    SSHMounter.dialogHook = nil
                    s.note("done")
                    NSApp.terminate(nil)
                }
                return
            }
            chosen[index].run { DispatchQueue.main.async { step(index + 1) } }
        }
        step(0)
    }
}
#endif

import AppKit

/// A folder on a computer reached over SSH: `ssh://user@host:port/path`, as WinEx keeps it, and
/// `user@host:path` as `scp` spells it. The path is the server's: "" is the home
/// folder, "docs" a folder in it (`ssh://host/~/docs`), "/var/www" a folder from the root.
struct SSHAddress: Hashable {
    var user: String?
    var host: String
    var port: Int?
    var path: String

    init(user: String?, host: String, port: Int?, path: String) {
        self.user = user.flatMap { $0.isEmpty ? nil : $0 }
        self.host = host
        self.port = port == 22 ? nil : port
        // "~" and "~/" are the home folder; "/~/docs" (from an address) is "docs" in it
        var path = path
        if path.hasPrefix("/~") { path.removeFirst() }
        if path == "~" || path == "~/" { path = "" }
        if path.hasPrefix("~/") { path.removeFirst(2) }
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        self.path = path
    }

    /// `ssh://` and `sftp://` addresses, and `user@host:path` / `host:/path` / `user@host:` as `scp`
    /// takes them. Without the colon ("nas.local", "user@nas.local") it's a file server's (smb),
    /// as in Finder.
    init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = text.lowercased()
        if lowered.hasPrefix("ssh://") || lowered.hasPrefix("sftp://") {
            guard let components = URLComponents(string: text),
                  let host = components.percentEncodedHost.flatMap({ $0.removingPercentEncoding }), !host.isEmpty else { return nil }
            self.init(user: components.user, host: host.trimmingCharacters(in: ["[", "]"]), port: components.port,
                      path: components.path.removingPercentEncoding ?? components.path)
            return
        }
        guard !text.contains("://"), !text.contains(" ") || text.contains(":") else { return nil }
        // user@host:path, host:path, user@host
        var rest = Substring(text)
        var user: String?
        if let at = rest.firstIndex(of: "@") {
            user = String(rest[..<at])
            rest = rest[rest.index(after: at)...]
        }
        var host: String
        var path = ""
        if rest.hasPrefix("[") , let close = rest.firstIndex(of: "]") {
            // [::1]:path
            host = String(rest[rest.index(after: rest.startIndex)..<close])
            let after = rest[rest.index(after: close)...]
            if after.hasPrefix(":") { path = String(after.dropFirst()) }
        } else if let colon = rest.firstIndex(of: ":") {
            host = String(rest[..<colon])
            path = String(rest[rest.index(after: colon)...])
            // "nas.local:445" is a server's port, not a folder
            if !path.isEmpty, path.allSatisfy(\.isNumber) { return nil }
        } else {
            // "user@nas.local" without a colon is a file server's login, as in Finder
            return nil
        }
        guard !host.isEmpty, !host.contains("/"), user?.isEmpty != true else { return nil }
        self.init(user: user, host: host, port: nil, path: path)
    }

    /// `ssh://user@host:port/path` (`/~/docs` for a folder in the home one, `/~` for home itself:
    /// with no path at all it would be the server, shown as the list of its folders).
    var url: URL {
        var components = URLComponents()
        components.scheme = "ssh"
        components.user = user
        components.host = host.contains(":") ? "[\(host)]" : host
        components.port = port
        components.path = path.isEmpty ? "/~" : path.hasPrefix("/") ? path : "/~/" + path
        return components.url ?? URL(string: "ssh://\(host)") ?? Places.networkURL
    }

    init?(url: URL) {
        guard url.scheme == "ssh" || url.scheme == "sftp" else { return nil }
        self.init(url.absoluteString)
    }

    /// The computer itself: `ssh://host:port` (shown as the list of its folders).
    var server: URL {
        var components = URLComponents()
        components.scheme = "ssh"
        components.host = host.contains(":") ? "[\(host)]" : host
        components.port = port
        return components.url ?? Places.networkURL
    }

    /// `user@host`, as ssh takes it.
    var sshTarget: String { (user.map { $0 + "@" } ?? "") + host }

    /// How the folder is listed on its server's page: «Домашняя папка», "~/docs", "/var/www".
    var folderTitle: String {
        path.isEmpty ? L("Домашняя папка") : path == "/" ? L("Весь сервер («/»)") : path.hasPrefix("/") ? path : "~/" + path
    }

    /// The name its mounted folder goes by in WinEx (tab, path): the server's for its home folder
    /// or its root, else the folder's own.
    var displayName: String {
        path.isEmpty || path == "/" ? ServerLook.name(of: server) : (path as NSString).lastPathComponent
    }

    /// The volume's name: the folder's ("www"), the server's for its home folder.
    var volumeName: String {
        if path.isEmpty || path == "/" { return Places.serverName(of: server) ?? host }
        return (path as NSString).lastPathComponent
    }

    /// The same folder, however the address was spelled.
    func isSameFolder(as other: SSHAddress) -> Bool {
        host.caseInsensitiveCompare(other.host) == .orderedSame && port == other.port && path == other.path
            && (user == nil || other.user == nil || user == other.user)
    }
}

/// Why an SSH connection didn't come up, read from what ssh, sftp and rclone say.
enum SSHFailure: Equatable {
    /// "Permission denied (publickey,password)": what the server would take instead.
    case denied(methods: [String])
    case unknownHost
    case hostKeyChanged
    case notFound
    case refused
    case timedOut
    /// Connected, but the server never said anything ("banner exchange"): it's there, busy or hung.
    case notAnswering
    case noSFTP
    case noSuchFolder
    case notAFolder
    /// The server hung up before logging in (too many tries lately: OpenSSH shuts its door for a while).
    case closed
    /// macOS couldn't mount the folder rclone serves.
    case mountFailed(String)
    case other(String)

    /// The server out of reach (another network, asleep, gone for a while), not something to fix.
    var isTheNetwork: Bool {
        switch self {
        case .timedOut, .notFound, .refused, .notAnswering, .closed, .mountFailed, .other: true
        case .denied, .unknownHost, .hostKeyChanged, .noSFTP, .noSuchFolder, .notAFolder: false
        }
    }

    static func classify(_ output: String) -> SSHFailure {
        let text = output.lowercased()
        if text.contains("remote host identification has changed") || text.contains("host key for") && text.contains("has changed") {
            return .hostKeyChanged
        }
        if text.contains("host key verification failed") || text.contains("host key is known for") {
            return .unknownHost
        }
        if let range = output.range(of: #"Permission denied \(([^)]*)\)"#, options: .regularExpression) {
            let inside = output[range].drop { $0 != "(" }.dropFirst().dropLast()
            return .denied(methods: inside.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        }
        if text.contains("permission denied") && !text.contains(": permission denied") { return .denied(methods: []) }
        // rclone's own ssh, with a password the server didn't take
        if text.contains("unable to authenticate") || text.contains("handshake failed") && text.contains("message type") {
            return .denied(methods: ["password"])
        }
        if text.contains("could not resolve hostname") || text.contains("nodename nor servname") { return .notFound }
        if text.contains("connection refused") { return .refused }
        if text.contains("banner exchange") { return .notAnswering }
        if text.contains("timed out") || text.contains("no route to host") || text.contains("network is unreachable")
            || text.contains("host is down") || text.contains("timeout waiting for prompt") {
            return .timedOut
        }
        // (rclone's own ssh doesn't pass on what the server said: an sftp-server not started is
        // "couldn't initialise SFTP" with the connection closed)
        if text.contains("subsystem request failed") || text.contains("sftp-server not found")
            || text.contains("couldn't initialise sftp") {
            return .noSFTP
        }
        if text.contains(": no such file or directory") || text.contains("directory not found") || text.contains("object not found") {
            return .noSuchFolder
        }
        if text.contains(": not a directory") || text.contains("is not a directory") { return .notAFolder }
        if text.contains("connection closed by") || text.contains("connection reset by") {
            return .closed
        }
        if text.contains("mount failed") {
            return .mountFailed(output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return .other(output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// What ssh or rclone said, without rclone's notices and timestamps: the lines that matter.
    static func readable(_ output: String) -> String {
        output.split(separator: "\n").compactMap { line -> String? in
            var line = line.replacingOccurrences(of: "Enter SFTP password:", with: "").trimmingCharacters(in: .whitespaces)
            if line.contains(" NOTICE: ") || line.isEmpty { return nil }
            // "2026/11/12 22:50:53 CRITICAL: Failed to create file system for …: NewFs: …" → the cause
            if let range = line.range(of: #"^\d{4}/\d\d/\d\d \d\d:\d\d:\d\d [A-Z]+: "#, options: .regularExpression) {
                line.removeSubrange(range)
            }
            if let cause = line.range(of: "NewFs: ") { line = String(line[cause.upperBound...]) }
            return line
        }.joined(separator: "\n")
    }

    /// The server would take a password (`denied` without a list: it didn't say — try one).
    var allowsPassword: Bool {
        guard case .denied(let methods) = self else { return false }
        return methods.isEmpty || methods.contains("password") || methods.contains("keyboard-interactive")
    }
}

/// Passwords for SSH servers, in the login keychain as internet passwords («SSH»), as other SSH
/// tools keep them. Written and read through Apple's `security` tool, which the item trusts: WinEx
/// is signed with its own certificate, and an item WinEx itself owned would make macOS ask for the
/// keychain password after every update of WinEx. (Blocking: off the main thread when it can be.)
enum SSHKeychain {
    private static func item(host: String, port: Int?, user: String) -> [String] {
        ["-s", host.lowercased(), "-a", user, "-r", "ssh ", "-P", String(port ?? 22)]
    }

    /// One at a time, in order: a password saved in the background is there for the next read.
    private static let queue = DispatchQueue(label: "WinEx.SSHKeychain")

    static func password(host: String, port: Int?, user: String) -> String? {
        queue.sync { read(host: host, port: port, user: user) }
    }

    private static func read(host: String, port: Int?, user: String) -> String? {
        let result = SSHTools.run("/usr/bin/security", ["find-internet-password"] + item(host: host, port: port, user: user) + ["-w"], timeout: 10)
        guard result.status == 0 else { return nil }
        var password = result.output
        if password.hasSuffix("\n") { password.removeLast() }
        return password
    }

    static func save(_ password: String, host: String, port: Int?, user: String) {
        queue.async { write(password, host: host, port: port, user: user) }
    }

    private static func write(_ password: String, host: String, port: Int?, user: String) {
        // On stdin (`security -i`), never on a command line: quotes and backslashes escaped
        func quoted(_ value: String) -> String {
            "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        let words = ["add-internet-password", "-U"] + item(host: host, port: port, user: user)
            + ["-l", "\(host) (SSH, WinEx)", "-T", "/usr/bin/security", "-w", password]
        _ = SSHTools.run("/usr/bin/security", ["-i"], input: words.map(quoted).joined(separator: " "), timeout: 10)
    }

    static func delete(host: String, port: Int?, user: String) {
        queue.async { _ = SSHTools.run("/usr/bin/security", ["delete-internet-password"] + item(host: host, port: port, user: user), timeout: 10) }
    }
}

/// Runs the system's ssh tools (blocking: off the main thread).
enum SSHTools {
    struct Result {
        let status: Int32
        let output: String
        let errors: String
    }

    /// Never a prompt in a terminal that isn't there; ~/.ssh/config and the agent as in Terminal.
    static var environment: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["SSH_ASKPASS_REQUIRE"] = "never"
        environment.removeValue(forKey: "DISPLAY")
        return environment
    }

    /// Runs `tool` to its end, with `input` on its stdin, given up after `timeout` seconds — or
    /// as soon as what it has said so far makes `abortWhen` true (nothing more will come of it).
    static func run(_ tool: String, _ arguments: [String], input: String? = nil, data: Data? = nil,
                    extraEnvironment: [String: String] = [:], timeout: TimeInterval = 30,
                    abortWhen: ((_ said: String, _ elapsed: TimeInterval) -> Bool)? = nil) -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        // Output to files, not pipes: nothing a long-lived child keeps open can hold this up
        let folder = FileManager.default.temporaryDirectory
        let outURL = folder.appendingPathComponent("winex-ssh-\(UUID().uuidString).out")
        let errURL = folder.appendingPathComponent("winex-ssh-\(UUID().uuidString).err")
        FileManager.default.createFile(atPath: outURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
        FileManager.default.createFile(atPath: errURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
        defer {
            try? FileManager.default.removeItem(at: outURL)
            try? FileManager.default.removeItem(at: errURL)
        }
        guard let out = try? FileHandle(forWritingTo: outURL), let err = try? FileHandle(forWritingTo: errURL) else {
            return Result(status: -1, output: "", errors: "")
        }
        process.standardOutput = out
        process.standardError = err
        let stdin = Pipe()
        process.standardInput = input == nil && data == nil ? FileHandle.nullDevice : stdin
        process.environment = environment.merging(extraEnvironment) { $1 }
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do { try process.run() } catch { return Result(status: -1, output: "", errors: error.localizedDescription) }
        try? out.close()
        try? err.close()
        if let input {
            try? stdin.fileHandleForWriting.write(contentsOf: Data((input + "\n").utf8))
            try? stdin.fileHandleForWriting.close()
        } else if let data {
            // (Large: written while it reads, off this thread)
            let writer = stdin.fileHandleForWriting
            DispatchQueue.global(qos: .userInitiated).async {
                try? writer.write(contentsOf: data)
                try? writer.close()
            }
        }
        let started = Date()
        let deadline = Date(timeIntervalSinceNow: timeout)
        while done.wait(timeout: .now() + 0.3) == .timedOut {
            let said = (try? String(contentsOf: errURL, encoding: .utf8)) ?? ""
            if abortWhen?(said, Date().timeIntervalSince(started)) == true {
                process.terminate()
                _ = done.wait(timeout: .now() + 2)
                return Result(status: -1, output: "", errors: said)
            }
            if Date() > deadline {
                process.terminate()
                _ = done.wait(timeout: .now() + 2)
                return Result(status: -1, output: "", errors: said.isEmpty ? "timed out" : said)
            }
        }
        let output = (try? String(contentsOf: outURL, encoding: .utf8)) ?? ""
        let errors = (try? String(contentsOf: errURL, encoding: .utf8)) ?? ""
        return Result(status: process.terminationStatus, output: output, errors: errors)
    }

    /// What ~/.ssh/config makes of `user@host -p port`: the user, the real host name and port.
    static func resolve(_ address: SSHAddress) -> (user: String, host: String, port: Int) {
        var arguments = ["-G"]
        if let port = address.port { arguments += ["-p", String(port)] }
        let result = run("/usr/bin/ssh", arguments + [address.sshTarget], timeout: 5)
        var values: [String: String] = [:]
        for line in result.output.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 1)
            if parts.count == 2, values[String(parts[0])] == nil { values[String(parts[0])] = String(parts[1]) }
        }
        return (values["user"] ?? address.user ?? NSUserName(), values["hostname"] ?? address.host,
                values["port"].flatMap(Int.init) ?? address.port ?? 22)
    }
}

/// The server's keys and ~/.ssh/known_hosts: what's trusted, what the server shows now.
enum SSHHostKeys {
    static var knownHostsFile: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh/known_hosts")
    }

    /// Where ssh keeps the server's keys and under what name, as ~/.ssh/config says
    /// (UserKnownHostsFile, HostKeyAlias) — ~/.ssh/known_hosts and "host" or "[host]:port" by default.
    static func knownHosts(host: String, port: Int) -> (file: URL, name: String) {
        let result = SSHTools.run("/usr/bin/ssh", ["-G", "-p", String(port), host], timeout: 5)
        var file = knownHostsFile, alias: String?
        for line in result.output.split(separator: "\n") {
            let parts = line.split(separator: " ")
            if parts.first == "userknownhostsfile", parts.count > 1 {
                file = URL(fileURLWithPath: (String(parts[1]) as NSString).expandingTildeInPath)
            }
            if parts.first == "hostkeyalias", parts.count > 1 { alias = String(parts[1]) }
        }
        return (file, alias ?? entryName(host: host, port: port))
    }

    /// "host", or "[host]:port" off the standard port — as known_hosts names it.
    static func entryName(host: String, port: Int) -> String {
        port == 22 ? host : "[\(host)]:\(port)"
    }

    /// The server's keys as it shows them now (known_hosts lines).
    static func scan(host: String, port: Int) -> [String] {
        let result = SSHTools.run("/usr/bin/ssh-keyscan", ["-T", "5", "-p", String(port), host], timeout: 15)
        return result.output.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("#") && !$0.isEmpty }
    }

    /// "SHA256:… (ED25519)" for each of the known_hosts `lines`.
    static func fingerprints(_ lines: [String]) -> [String] {
        guard !lines.isEmpty else { return [] }
        let result = SSHTools.run("/usr/bin/ssh-keygen", ["-l", "-f", "-"], input: lines.joined(separator: "\n"), timeout: 5)
        return fingerprintLines(result.output)
    }

    /// The host key algorithms of the keys known_hosts has for the server ("ssh-ed25519"; an RSA
    /// key's three). rclone's own ssh is told them: otherwise it asks the server for another kind
    /// it may also have (RSA) and calls the known one a mismatch.
    static func knownAlgorithms(host: String, port: Int) -> [String] {
        let (file, name) = knownHosts(host: host, port: port)
        let result = SSHTools.run("/usr/bin/ssh-keygen", ["-F", name, "-f", file.path], timeout: 5)
        return algorithms(knownHostsLines: result.output)
    }

    static func algorithms(knownHostsLines output: String) -> [String] {
        var result: [String] = []
        for line in output.split(separator: "\n") where !line.hasPrefix("#") {
            let parts = line.split(separator: " ")
            // (A marker such as "@cert-authority" comes first)
            guard let type = parts.first(where: { $0.hasPrefix("ssh-") || $0.hasPrefix("ecdsa-") || $0.hasPrefix("sk-") }).map(String.init) else { continue }
            let algorithms = type == "ssh-rsa" ? ["rsa-sha2-512", "rsa-sha2-256", "ssh-rsa"] : [type]
            for algorithm in algorithms where !result.contains(algorithm) { result.append(algorithm) }
        }
        return result
    }

    /// The fingerprints known_hosts has for the server.
    static func known(host: String, port: Int) -> [String] {
        let (file, name) = knownHosts(host: host, port: port)
        let result = SSHTools.run("/usr/bin/ssh-keygen", ["-l", "-F", name, "-f", file.path], timeout: 5)
        return fingerprintLines(result.output)
    }

    /// ssh-keygen's "256 SHA256:abc host (ED25519)" → "SHA256:abc (ED25519)".
    static func fingerprintLines(_ output: String) -> [String] {
        output.split(separator: "\n").compactMap { line in
            guard !line.hasPrefix("#") else { return nil }
            let parts = line.split(separator: " ")
            guard let print = parts.first(where: { $0.hasPrefix("SHA256:") }) else { return nil }
            return String(print) + (parts.last.map { $0.hasPrefix("(") ? " " + $0 : "" } ?? "")
        }
    }

    /// Trusts the keys the server showed: added to known_hosts (the old ones of that server
    /// removed first when `replacing`).
    static func trust(_ lines: [String], host: String, port: Int, replacing: Bool) -> Bool {
        let fm = FileManager.default
        let (knownHostsFile, name) = knownHosts(host: host, port: port)
        // (keyscan names them by the address; under HostKeyAlias ssh looks for the alias)
        let defaultName = entryName(host: host, port: port)
        let lines = name == defaultName ? lines : lines.map { line in
            line.hasPrefix(defaultName + " ") ? name + line.dropFirst(defaultName.count) : line
        }
        let folder = knownHostsFile.deletingLastPathComponent()
        if !fm.fileExists(atPath: folder.path) {
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        if replacing, fm.fileExists(atPath: knownHostsFile.path) {
            _ = SSHTools.run("/usr/bin/ssh-keygen", ["-R", name, "-f", knownHostsFile.path], timeout: 5)
        }
        if !fm.fileExists(atPath: knownHostsFile.path) {
            fm.createFile(atPath: knownHostsFile.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let handle = try? FileHandle(forWritingTo: knownHostsFile) else { return false }
        defer { try? handle.close() }
        do {
            let end = try handle.seekToEnd()
            var text = lines.joined(separator: "\n") + "\n"
            // (A file not ending in a new line: ours starts on one)
            if end > 0, let last = try? Data(contentsOf: knownHostsFile).last, last != UInt8(ascii: "\n") { text = "\n" + text }
            try handle.write(contentsOf: Data(text.utf8))
            return true
        } catch {
            return false
        }
    }
}

/// The SSH folders WinEx connected to: listed on their server's page and in the sidebar until
/// disconnected, as a file server's shares are — after WinEx restarts too.
enum SSHFolders {
    private static let key = "sshFolders"
    private static let authKey = "sshAuthMethods"

    static var all: [SSHAddress] {
        (AppDefaults.store.stringArray(forKey: key) ?? []).compactMap(SSHAddress.init)
    }

    static func folders(on server: URL) -> [SSHAddress] {
        all.filter { Places.sameServer($0.server, server) && $0.port == SSHAddress(url: server)?.port }
    }

    /// The folders to connect again when WinEx starts (those connected when it quit).
    private static let restoreKey = "sshRestore"

    static func restoreLater(_ address: SSHAddress) {
        var list = AppDefaults.store.stringArray(forKey: restoreKey) ?? []
        if !list.contains(address.url.absoluteString) { list.append(address.url.absoluteString) }
        AppDefaults.store.set(list, forKey: restoreKey)
    }

    static func takeToRestore() -> [SSHAddress] {
        let list = AppDefaults.store.stringArray(forKey: restoreKey) ?? []
        AppDefaults.store.removeObject(forKey: restoreKey)
        return list.compactMap(SSHAddress.init)
    }

    /// Tabs that were in an SSH folder not mounted (yet) when they opened: where they were, so
    /// they go back once it's connected again.
    nonisolated(unsafe) static var waitingTabs: [String: URL] = [:]

    /// The one folder connected on an SSH computer (remembered or mounted), if there's just one.
    static func onlyFolder(on server: URL) -> SSHAddress? {
        var folders = folders(on: server)
        for share in Places.mountedShares(on: server) {
            if let address = SSHAddress(url: share.remount), !folders.contains(where: { $0.isSameFolder(as: address) }) {
                folders.append(address)
            }
        }
        return folders.count == 1 ? folders.first : nil
    }

    static func add(_ address: SSHAddress) {
        var list = all.filter { !$0.isSameFolder(as: address) }
        list.append(address)
        AppDefaults.store.set(list.map(\.url.absoluteString), forKey: key)
    }

    static func remove(on server: URL) {
        let kept = all.filter { !(Places.sameServer($0.server, server) && $0.port == SSHAddress(url: server)?.port) }
        AppDefaults.store.set(kept.map(\.url.absoluteString), forKey: key)
    }

    /// How WinEx got in last time («key» or «password»), by `user@host:port`: then a failure
    /// can say what changed.
    static func lastAuth(_ account: String) -> String? {
        (AppDefaults.store.dictionary(forKey: authKey) as? [String: String])?[account]
    }

    /// Servers whose SFTP is reached by starting sftp-server (their subsystem is off).
    private static let startsSFTPKey = "sshStartsSFTP"

    static func startsSFTP(_ account: String) -> Bool {
        (AppDefaults.store.stringArray(forKey: startsSFTPKey) ?? []).contains(account)
    }

    static func setStartsSFTP(_ on: Bool, for account: String) {
        var list = Set(AppDefaults.store.stringArray(forKey: startsSFTPKey) ?? [])
        if on { list.insert(account) } else { list.remove(account) }
        AppDefaults.store.set(list.sorted(), forKey: startsSFTPKey)
    }

    static func setLastAuth(_ method: String, for account: String) {
        var all = (AppDefaults.store.dictionary(forKey: authKey) as? [String: String]) ?? [:]
        all[account] = method
        AppDefaults.store.set(all, forKey: authKey)
    }

    /// The SSH folders mounted now, by mount point: the address, and the rclone serving it
    /// (WinEx's own NFS server on 127.0.0.1 — the volume itself only says "127.0.0.1:/").
    private static let mountsKey = "sshMounts"

    struct Mount {
        let address: URL
        /// Its rclone.
        let pid: Int32
        /// Its connection's ssh (0: none).
        let keeper: Int32
    }

    static func registerMount(_ volume: URL, address: SSHAddress, pid: Int32, keeper: Int32) {
        var mounts = AppDefaults.store.dictionary(forKey: mountsKey) as? [String: [String: Any]] ?? [:]
        mounts[volume.standardizedFileURL.path] = ["address": address.url.absoluteString, "pid": Int(pid), "keeper": Int(keeper)]
        AppDefaults.store.set(mounts, forKey: mountsKey)
        var places = AppDefaults.store.dictionary(forKey: placesKey) as? [String: String] ?? [:]
        places[volume.standardizedFileURL.path] = address.url.absoluteString
        AppDefaults.store.set(places, forKey: placesKey)
    }

    /// Where each SSH folder was mounted, kept after it's unmounted (WinEx unmounts them when it
    /// quits): a tab left in one comes back as its server.
    private static let placesKey = "sshMountPlaces"

    /// The server of the SSH folder `url` was in, when that folder isn't mounted now.
    static func serverOfUnmounted(_ url: URL) -> URL? {
        let path = url.standardizedFileURL.path
        let root = SSHMounter.mountRoot.path
        guard url.isFileURL, path.hasPrefix(root + "/") else { return nil }
        let places = AppDefaults.store.dictionary(forKey: placesKey) as? [String: String] ?? [:]
        guard let (mountPoint, address) = places.first(where: { path == $0.key || path.hasPrefix($0.key + "/") }),
              !MountTable.isMountPoint(URL(fileURLWithPath: mountPoint)) else { return nil }
        return SSHAddress(url: URL(string: address) ?? url)?.server
    }

    nonisolated static var mounts: [String: Mount] {
        let stored = AppDefaults.store.dictionary(forKey: mountsKey) as? [String: [String: Any]] ?? [:]
        return stored.compactMapValues { entry in
            guard let address = (entry["address"] as? String).flatMap(URL.init(string:)), let pid = entry["pid"] as? Int else { return nil }
            return Mount(address: address, pid: Int32(pid), keeper: Int32(entry["keeper"] as? Int ?? 0))
        }
    }

    static func forgetMount(_ path: String) {
        var mounts = AppDefaults.store.dictionary(forKey: mountsKey) as? [String: [String: Any]] ?? [:]
        mounts[path] = nil
        AppDefaults.store.set(mounts, forKey: mountsKey)
    }

    /// The name an SSH folder mounted at `path` goes by (not its mount folder's, "nas 2").
    static func displayName(ofMountPoint path: String) -> String? {
        registeredAddress(atMountPoint: path).flatMap { SSHAddress(url: $0) }?.displayName
    }

    /// A file of a server's /proc, /sys or /dev (its whole disk mounted, "/"): not a file to read
    /// for a preview — /dev/zero never ends, /proc's change as they're read.
    nonisolated static func isSystemPseudoFile(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let root = SSHMounter.mountRoot.path + "/"
        guard url.isFileURL, path.hasPrefix(root) else { return false }
        let inside = path.dropFirst(root.count).split(separator: "/", maxSplits: 2).map(String.init)
        guard inside.count >= 2, ["proc", "sys", "dev"].contains(inside[1]),
              let address = mounts[root + inside[0]].flatMap({ SSHAddress(url: $0.address) }) else { return false }
        return address.path == "/"
    }

    static func registeredAddress(atMountPoint path: String) -> URL? {
        guard path.hasPrefix(SSHMounter.mountRoot.path) else { return nil }
        return mounts[path]?.address
    }
}

/// Mounts SSH folders: rclone (inside WinEx) logs in over SFTP and serves the folder as NFS on
/// 127.0.0.1, which macOS mounts by itself — nothing to install, no system extension to allow.
/// A key from ~/.ssh or the agent first (through the system's ssh, with ~/.ssh/config), then the
/// password saved in the keychain, then the user's — and says what went wrong when the password
/// changed, the key isn't taken any more or the server's key isn't the one trusted.
@MainActor
enum SSHMounter {
    nonisolated static var rclone: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/rclone") }

    /// The copy rclone runs from: outside WinEx.app, or macOS takes it for WinEx itself and the
    /// Dock shows WinEx running after it quit (rclone stays while a folder is mounted).
    nonisolated static var runningRclone: URL {
        let copy = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/WinEx/bin/rclone")
        let fm = FileManager.default
        let source = try? fm.attributesOfItem(atPath: rclone.path)
        let current = try? fm.attributesOfItem(atPath: copy.path)
        // (Copied again when WinEx brings another one; a running copy keeps its old file)
        if current == nil || current?[.size] as? Int != source?[.size] as? Int
            || current?[.modificationDate] as? Date != source?[.modificationDate] as? Date {
            try? fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.removeItem(at: copy)
            do { try fm.copyItem(at: rclone, to: copy) } catch { return rclone }
        }
        return copy
    }

    /// Where WinEx mounts SSH folders (folders of the user's: no administrator needed).
    nonisolated static var mountRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/WinEx/SSH")
    }

    nonisolated static var logRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/WinEx/SSH")
    }

    /// The folder, mounted if it isn't (asking what's needed), or nil. `silent`: nothing asked or
    /// shown — with a key or the saved password, or not at all (WinEx starting).
    static func mount(_ address: SSHAddress, silent: Bool = false, completion: @escaping @MainActor (URL?) -> Void) {
        if let volume = existingMount(for: address) {
            // (Still mounted — after ⏏ couldn't let it go: it's back in the sidebar all the same)
            SSHFolders.add(address)
            ServerShares.setConnected(address.server, true)
            return completion(volume)
        }
        guard FileManager.default.isExecutableFile(atPath: rclone.path) else {
            if silent { return completion(nil) }
            failed(address, message: L("В этой сборке WinEx нет rclone."), completion: completion)
            return
        }
        Connection(address: address, silent: silent, completion: completion).start()
    }

    /// An SSH folder connected again by itself at launch: windows that were in it go back there.
    static let restored = Notification.Name("WinExSSHFolderRestored")

    /// Unmounted (⏏, Finder, `umount`): its rclone stops, its folders go. Watched from launch,
    /// when the folders left connected last time are connected again.
    static func startWatching() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { _ in
            DispatchQueue.global(qos: .utility).async { reap() }
        }
        let watchdog = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        watchdog.schedule(deadline: .now() + 5, repeating: 5, leeway: .seconds(1))
        watchdog.setEventHandler { watch() }
        DispatchQueue.global(qos: .utility).async {
            reap(rememberingStale: true)
            DispatchQueue.main.async { MainActor.assumeIsolated {
                restoreAtLaunch()
                watchdog.resume()
            } }
        }
        self.watchdog = watchdog
    }

    private static var watchdog: DispatchSourceTimer?

    /// Every few seconds. A folder whose rclone went (killed, crashed) or whose connection did
    /// (the server out of reach: its keep-alives go unanswered) would only make whatever reads
    /// it wait — many seconds each time. It's unmounted, its tabs wait on its server's page, and
    /// it's connected again as soon as it can be: at once after a crash, when the server is back
    /// after a network loss. (Files not sent yet stay in its cache and go then.)
    nonisolated static func watch() {
        let broken = SSHFolders.mounts.filter { path, mount in
            MountTable.isMountPoint(URL(fileURLWithPath: path))
                && (!isOurRclone(mount.pid) || mount.keeper > 0 && !isOurSSH(mount.keeper))
        }
        DispatchQueue.main.async { MainActor.assumeIsolated {
            if !broken.isEmpty { reconnect(broken) }
            retryWaiting()
        } }
    }

    private static func reconnect(_ broken: [String: SSHFolders.Mount]) {
        // (Still those folders: one connected anew at the same place meanwhile isn't touched)
        let fresh = broken.filter { !healing.contains($0.key) && SSHFolders.mounts[$0.key]?.pid == $0.value.pid }
        guard !fresh.isEmpty else { return }
        #if DEBUG
        debugSilentLog.append("reconnecting \(fresh.map { "\(URL(fileURLWithPath: $0.key).lastPathComponent) rclone \(isOurRclone($0.value.pid)) ssh \(isOurSSH($0.value.keeper))" })")
        #endif
        healing.formUnion(fresh.keys)
        for (path, mount) in fresh {
            guard let address = SSHAddress(url: mount.address) else { continue }
            for controller in AppDelegate.shared.windowControllers {
                controller.waitForServer(address.server, volume: URL(fileURLWithPath: path))
            }
        }
        DispatchQueue.global(qos: .utility).async {
            for (path, mount) in fresh where SSHFolders.mounts[path]?.pid == mount.pid {
                // (Forgotten first: the unmount's notification has nothing left to wait for)
                SSHFolders.forgetMount(path)
                // (rclone first: waiting on the server, it would hold the unmount up for seconds)
                if isOurRclone(mount.pid) { kill(mount.pid, SIGTERM) }
                stopConnection(mount)
                _ = SSHTools.run("/sbin/umount", ["-f", path], timeout: 10)
                rmdir(path)
            }
            DispatchQueue.main.async { MainActor.assumeIsolated {
                for (path, mount) in fresh {
                    // (Kept a while: the system's "unmounted" may come later than this, and it's
                    // no disk ejected — its tabs and its server stay)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 10) { healing.remove(path) }
                    if let address = SSHAddress(url: mount.address) { waiting[address.url.absoluteString] = address }
                }
                NotificationCenter.default.post(name: ServerShares.connectionsChanged, object: nil)
                retryWaiting()
            } }
        }
    }

    /// Mount points of folders being unmounted to be connected again: their unmounting isn't a
    /// disk ejected (their tabs stay).
    static var healing: Set<String> = []

    /// Folders to connect again by themselves (WinEx starting, the connection lost), by address.
    static var waiting: [String: SSHAddress] = [:]
    /// Of those, the ones whose server didn't answer last time.
    private static var unreachable: Set<String> = []
    private static var trying: Set<String> = []
    private static var lastTry: [String: Date] = [:]
    /// Why a silent connection failed last, by address.
    static var lastFailure: [String: SSHFailure] = [:]

    /// Each waiting folder tried again — every 10 s while its server is out of reach; given up
    /// when it's not the network (a password changed, a key refused): then the user connects.
    static func retryWaiting() {
        for (key, address) in waiting where !trying.contains(key) && Date().timeIntervalSince(lastTry[key] ?? .distantPast) >= 10 {
            trying.insert(key)
            lastTry[key] = Date()
            mount(address, silent: true) { volume in
                trying.remove(key)
                if let volume {
                    waiting[key] = nil
                    unreachable.remove(key)
                    NotificationCenter.default.post(name: restored, object: volume, userInfo: ["server": address.server])
                } else if lastFailure[key]?.isTheNetwork ?? false {
                    unreachable.insert(key)
                } else {
                    waiting[key] = nil
                    unreachable.remove(key)
                }
                NotificationCenter.default.post(name: ServerShares.connectionsChanged, object: nil)
            }
        }
    }

    /// What the server's page says while its folders wait for it.
    static func waitingNote(for server: URL) -> String? {
        let mine = waiting.filter { Places.sameServer($0.value.server, server) }
        guard !mine.isEmpty else { return nil }
        let name = ServerLook.name(of: server)
        return mine.keys.contains(where: unreachable.contains)
            ? L("Нет связи с «%@». Папки подключатся сами, когда сервер снова будет в сети.", name)
            : L("Подключение к «%@»…", name)
    }

    /// The server ejected: its folders don't wait for it any more.
    static func stopWaiting(on server: URL) {
        for (key, address) in waiting where Places.sameServer(address.server, server) {
            waiting[key] = nil
            unreachable.remove(key)
        }
    }

    /// The SSH folders connected when WinEx quit (or crashed): connected again, silently — and
    /// later, when their server isn't there yet.
    static func restoreAtLaunch() {
        guard Settings.sshFolders else { return }
        for address in SSHFolders.takeToRestore() { waiting[address.url.absoluteString] = address }
        retryWaiting()
    }

    /// An SSH folder about to be connected: whether SSH folders are switched on in Settings — if
    /// not, said so, with a button to Settings.
    static func allowed() -> Bool {
        guard !Settings.sshFolders else { return true }
        let alert = NSAlert()
        alert.messageText = L("Папки по SSH выключены")
        alert.informativeText = L("Подключение папок по SSH пока экспериментальное и работает не всегда стабильно. Его можно включить в Настройках ▸ Основные ▸ «Папки по SSH (экспериментально)».")
        alert.addButton(withTitle: L("Открыть настройки"))
        alert.addButton(withTitle: L("Отменить"))
        if present(alert, "ssh-off") == .alertFirstButtonReturn { AppDelegate.shared.showSettings(tab: .general) }
        return false
    }

    /// Settings ▸ «Папки по SSH» switched off: every SSH computer disconnected, as its ⏏ does
    /// (other apps with their files open are said to lose them first — false: the user kept them).
    static func switchOff() -> Bool {
        let shares = Places.mountedShares().filter { Places.isSSH($0.remount) }
        var servers = ServerShares.connected.filter(Places.isSSH)
        for server in shares.compactMap({ Places.serverRoot($0.remount) })
            where !servers.contains(where: { Places.sameServer($0, server) }) { servers.append(server) }
        // Any connected: asked first, naming them
        if !servers.isEmpty {
            let names = servers.map { "«" + ServerLook.name(of: $0) + "»" }.joined(separator: ", ")
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L("Выключить папки по SSH?")
            alert.informativeText = L("Все серверы, подключённые по SSH, отключатся: %@. Их папки потом нужно будет подключить заново.", names)
            let off = alert.addButton(withTitle: L("Отключить"))
            off.hasDestructiveAction = true
            alert.addButton(withTitle: L("Отменить"))
            guard present(alert, "ssh-switch-off") == .alertFirstButtonReturn else { return false }
        }
        guard mayLeave(shares.map(\.volume), quitting: false) else { return false }
        waiting.removeAll()
        unreachable.removeAll()
        for server in servers {
            let mine = shares.filter { Places.sameServer($0.remount, server) }
            for controller in AppDelegate.shared.windowControllers { controller.leaveServer(server, volumes: mine.map(\.volume)) }
            for share in mine { Places.unmount(share.volume) }
            SSHFolders.remove(on: server)
            ServerShares.setConnected(server, false)
        }
        NotificationCenter.default.post(name: ServerShares.connectionsChanged, object: nil)
        return true
    }

    /// Before quitting or ejecting: other apps with files of these folders open lose them (unsaved
    /// changes with them) — said, and the user chooses. true: go on.
    static func mayLeave(_ volumes: [URL], quitting: Bool) -> Bool {
        let me = ProcessInfo.processInfo.processIdentifier
        var apps: [String] = []
        for volume in volumes {
            // (-b: never waits on the volume itself; files of this volume by its mount point)
            let listed = SSHTools.run("/usr/sbin/lsof", ["-b", "-w", "-F", "pc", "--", volume.path], timeout: 5)
            var pid: Int32 = 0
            for line in listed.output.split(separator: "\n") {
                if line.hasPrefix("p") { pid = Int32(line.dropFirst()) ?? 0 }
                if line.hasPrefix("c"), pid != me, !isOurRclone(pid) {
                    let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? String(line.dropFirst())
                    if !apps.contains(name) { apps.append(name) }
                }
            }
        }
        guard !apps.isEmpty else { return true }
        let names = volumes.compactMap { SSHFolders.displayName(ofMountPoint: $0.standardizedFileURL.path) }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Файлы с «%@» открыты в: %@", names.first ?? "SSH", apps.joined(separator: ", "))
        alert.informativeText = quitting
            ? L("Когда WinEx закроется, папка отключится, и эти программы потеряют доступ к файлам — несохранённые изменения пропадут. Сначала сохраните и закройте их.")
            : L("Папка отключится, и эти программы потеряют доступ к файлам — несохранённые изменения пропадут. Сначала сохраните и закройте их.")
        alert.addButton(withTitle: L("Отменить"))
        let go = alert.addButton(withTitle: quitting ? L("Выйти всё равно") : L("Отключить всё равно"))
        go.hasDestructiveAction = true
        return present(alert, "open-files") == .alertSecondButtonReturn
    }

    /// The server has no SFTP and no sftp-server: whether WinEx may put its own there.
    static func mayInstallSFTPServer(on name: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = L("На «%@» выключен SFTP", name)
        alert.informativeText = L("WinEx работает с файлами на сервере по SFTP. Включите SFTP в настройках сервера — или WinEx скопирует на сервер программу sftp-server из OpenSSH (около 330 КБ, в папку ~/.winex вашей учётной записи) и будет запускать её сам. Больше на сервере ничего не меняется.")
            + "\n\n" + L("Synology: Панель управления ▸ Файловые службы ▸ FTP ▸ «Включить службу SFTP». Linux: установите пакет openssh-sftp-server. Home Assistant: включите «sftp» в настройках дополнения SSH.")
        alert.addButton(withTitle: L("Скопировать и подключить"))
        alert.addButton(withTitle: L("Отменить"))
        return present(alert, "install-sftp") == .alertFirstButtonReturn
    }

    /// Stops the rclone of each SSH folder no longer mounted — once the files written to it have
    /// reached the server; unmounts one whose rclone is gone (WinEx's crash, a kill): an NFS
    /// volume without its server would only answer with errors. At launch those are noted to be
    /// connected again. (Files not sent yet stay in the folder's cache and go when it's connected
    /// again.)
    nonisolated static func reap(rememberingStale: Bool = false) {
        for (path, mount) in SSHFolders.mounts {
            let mountPoint = URL(fileURLWithPath: path)
            let mounted = MountTable.isMountPoint(mountPoint)
            let alive = isOurRclone(mount.pid)
            if mounted, alive { continue }
            let address = SSHAddress(url: mount.address)
            if rememberingStale, mounted, let address { SSHFolders.restoreLater(address) }
            if mounted { _ = SSHTools.run("/sbin/umount", ["-f", path], timeout: 10) }
            if alive {
                if let address { waitForUploads(address, rclone: mount.pid, limit: 3600) }
                kill(mount.pid, SIGTERM)
            }
            stopConnection(mount)
            // (Another reap may have let it go meanwhile — and a new connection taken the place)
            guard SSHFolders.mounts[path]?.pid == mount.pid else { continue }
            SSHFolders.forgetMount(path)
            rmdir(path)
        }
    }

    /// A folder's own ssh connection ended.
    nonisolated static func stopConnection(_ mount: SSHFolders.Mount) {
        if isOurSSH(mount.keeper) { kill(mount.keeper, SIGTERM) }
    }

    /// `pid` is still an ssh of the system's (a folder's connection).
    nonisolated static func isOurSSH(_ pid: Int32) -> Bool {
        guard pid > 0, kill(pid, 0) == 0 else { return false }
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
        return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) } == "/usr/bin/ssh"
    }

    /// Every SSH folder unmounted and its rclone stopped: WinEx quitting (they're WinEx's alone).
    /// WinEx's own windows still hold the folders while it quits, so a small detached shell does
    /// it once WinEx has gone: unmount (forced if it must), then rclone stopped, the folder removed.
    nonisolated static func unmountAll() {
        let me = ProcessInfo.processInfo.processIdentifier
        for (path, mount) in SSHFolders.mounts {
            // Connected again when WinEx starts
            if MountTable.isMountPoint(URL(fileURLWithPath: path)), let address = SSHAddress(url: mount.address) {
                SSHFolders.restoreLater(address)
            }
            func quote(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
            let quoted = quote(path)
            let meta = SSHAddress(url: mount.address).map { quote(cacheFolder($0).appendingPathComponent("vfsMeta").path) } ?? "/nonexistent"
            let rclonePid = isOurRclone(mount.pid) ? mount.pid : 0
            let keeperPid = isOurSSH(mount.keeper) ? mount.keeper : 0
            // (Its shared ssh connection too: left for a minute, macOS would count WinEx running)
            let closing = SSHAddress(url: mount.address).map {
                (["/usr/bin/ssh"] + closeSharedConnection($0)).map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
                    .joined(separator: " ") + " >/dev/null 2>&1"
            } ?? ""
            // rclone stopped only after the unmount and once every file written has reached the
            // server (an hour at most: what's left goes when the folder is connected again)
            let script = """
                while kill -0 \(me) 2>/dev/null; do sleep 0.2; done
                umount \(quoted) 2>/dev/null || { sleep 1; umount \(quoted) 2>/dev/null; } || umount -f \(quoted)
                if [ \(rclonePid) -gt 0 ]; then
                  n=0; while [ $n -lt 3600 ] && kill -0 \(rclonePid) 2>/dev/null && grep -rqsE '"Dirty": *true' \(meta); do sleep 1; n=$((n+1)); done
                  kill \(rclonePid) 2>/dev/null; while kill -0 \(rclonePid) 2>/dev/null; do sleep 0.2; done
                fi
                if [ \(keeperPid) -gt 0 ]; then kill \(keeperPid) 2>/dev/null; fi
                \(closing)
                rmdir \(quoted) 2>/dev/null
                """
            let process = DetachedProcess(URL(fileURLWithPath: "/bin/sh"), ["-c", script], environment: SSHTools.environment, input: nil)
            process?.reapWhenDone()
            SSHFolders.forgetMount(path)
        }
    }

    /// One SSH folder unmounted (⏏), its rclone stopped.
    /// A tab showing it may still hold it for a moment: tried again, then forced (rclone has
    /// written everything a second after each file was closed).
    nonisolated static func unmount(_ volume: URL) -> Bool {
        let path = volume.standardizedFileURL.path
        for attempt in 0..<3 where MountTable.isMountPoint(volume) {
            if attempt > 0 { Thread.sleep(forTimeInterval: 1) }
            _ = SSHTools.run("/sbin/umount", [path], timeout: 10)
        }
        if MountTable.isMountPoint(volume) { _ = SSHTools.run("/sbin/umount", ["-f", path], timeout: 10) }
        reap()
        return !MountTable.isMountPoint(volume)
    }

    /// `pid` is still a running rclone of WinEx's (not another process given the same number).
    nonisolated static func isOurRclone(_ pid: Int32) -> Bool {
        guard pid > 0, kill(pid, 0) == 0 else { return false }
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
        let path = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        return path.hasSuffix("/WinEx/bin/rclone") || path.hasSuffix("/Helpers/rclone")
    }

    /// Where the folder is mounted now, if it is.
    nonisolated static func existingMount(for address: SSHAddress) -> URL? {
        Places.mountedShares().first { share in
            SSHAddress(url: share.remount).map { $0.isSameFolder(as: address) } == true
        }?.volume
    }

    fileprivate static func failed(_ address: SSHAddress, message: String, detail: String? = nil, completion: @escaping @MainActor (URL?) -> Void) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = detail ?? ""
        present(alert, "failure")
        completion(nil)
    }

    /// One connection: tries, asks, tries again.
    @MainActor
    private final class Connection {
        let address: SSHAddress
        let completion: @MainActor (URL?) -> Void
        /// Nothing asked or shown: a key or the saved password, else nothing (WinEx starting).
        let silent: Bool
        /// After ~/.ssh/config: who, where.
        var user = ""
        var host = ""
        var port = 22
        var account: String { "\(user)@\(host.lowercased()):\(port)" }
        /// Keeps itself alive while it works.
        var retained: Connection?
        /// The server's SFTP subsystem is off: sftp-server started as a command (remembered per server).
        var startsSFTP = false
        /// WinEx's own sftp-server tried on the server once in this connection.
        var installedSFTP = false

        init(address: SSHAddress, silent: Bool, completion: @escaping @MainActor (URL?) -> Void) {
            self.address = address
            self.silent = silent
            self.completion = completion
        }

        func start() {
            retained = self
            let address = address
            background({ SSHTools.resolve(address) }) { [self] resolved in
                (user, host, port) = resolved
                startsSFTP = SSHFolders.startsSFTP(account)
                preflight()
            }
        }

        /// The server's key, the keys and the folder, checked with sftp first — quickly, with
        /// nothing started and nothing asked.
        func preflight() {
            let login = login(password: nil)
            background({ SSHMounter.check(login) }) { [self] problem in
                guard let problem else { return attempt(password: nil, savedPassword: false, save: false) }
                failed(SSHFailure.classify(problem), output: problem, password: nil, savedPassword: false, save: false)
            }
        }

        func login(password: String?) -> SSHMounter.Login {
            var login = SSHMounter.Login(address: address, user: user, host: host, port: port, password: password)
            login.startsSFTP = startsSFTP
            login.interactive = !silent
            return login
        }

        func finish(_ volume: URL?) {
            SSHMounter.lastFailure[address.url.absoluteString] = volume == nil ? lastFailure ?? .other("") : nil
            completion(volume)
            retained = nil
        }

        private func background<T>(_ work: @escaping @Sendable () -> T, then: @escaping @MainActor (T) -> Void) {
            DispatchQueue.global(qos: .userInitiated).async {
                let value = work()
                DispatchQueue.main.async { MainActor.assumeIsolated { then(value) } }
            }
        }

        /// One try: with the keys (`password` nil) or with a password (checked first, with the
        /// folder, as sftp checked them for the keys).
        func attempt(password: String?, savedPassword: Bool, save: Bool) {
            let login = login(password: password)
            background({ () -> (mounted: URL?, pid: Int32, keeper: Int32, output: String) in
                if password != nil, let problem = SSHMounter.check(login) { return (nil, 0, 0, problem) }
                return SSHMounter.serveAndMount(login)
            }) { [self] result in
                if let mountPoint = result.mounted {
                    succeeded(at: mountPoint, pid: result.pid, keeper: result.keeper, password: password, save: save)
                } else {
                    failed(SSHFailure.classify(result.output), output: result.output, password: password, savedPassword: savedPassword, save: save)
                }
            }
        }

        private func succeeded(at mountPoint: URL, pid: Int32, keeper: Int32, password: String?, save: Bool) {
            SSHFolders.registerMount(mountPoint, address: address, pid: pid, keeper: keeper)
            SSHMounter.waiting[address.url.absoluteString] = nil
            SSHFolders.add(address)
            SSHFolders.setLastAuth(password == nil ? "key" : "password", for: account)
            SSHFolders.setStartsSFTP(startsSFTP, for: account)
            if let password, save { SSHKeychain.save(password, host: host, port: port, user: user) }
            ServerShares.setConnected(address.server, true)
            ServerReachability.reached(address.server)
            finish(mountPoint)
        }

        /// What went wrong last (for a silent connection: whether to try again later).
        var lastFailure: SSHFailure?

        private func failed(_ failure: SSHFailure, output: String, password: String?, savedPassword: Bool, save: Bool) {
            lastFailure = failure
            #if DEBUG
            SSHMounter.debugLastOutput = output
            #endif
            let name = Places.serverName(of: address.server) ?? address.host
            switch failure {
            case .denied:
                if password == nil {
                    // The keys didn't do: a password, if the server takes one
                    let keyWorkedBefore = SSHFolders.lastAuth(account) == "key"
                    guard failure.allowsPassword else {
                        return showFailure(keyWorkedBefore
                            ? L("Сервер «%@» больше не принимает ваш ключ", name)
                            : L("Сервер «%@» пускает только по ключу", name),
                            detail: keyWorkedBefore
                                ? L("Раньше WinEx входил как %@ по ключу из ~/.ssh, теперь сервер его не принимает. Возможно, ключ убрали с сервера или заменили на этом Mac.", user)
                                : L("Подходящего ключа для %@ нет ни в ~/.ssh, ни в ssh-agent. Добавьте свой открытый ключ на сервер (ssh-copy-id) и подключитесь снова.", user))
                    }
                    // (The keychain off the main thread: if macOS asks about it, WinEx doesn't stop)
                    let (host, port, user) = (host, port, user)
                    return background({ SSHKeychain.password(host: host, port: port, user: user) }) { [self] saved in
                        if let saved { return attempt(password: saved, savedPassword: true, save: false) }
                        askPassword(note: keyWorkedBefore
                            ? L("Сервер больше не принимает ваш ключ из ~/.ssh — раньше WinEx входил по нему. Войдите по паролю.")
                            : nil)
                    }
                }
                askPassword(note: savedPassword
                    ? L("Сохранённый в Связке ключей пароль не подошёл — возможно, его сменили. Введите новый.")
                    : L("Неверный пароль. Попробуйте ещё раз."), forgetSaved: savedPassword)
            case .unknownHost, .hostKeyChanged:
                confirmHost(changed: failure == .hostKeyChanged, retry: { [self] in
                    if let password { attempt(password: password, savedPassword: savedPassword, save: save) } else { preflight() }
                })
            case .notFound:
                showFailure(L("Сервер «%@» не найден", address.host), detail: L("Проверьте адрес и подключение к сети."))
            case .refused:
                showFailure(L("«%@» не принимает подключения по SSH", name),
                            detail: L("На порту %@ никто не отвечает. Включён ли на сервере SSH («Удалённый вход» на Mac), и тот ли это порт?", String(port)))
            case .timedOut:
                showFailure(L("Сервер «%@» не отвечает", name), detail: L("Он выключен, в другой сети, или его закрывает брандмауэр."))
            case .notAnswering:
                showFailure(L("Сервер «%@» не отвечает", name),
                            detail: L("Он в сети и принимает подключение, но SSH на нём молчит — сервер перегружен или завис. Подождите немного или перезагрузите его."))
            case .closed:
                showFailure(L("«%@» закрыл соединение", name),
                            detail: L("Сервер оборвал связь до входа. Так бывает после нескольких неудачных попыток подряд: сервер на время перестаёт пускать этот компьютер. Подождите минуту и подключитесь снова."))
            case .noSFTP where !startsSFTP:
                // Turned off on the server: its sftp-server started over SSH instead
                startsSFTP = true
                if let password { attempt(password: password, savedPassword: savedPassword, save: save) } else { preflight() }
            case .noSFTP where !installedSFTP:
                // No sftp-server on the server at all: WinEx's own put there (if the user agrees),
                // then started
                installedSFTP = true
                guard !silent, SSHMounter.mayInstallSFTPServer(on: name) else {
                    return failed(.noSFTP, output: output, password: password, savedPassword: savedPassword, save: save)
                }
                var installing = login(password: password)
                installing.startsSFTP = true
                let login = installing
                background({ SSHMounter.installSFTPServer(login) }) { [self] problem in
                    guard problem == nil else {
                        return failed(.noSFTP, output: problem ?? "", password: password, savedPassword: savedPassword, save: save)
                    }
                    if let password { attempt(password: password, savedPassword: savedPassword, save: save) } else { preflight() }
                }
            case .noSFTP:
                showFailure(L("На «%@» не включён SFTP", name),
                            detail: L("Вход по SSH работает, но сервер не даёт работать с файлами (подсистема sftp).")
                                + "\n\n" + L("Synology: Панель управления ▸ Файловые службы ▸ FTP ▸ «Включить службу SFTP». Linux: установите пакет openssh-sftp-server. Home Assistant: включите «sftp» в настройках дополнения SSH."))
            case .noSuchFolder:
                showFailure(L("На «%@» нет папки «%@»", name, address.folderTitle))
            case .notAFolder:
                showFailure(L("«%@» на «%@» — не папка", address.folderTitle, name))
            case .mountFailed(let message):
                showFailure(L("macOS не смогла подключить папку «%@»", address.folderTitle), detail: message)
            case .other(let message):
                let shown = SSHFailure.readable(message)
                showFailure(L("Не удалось подключиться к «%@».", name), detail: shown.isEmpty ? nil : shown)
            }
        }

        private func showFailure(_ message: String, detail: String? = nil) {
            #if DEBUG
            if silent { SSHMounter.debugSilentLog.append("\(address.url.absoluteString): \(message) \(detail ?? "")") }
            #endif
            if silent { return finish(nil) }
            SSHMounter.failed(address, message: message, detail: detail) { [self] _ in finish(nil) }
        }

        private func askPassword(note: String?, forgetSaved: Bool = false) {
            guard !silent else { return finish(nil) }
            guard let (password, save) = SSHMounter.askPassword(user: user, host: address.host, note: note) else {
                return finish(nil)
            }
            // The old one only goes once the new one has let us in (or isn't to be kept)
            if forgetSaved, !save { SSHKeychain.delete(host: host, port: port, user: user) }
            attempt(password: password, savedPassword: false, save: save)
        }

        /// The server's key: shown the first time (trusted with a click, as ssh asks), a warning
        /// when it changed.
        private func confirmHost(changed: Bool, retry: @escaping @MainActor () -> Void) {
            guard !silent else { return finish(nil) }
            let (host, port) = (self.host, self.port)
            background({ () -> ([String], [String], [String]) in
                let lines = SSHHostKeys.scan(host: host, port: port)
                return (lines, SSHHostKeys.fingerprints(lines), changed ? SSHHostKeys.known(host: host, port: port) : [])
            }) { [self] lines, prints, old in
                guard !lines.isEmpty else {
                    return showFailure(L("Не удалось получить ключ сервера «%@»", address.host))
                }
                let alert = NSAlert()
                let name = Places.serverName(of: address.server) ?? address.host
                if changed {
                    alert.alertStyle = .critical
                    alert.messageText = L("Ключ сервера «%@» изменился", name)
                    alert.informativeText = L("Так бывает, когда сервер переустановили, — но так же выглядит и подмена сервера. Подключайтесь, только если знаете, почему ключ сменился.")
                        + "\n\n" + L("Был:") + "\n" + (old.isEmpty ? "—" : old.joined(separator: "\n"))
                        + "\n\n" + L("Сейчас:") + "\n" + prints.joined(separator: "\n")
                    alert.addButton(withTitle: L("Отменить"))
                    alert.addButton(withTitle: L("Доверять новому ключу"))
                    alert.buttons.last?.hasDestructiveAction = true
                } else {
                    alert.messageText = L("Первое подключение к «%@»", name)
                    alert.informativeText = L("WinEx ещё не знает этот сервер. Отпечаток его ключа:")
                        + "\n\n" + prints.joined(separator: "\n") + "\n\n"
                        + L("Если сомневаетесь, сравните его с отпечатком на самом сервере. После подключения ключ запомнится в ~/.ssh/known_hosts, как в Терминале.")
                    alert.addButton(withTitle: L("Подключить"))
                    alert.addButton(withTitle: L("Отменить"))
                }
                let answer = SSHMounter.present(alert, changed ? "host-key-changed" : "host-key-new")
                let trusted = answer == (changed ? .alertSecondButtonReturn : .alertFirstButtonReturn)
                guard trusted else { return finish(nil) }
                guard SSHHostKeys.trust(lines, host: host, port: port, replacing: changed) else {
                    return showFailure(L("Не удалось записать ключ сервера в ~/.ssh/known_hosts"))
                }
                retry()
            }
        }
    }

    #if DEBUG
    /// Scenarios answer the dialogs themselves: (kind, title, text) → the button (0: the first)
    /// and what's typed.
    static var dialogHook: ((String, String, String) -> (button: Int, text: String?))?
    #endif

    #if DEBUG
    /// What silent connections gave up on (scenarios read it).
    static var debugSilentLog: [String] = []
    /// What ssh, sftp or rclone said when a connection failed last.
    static var debugLastOutput = ""
    #endif

    /// Shows a dialog (or, in a scenario, lets it be answered).
    @discardableResult
    static func present(_ alert: NSAlert, _ kind: String, field: NSTextField? = nil) -> NSApplication.ModalResponse {
        #if DEBUG
        if let dialogHook {
            let answer = dialogHook(kind, alert.messageText, alert.informativeText)
            if let text = answer.text { field?.stringValue = text }
            return NSApplication.ModalResponse(rawValue: NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + answer.button)
        }
        #endif
        return alert.runModal()
    }

    /// The password window: the account, a note (why it's asked again), «Запомнить в Связке ключей».
    static func askPassword(user: String, host: String, note: String?) -> (String, Bool)? {
        let alert = NSAlert()
        alert.messageText = L("Пароль для %@@%@", user, host)
        alert.informativeText = note ?? L("Ключ из ~/.ssh не подошёл — сервер просит пароль.")
        if note != nil { alert.alertStyle = .warning }
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 30, width: 260, height: 24))
        field.placeholderString = L("Пароль")
        let remember = NSButton(checkboxWithTitle: L("Запомнить в Связке ключей"), target: nil, action: nil)
        remember.state = .on
        remember.frame = NSRect(x: 0, y: 0, width: 260, height: 20)
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 56))
        box.addSubview(field)
        box.addSubview(remember)
        alert.accessoryView = box
        alert.addButton(withTitle: L("Подключиться"))
        alert.addButton(withTitle: L("Отменить"))
        alert.window.initialFirstResponder = field
        guard present(alert, "password", field: field) == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return nil }
        return (field.stringValue, remember.state == .on)
    }

    /// A folder of its own to mount on (named as the volume; "www 2" when "www" is taken).
    nonisolated static func newMountPoint(for address: SSHAddress) -> URL {
        let fm = FileManager.default
        try? fm.createDirectory(at: mountRoot, withIntermediateDirectories: true)
        // Empty folders left by volumes gone meanwhile
        for leftover in (try? fm.contentsOfDirectory(at: mountRoot, includingPropertiesForKeys: nil)) ?? []
            where !MountTable.isMountPoint(leftover) && SSHFolders.mounts[leftover.standardizedFileURL.path] == nil {
            rmdir(leftover.path)   // (only empty ones: nothing of the user's is ever deleted)
        }
        let base = address.volumeName.replacingOccurrences(of: "/", with: "-")
        var candidate = mountRoot.appendingPathComponent(base.isEmpty ? address.host : base)
        var number = 2
        // (Nor one a folder being let go still has: it's removed once that folder's files are sent)
        let leaving = Set(SSHFolders.mounts.keys)
        while fm.fileExists(atPath: candidate.path) || leaving.contains(candidate.standardizedFileURL.path) {
            candidate = mountRoot.appendingPathComponent("\(base) \(number)")
            number += 1
        }
        return candidate
    }

    /// Who logs in where, and how.
    struct Login: Sendable {
        let address: SSHAddress
        /// After ~/.ssh/config.
        let user: String
        let host: String
        let port: Int
        /// nil: with the keys, through the system's ssh.
        let password: String?
        /// The server has no SFTP subsystem: its sftp-server started as a command.
        var startsSFTP = false
        /// Questions other than the password (a one-time code) may be asked in a dialog.
        var interactive = false
    }

    /// A server with SFTP turned off often still has the program: it's started over the SSH
    /// connection itself, from the usual places. (Run by `sh`, whatever the user's shell on the
    /// server is — fish or csh wouldn't take this.)
    nonisolated static let sftpServerCommand = remoteShell(
        "for p in /usr/lib/ssh/sftp-server /usr/lib/openssh/sftp-server /usr/libexec/sftp-server /usr/libexec/openssh/sftp-server /usr/lib/sftp-server /usr/local/libexec/sftp-server \"$HOME/.winex/sftp-server\"; do [ -x \"$p\" ] && exec \"$p\"; done; echo \"sftp-server not found\" >&2; exit 127")

    /// `script` as one command for the server's shell, whichever it is: `sh -c '…'`.
    nonisolated static func remoteShell(_ script: String) -> String {
        "sh -c '" + script.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// None anywhere on the server: WinEx's own (OpenSSH's, static, for Linux) copied into
    /// ~/.winex over plain SSH, as VS Code puts its server. nil when it's there; else what went wrong.
    nonisolated static func installSFTPServer(_ login: Login) -> String? {
        let (ssh, environment) = sshArguments(login, master: false)
        let system = SSHTools.run("/usr/bin/ssh", ssh + [remoteShell("uname -sm")], extraEnvironment: environment, timeout: 30)
        guard system.status == 0 else { return system.errors + "\n" + system.output }
        guard let binary = sftpServerBinary(forUname: system.output) else {
            return "sftp-server not found (\(system.output.trimmingCharacters(in: .whitespacesAndNewlines)))"
        }
        // (Runnable by all: on some systems — Synology — files in a home get another owner; it's
        // OpenSSH's own program, nothing secret)
        let install = remoteShell("umask 022 && mkdir -p \"$HOME/.winex\" && cat > \"$HOME/.winex/sftp-server.part\" && chmod 755 \"$HOME/.winex/sftp-server.part\" && mv -f \"$HOME/.winex/sftp-server.part\" \"$HOME/.winex/sftp-server\"")
        let copied = SSHTools.run("/usr/bin/ssh", ssh + [install], data: binary, extraEnvironment: environment, timeout: 120)
        return copied.status == 0 ? nil : copied.errors + "\n" + copied.output
    }

    /// WinEx's sftp-server for a server `uname -sm` describes, if it has one (Linux on Intel or ARM).
    nonisolated static func sftpServerBinary(forUname uname: String) -> Data? {
        let parts = uname.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ")
        let arch: String? = switch parts.last.map(String.init) {
        case "x86_64", "amd64": "amd64"
        case "aarch64", "arm64": "arm64"
        case "armv7l", "armv8l": "armv7"
        default: nil
        }
        guard parts.first == "Linux", let arch else { return nil }
        return try? Data(contentsOf: Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/sftp-server/sftp-server-linux-\(arch)"))
    }

    /// The system's ssh for `login` (with ~/.ssh/config, the agent and known_hosts, as in
    /// Terminal), and what it needs in its environment. With the keys: never asking. With a
    /// password: given by WinEx's askpass, which asks anything else (a one-time code) in a dialog
    /// when the connection may ask. `master`: the folder's own connection, which its rclone's
    /// sessions go through, kept with keep-alives — it ends ~12 s after the server is gone.
    nonisolated static func sshArguments(_ login: Login, master: Bool) -> (arguments: [String], environment: [String: String]) {
        let (options, environment) = sshOptions(login, master: master)
        let (port, destination) = destination(login)
        return (options + (port.map { ["-p", String($0)] } ?? []) + [destination], environment)
    }

    /// sshArguments without where to.
    nonisolated static func sshOptions(_ login: Login, master: Bool) -> (options: [String], environment: [String: String]) {
        var arguments = ["-o", "StrictHostKeyChecking=yes", "-o", "ConnectTimeout=10"]
        var environment: [String: String] = [:]
        if let password = login.password {
            // (BatchMode off before anything else: `sftp -b` turns it on, which silences askpass)
            arguments = ["-o", "BatchMode=no"] + arguments + ["-o", "PubkeyAuthentication=no", "-o", "NumberOfPasswordPrompts=1"]
            environment = ["SSH_ASKPASS": askpass.path, "SSH_ASKPASS_REQUIRE": "force", "WINEX_SSH_SECRET": password,
                           "WINEX_SSH_INTERACTIVE": login.interactive ? "1" : "0"]
        } else {
            arguments += ["-o", "BatchMode=yes"]
        }
        if master {
            arguments += ["-N", "-o", "ControlMaster=yes", "-o", "ControlPersist=no", "-o", "ControlPath=" + controlPath(login.address),
                          "-o", "ServerAliveInterval=4", "-o", "ServerAliveCountMax=3"]
        } else {
            arguments += ["-o", "ControlMaster=no", "-o", "ControlPath=none"]
        }
        return (arguments, environment)
    }

    /// Where to: the address as given with the keys (an alias of ~/.ssh/config stays one), as
    /// resolved with a password (no keys tried).
    nonisolated static func destination(_ login: Login) -> (port: Int?, host: String) {
        login.password != nil ? (login.port, "\(login.user)@\(login.host)") : (login.address.port, login.address.sshTarget)
    }

    /// Answers ssh's questions: the password it was given (in its environment, only for the
    /// connection's ssh); anything else — a one-time code — asked in a dialog when it may ask.
    nonisolated static var askpass: URL {
        let script = """
            #!/bin/sh
            # WinEx: answers ssh's questions (see SSHMounter.askpass)
            case "$1" in
              *assword*) if [ -n "$WINEX_SSH_SECRET" ]; then printf '%s\\n' "$WINEX_SSH_SECRET"; exit 0; fi ;;
            esac
            [ "$WINEX_SSH_INTERACTIVE" = 1 ] || exit 1
            exec /usr/bin/osascript -e 'on run argv' -e 'display dialog (item 1 of argv) default answer "" with hidden answer with title "WinEx" with icon caution' -e 'return text returned of result' -e 'end run' "$1"

            """
        let url = dataRoot.appendingPathComponent("askpass.sh")
        if (try? String(contentsOf: url, encoding: .utf8)) != script {
            try? FileManager.default.createDirectory(at: dataRoot, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: url)
            FileManager.default.createFile(atPath: url.path, contents: Data(script.utf8), attributes: [.posixPermissions: 0o700])
        }
        return url
    }

    /// The server's key, the login and the folder, checked with sftp on a connection of its own —
    /// quickly, nothing started. (Not the folder's shared one: what the server says there — no
    /// SFTP, a key refused — would be told to that connection, not to sftp.) nil when all is well.
    nonisolated static func check(_ login: Login) -> String? {
        var (arguments, environment) = sshOptions(login, master: false)
        let (port, destination) = destination(login)
        // (sftp takes the port as -P; a path for -s: run as a command instead of the subsystem)
        if let port { arguments += ["-P", String(port)] }
        if login.startsSFTP { arguments += ["-s", sftpServerCommand] }
        arguments += ["-b", "-", destination]
        let quoted = login.address.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let commands = login.address.path.isEmpty ? "pwd" : "cd \"\(quoted)\""
        let result = SSHTools.run("/usr/bin/sftp", arguments, input: commands, extraEnvironment: environment, timeout: 60)
        return result.status == 0 ? nil : result.errors + "\n" + result.output
    }

    /// rclone's options: the system's ssh through the folder's shared connection — never a login
    /// of its own (when the connection is gone, it fails at once instead of hanging).
    nonisolated static func sftpArguments(_ login: Login) -> [String] {
        // (An empty settings file of its own: rclone neither reads the user's nor complains)
        let config = dataRoot.appendingPathComponent("rclone.conf").path
        if !FileManager.default.fileExists(atPath: config) {
            try? FileManager.default.createDirectory(at: dataRoot, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: config, contents: Data())
        }
        let (port, destination) = destination(login)
        let ssh = ["ssh", "-o", "ControlMaster=no", "-o", "ControlPath=" + controlPath(login.address), "-o", "BatchMode=yes",
                   "-o", "ConnectTimeout=5", "-o", "StrictHostKeyChecking=yes"] + (port.map { ["-p", String($0)] } ?? []) + [destination]
        // (The server's key is checked by ssh itself, against ~/.ssh/known_hosts)
        var arguments = ["--config", config, "--sftp-ssh", ssh.joined(separator: " "), "--sftp-known-hosts-file", "none"]
        if login.startsSFTP { arguments += ["--sftp-server-command", sftpServerCommand] }
        // No probing the server with commands at the start (which shell, md5sum, sha1sum), and a
        // few sessions at most — a server takes 10 on a connection (sshd's MaxSessions)
        arguments += ["--sftp-shell-type", "unix", "--sftp-disable-hashcheck", "--sftp-connections", "8"]
        return arguments
    }

    /// ":sftp:path" — the folder from the home one ("" is home itself).
    nonisolated static func remote(_ address: SSHAddress) -> String { ":sftp:" + address.path }

    /// The socket of a folder's shared connection: short (a socket's path is at most 104 bytes),
    /// in the user's own temporary folder, one per folder.
    nonisolated static func controlPath(_ address: SSHAddress) -> String {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wx").path
        mkdir(folder, 0o700)
        return folder + "/" + storageKey(address)
    }

    /// 16 hex digits that stand for a folder (who, where, which folder) — FNV-1a, 64-bit.
    nonisolated static func storageKey(_ address: SSHAddress) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        let text = "\(address.user ?? "")@\(address.host.lowercased()):\(address.port ?? 22)/\(address.path)"
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        return String(format: "%016llx", hash)
    }

    /// ssh's arguments that end a folder's shared connection.
    nonisolated static func closeSharedConnection(_ address: SSHAddress) -> [String] {
        ["-o", "ControlPath=" + controlPath(address), "-O", "exit", address.sshTarget]
    }

    /// What WinEx keeps for SSH folders: each folder's write cache (files not yet on the server
    /// stay there until they are, across a quit or a crash) and the "._" files macOS keeps
    /// extended attributes in — tags — which go to this Mac, not the server. Not in Caches:
    /// macOS may empty that.
    nonisolated static var dataRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/WinEx/SSH Data")
    }

    nonisolated static func cacheFolder(_ address: SSHAddress) -> URL {
        dataRoot.appendingPathComponent(storageKey(address)).appendingPathComponent("cache")
    }

    /// Files written to the folder that haven't reached the server yet (their paths in it).
    nonisolated static func pendingUploads(_ address: SSHAddress) -> [String] {
        let meta = cacheFolder(address).appendingPathComponent("vfsMeta")
        guard let walker = FileManager.default.enumerator(at: meta, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        var pending: [String] = []
        for case let url as URL in walker where (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
            guard let text = try? String(contentsOf: url, encoding: .utf8),
                  text.range(of: #""Dirty"\s*:\s*true"#, options: .regularExpression) != nil else { continue }
            // (vfsMeta/<remote>/path)
            let parts = url.path.dropFirst(meta.path.count + 1).split(separator: "/", maxSplits: 1)
            pending.append(parts.count == 2 ? String(parts[1]) : url.lastPathComponent)
        }
        return pending
    }

    /// Waits while `address`'s rclone (`pid`) is still sending files, up to `limit` seconds.
    nonisolated static func waitForUploads(_ address: SSHAddress, rclone pid: Int32, limit: TimeInterval) {
        let deadline = Date(timeIntervalSinceNow: limit)
        while isOurRclone(pid), !pendingUploads(address).isEmpty, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    /// The folder's shared connection started (the login itself), then rclone serving the folder
    /// over NFS on a free port of 127.0.0.1 through it, then mounted there.
    nonisolated static func serveAndMount(_ login: Login) -> (mounted: URL?, pid: Int32, keeper: Int32, output: String) {
        let fm = FileManager.default
        let mountPoint = newMountPoint(for: login.address)
        guard let port = freePort() else { return (nil, 0, 0, "no free port") }
        let data = dataRoot.appendingPathComponent(storageKey(login.address))
        let cache = data.appendingPathComponent("cache"), metadata = data.appendingPathComponent("metadata")
        for folder in [mountPoint, logRoot, cache, metadata] { try? fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        let log = logRoot.appendingPathComponent(mountPoint.lastPathComponent + ".log")
        let keeperLog = logRoot.appendingPathComponent(mountPoint.lastPathComponent + ".ssh.log")
        fm.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600])
        func said() -> String { (try? String(contentsOf: log, encoding: .utf8)) ?? "" }

        // The connection: the login happens here
        _ = SSHTools.run("/usr/bin/ssh", closeSharedConnection(login.address), timeout: 5)
        let (ssh, sshEnvironment) = sshArguments(login, master: true)
        guard let keeper = DetachedProcess(URL(fileURLWithPath: "/usr/bin/ssh"), ssh,
                                           environment: SSHTools.environment.merging(sshEnvironment) { $1 },
                                           input: nil, errorLog: keeperLog) else {
            rmdir(mountPoint.path)
            return (nil, 0, 0, "ssh didn't start")
        }
        let started = Date()
        while SSHTools.run("/usr/bin/ssh", ["-o", "ControlPath=" + controlPath(login.address), "-O", "check", login.address.sshTarget], timeout: 5).status != 0 {
            if !keeper.isRunning || Date().timeIntervalSince(started) > 40 {
                keeper.terminate()
                rmdir(mountPoint.path)
                let output = (try? String(contentsOf: keeperLog, encoding: .utf8)) ?? ""
                return (nil, 0, 0, output.isEmpty ? "timed out" : output)
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        keeper.reapWhenDone(noting: log)

        let arguments = ["serve", "nfs", remote(login.address), "--addr", "127.0.0.1:\(port)",
                         // Written to the server a second after the file is closed; kept here till then
                         "--vfs-cache-mode", "writes", "--vfs-write-back", "1s", "--cache-dir", cache.path,
                         // Written into the file itself, not a new one renamed over it: a script
                         // stays executable, the file keeps its permissions and owner
                         "--inplace",
                         // Changes made elsewhere show within seconds
                         "--dir-cache-time", "5s",
                         "--log-file", log.path, "--log-level", "NOTICE"] + sftpArguments(login)
        // Only this user's calls answered; "._" files kept here (see scripts/rclone-winex/winex.go)
        let environment = SSHTools.environment.merging(["WINEX_NFS_PRIVATE": "1", "WINEX_NFS_APPLEDOUBLE": metadata.path]) { $1 }
        guard let process = DetachedProcess(runningRclone, arguments, environment: environment, input: nil) else {
            keeper.terminate()
            rmdir(mountPoint.path)
            return (nil, 0, 0, "rclone didn't start")
        }
        func giveUp(_ output: String) -> (URL?, Int32, Int32, String) {
            process.terminate()
            keeper.terminate()
            rmdir(mountPoint.path)
            return (nil, 0, 0, output)
        }
        // Serving once it answers on its port
        while !answers(port) {
            if !process.isRunning { return giveUp(said()) }
            if Date().timeIntervalSince(started) > 60 { return giveUp(said() + "\ntimed out") }
            Thread.sleep(forTimeInterval: 0.1)
        }
        // macOS's NFS client, as the user: no administrator, no extension. "soft": if rclone is
        // ever gone, programs get an error instead of hanging on the volume
        // "nobrowse": only WinEx shows it — not Finder, the desktop or Open/Save panels
        // "acdir…": a folder's listing checked again within 1–2 s (changes made on the server show)
        let options = "port=\(port),mountport=\(port),tcp,vers=3,locallocks,soft,intr,timeo=50,retrans=3,acdirmin=1,acdirmax=2,nobrowse"
        let mount = SSHTools.run("/sbin/mount_nfs", ["-o", options, "127.0.0.1:/", mountPoint.path], timeout: 30)
        guard mount.status == 0, MountTable.isMountPoint(mountPoint) else {
            return giveUp("mount failed: " + mount.errors + mount.output)
        }
        process.reapWhenDone(noting: log)
        return (mountPoint, process.pid, keeper.pid, said())
    }

    /// A port of 127.0.0.1 nobody listens on now.
    nonisolated static func freePort() -> Int? {
        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard socket >= 0 else { return nil }
        defer { close(socket) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0 else { return nil }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(socket, $0, &length) }
        }
        return named == 0 ? Int(UInt16(bigEndian: address.sin_port)) : nil
    }

    /// Something listens on 127.0.0.1:`port`.
    nonisolated static func answers(_ port: Int) -> Bool {
        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard socket >= 0 else { return false }
        defer { close(socket) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = UInt16(port).bigEndian
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        } == 0
    }
}

/// A program started in a session of its own (`setsid`): when WinEx quits, macOS ends the
/// processes of its group — rclone, serving a mounted folder, has to stay.
final class DetachedProcess: @unchecked Sendable {
    let pid: pid_t
    private var exited = false
    private let lock = NSLock()

    /// Started with `input` (and a new line) on its stdin, its output thrown away (what it says
    /// on stderr kept in `errorLog`, if given); nil if it didn't start.
    init?(_ executable: URL, _ arguments: [String], environment: [String: String], input: String?, errorLog: URL? = nil) {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
        var fds: [Int32] = [-1, -1]
        if input != nil {
            guard pipe(&fds) == 0 else { return nil }
            posix_spawn_file_actions_adddup2(&actions, fds[0], 0)
        } else {
            posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        }
        posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 2, errorLog?.path ?? "/dev/null", O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        let argv = ([executable.path] + arguments).map { strdup($0) } + [nil]
        let envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }
        var pid: pid_t = 0
        let status = posix_spawn(&pid, executable.path, &actions, &attributes, argv, envp)
        if input != nil { close(fds[0]) }
        guard status == 0 else {
            if input != nil { close(fds[1]) }
            return nil
        }
        self.pid = pid
        if let input, fds[1] >= 0 {
            let data = Array((input + "\n").utf8)
            _ = data.withUnsafeBufferPointer { write(fds[1], $0.baseAddress, $0.count) }
            close(fds[1])
        }
    }

    /// Still running (and, once ended, collected: no zombie left).
    var isRunning: Bool {
        lock.lock(); defer { lock.unlock() }
        if exited { return false }
        var status: Int32 = 0
        let result = waitpid(pid, &status, WNOHANG)
        if result == pid || result == -1 { exited = true; return false }
        return true
    }

    func terminate() {
        guard isRunning else { return }
        kill(pid, SIGTERM)
    }

    /// Collects it whenever it ends, on a thread that waits for that (it may outlive WinEx);
    /// how it ended goes at the end of `log`, if given.
    func reapWhenDone(noting log: URL? = nil) {
        let pid = self.pid
        Thread.detachNewThread {
            var status: Int32 = 0
            guard waitpid(pid, &status, 0) == pid, let log, let file = try? FileHandle(forWritingTo: log) else { return }
            let signal = status & 0x7f
            let how = signal == 0 ? "exited with status \((status >> 8) & 0xff)" : "ended by signal \(signal)"
            _ = try? file.seekToEnd()
            try? file.write(contentsOf: Data("\(Date()) WinEx: process \(pid) \(how)\n".utf8))
            try? file.close()
        }
    }
}

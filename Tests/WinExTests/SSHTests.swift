import Foundation
import Testing
@testable import WinEx

struct SSHAddressTests {
    @Test func readsURLs() throws {
        let home = try #require(SSHAddress("ssh://pi@raspberrypi.local"))
        #expect(home.user == "pi" && home.host == "raspberrypi.local" && home.port == nil && home.path == "")
        // Home is a folder to mount, not the server's list of folders
        #expect(home.url.absoluteString == "ssh://pi@raspberrypi.local/~")
        #expect(!Places.listsShares(home.url) && SSHAddress(url: home.url) == home)

        let www = try #require(SSHAddress("ssh://root@10.0.0.5:2222/var/www"))
        #expect(www.port == 2222 && www.path == "/var/www")
        #expect(www.url.absoluteString == "ssh://root@10.0.0.5:2222/var/www")
        #expect(www.server.absoluteString == "ssh://10.0.0.5:2222")

        // A folder in the home one: "/~/docs" in an address, "docs" for rclone
        let docs = try #require(SSHAddress("ssh://me@host/~/docs"))
        #expect(docs.path == "docs" && SSHMounter.remote(docs) == ":sftp:docs")
        #expect(docs.url.absoluteString == "ssh://me@host/~/docs")
        #expect(SSHAddress(url: docs.url) == docs)

        #expect(SSHAddress("sftp://host/srv/")?.path == "/srv")
        #expect(SSHAddress("ssh://host:22")?.port == nil)
        #expect(SSHAddress("ssh://me@host/My%20Files")?.path == "/My Files")
    }

    @Test func readsScpForms() {
        #expect(SSHAddress("me@host:/var/www")?.path == "/var/www")
        #expect(SSHAddress("me@host:")?.path == "")
        #expect(SSHAddress("host:projects")?.path == "projects")
        #expect(SSHAddress("me@host:~/projects")?.path == "projects")
        #expect(SSHAddress("me@[fe80::1]:/tmp")?.host == "fe80::1")
        // Not SSH: a file server's address, as Finder takes it
        #expect(SSHAddress("nas.local") == nil)
        #expect(SSHAddress("me@nas.local") == nil)
        #expect(SSHAddress("nas.local:445") == nil)
        #expect(SSHAddress("smb://nas.local/share") == nil)
    }

    @Test @MainActor func connectWindowTurnsScpFormsIntoAddresses() {
        #expect(ConnectToServerWindow.normalized("me@host:/srv", ssh: true) == "ssh://me@host/srv")
        // SSH folders switched off (the default): an scp-style address is taken as a server name
        #expect(ConnectToServerWindow.normalized("me@host:/srv", ssh: false) == "smb://me@host:/srv")
        #expect(ConnectToServerWindow.normalized("nas.local") == "smb://nas.local")
        #expect(ConnectToServerWindow.normalized("ssh://host") == "ssh://host")
    }

    @Test func namesAndFolders() throws {
        let www = try #require(SSHAddress("ssh://me@host/var/www"))
        #expect(www.volumeName == "www")
        #expect(SSHAddress("ssh://me@nas.local")?.volumeName == "nas")
        #expect(SSHAddress("ssh://me@host/~/docs")?.folderTitle == "~/docs")
        #expect(www.folderTitle == "/var/www")
        // The same folder whoever is named, but not another folder or port
        #expect(www.isSameFolder(as: try #require(SSHAddress("ssh://host/var/www"))))
        #expect(!www.isSameFolder(as: try #require(SSHAddress("ssh://me@host/var"))))
        #expect(!www.isSameFolder(as: try #require(SSHAddress("ssh://me@host:2222/var/www"))))
    }

    @Test func sshIsAPlaceOfItsOwn() throws {
        let ssh = try #require(URL(string: "ssh://nas.local"))
        let smb = try #require(URL(string: "smb://NAS._smb._tcp.local"))
        #expect(Places.isServer(ssh) && Places.listsShares(ssh))
        #expect(!Places.sameServer(ssh, smb))
        #expect(Places.sameServer(ssh, try #require(URL(string: "ssh://NAS.local:22"))))
        #expect(!Places.sameServer(ssh, try #require(URL(string: "ssh://nas.local:2222"))))
        // Its root folder ("/") is a folder to mount, not the server
        #expect(!Places.listsShares(try #require(URL(string: "ssh://me@nas.local/"))))
        #expect(SSHAddress("ssh://me@nas.local/")?.path == "/")
        // A folder of it isn't a list but a thing to mount
        #expect(!Places.listsShares(try #require(URL(string: "ssh://me@nas.local/var/www"))))
        // Names and icons are kept apart too
        #expect(ServerLook.key(ssh) == "ssh://nas:22")
        #expect(ServerLook.key(smb) == "nas")
        #expect(ServerLook.key(try #require(URL(string: "smb://nas.local"))) == "nas")
    }

    @Test func mountTableReadsSSHVolumes() {
        #expect(MountTable.sshAddress(source: "ssh://me@host/var/www", volume: "/tmp/x")?.absoluteString == "ssh://me@host/var/www")
        #expect(MountTable.sshAddress(source: "/dev/disk3s1", volume: "/nowhere-\(UUID().uuidString)") == nil)
    }
}

struct SSHFailureTests {
    @Test func readsWhatSSHSays() {
        #expect(SSHFailure.classify("me@host: Permission denied (publickey,password,keyboard-interactive).\nremote host has disconnected")
                == .denied(methods: ["publickey", "password", "keyboard-interactive"]))
        #expect(SSHFailure.classify("Permission denied (publickey).").allowsPassword == false)
        #expect(SSHFailure.classify("Permission denied (publickey,password).").allowsPassword)
        #expect(SSHFailure.classify("No ED25519 host key is known for host and you have requested strict checking.\nHost key verification failed.")
                == .unknownHost)
        #expect(SSHFailure.classify("""
            @@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
            @    WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!     @
            @@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
            Host key verification failed.
            """) == .hostKeyChanged)
        #expect(SSHFailure.classify("ssh: Could not resolve hostname nope: nodename nor servname provided, or not known") == .notFound)
        #expect(SSHFailure.classify("ssh: connect to host 10.0.0.5 port 22: Connection refused") == .refused)
        #expect(SSHFailure.classify("ssh: connect to host 10.0.0.9 port 22: Operation timed out") == .timedOut)
        #expect(SSHFailure.classify("subsystem request failed on channel 0") == .noSFTP)
        #expect(SSHFailure.classify("Connection timed out during banner exchange\nConnection to 10.0.0.5 port 22 timed out") == .notAnswering)
        #expect(SSHFailure.classify("Connection closed by 127.0.0.1 port 2222\nConnection closed") == .closed)
        // What rclone says
        #expect(SSHFailure.classify("NewFs: couldn't connect SSH: ssh: handshake failed: ssh: unexpected message type 51 (expected 60)")
                == .denied(methods: ["password"]))
        #expect(SSHFailure.classify("ssh: handshake failed: ssh: unable to authenticate, attempted methods [none password]").allowsPassword)
        #expect(SSHFailure.classify("error listing: directory not found") == .noSuchFolder)
        #expect(SSHFailure.classify("mount failed: mount_nfs: can't mount") == .mountFailed("mount failed: mount_nfs: can't mount"))
        #expect(SSHFailure.classify("host:/nope: No such file or directory") == .noSuchFolder)
        #expect(SSHFailure.classify("host:/etc/hosts: Not a directory") == .notAFolder)
    }

    @Test func readsFingerprints() {
        let output = """
            # host:22 SSH-2.0-OpenSSH_9.9
            256 SHA256:abcDEF123 host (ED25519)
            3072 SHA256:xyz789 host (RSA)
            """
        #expect(SSHHostKeys.fingerprintLines(output) == ["SHA256:abcDEF123 (ED25519)", "SHA256:xyz789 (RSA)"])
        #expect(SSHHostKeys.entryName(host: "h", port: 22) == "h")
        #expect(SSHHostKeys.entryName(host: "h", port: 2222) == "[h]:2222")
    }

    @Test func rcloneArguments() throws {
        let address = try #require(SSHAddress("ssh://me@nas:2222/srv"))
        let withKey = SSHMounter.sftpArguments(.init(address: address, user: "me", host: "nas.local", port: 2222, password: nil))
        // The system's ssh (~/.ssh/config, the agent) through the folder's own connection only:
        // never a login of its own, never asking
        let ssh = zip(withKey, withKey.dropFirst()).first { $0.0 == "--sftp-ssh" }?.1 ?? ""
        #expect(ssh.hasPrefix("ssh ") && ssh.contains("BatchMode=yes") && ssh.contains("ControlMaster=no")
                && ssh.contains("ControlPath=" + SSHMounter.controlPath(address)) && ssh.contains("-p 2222") && ssh.hasSuffix("me@nas"))
        #expect(withKey.contains("--sftp-disable-hashcheck") && withKey.contains("--sftp-connections"))
        #expect(!withKey.contains("--sftp-ask-password"))
        // A password: the same, to the address as ~/.ssh/config resolved it; the password never
        // in the arguments
        let login = SSHMounter.Login(address: address, user: "me", host: "nas.local", port: 2222, password: "secret")
        let withPassword = SSHMounter.sftpArguments(login)
        #expect(!withPassword.joined().contains("secret") && withPassword.joined(separator: " ").contains("me@nas.local"))
        #expect(SSHMounter.remote(address) == ":sftp:/srv")
        // The folder's connection: asks nothing with the keys; with a password, its askpass does
        let (master, environment) = SSHMounter.sshArguments(login, master: true)
        #expect(master.contains("-N") && master.contains("ControlMaster=yes") && master.contains("PubkeyAuthentication=no")
                && !master.joined().contains("secret") && environment["WINEX_SSH_SECRET"] == "secret")
        let (keyed, keyEnvironment) = SSHMounter.sshArguments(.init(address: address, user: "me", host: "nas.local", port: 2222, password: nil), master: false)
        #expect(keyed.contains("BatchMode=yes") && keyed.contains("ControlPath=none") && keyEnvironment.isEmpty
                && Array(keyed.suffix(3)) == ["-p", "2222", "me@nas"])
    }

    @Test func foldersAreKeptApart() throws {
        let www = try #require(SSHAddress("ssh://me@nas:2222/srv"))
        let home = try #require(SSHAddress("ssh://me@nas:2222"))
        // A connection, a cache and "._" files per folder; the same folder, the same ones
        #expect(SSHMounter.storageKey(www) != SSHMounter.storageKey(home) && SSHMounter.storageKey(www).count == 16)
        #expect(SSHMounter.storageKey(www) == SSHMounter.storageKey(try #require(SSHAddress("ssh://me@NAS:2222/srv"))))
        #expect(SSHMounter.controlPath(www).utf8.count < 104)
        #expect(SSHMounter.closeSharedConnection(www) == ["-o", "ControlPath=" + SSHMounter.controlPath(www), "-O", "exit", "me@nas"])
    }

    @Test func remoteCommandsRunInSh() {
        // Whatever the user's shell on the server (fish, csh): sh runs them
        #expect(SSHMounter.remoteShell("echo 'a' $HOME") == #"sh -c 'echo '\''a'\'' $HOME'"#)
        #expect(SSHMounter.sftpServerCommand.hasPrefix("sh -c '") && SSHMounter.sftpServerCommand.hasSuffix("'"))
        #expect(SSHMounter.sftpServerBinary(forUname: "FreeBSD amd64") == nil)
    }

    @Test func networkFailuresAreTriedAgain() {
        #expect(SSHFailure.timedOut.isTheNetwork && SSHFailure.notAnswering.isTheNetwork && SSHFailure.notFound.isTheNetwork)
        #expect(!SSHFailure.denied(methods: ["password"]).isTheNetwork && !SSHFailure.hostKeyChanged.isTheNetwork)
    }

    @Test func knownHostKeyKinds() {
        let lines = """
            # Host nas found: line 15
            nas ssh-ed25519 AAAAC3Nza
            nas ssh-rsa AAAAB3Nza
            @cert-authority nas ecdsa-sha2-nistp256 AAAAE2V
            """
        #expect(SSHHostKeys.algorithms(knownHostsLines: lines)
                == ["ssh-ed25519", "rsa-sha2-512", "rsa-sha2-256", "ssh-rsa", "ecdsa-sha2-nistp256"])
    }

    @Test func readableMessages() {
        let said = """
            2026/11/12 22:50:53 NOTICE: Config file "/x/rclone.conf" not found - using defaults
            Enter SFTP password: 2026/11/12 22:50:53 CRITICAL: Failed to create file system for ":sftp:": NewFs: couldn't connect SSH: ssh: handshake failed: knownhosts: key mismatch
            """
        #expect(SSHFailure.readable(said) == "couldn't connect SSH: ssh: handshake failed: knownhosts: key mismatch")
        #expect(SSHFailure.classify("NewFs: couldn't initialise SFTP: ssh: subsystem request failed") == .noSFTP)
        #expect(SSHFailure.classify("couldn't initialise SFTP: error receiving version packet from server: server unexpectedly closed connection: unexpected EOF") == .noSFTP)
    }

    /// Through Apple's `security` tool: a password with quotes, spaces and backslashes comes back
    /// as it was, and nothing is left (a throwaway host, in the login keychain for a moment).
    /// Only with WINEX_KEYCHAIN_TESTS=1: it uses the real login keychain, which may be locked and
    /// then asks for its password on screen.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["WINEX_KEYCHAIN_TESTS"] != nil))
    func keychainRoundTrip() {
        let host = "winex-test-\(UUID().uuidString.prefix(8)).invalid"
        let password = #"a "b" c\d $x'q"#
        SSHKeychain.save(password, host: host, port: 2222, user: "tester")
        #expect(SSHKeychain.password(host: host, port: 2222, user: "tester") == password)
        #expect(SSHKeychain.password(host: host, port: 22, user: "tester") == nil)
        SSHKeychain.save("second", host: host, port: 2222, user: "tester")
        #expect(SSHKeychain.password(host: host, port: 2222, user: "tester") == "second")
        SSHKeychain.delete(host: host, port: 2222, user: "tester")
        #expect(SSHKeychain.password(host: host, port: 2222, user: "tester") == nil)
    }

    @Test func freePorts() throws {
        let port = try #require(SSHMounter.freePort())
        #expect(port > 1024 && !SSHMounter.answers(port))
    }
}

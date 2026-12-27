// The Pi Agent install this menu controls, and the one way the menu changes it: the install's own `pi-agent`
// command (rootfs/bin/pi-agent). Nothing here starts Pi Web, writes the plist or the settings files: the command
// does, with the same checks it makes in Terminal (docs/DESKTOP-CONTROLS.md). The menu only reads, to show them,
// the settings files pi-agent-settings.sh documents (remote-access, remote-access-password, VERSION).

import Foundation

struct KitCall {
    let args: [String]
    let status: Int32
    let output: String
    var ok: Bool { status == 0 }

    /// The last lines of what the command printed, for an alert.
    var tail: String {
        let lines = output.split(separator: "\n", omittingEmptySubsequences: true).suffix(8)
        return lines.joined(separator: "\n")
    }
}

/// Bytes a pipe's handler appends on its own thread.
final class LockedData {
    private let lock = NSLock()
    private var bytes = Data()
    func append(_ chunk: Data) { lock.lock(); bytes.append(chunk); lock.unlock() }
    var data: Data { lock.lock(); defer { lock.unlock() }; return bytes }
}

/// launchd's view of the agent: loaded or not, and its process when it runs.
struct ServiceState {
    var loaded = false
    var pid: String?
}

final class Kit {
    static let defaultLabel = "io.woowtech.pi-agent"
    static let defaultPort = "30141"

    /// The environment the app was opened with. Only the names below reach the command.
    let environment: [String: String]
    let userHome: String
    /// PI_AGENT_LAUNCHD_LABEL: another label only for the CI's scoped installs, as the command itself takes it.
    let label: String
    /// PI_AGENT_HOME: the environment's, else the one the launchd agent was written for, else the default.
    let home: URL
    /// $PI_AGENT_HOME/bin/pi-agent, or the stand-in a test names (PI_AGENT_TRAY_CLI).
    let cli: URL?
    let cliIsStandIn: Bool

    private let lock = NSLock()
    private var calls: [[String: Any]] = []

    init(environment env: [String: String] = ProcessInfo.processInfo.environment) {
        environment = env
        if let h = env["HOME"], h.hasPrefix("/") { userHome = h } else { userHome = NSHomeDirectory() }
        label = Kit.validLabel(env["PI_AGENT_LAUNCHD_LABEL"]) ?? Kit.defaultLabel
        home = Kit.locateHome(env: env, userHome: userHome, label: label)
        let fm = FileManager.default
        if let standIn = env["PI_AGENT_TRAY_CLI"], standIn.hasPrefix("/"), Kit.ownedAndPrivate(standIn) {
            cli = URL(fileURLWithPath: standIn)
            cliIsStandIn = true
        } else {
            let own = home.appendingPathComponent("bin/pi-agent")
            cli = fm.isExecutableFile(atPath: own.path) ? own : nil
            cliIsStandIn = false
        }
    }

    var installed: Bool { cli != nil }
    var plistURL: URL { URL(fileURLWithPath: userHome).appendingPathComponent("Library/LaunchAgents/\(label).plist") }
    var logURL: URL { home.appendingPathComponent("logs/pi-web.log") }

    static func validLabel(_ value: String?) -> String? {
        guard let value, !value.isEmpty,
              value.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || ".-_".unicodeScalars.contains($0) }),
              value.allSatisfy({ $0.isASCII })
        else { return nil }
        return value
    }

    /// The order of scripts/macos/pi-agent-launch.sh: the plist's PI_AGENT_HOME wins over the default, so the menu
    /// controls the install that launchd starts.
    static func locateHome(env: [String: String], userHome: String, label: String) -> URL {
        if let h = env["PI_AGENT_HOME"], h.hasPrefix("/") { return URL(fileURLWithPath: h) }
        let plist = URL(fileURLWithPath: userHome).appendingPathComponent("Library/LaunchAgents/\(label).plist")
        if let data = try? Data(contentsOf: plist),
           let object = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let vars = object["EnvironmentVariables"] as? [String: Any],
           let h = vars["PI_AGENT_HOME"] as? String, h.hasPrefix("/") {
            return URL(fileURLWithPath: h)
        }
        let data = env["XDG_DATA_HOME"].flatMap { $0.hasPrefix("/") ? $0 : nil } ?? (userHome + "/.local/share")
        return URL(fileURLWithPath: data).appendingPathComponent("pi-agent")
    }

    /// A stand-in command runs only when it is this user's file that nobody else can change.
    static func ownedAndPrivate(_ path: String) -> Bool {
        var st = stat()
        guard stat(path, &st) == 0 else { return false }
        return st.st_uid == getuid() && (st.st_mode & S_IFMT) == S_IFREG && (st.st_mode & 0o022) == 0
            && FileManager.default.isExecutableFile(atPath: path)
    }

    /// What the command gets: a plain PATH, as launchd gives the agent, and only these names of the app's
    /// environment. Never a PI_WEB_PASSWORD or PI_WEB_HOSTNAME the app may have inherited, never PI_WEB_PORT
    /// (the saved port decides), never PI_CODING_AGENT_DIR (which would make `pi-agent` refuse to restart).
    var childEnvironment: [String: String] {
        var e: [String: String] = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME": userHome,
            "LANG": environment["LANG"] ?? "en_US.UTF-8",
            "PI_AGENT_HOME": home.path,
        ]
        for name in ["USER", "LOGNAME", "SHELL", "TMPDIR", "LC_ALL", "LC_CTYPE", "XDG_DATA_HOME", "XDG_CONFIG_HOME",
                     "PI_AGENT_LAUNCHD_LABEL", "PI_AGENT_LAUNCHD_EPHEMERAL", "PI_AGENT_UPDATE_URL", "PI_AGENT_TRAY_TRACE"] {
            if let v = environment[name] { e[name] = v }
        }
        if e["USER"] == nil { e["USER"] = NSUserName() }
        return e
    }

    // MARK: Running the command

    /// Runs `pi-agent ARGS`; `stdin` is the only way a password reaches it (never argv, never the environment).
    /// Returns when the command ends, or after `timeout` seconds (then it is stopped).
    @discardableResult
    func run(_ args: [String], stdin: Data? = nil, timeout: TimeInterval = 60, purpose: String = "action") -> KitCall {
        guard let cli else {
            let call = KitCall(args: args, status: 127, output: "pi-agent not found under \(home.path)/bin")
            record(call, purpose: purpose, ms: 0)
            return call
        }
        let process = Process()
        process.executableURL = cli
        process.arguments = args
        process.environment = childEnvironment
        process.currentDirectoryURL = FileManager.default.fileExists(atPath: home.path) ? home : URL(fileURLWithPath: "/")
        let out = Pipe()
        process.standardOutput = out
        process.standardError = out
        let input = Pipe()
        process.standardInput = stdin == nil ? FileHandle.nullDevice : input

        let buffer = LockedData()
        let eof = DispatchSemaphore(value: 0)
        out.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                eof.signal()
                return
            }
            buffer.append(chunk)
        }
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        let started = Date()
        do { try process.run() } catch {
            out.fileHandleForReading.readabilityHandler = nil
            let call = KitCall(args: args, status: 126, output: error.localizedDescription)
            record(call, purpose: purpose, ms: 0)
            return call
        }
        if let stdin {
            try? input.fileHandleForWriting.write(contentsOf: stdin)
            try? input.fileHandleForWriting.close()
        }
        var timedOut = false
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            _ = exited.wait(timeout: .now() + 5)
        }
        // A program the command started in the background may keep the pipe open: two seconds, then what came.
        _ = eof.wait(timeout: .now() + 2)
        out.fileHandleForReading.readabilityHandler = nil
        var text = String(decoding: buffer.data, as: UTF8.self)
        if timedOut { text += "\n(stopped after \(Int(timeout)) seconds)" }
        let status: Int32 = timedOut ? 124 : process.terminationStatus
        let call = KitCall(args: args, status: status, output: text)
        record(call, purpose: purpose, ms: Int(Date().timeIntervalSince(started) * 1000))
        return call
    }

    private func record(_ call: KitCall, purpose: String, ms: Int) {
        lock.lock()
        defer { lock.unlock() }
        calls.append(["args": call.args, "exit": Int(call.status), "ms": ms, "purpose": purpose,
                      "output": Kit.redacted(String(call.output.suffix(1500)))])
    }

    /// Every command the app ran, in order (the selftest's record; never the stdin of a call).
    var trace: [[String: Any]] {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }

    /// Long tokens out of anything kept (the command prints no password, but a log line might carry a token).
    static func redacted(_ text: String) -> String {
        guard let re = try? NSRegularExpression(pattern: "[A-Za-z0-9_-]{32,}") else { return text }
        return re.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "<redacted>")
    }

    // MARK: What the menu shows

    /// How long one status read may wait for the command. The menu never waits for it (main.swift reads off the main
    /// thread); this only bounds how long a hung `pi-agent` keeps the shown state old.
    static let statusTimeout: TimeInterval = 5

    /// The port of `pi-agent url` (the saved one, else 30141).
    func currentPort() -> String {
        let call = run(["url"], timeout: Kit.statusTimeout, purpose: "refresh")
        if call.ok, let match = call.output.range(of: #":[0-9]{1,5}\s*$"#, options: .regularExpression) {
            let digits = call.output[match].dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
            if Port.check(digits) == nil { return digits }
        }
        return Kit.defaultPort
    }

    /// `pi-agent status`: on macOS the line of `launchctl list` whose label is exactly this one, or "not loaded".
    func serviceState() -> ServiceState {
        let call = run(["status"], timeout: Kit.statusTimeout, purpose: "refresh")
        var state = ServiceState()
        for line in call.output.split(separator: "\n") {
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard fields.count >= 3, fields.last == label else { continue }
            state.loaded = true
            if let pid = fields.first, pid != "-", Int(pid) != nil { state.pid = pid }
        }
        return state
    }

    /// pi-agent-settings.sh's pa_set_remote_configured: the file says "on".
    var remoteConfigured: Bool {
        let url = home.appendingPathComponent("remote-access")
        guard !Kit.isLink(url.path), let text = try? String(contentsOf: url, encoding: .utf8) else { return false }
        return text.split(separator: "\n").first.map { $0.trimmingCharacters(in: .whitespaces) } == "on"
    }

    /// pi-agent-settings.sh's pa_set_password_problem, read only: a regular file of this user, mode 600 or 400,
    /// at least 8 bytes. Its content is never read here.
    var passwordUsable: Bool {
        let path = home.appendingPathComponent("remote-access-password").path
        var st = stat()
        guard lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_uid == getuid() else { return false }
        let mode = st.st_mode & 0o777
        return (mode == 0o600 || mode == 0o400) && st.st_size >= Int64(RemoteAccess.minimumLength)
    }

    var version: String {
        let url = home.appendingPathComponent("VERSION")
        guard let text = try? String(contentsOf: url, encoding: .utf8),
              let first = text.split(separator: "\n").first?.trimmingCharacters(in: .whitespaces), !first.isEmpty
        else { return "?" }
        return first
    }

    static func isLink(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFLNK
    }
}

/// `pi-agent update-check --json`: {"installed","latest","updateAvailable","url"}.
struct UpdateInfo {
    let installed: String
    let latest: String
    let available: Bool
    let url: URL?

    init?(json text: String) {
        guard let line = text.split(separator: "\n").last(where: { $0.hasPrefix("{") }),
              let data = line.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let latest = object["latest"] as? String, let available = object["updateAvailable"] as? Bool
        else { return nil }
        installed = object["installed"] as? String ?? "?"
        self.latest = latest
        self.available = available
        // Only the kit's own releases are opened.
        if let s = object["url"] as? String, s.hasPrefix("https://github.com/WOOWTECH/Woow_native_os_pi_agent/") {
            url = URL(string: s)
        } else {
            url = nil
        }
    }
}

// How the menu runs the install's `pi-agent` (kit.swift) and lsof (remote-access.swift): in a process group of its own,
// with its output collected, an optional stdin and a time limit. When the limit passes the whole group is stopped,
// SIGTERM and then, after a short grace, SIGKILL: a program the command started that hangs with it (a launchctl or a
// curl under `pi-agent status`) ends with it instead of outliving the stopped command (review of the 0.2.28 candidate,
// minor 1). Foundation's Process has no way to choose the child's process group, so this is posix_spawn with
// POSIX_SPAWN_SETPGROUP. A command that ends in time keeps what it started in the background (as in Terminal).

import Foundation

struct SpawnResult {
    /// The exit status; 128 + N when signal N ended it; 124 after the time limit; 126 when it could not start.
    let status: Int32
    let output: Data
    let timedOut: Bool
}

enum Spawn {
    /// How long the group has after SIGTERM before SIGKILL.
    static let grace: TimeInterval = 2

    /// Runs EXECUTABLE ARGS with exactly ENVIRONMENT (the app's own when nil), in DIRECTORY when it exists, stdin from
    /// STDIN (else /dev/null), stdout and stderr together into the output (stderr to /dev/null with discardStderr).
    static func run(_ executable: String, _ args: [String], environment: [String: String]? = nil, directory: String? = nil,
                    stdin: Data? = nil, discardStderr: Bool = false, timeout: TimeInterval) -> SpawnResult {
        func failed(_ what: String, _ code: Int32) -> SpawnResult {
            SpawnResult(status: 126, output: Data("\(what): \(String(cString: strerror(code)))".utf8), timedOut: false)
        }
        var outFDs: [Int32] = [-1, -1]
        guard pipe(&outFDs) == 0 else { return failed("pipe", errno) }
        var inFDs: [Int32] = [-1, -1]
        if stdin != nil {
            guard pipe(&inFDs) == 0 else {
                let e = errno; close(outFDs[0]); close(outFDs[1]); return failed("pipe", e)
            }
        }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        if stdin != nil { posix_spawn_file_actions_adddup2(&actions, inFDs[0], 0) }
        else { posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0) }
        posix_spawn_file_actions_adddup2(&actions, outFDs[1], 1)
        if discardStderr { posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0) }
        else { posix_spawn_file_actions_adddup2(&actions, outFDs[1], 2) }
        if let directory, FileManager.default.fileExists(atPath: directory) {
            posix_spawn_file_actions_addchdir_np(&actions, directory)
        }

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // A group of its own (pgid = its pid), no blocked signals, the usual signals at their defaults (the app ignores
        // SIGPIPE), and no descriptor of the app but the three above (CLOEXEC_DEFAULT, Apple's).
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF |
                                                    POSIX_SPAWN_CLOEXEC_DEFAULT))
        posix_spawnattr_setpgroup(&attributes, 0)
        var noSignals = sigset_t()
        sigemptyset(&noSignals)
        posix_spawnattr_setsigmask(&attributes, &noSignals)
        var defaults = sigset_t()
        sigemptyset(&defaults)
        for number in [SIGPIPE, SIGINT, SIGTERM, SIGHUP, SIGQUIT, SIGALRM, SIGCHLD, SIGUSR1, SIGUSR2, SIGTSTP, SIGTTIN, SIGTTOU] {
            sigaddset(&defaults, number)
        }
        posix_spawnattr_setsigdefault(&attributes, &defaults)

        let argv: [UnsafeMutablePointer<CChar>?] = ([executable] + args).map { strdup($0) } + [nil]
        let env = environment ?? ProcessInfo.processInfo.environment
        let envp: [UnsafeMutablePointer<CChar>?] = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }
        var pid: pid_t = 0
        let spawned = posix_spawn(&pid, executable, &actions, &attributes, argv, envp)
        close(outFDs[1])
        if stdin != nil { close(inFDs[0]) }
        guard spawned == 0 else {
            close(outFDs[0])
            if stdin != nil { close(inFDs[1]) }
            return failed(executable, spawned)
        }

        let buffer = LockedData()
        let eof = DispatchSemaphore(value: 0)
        let reader = FileHandle(fileDescriptor: outFDs[0], closeOnDealloc: true)
        reader.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                eof.signal()
                return
            }
            buffer.append(chunk)
        }
        let exited = DispatchSemaphore(value: 0)
        let waitStatus = LockedStatus()
        let child = pid
        Thread.detachNewThread {
            var status: Int32 = 0
            while waitpid(child, &status, 0) < 0 && errno == EINTR {}
            waitStatus.set(status)
            exited.signal()
        }

        if let stdin {
            let fd = inFDs[1]
            _ = fcntl(fd, F_SETNOSIGPIPE, 1)
            stdin.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                guard var p = raw.baseAddress else { return }
                var left = raw.count
                while left > 0 {
                    let n = write(fd, p, left)
                    if n < 0 { if errno == EINTR { continue }; break }
                    left -= n
                    p += n
                }
            }
            close(fd)
        }

        var timedOut = false
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            stopGroup(child, exited: exited)
        }
        // A program the command started in the background may keep the pipe open: two seconds, then what came.
        _ = eof.wait(timeout: .now() + 2)
        reader.readabilityHandler = nil
        let raw = waitStatus.value
        let endedBy = raw & 0x7f
        let status: Int32 = timedOut ? 124 : (endedBy == 0 ? (raw >> 8) & 0xff : 128 + endedBy)
        return SpawnResult(status: status, output: buffer.data, timedOut: timedOut)
    }

    /// SIGTERM to the group of PID; once the command has ended and the rest of the group is gone, or after the grace,
    /// SIGKILL to what is left of it.
    static func stopGroup(_ pid: pid_t, exited: DispatchSemaphore) {
        kill(-pid, SIGTERM)
        let deadline = Date().addingTimeInterval(grace)
        let ended = exited.wait(timeout: .now() + grace) == .success
        while Date() < deadline && kill(-pid, 0) == 0 { usleep(50_000) }
        kill(-pid, SIGKILL)
        if !ended { _ = exited.wait(timeout: .now() + 5) }
    }
}

/// The wait status the waiting thread hands over.
final class LockedStatus {
    private let lock = NSLock()
    private var status: Int32 = 0
    func set(_ value: Int32) { lock.lock(); status = value; lock.unlock() }
    var value: Int32 { lock.lock(); defer { lock.unlock() }; return status }
}

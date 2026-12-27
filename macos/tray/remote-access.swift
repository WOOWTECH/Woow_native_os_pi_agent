// Access from other devices. Upstream's remote-access.swift (MIT, agegr; THIRD_PARTY_NOTICES) kept the switch in
// the app's defaults and the password in its own Application Support file, and started its own server with them.
// Here both belong to the install, as `pi-agent remote` keeps them for Terminal too: the switch in
// $PI_AGENT_HOME/remote-access, the password in $PI_AGENT_HOME/remote-access-password (0600, written by the
// command from its stdin), and pi-web-start.sh binds 0.0.0.0 only while the switch is on and every condition of
// the command holds (Pi Web 0.25.0 or later, its .next writable, a usable password). Off by default.

import Foundation

enum RemoteAccess {
    /// pi-agent-settings.sh's PA_SET_PASSWORD_MIN.
    static let minimumLength = 8

    /// The IPv4 addresses other devices can reach, as pi-web prints them under "Reachable at"
    /// (bin/network-addresses.js). Upstream's function, unchanged.
    static func addresses() -> [String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(list) }
        var found: [String] = []
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(entry.pointee.ifa_flags)
            guard let address = entry.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_LOOPBACK == 0
            else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count),
                           nil, 0, NI_NUMERICHOST) == 0 {
                let text = String(cString: host)
                if !found.contains(text) { found.append(text) }
            }
        }
        return found
    }

    /// Whether the running Pi Web takes connections from the network: it listens on every interface, not only on
    /// 127.0.0.1. The menu shows this next to the saved switch, so what runs is never hidden. Asked of lsof, not by
    /// connecting to a network address: on macOS 15 that connection would need the Local Network permission.
    static func listening(port: String) -> Bool {
        guard Port.check(port) == nil else { return false }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-Fn"]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        let buffer = LockedData()
        let eof = DispatchSemaphore(value: 0)
        out.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil; eof.signal(); return }
            buffer.append(chunk)
        }
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do { try process.run() } catch { out.fileHandleForReading.readabilityHandler = nil; return false }
        // At most Kit.statusTimeout: an lsof that hangs (a stale network mount) must not keep the status read waiting.
        if exited.wait(timeout: .now() + Kit.statusTimeout) == .timedOut {
            process.terminate()
            _ = exited.wait(timeout: .now() + 2)
        }
        _ = eof.wait(timeout: .now() + 1)
        out.fileHandleForReading.readabilityHandler = nil
        let text = String(decoding: buffer.data, as: UTF8.self)
        return text.split(separator: "\n").contains { line in
            line == "n*:\(port)" || line == "n0.0.0.0:\(port)" || line == "n[::]:\(port)"
        }
    }
}

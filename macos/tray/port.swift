// The port Pi Web listens on. Upstream's port.swift (MIT, agegr; THIRD_PARTY_NOTICES) kept it in the app's
// defaults; here the install keeps it ($PI_AGENT_HOME/pi-web-port, the plist) and `pi-agent port N` changes it.
// What stays from upstream: the range, the Fetch standard's bad ports, the check whether something answers, and
// the suggestion of a free port. They only give the dialog a quick answer: the command checks again and decides.

import Foundation

enum Port {
    /// Below 1024 the server would need root on 127.0.0.1.
    static let range = 1024...65535
    /// The Fetch standard's bad ports (pi-agent-settings.sh, PA_SET_BAD_PORTS, has the same list).
    static let reserved: Set<Int> = [
        1719, 1720, 1723, 2049, 3659, 4045, 4190, 5060, 5061, 6000, 6566, 6665, 6666, 6667, 6668, 6669, 6679, 6697, 10080,
    ]

    /// nil for a port Pi Web may use, else why not.
    static func check(_ text: String) -> String? {
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && $0.isNumber }), !text.hasPrefix("0"),
              let number = Int(text), range.contains(number)
        else { return L("port.invalid") }
        return reserved.contains(number) ? L("port.unavailable", text) : nil
    }

    /// The dialog's check: a usable number, and free unless it is the port Pi Web has now.
    static func problem(_ text: String, current: String) -> String? {
        if let problem = check(text) { return problem }
        if text != current && answers(host: "127.0.0.1", port: text) { return L("port.unavailable", text) }
        return nil
    }

    /// Whether something accepts a connection on HOST:PORT within `timeoutMs` (a local address answers at once).
    static func answers(host: String, port: String, timeoutMs: Int32 = 500) -> Bool {
        guard let number = UInt16(port), number > 0 else { return false }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = number.bigEndian
        guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else { return false }
        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        let rc = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if rc == 0 { return true }
        guard errno == EINPROGRESS else { return false }
        var entry = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        guard poll(&entry, 1, timeoutMs) == 1 else { return false }
        var error: Int32 = 0
        var length = socklen_t(MemoryLayout<Int32>.size)
        guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length) == 0 else { return false }
        return error == 0
    }

    /// The next port up that Pi Web could take, to suggest.
    static func suggestion(after port: String) -> String {
        let start = (Int(port) ?? 30141) + 1
        return (start..<(start + 20)).first(where: { check(String($0)) == nil && !answers(host: "127.0.0.1", port: String($0)) })
            .map(String.init) ?? ""
    }

    /// Waits until Pi Web answers on PORT, or `seconds` pass.
    static func waitUntilAnswering(_ port: String, seconds: Double) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            if answers(host: "127.0.0.1", port: port) { return true }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return answers(host: "127.0.0.1", port: port)
    }
}

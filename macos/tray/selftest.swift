// --selftest OUT.json: CI chooses every menu item as a click would, with scripted answers to the dialogs, and
// records which command of the install each one ran (docs/MACOS-MENU-BAR-APP.md, "Tests"). Not part of using the
// app: nothing here runs unless the flag is given.
//
//   PI_AGENT_TRAY_TEST_PORT            the answer to Port…
//   PI_AGENT_TRAY_TEST_PASSWORD_FILE   a file with the password for Allow Access from Other Devices
//   PI_AGENT_TRAY_TEST_HTTP=1          also check Pi Web over 127.0.0.1 after each change (a real install)
//   PI_AGENT_TRAY_TEST_SHOTS=DIR       a screenshot of the screen after Open Pi Web, taken once a browser window shows the
//                                      Pi Web page (its title) and the page has drawn its interface (not a blank page
//                                      still loading), and the open menu (--screenshot-menu)
//   PI_AGENT_TRAY_TEST_HANDSHAKE=DIR   with remote access on and off, write DIR/<name>.ready and wait for
//                                      DIR/<name>.done (JSON) from a script that checks Pi Web from the network side
//   PI_AGENT_TRAY_TEST_WAIT_S          how long a change waits for Pi Web to answer (0: not at all)
//
// The order: Open Pi Web, Port…, Restart (Start when launchd has no agent), Allow Access on, the same off, Check
// for Updates, Open at Login on and off, then Quit, after the report is written.

import AppKit
import ImageIO

final class SelfTest {
    let out: URL
    let shots: URL?
    let handshake: URL?
    let http: Bool
    let newPort: String?
    weak var app: AppDelegate?
    private var steps: [[String: Any]] = []
    private var checks: [[String: Any]] = []
    private var report: [String: Any] = [:]
    private let finishLock = NSLock()
    private var finished = false

    init(out: URL, environment env: [String: String]) {
        self.out = out
        shots = env["PI_AGENT_TRAY_TEST_SHOTS"].map { URL(fileURLWithPath: $0) }
        handshake = env["PI_AGENT_TRAY_TEST_HANDSHAKE"].map { URL(fileURLWithPath: $0) }
        http = env["PI_AGENT_TRAY_TEST_HTTP"] == "1"
        newPort = env["PI_AGENT_TRAY_TEST_PORT"]
    }

    func start(app: AppDelegate) {
        self.app = app
        DispatchQueue.global().asyncAfter(deadline: .now() + 1500) {
            self.finish(error: "watchdog: the selftest took longer than 25 minutes")
            exit(3)
        }
        Thread.detachNewThread { self.body() }
    }

    // MARK: Helpers

    private func onMain<T>(_ f: () -> T) -> T { DispatchQueue.main.sync(execute: f) }

    private func check(_ name: String, _ ok: Bool, _ detail: Any? = nil) {
        var entry: [String: Any] = ["check": name, "ok": ok]
        if let detail { entry["detail"] = detail }
        checks.append(entry)
        FileHandle.standardError.write(Data("selftest: \(ok ? "PASS" : "FAIL")  \(name)\n".utf8))
    }

    /// Chooses menu item ID and waits for everything it started: the command on the work queue, what the command
    /// handed back to the menu, and a second command the first one's end started (Port… opens the page after).
    @discardableResult
    private func step(_ id: String) -> [String: Any] {
        guard let app else { return [:] }
        // A click comes after the menu opened and read the state: read it now, then choose the item on it.
        app.refreshNow()
        let traceBefore = app.kit.trace.count
        let dialogsBefore = (app.prompts as? ScriptedPrompts)?.dialogs.count ?? 0
        let started = Date()
        var info = onMain { app.invoke(id) }
        for _ in 0..<3 {
            app.work.sync {}
            onMain {}
        }
        let trace = app.kit.trace
        info["kit"] = Array(trace[min(traceBefore, trace.count)...]).filter { ($0["purpose"] as? String) != "refresh" }
        if let scripted = app.prompts as? ScriptedPrompts {
            let d = scripted.dialogs
            info["dialogs"] = Array(d[min(dialogsBefore, d.count)...])
        }
        info["seconds"] = Int(Date().timeIntervalSince(started))
        steps.append(info)
        check("menu item '\(id)' is there and enabled", info["enabled"] as? Bool == true, info["title"] ?? "")
        FileHandle.standardError.write(Data("selftest: step \(id): \((info["kit"] as? [[String: Any]])?.map { ($0["args"] as? [String] ?? []).joined(separator: " ") } ?? [])\n".utf8))
        return info
    }

    private func state() -> TrayState {
        guard let app else { return TrayState() }
        return app.refreshNow()
    }

    private func kitCommands(_ info: [String: Any]) -> [String] {
        ((info["kit"] as? [[String: Any]]) ?? []).map { ($0["args"] as? [String] ?? []).joined(separator: " ") }
    }

    private func kitExits(_ info: [String: Any]) -> [Int] {
        ((info["kit"] as? [[String: Any]]) ?? []).map { $0["exit"] as? Int ?? -1 }
    }

    // MARK: The run

    private func body() {
        guard let app else { return }
        report["home"] = app.kit.home.path
        report["label"] = app.kit.label
        report["cliIsStandIn"] = app.kit.cliIsStandIn
        report["bundleIdentifier"] = Bundle.main.bundleIdentifier ?? ""
        report["bundlePath"] = Bundle.main.bundlePath
        report["appVersion"] = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let s0 = state()
        report["menuInitial"] = onMain { app.menuSnapshot() }
        // Opening the menu shows the last state and reads a new one on statusQueue: the main thread waits for no command.
        var openMs: [Int] = []
        for _ in 0..<5 {
            openMs.append(onMain { () -> Int in
                let began = Date()
                app.menuNeedsUpdate(app.menu)
                return Int(Date().timeIntervalSince(began) * 1000)
            })
            Thread.sleep(forTimeInterval: 0.2)
        }
        report["menuOpenMs"] = openMs
        check("opening the menu waits for no command on the main thread (under 500 ms each)", (openMs.max() ?? 0) < 500, openMs)
        check("the menu found the install", s0.installed, app.kit.home.path)
        check("access from other devices is off at the start (the default)", !s0.remoteConfigured)
        if http { check("Pi Web answers on port \(s0.port) before the first item", s0.answering) }

        // Open Pi Web
        var info = step("open")
        check("Open Pi Web runs `pi-agent open`", kitCommands(info) == ["open"] && kitExits(info) == [0], kitCommands(info))
        if let dir = shots {
            // The screenshot proves the page opened only once it has loaded: a browser window's title is Pi Web's
            // ("Pi Web", or "FOLDER - Pi Web"; the server's HTML has it before the page draws anything), and then that
            // window, below its toolbar, is no longer a blank white page (Pi Web's sidebar and text are drawn).
            let seen = Self.waitForBrowserWindow(titled: "Pi Web", seconds: 90)
            var detail = seen.detail
            var drawn = 0.0
            if let bounds = seen.bounds {
                var shares: [Double] = []
                let until = Date().addingTimeInterval(90)
                repeat {
                    var problem = ""
                    let share = Self.drawnShare(window: bounds, scratch: dir, problem: &problem)
                    shares.append(share.map { ($0 * 1000).rounded() / 1000 } ?? -1)
                    if !problem.isEmpty { detail["probeProblem"] = problem }
                    if let share {
                        drawn = share
                        if share >= Self.drawnThreshold { break }
                    }
                    Thread.sleep(forTimeInterval: 2)
                } while Date() < until
                detail["drawnShares"] = shares
                detail["bounds"] = [bounds.minX, bounds.minY, bounds.width, bounds.height].map { Int($0) }
            }
            report["browserAfterOpen"] = detail
            check("a browser window shows the Pi Web page, drawn, before the screenshot (its title, then not a blank page)",
                  seen.title != nil && drawn >= Self.drawnThreshold, detail)
            Thread.sleep(forTimeInterval: 1)
            shot("02-after-open-pi-web.png")
        }

        // Port…
        let oldPort = s0.port
        info = step("port")
        if let p = newPort {
            check("Port… runs `pi-agent port \(p) --restart`, then `pi-agent open`",
                  kitCommands(info) == ["port \(p) --restart", "open"] && kitExits(info) == [0, 0], kitCommands(info))
            let s1 = state()
            check("the menu shows port \(p)", s1.port == p, s1.port)
            if http {
                check("Pi Web answers on the new port \(p)", Port.answers(host: "127.0.0.1", port: p))
                check("nothing answers on the old port \(oldPort)", !Port.answers(host: "127.0.0.1", port: oldPort))
            }
        }

        // Restart (or Start)
        let loaded = state().service.loaded
        info = step("restart")
        let expected = loaded ? "restart" : "start"
        check("Restart runs `pi-agent \(expected)`", kitCommands(info) == [expected] && kitExits(info) == [0], kitCommands(info))
        if http { check("Pi Web answers after the restart", state().answering) }

        // Allow Access from Other Devices: on
        info = step("remote")
        check("Allow Access (on) runs `pi-agent remote password --stdin`, then `pi-agent remote on --restart`",
              kitCommands(info) == ["remote password --stdin", "remote on --restart"] && kitExits(info) == [0, 0], kitCommands(info))
        let s2 = state()
        check("the item is checked with access on", s2.remoteConfigured)
        check("the password file is 0600", Self.mode(app.kit.home.appendingPathComponent("remote-access-password").path) == "600",
              Self.mode(app.kit.home.appendingPathComponent("remote-access-password").path))
        report["menuRemoteOn"] = onMain { app.menuSnapshot() }
        if http {
            check("Pi Web listens on every interface (lsof)", s2.remoteListening)
            let r = Self.get("http://127.0.0.1:\(s2.port)/")
            check("this Mac too signs in now: / answers 307 to /login", r.status == 307 && (r.location ?? "").contains("/login"),
                  "\(r.status) \(r.location ?? r.error ?? "")")
            let copies = (report["menuRemoteOn"] as? [[String: Any]] ?? []).filter { ($0["id"] as? String) == "copy" }
            check("the menu offers the network address to copy", !copies.isEmpty, copies.map { $0["title"] ?? "" })
        }
        handshakeWith("remote-on", port: s2.port)

        // Allow Access from Other Devices: off
        info = step("remote")
        check("Allow Access (off) runs `pi-agent remote off --restart`",
              kitCommands(info) == ["remote off --restart"] && kitExits(info) == [0], kitCommands(info))
        let s3 = state()
        check("the item is unchecked with access off", !s3.remoteConfigured)
        if http {
            check("Pi Web listens on 127.0.0.1 only again (lsof)", s3.answering && !s3.remoteListening)
            // 200 only: neither 307 to /login (access on) nor 403 (Pi Web refusing this Mac's own 127.0.0.1 with
            // access off, native 0.2.30's loopback Hosts only) passes. A few tries while the restarted Pi Web settles.
            var r = Self.get("http://127.0.0.1:\(s3.port)/")
            var tries = 0
            while r.status != 200 && tries < 15 { Thread.sleep(forTimeInterval: 2); tries += 1; r = Self.get("http://127.0.0.1:\(s3.port)/") }
            check("/ answers 200 on this Mac without a password (not 307 to /login, not 403)", r.status == 200,
                  "\(r.status) \(r.location ?? r.error ?? "")")
        }
        handshakeWith("remote-off", port: s3.port)

        // Check for Updates
        info = step("update")
        check("Check for Updates runs `pi-agent update-check --json`",
              kitCommands(info) == ["update-check --json"] && kitExits(info) == [0], kitCommands(info))
        let answered = ((info["dialogs"] as? [[String: Any]]) ?? []).contains { d in
            let t = d["title"] as? String ?? ""
            return t.contains(appName)
        }
        check("Check for Updates answers in a dialog", answered, info["dialogs"] ?? [])

        // Open at Login (SMAppService for this app), on then off
        var login: [String: Any] = ["before": LoginItem.statusName]
        step("login")
        login["afterFirst"] = LoginItem.statusName
        step("login")
        login["afterSecond"] = LoginItem.statusName
        report["loginItem"] = login
        let first = login["afterFirst"] as? String ?? ""
        check("Open at Login registers this app with SMAppService", first == "enabled" || first == "requiresApproval", login)
        check("choosing it again unregisters it", (login["afterSecond"] as? String) == "notRegistered" || (login["afterSecond"] as? String) == "notFound", login)

        report["menuFinal"] = onMain { app.menuSnapshot() }
        finish(error: nil)
        // Quit: the app goes, Pi Web stays (the CI script checks that after this process ended).
        _ = onMain { app.invoke("quit") }
    }

    /// Lets a script outside this app check Pi Web from the network side (other devices), then records its answer.
    private func handshakeWith(_ name: String, port: String) {
        guard let dir = handshake else { return }
        let ready = dir.appendingPathComponent("\(name).ready"), done = dir.appendingPathComponent("\(name).done")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? Data("{\"port\":\"\(port)\"}\n".utf8).write(to: ready)
        let deadline = Date().addingTimeInterval(120)
        while !FileManager.default.fileExists(atPath: done.path) && Date() < deadline { Thread.sleep(forTimeInterval: 0.5) }
        Thread.sleep(forTimeInterval: 0.3)
        guard let data = try? Data(contentsOf: done),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return check("network-side check '\(name)' answered", false, "no \(done.lastPathComponent) within 120 s") }
        check("network-side check '\(name)'", object["ok"] as? Bool == true, object)
    }

    /// A screenshot of the whole screen. The open menu is not taken here: while it is open, its tracking loop holds the
    /// main thread, and this run must never wait on that. `--screenshot-menu`, a separate copy of the app that may be
    /// stopped, takes those (tests/macos-tray-live.sh).
    private func shot(_ name: String) {
        guard let dir = shots else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        _ = Self.tool("/usr/sbin/screencapture", ["-x", url.path])
        var shotsList = report["screenshots"] as? [String] ?? []
        shotsList.append(name + (FileManager.default.fileExists(atPath: url.path) ? "" : " (not written)"))
        report["screenshots"] = shotsList
    }

    private func finish(error: String?) {
        finishLock.lock()
        defer { finishLock.unlock() }
        guard !finished, let app else { return }
        finished = true
        report["steps"] = steps
        report["checks"] = checks
        report["trace"] = app.kit.trace
        if let scripted = app.prompts as? ScriptedPrompts { report["dialogs"] = scripted.dialogs }
        if let error { report["error"] = error }
        let failed = checks.filter { $0["ok"] as? Bool != true }.count
        report["pass"] = error == nil && failed == 0 && !checks.isEmpty
        report["failedChecks"] = failed
        Self.writeJSON(report, to: out)
    }

    // MARK: Static helpers (also used by --snapshot and --screenshot-menu)

    static func writeJSON(_ object: [String: Any], to url: URL) {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url)
    }

    /// `--screenshot-menu`: the menu opened from the menu bar, a screenshot of the whole screen, then this copy of the
    /// app ends from this thread (the open menu's tracking loop holds the main thread).
    static func screenshotOfMenu(app: AppDelegate, to url: URL) -> Never {
        app.openMenuForScreenshot()
        Thread.sleep(forTimeInterval: 2.5)
        let rc = tool("/usr/sbin/screencapture", ["-x", url.path])
        FileHandle.standardError.write(Data("screencapture exit \(rc), menu open: \(app.menuOpened)\n".utf8))
        exit(rc == 0 ? 0 : 4)
    }

    @discardableResult
    static func tool(_ path: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return 127 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    /// Waits until an on-screen window's title contains TEXT: the page's title, which a browser shows only after it
    /// loaded the page. Returns that window's owner and title, or nil with what was on screen at the end.
    static func waitForBrowserWindow(titled text: String, seconds: Double) -> (title: String?, bounds: CGRect?, detail: [String: Any]) {
        let began = Date()
        var names: [String] = []
        while true {
            names = []
            let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]) ?? []
            for w in list {
                let owner = w[kCGWindowOwnerName as String] as? String ?? "?"
                let name = w[kCGWindowName as String] as? String ?? ""
                if !name.isEmpty { names.append("\(owner): \(name)") }
                if name.contains(text) && owner != appName {
                    var bounds: CGRect?
                    if let d = w[kCGWindowBounds as String] as? NSDictionary {
                        bounds = CGRect(dictionaryRepresentation: d as CFDictionary)
                    }
                    return (name, bounds, ["owner": owner, "title": name, "seconds": Int(Date().timeIntervalSince(began))])
                }
            }
            if Date().timeIntervalSince(began) > seconds { break }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return (nil, nil, ["seconds": Int(seconds), "windows": Array(names.prefix(12))])
    }

    /// A page that has drawn its interface: at least this share of the sampled pixels below the toolbar is not white.
    /// A blank page still loading is white there (run 52081337009: the title was Pi Web's, the page still blank).
    static let drawnThreshold = 0.05

    /// The share of sampled pixels inside the window's BOUNDS (global points, top-left origin, as CGWindowList gives
    /// them), below its top fifth (the toolbar), that are not white; nil, with the reason in PROBLEM, when the screen
    /// cannot be captured or read. The picture of the screen is taken as the other screenshots are (screencapture -x)
    /// into SCRATCH, drawn into an 8-bit RGBA buffer of known layout, and removed.
    static func drawnShare(window bounds: CGRect, scratch: URL, problem: inout String) -> Double? {
        let file = scratch.appendingPathComponent("probe-window.png")
        defer { try? FileManager.default.removeItem(at: file) }
        let rc = tool("/usr/sbin/screencapture", ["-x", file.path])
        guard rc == 0, let data = try? Data(contentsOf: file) else {
            let size = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int
            problem = "screencapture exit \(rc), \(file.lastPathComponent) " + (size.map { "\($0) bytes, unreadable" } ?? "not written")
            return nil
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { problem = "not an image"; return nil }
        let width = image.width, height = image.height
        let screen = CGDisplayBounds(CGMainDisplayID())
        guard width > 0, height > 0, screen.width > 0 else { problem = "empty image or screen"; return nil }
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { problem = "no bitmap context"; return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let raw = context.data else { problem = "no bitmap data"; return nil }
        let pixels = raw.bindMemory(to: UInt8.self, capacity: width * height * 4)
        let scale = CGFloat(width) / screen.width
        let left = max(0, Int((bounds.minX - screen.minX) * scale)), right = min(width, Int((bounds.maxX - screen.minX) * scale))
        let top = max(0, Int((bounds.minY - screen.minY + bounds.height / 5) * scale))
        let bottom = min(height, Int((bounds.maxY - screen.minY) * scale))
        guard left < right, top < bottom else { problem = "window outside the screen (scale \(scale))"; return nil }
        // The buffer's first row is the top of the picture (CGContext draws the image upright into memory top-down).
        var sampled = 0, inked = 0
        var y = top
        while y < bottom {
            var x = left
            while x < right {
                let i = (y * width + x) * 4
                if pixels[i + 3] >= 128 {
                    sampled += 1
                    if min(pixels[i], pixels[i + 1], pixels[i + 2]) < 252 { inked += 1 }
                }
                x += 6
            }
            y += 6
        }
        guard sampled > 0 else { problem = "no opaque pixel in the window"; return nil }
        return Double(inked) / Double(sampled)
    }

    static func mode(_ path: String) -> String {
        var st = stat()
        guard lstat(path, &st) == 0 else { return "missing" }
        return String(st.st_mode & 0o777, radix: 8)
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private final class Answer {
        private let lock = NSLock()
        private var value: (status: Int, location: String?, error: String?) = (0, nil, "no answer")
        func set(_ status: Int, _ location: String?, _ error: String?) { lock.lock(); value = (status, location, error); lock.unlock() }
        func get() -> (status: Int, location: String?, error: String?) { lock.lock(); defer { lock.unlock() }; return value }
    }

    /// One GET, redirects not followed: the status and Location, or the error.
    static func get(_ address: String) -> (status: Int, location: String?, error: String?) {
        guard let url = URL(string: address) else { return (0, nil, "bad URL") }
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        let done = DispatchSemaphore(value: 0)
        let box = Answer()
        session.dataTask(with: request) { _, response, error in
            if let r = response as? HTTPURLResponse { box.set(r.statusCode, r.value(forHTTPHeaderField: "Location"), nil) }
            else { box.set(0, nil, error?.localizedDescription ?? "no answer") }
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 15)
        return box.get()
    }
}

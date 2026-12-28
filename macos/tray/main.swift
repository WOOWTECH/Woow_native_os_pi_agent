// Pi Agent.app: the menu bar control of a Pi Agent install (native kit, docs/MACOS-MENU-BAR-APP.md).
//
// It starts nothing of its own. Pi Web runs as the install's launchd agent (io.woowtech.pi-agent, RunAtLoad), and
// every change goes through the install's own `pi-agent` command, with the checks it makes in Terminal: start and
// restart, the port, access from other devices, the update check. Quitting the app leaves Pi Web running. It has
// no Dock icon (LSUIElement): the page in the browser is the window people use.
//
// Forked from upstream pi-web's packaging/macos/launcher (MIT License, Copyright (c) 2026 agegr; see
// THIRD_PARTY_NOTICES): the menu, its dialogs, the login item and the address list follow upstream. Gone: the
// payload copied into ~/Library/Caches, the server process the app started with the user's shell environment, and
// the self-updater, which replaced the app with upstream's own Pi Web (without the Omnigent, Agent Connect and
// AI 帳號 parts of this kit).

import AppKit

let appName = "Pi Agent"
let releasesURL = URL(string: "https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases")!

/// Text in the user's macOS language, from the bundle's <lang>.lproj/Localizable.strings (en, zh-Hant).
func L(_ key: String, _ args: String...) -> String {
    let format = NSLocalizedString(key, comment: "")
    return args.isEmpty ? format : String(format: format, arguments: args)
}

/// What the menu shows. Read off the main thread (AppDelegate.readState) when the menu opens, every 30 s and after
/// each change; the menu shows the last one read meanwhile.
struct TrayState {
    /// false until the first read is done: the status line then says it is reading.
    var read = false
    var installed = false
    var port = Kit.defaultPort
    var service = ServiceState()
    var answering = false
    var remoteConfigured = false
    var remoteListening = false
    var version = "?"
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    let kit: Kit
    let prompts: Prompts
    let selftest: SelfTest?
    /// --snapshot OUT / --screenshot-menu OUT: one look at the menu, then quit (CI).
    let oneShot: (mode: String, path: String)?
    /// How long a start or restart may take before the menu stops waiting for Pi Web to answer.
    let waitSeconds: Double

    private(set) var statusItem: NSStatusItem?
    let menu = NSMenu()
    private var statusLine = NSMenuItem()
    private var setupItem = NSMenuItem()
    private var openItem = NSMenuItem()
    private var restartItem = NSMenuItem()
    private var logItem = NSMenuItem()
    private var remoteItem = NSMenuItem()
    private var portItem = NSMenuItem()
    private var loginItem = NSMenuItem()
    private var versionItem = NSMenuItem()
    private var updateItem = NSMenuItem()
    private var quitItem = NSMenuItem()
    private static let remoteDetailTag = 7

    /// One change at a time: the command runs here, off the main thread, and the items that change something
    /// wait until it is done.
    let work = DispatchQueue(label: "io.woowtech.pi-agent.menu.work")
    private(set) var busy = false
    private var checking = false
    private(set) var state = TrayState()
    private var availableUpdate: UpdateInfo?
    private var updateTimer: Timer?
    private var statusTimer: Timer?
    private(set) var menuOpened = false
    private var lockFD: Int32 = -1

    /// The status read (`pi-agent url`, `pi-agent status`, the port probe, lsof) runs here and never on the main thread,
    /// so a `pi-agent` that hangs cannot freeze the menu: it opens with the last state and changes in place when the
    /// read is done (each command at most Kit.statusTimeout seconds).
    let statusQueue = DispatchQueue(label: "io.woowtech.pi-agent.menu.status")
    private var refreshing = false
    private var refreshWaiters: [() -> Void] = []
    /// Tickets of the reads: a read that started earlier never replaces the state of one that started later.
    private let readLock = NSLock()
    private var readsStarted = 0
    private var readApplied = 0
    /// For --snapshot: when the app started, how long opening the menu took on the main thread while the first read
    /// was still running, and when the first read was shown.
    let launchedAt = Date()
    private(set) var menuOpenMs: Int?
    private(set) var firstReadMs: Int?

    init(kit: Kit, prompts: Prompts, selftest: SelfTest?, oneShot: (String, String)?, waitSeconds: Double) {
        self.kit = kit
        self.prompts = prompts
        self.selftest = selftest
        self.oneShot = oneShot.map { (mode: $0.0, path: $0.1) }
        self.waitSeconds = waitSeconds
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGPIPE, SIG_IGN)
        if oneShot == nil && !takeSingleInstanceLock() {
            // Opened again: the running menu opens the page (upstream's reopen), this copy leaves.
            DistributedNotificationCenter.default().postNotificationName(
                Self.reopenNotification, object: nil, userInfo: nil, deliverImmediately: true)
            FileHandle.standardError.write(Data("Pi Agent menu: already running; asked it to open Pi Web\n".utf8))
            exit(0)
        }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(reopenRequested), name: Self.reopenNotification, object: nil)
        buildStatusItem()
        // Files only (no command): whether there is an install to control, so the menu is right before the first read.
        state.installed = kit.installed
        state.version = kit.version
        refreshInBackground()
        if let oneShot {
            if oneShot.mode == "snapshot" {
                let began = Date()
                menuNeedsUpdate(menu)
                menuOpenMs = Int(Date().timeIntervalSince(began) * 1000)
            }
            // One look at the menu once the first read is shown.
            refreshInBackground {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.runOneShot(oneShot.mode, oneShot.path) }
            }
            return
        }
        if let selftest {
            selftest.start(app: self)
            return
        }
        // The state also follows changes made in Terminal while the menu is closed (as the Windows tray does).
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.refreshInBackground() }
        RunLoop.main.add(timer, forMode: .common)
        statusTimer = timer
        // At login the network may not be up yet: the first quiet check after 5 minutes, then once a day.
        updateTimer = Timer.scheduledTimer(withTimeInterval: 5 * 60, repeats: false) { [weak self] _ in
            self?.quietUpdateCheck()
            self?.updateTimer = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
                self?.quietUpdateCheck()
            }
        }
    }

    // MARK: One instance

    static let reopenNotification = Notification.Name("io.woowtech.pi-agent.menu.reopen")

    /// A lock in the user's Application Support folder, held while the app runs (the kernel drops it at exit).
    private func takeSingleInstanceLock() -> Bool {
        let fm = FileManager.default
        guard let support = try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent(appName) else { return true }
        try? fm.createDirectory(at: support, withIntermediateDirectories: true)
        let path = support.appendingPathComponent("menu.lock").path
        let fd = open(path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return true }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            close(fd)
            return false
        }
        lockFD = fd
        return true
    }

    @objc private func reopenRequested() { openPiWeb() }

    /// Opening the app again from Finder while it runs opens the page: the way back when the menu bar hides it.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openPiWeb()
        return false
    }

    // MARK: State

    /// Reads what the menu shows: the port and launchd's view through the command, whether Pi Web answers, and
    /// the remote-access switch from its file. It waits for the command (up to Kit.statusTimeout per call), so it
    /// never runs on the main thread: statusQueue, the work queue after a change, or the selftest's thread.
    func readState() -> TrayState {
        dispatchPrecondition(condition: .notOnQueue(.main))
        var s = TrayState()
        s.read = true
        s.installed = kit.installed
        if s.installed {
            s.port = kit.currentPort()
            s.service = kit.serviceState()
            s.answering = Port.answers(host: "127.0.0.1", port: s.port)
            s.remoteConfigured = kit.remoteConfigured
            s.remoteListening = s.answering && RemoteAccess.listening(port: s.port)
            s.version = kit.version
        }
        return s
    }

    /// Any thread: the ticket of a read that starts now.
    private func startRead() -> Int {
        readLock.lock()
        defer { readLock.unlock() }
        readsStarted += 1
        return readsStarted
    }

    /// Main thread: shows the state of read TICKET, unless a read that started later is shown already.
    private func apply(_ s: TrayState, read ticket: Int) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard ticket > readApplied else { return }
        readApplied = ticket
        state = s
        if firstReadMs == nil { firstReadMs = Int(Date().timeIntervalSince(launchedAt) * 1000) }
        updateMenuTitles()
    }

    /// Main thread: reads the state on statusQueue and shows it when done (an open menu changes in place). Returns at
    /// once. Asked again while a read runs, it waits for that read; DONE runs on the main thread after it is shown.
    func refreshInBackground(then done: (() -> Void)? = nil) {
        dispatchPrecondition(condition: .onQueue(.main))
        // While a change runs (busy), the 30 s timer and opening the menu read nothing: the change reads the state
        // itself when its command is done (change()), and a read in between would only run `pi-agent url` and
        // `pi-agent status` beside the change's command for a state it is about to replace (review minor 2).
        if busy && done == nil { return }
        if let done { refreshWaiters.append(done) }
        guard !refreshing else { return }
        refreshing = true
        let ticket = startRead()
        statusQueue.async {
            let s = self.readState()
            DispatchQueue.main.async {
                self.refreshing = false
                self.apply(s, read: ticket)
                let waiters = self.refreshWaiters
                self.refreshWaiters = []
                waiters.forEach { $0() }
            }
        }
    }

    /// Not on the main thread: reads now and returns once the menu shows it (the selftest).
    @discardableResult
    func refreshNow() -> TrayState {
        let ticket = startRead()
        let s = readState()
        DispatchQueue.main.sync { self.apply(s, read: ticket) }
        return s
    }

    var statusText: String {
        if !state.installed { return L("status.notInstalled") }
        if busy { return L("status.working") }
        if !state.read { return L("status.reading") }
        if state.answering {
            return state.remoteListening ? L("status.runningNetwork", state.port) : L("status.running", state.port)
        }
        if state.service.loaded { return state.service.pid == nil ? L("status.notAnswering", state.port) : L("status.starting", state.port) }
        return L("status.stopped")
    }

    // MARK: Menu

    private func item(_ id: String, _ title: String, _ action: Selector?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.identifier = NSUserInterfaceItemIdentifier(id)
        if action != nil && action != #selector(NSApplication.terminate(_:)) { item.target = self }
        return item
    }

    private func buildStatusItem() {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = Self.statusImage()
        status.button?.toolTip = appName
        status.button?.setAccessibilityTitle(appName)
        statusLine = item("status", "", nil)
        statusLine.isEnabled = false
        setupItem = item("setup", L("menu.setup"), #selector(openSetup))
        openItem = item("open", L("menu.open"), #selector(openPiWeb))
        restartItem = item("restart", L("menu.restart"), #selector(restartPiWeb))
        logItem = item("log", L("menu.showLog"), #selector(showLog))
        remoteItem = item("remote", L("remote.menu"), #selector(toggleRemoteAccess))
        portItem = item("port", "", #selector(changePort))
        loginItem = item("login", L("login.menu"), #selector(toggleLoginItem))
        versionItem = item("version", "", #selector(openReleases))
        updateItem = item("update", L("update.checkMenu"), #selector(updateClicked))
        quitItem = item("quit", L("menu.quit"), #selector(NSApplication.terminate(_:)))
        quitItem.toolTip = L("menu.quitTip")
        for entry in [statusLine, setupItem, openItem, restartItem, logItem, NSMenuItem.separator(),
                      remoteItem, portItem, loginItem, NSMenuItem.separator(),
                      versionItem, updateItem, NSMenuItem.separator(), quitItem] {
            menu.addItem(entry)
        }
        menu.delegate = self
        status.menu = menu
        statusItem = status
    }

    /// Each time the menu opens: the last state at once, and a new read off the main thread that changes the open
    /// menu in place when it is done. Nothing here waits for `pi-agent`.
    func menuNeedsUpdate(_ menu: NSMenu) {
        updateMenuTitles()
        refreshInBackground()
    }

    func updateMenuTitles() {
        statusLine.title = statusText
        setupItem.isHidden = state.installed
        restartItem.title = state.service.loaded ? L("menu.restart") : L("menu.start")
        portItem.title = L("port.menu", state.port)
        loginItem.state = LoginItem.enabled ? .on : .off
        versionItem.title = L("menu.version", state.version)
        if !checking {
            updateItem.title = availableUpdate.map { L("update.menu", $0.latest) } ?? L("update.checkMenu")
        }
        for entry in menu.items where entry.tag == Self.remoteDetailTag { menu.removeItem(entry) }
        remoteItem.state = state.remoteConfigured ? .on : .off
        guard state.remoteConfigured && state.installed else { return }
        var index = menu.index(of: remoteItem)
        let first = index + 1
        if state.remoteListening {
            for address in RemoteAccess.addresses() {
                let url = "http://\(address):\(state.port)"
                let entry = item("copy", L("remote.copy", url), #selector(copyAddress(_:)))
                entry.representedObject = url
                index += 1
                menu.insertItem(entry, at: index)
            }
        }
        index += 1
        menu.insertItem(item("password", L("remote.changeMenu"), #selector(changePassword)), at: index)
        for entry in menu.items[first...index] { entry.tag = Self.remoteDetailTag }
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuOpened = true
        if availableUpdate != nil { showUpdateBadge(false) }
    }

    func menuDidClose(_ menu: NSMenu) { menuOpened = false }

    /// The menu enables its items itself (autoenablesItems): it asks here.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(openSetup), #selector(openReleases), #selector(toggleLoginItem), #selector(copyAddress(_:)),
             #selector(NSApplication.terminate(_:)):
            return true
        case #selector(updateClicked):
            return state.installed && !checking
        case #selector(openPiWeb), #selector(showLog):
            return state.installed
        default:
            return state.installed && !busy
        }
    }

    // MARK: Actions

    @objc func openSetup() {
        let command = URL(fileURLWithPath: "/Applications/Pi Agent.command")
        if FileManager.default.fileExists(atPath: command.path) { NSWorkspace.shared.open(command) }
        else { prompts.notice(L("error.title"), L("error.notInstalled", kit.home.path)) }
    }

    /// `pi-agent open`: the page in the default browser, at the port the install uses.
    @objc func openPiWeb() {
        guard kit.installed else { return openSetup() }
        work.async {
            let call = self.kit.run(["open"], timeout: 30)
            if !call.ok { DispatchQueue.main.async { self.failed(call) } }
        }
    }

    @objc func showLog() {
        let fm = FileManager.default
        if fm.fileExists(atPath: kit.logURL.path) { NSWorkspace.shared.activateFileViewerSelecting([kit.logURL]) }
        else { NSWorkspace.shared.open(kit.logURL.deletingLastPathComponent()) }
    }

    /// `pi-agent restart` (it ends the running conversations, so it asks first), or `pi-agent start` when launchd
    /// has no agent loaded.
    @objc func restartPiWeb() {
        if !state.service.loaded { return change(["start"], port: state.port) }
        guard prompts.confirm(L("restart.title"), L("restart.detail"), L("restart.button")) else { return }
        change(["restart"], port: state.port)
    }

    /// `pi-agent port N --restart`, then the page at the new address (the open pages belong to the old one).
    @objc func changePort() {
        let current = state.port
        guard let chosen = prompts.askPort(L("port.title"), L("port.detail"), L("remote.changeButton"), initial: current,
                                           validate: { Port.problem($0, current: current) }),
              chosen != current
        else { return }
        change(["port", chosen, "--restart"], port: chosen) { ok in
            if ok { self.openPiWeb() }
        }
    }

    @objc func copyAddress(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url, forType: .string)
    }

    /// On: a password first when the install has no usable one (`pi-agent remote password --stdin`), then
    /// `pi-agent remote on --restart`, which refuses when any condition does not hold. Off: `pi-agent remote off
    /// --restart`.
    @objc func toggleRemoteAccess() {
        let port = state.port
        if state.remoteConfigured {
            guard prompts.confirm(L("remoteOff.title"), L("remoteOff.detail"), L("remoteOff.button")) else { return }
            return change(["remote", "off", "--restart"], port: port)
        }
        var password: String?
        if !kit.passwordUsable {
            guard let p = prompts.askPassword(L("remote.title"), L("remote.detail"), L("remote.turnOn")) else { return }
            password = p
        } else {
            guard prompts.confirm(L("remote.title"), L("remote.detail"), L("remote.turnOn")) else { return }
        }
        change(["remote", "on", "--restart"], port: port, password: password)
    }

    /// `pi-agent remote password --stdin`, then `pi-agent restart`: Pi Web reads the password at its start.
    @objc func changePassword() {
        guard let p = prompts.askPassword(L("remote.changeTitle"), L("remote.changeDetail"), L("remote.changeButton")) else { return }
        change(["restart"], port: state.port, password: p)
    }

    /// Runs a command that changes something, with the menu's items waiting; then waits for Pi Web to answer on
    /// `port`. With `password`, `pi-agent remote password --stdin` comes first and must succeed.
    func change(_ args: [String], port: String, password: String? = nil, then done: ((Bool) -> Void)? = nil) {
        busy = true
        statusLine.title = statusText
        work.async {
            var call: KitCall?
            if let password {
                let saved = self.kit.run(["remote", "password", "--stdin"], stdin: Data((password + "\n").utf8), timeout: 30)
                if !saved.ok { call = saved }
            }
            if call == nil {
                // A restart stops Pi Web and waits for launchd; the command's own waits stay inside this.
                call = self.kit.run(args, timeout: 240)
            }
            var answering = true
            if let call, call.ok, self.waitSeconds > 0 {
                answering = Port.waitUntilAnswering(port, seconds: self.waitSeconds)
            }
            let result = call!
            // The state after the change, read here (off the main thread) before the menu's items are released.
            let ticket = self.startRead()
            let after = self.readState()
            DispatchQueue.main.async {
                self.busy = false
                self.apply(after, read: ticket)
                self.updateMenuTitles()
                if !result.ok { self.failed(result) }
                else if !answering { self.prompts.notice(L("error.title"), L("error.notAnswering", port)) }
                done?(result.ok)
            }
        }
    }

    private func failed(_ call: KitCall) {
        let name = call.args.prefix(2).joined(separator: " ")
        prompts.notice(L("error.title"), L("error.kitFailed", name, String(call.status)) + "\n\n" + call.tail)
    }

    @objc func toggleLoginItem() {
        do {
            if LoginItem.enabled { try LoginItem.disable() }
            else {
                guard !LoginItem.isTranslocated else { return prompts.notice(L("login.failed"), L("login.moveFirst")) }
                try LoginItem.enable(openSettings: selftest == nil)
            }
        } catch {
            prompts.notice(L("login.failed"), error.localizedDescription)
        }
        loginItem.state = LoginItem.enabled ? .on : .off
    }

    @objc func openReleases() { NSWorkspace.shared.open(releasesURL) }

    // MARK: Updates

    /// `pi-agent update-check --json`, which asks the kit's releases on GitHub. It never downloads or installs
    /// anything; an update is the release page and the kit's own update path.
    @objc func updateClicked() {
        checking = true
        updateItem.title = L("update.checking")
        work.async {
            let call = self.kit.run(["update-check", "--json"], timeout: 60)
            let info = call.ok ? UpdateInfo(json: call.output) : nil
            DispatchQueue.main.async {
                self.checking = false
                self.updateItem.title = L("update.checkMenu")
                guard let info else {
                    return self.prompts.notice(L("update.checkFailed"), call.tail)
                }
                self.availableUpdate = info.available ? info : nil
                self.updateMenuTitles()
                self.showUpdateBadge(false)
                if !info.available { return self.prompts.notice(L("update.upToDate", info.installed), "") }
                let choice = self.prompts.choose(L("update.title", info.latest), L("update.detail", info.installed),
                                                 [L("update.openPage"), L("update.later")])
                if choice == 0 { NSWorkspace.shared.open(info.url ?? releasesURL) }
            }
        }
    }

    /// The daily check: a dot on the menu bar icon when there is a newer release, nothing else.
    private func quietUpdateCheck() {
        guard kit.installed, !checking else { return }
        work.async {
            let call = self.kit.run(["update-check", "--json"], timeout: 60, purpose: "daily")
            guard call.ok, let info = UpdateInfo(json: call.output), info.available else { return }
            DispatchQueue.main.async {
                let seen = UserDefaults.standard.string(forKey: "seenUpdateVersion") == info.latest
                self.availableUpdate = info
                self.updateMenuTitles()
                if !seen { self.showUpdateBadge(true) }
            }
        }
    }

    private func showUpdateBadge(_ on: Bool) {
        if !on, let info = availableUpdate { UserDefaults.standard.set(info.latest, forKey: "seenUpdateVersion") }
        statusItem?.button?.image = Self.statusImage(badge: on)
        statusItem?.button?.toolTip = on ? availableUpdate.map { L("update.title", $0.latest) } : appName
    }

    /// The π of the menu bar. Plain, a template image the menu bar tints; with a red dot (an update), not a
    /// template, so the π takes the menu bar's text color. Upstream's drawing.
    static func statusImage(badge: Bool = false) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let text = NSAttributedString(string: "π", attributes: [
                .font: NSFont.systemFont(ofSize: 17, weight: .semibold),
                .foregroundColor: badge ? NSColor.labelColor : NSColor.black,
            ])
            let bounds = text.size()
            text.draw(at: NSPoint(x: (rect.width - bounds.width) / 2, y: (rect.height - bounds.height) / 2))
            if badge {
                NSColor.systemRed.setFill()
                NSBezierPath(ovalIn: NSRect(x: rect.width - 7, y: rect.height - 7, width: 6, height: 6)).fill()
            }
            return true
        }
        image.isTemplate = !badge
        return image
    }

    // MARK: CI helpers (selftest.swift)

    /// The menu as it shows the last state read: id, title, enabled, checked, hidden.
    func menuSnapshot() -> [[String: Any]] {
        updateMenuTitles()
        return menu.items.map { entry in
            if entry.isSeparatorItem { return ["separator": true] }
            return ["id": entry.identifier?.rawValue ?? "", "title": entry.title,
                    "enabled": entry.action != nil && validateMenuItem(entry), "checked": entry.state == .on,
                    "hidden": entry.isHidden]
        }
    }

    /// Chooses the menu item ID as a click would, on the last state read (the selftest reads it just before), then its
    /// action if enabled.
    func invoke(_ id: String) -> [String: Any] {
        updateMenuTitles()
        guard let index = menu.items.firstIndex(where: { $0.identifier?.rawValue == id }) else {
            return ["item": id, "error": "no such menu item"]
        }
        let entry = menu.items[index]
        let enabled = entry.action != nil && validateMenuItem(entry) && !entry.isHidden
        let info: [String: Any] = ["item": id, "title": entry.title, "enabled": enabled, "checkedBefore": entry.state == .on]
        if enabled { menu.performActionForItem(at: index) }
        return info
    }

    /// Opens the menu from the menu bar, as a click does (for --screenshot-menu). Returns at once; the menu stays
    /// open until that copy of the app ends.
    func openMenuForScreenshot() {
        DispatchQueue.main.async {
            self.statusItem?.button?.performClick(nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            guard !self.menuOpened, let button = self.statusItem?.button else { return }
            self.menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
        }
    }

    private func runOneShot(_ mode: String, _ path: String) {
        let url = URL(fileURLWithPath: path)
        switch mode {
        case "snapshot":
            let report: [String: Any] = ["installed": state.installed, "home": kit.home.path, "label": kit.label,
                                         "menu": menuSnapshot(), "trace": kit.trace, "stateRead": state.read,
                                         "menuOpenMs": menuOpenMs ?? -1, "firstReadMs": firstReadMs ?? -1]
            SelfTest.writeJSON(report, to: url)
            exit(0)
        default:
            Thread.detachNewThread { SelfTest.screenshotOfMenu(app: self, to: url) }
        }
    }
}

// MARK: Start

let launchArguments = CommandLine.arguments
func argument(after flag: String) -> String? {
    guard let i = launchArguments.firstIndex(of: flag), i + 1 < launchArguments.count else { return nil }
    return launchArguments[i + 1]
}

let launchEnvironment = ProcessInfo.processInfo.environment
let launchKit = Kit(environment: launchEnvironment)
let selftestOut = argument(after: "--selftest")
var launchOneShot: (String, String)?
if let path = argument(after: "--snapshot") { launchOneShot = ("snapshot", path) }
if let path = argument(after: "--screenshot-menu") { launchOneShot = ("screenshot", path) }
let launchScripted = selftestOut != nil || launchOneShot != nil
let launchPrompts: Prompts = launchScripted ? ScriptedPrompts(environment: launchEnvironment) : ScreenPrompts()
let launchSelftest = selftestOut.map { SelfTest(out: URL(fileURLWithPath: $0), environment: launchEnvironment) }
let launchWait = Double(launchEnvironment["PI_AGENT_TRAY_TEST_WAIT_S"] ?? "") ?? 90

let application = NSApplication.shared
let appDelegate = AppDelegate(kit: launchKit, prompts: launchPrompts, selftest: launchSelftest, oneShot: launchOneShot,
                              waitSeconds: launchScripted ? launchWait : 90)
application.delegate = appDelegate
application.setActivationPolicy(.accessory)
application.run()

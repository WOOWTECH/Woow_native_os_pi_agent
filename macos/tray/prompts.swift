// The dialogs of the menu. On screen, upstream's alerts (MIT, agegr; THIRD_PARTY_NOTICES): the port field and the
// twice-typed password. In the selftest, scripted answers, so CI can drive every menu item without a person.

import AppKit

protocol Prompts: AnyObject {
    func confirm(_ title: String, _ detail: String, _ button: String) -> Bool
    /// A port that passes `validate`, or nil when cancelled.
    func askPort(_ title: String, _ detail: String, _ button: String, initial: String, validate: (String) -> String?) -> String?
    /// A password typed twice, at least RemoteAccess.minimumLength long, or nil when cancelled.
    func askPassword(_ title: String, _ detail: String, _ button: String) -> String?
    func notice(_ title: String, _ detail: String)
    /// The index of the button chosen.
    func choose(_ title: String, _ detail: String, _ buttons: [String]) -> Int
}

final class ScreenPrompts: Prompts {
    func confirm(_ title: String, _ detail: String, _ button: String) -> Bool {
        choose(title, detail, [button, L("button.cancel")]) == 0
    }

    func askPort(_ title: String, _ detail: String, _ button: String, initial: String, validate: (String) -> String?) -> String? {
        var text = initial
        var problem: String?
        while true {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = problem.map { detail + "\n\n" + $0 } ?? detail
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
            field.stringValue = text
            alert.accessoryView = field
            alert.addButton(withTitle: button)
            alert.addButton(withTitle: L("button.cancel"))
            alert.window.initialFirstResponder = field
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            text = field.stringValue.trimmingCharacters(in: .whitespaces)
            if let p = validate(text) { problem = p; continue }
            return text
        }
    }

    func askPassword(_ title: String, _ detail: String, _ button: String) -> String? {
        var problem: String?
        while true {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = problem.map { detail + "\n\n" + $0 } ?? detail
            let first = NSSecureTextField(frame: NSRect(x: 0, y: 30, width: 260, height: 24))
            first.placeholderString = L("remote.password", String(RemoteAccess.minimumLength))
            let second = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
            second.placeholderString = L("remote.repeat")
            first.nextKeyView = second
            let fields = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 54))
            fields.addSubview(first)
            fields.addSubview(second)
            alert.accessoryView = fields
            alert.addButton(withTitle: button)
            alert.addButton(withTitle: L("button.cancel"))
            alert.window.initialFirstResponder = first
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            let password = first.stringValue
            if let p = Self.passwordProblem(password, password2: second.stringValue) { problem = p; continue }
            return password
        }
    }

    static func passwordProblem(_ password: String, password2: String) -> String? {
        if password.count < RemoteAccess.minimumLength { return L("remote.tooShort", String(RemoteAccess.minimumLength)) }
        if password != password2 { return L("remote.mismatch") }
        // The command keeps the first line only.
        if password.contains("\n") || password.contains("\r") { return L("remote.mismatch") }
        return nil
    }

    func notice(_ title: String, _ detail: String) {
        _ = choose(title, detail, [L("button.ok")])
    }

    func choose(_ title: String, _ detail: String, _ buttons: [String]) -> Int {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        for b in buttons { alert.addButton(withTitle: b) }
        let r = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return max(0, min(buttons.count - 1, r))
    }
}

/// The selftest's answers: PI_AGENT_TRAY_TEST_PORT, the password from the file PI_AGENT_TRAY_TEST_PASSWORD_FILE
/// (never from the environment itself), every confirmation yes, an update offer answered with
/// PI_AGENT_TRAY_TEST_UPDATE_CHOICE (0 open the page, 1 later; default later). Each dialog is recorded, without
/// the password.
final class ScriptedPrompts: Prompts {
    private let lock = NSLock()
    private var entries: [[String: Any]] = []
    let port: String?
    let password: String?
    let updateChoice: Int

    init(environment env: [String: String]) {
        port = env["PI_AGENT_TRAY_TEST_PORT"]
        if let file = env["PI_AGENT_TRAY_TEST_PASSWORD_FILE"],
           let text = try? String(contentsOfFile: file, encoding: .utf8) {
            password = text.split(separator: "\n").first.map(String.init)
        } else {
            password = nil
        }
        updateChoice = Int(env["PI_AGENT_TRAY_TEST_UPDATE_CHOICE"] ?? "") ?? 1
    }

    private func record(_ entry: [String: Any]) {
        lock.lock()
        entries.append(entry)
        lock.unlock()
    }

    var dialogs: [[String: Any]] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }

    func confirm(_ title: String, _ detail: String, _ button: String) -> Bool {
        record(["dialog": "confirm", "title": title, "answer": button])
        return true
    }

    func askPort(_ title: String, _ detail: String, _ button: String, initial: String, validate: (String) -> String?) -> String? {
        guard let port else { record(["dialog": "port", "title": title, "initial": initial, "answer": "cancel"]); return nil }
        if let problem = validate(port) {
            record(["dialog": "port", "title": title, "initial": initial, "answer": port, "refused": problem])
            return nil
        }
        record(["dialog": "port", "title": title, "initial": initial, "answer": port])
        return port
    }

    func askPassword(_ title: String, _ detail: String, _ button: String) -> String? {
        guard let password else { record(["dialog": "password", "title": title, "answer": "cancel"]); return nil }
        if let problem = ScreenPrompts.passwordProblem(password, password2: password) {
            record(["dialog": "password", "title": title, "refused": problem])
            return nil
        }
        record(["dialog": "password", "title": title, "answer": "(\(password.count) characters, typed twice)"])
        return password
    }

    func notice(_ title: String, _ detail: String) {
        record(["dialog": "notice", "title": title, "detail": Kit.redacted(detail)])
    }

    func choose(_ title: String, _ detail: String, _ buttons: [String]) -> Int {
        let i = max(0, min(buttons.count - 1, updateChoice))
        record(["dialog": "choose", "title": title, "detail": Kit.redacted(detail), "buttons": buttons, "answer": buttons[i]])
        return i
    }
}

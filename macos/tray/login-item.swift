// Open this menu at login: the app as one of macOS's login items (SMAppService.mainApp, macOS 13). Upstream's
// login-item.swift (MIT, agegr; THIRD_PARTY_NOTICES) without its update hand-over: this app never replaces itself.
//
// It concerns only this menu. Pi Web itself starts at login without it: the install's launchd agent has RunAtLoad.

import AppKit
import ServiceManagement

enum LoginItem {
    static var enabled: Bool { SMAppService.mainApp.status == .enabled }

    static var statusName: String {
        switch SMAppService.mainApp.status {
        case .notRegistered: return "notRegistered"
        case .enabled: return "enabled"
        case .requiresApproval: return "requiresApproval"
        case .notFound: return "notFound"
        @unknown default: return "unknown"
        }
    }

    static func enable(openSettings: Bool = true) throws {
        do { try SMAppService.mainApp.register() } catch {
            // Turned off in System Settings, it can only be turned on there.
            guard SMAppService.mainApp.status == .requiresApproval else { throw error }
        }
        if openSettings && SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    static func disable() throws { try SMAppService.mainApp.unregister() }

    /// Opened where it was downloaded, the app runs from a read-only copy at a random path, which macOS would
    /// register and lose at the next login.
    static var isTranslocated: Bool { Bundle.main.bundleURL.path.contains("/AppTranslocation/") }
}

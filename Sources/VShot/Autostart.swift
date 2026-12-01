import Foundation
import AppKit
import ServiceManagement

// MARK: - Native macOS "Open at Login" ("Abrir no Início da Sessão") via SMAppService.mainApp

enum Autostart {
    private static let legacyLaunchAgentURL: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        .appendingPathComponent("com.vshot.mac.plist")

    static var isAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    static var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    static func apply(enabled: Bool) throws {
        // Always clean up legacy LaunchAgent plist so macOS doesn't register a bare EXEC
        // under "Atividade de Apps em 2º Plano" instead of "Abrir no Início da Sessão".
        if FileManager.default.fileExists(atPath: legacyLaunchAgentURL.path) {
            try? FileManager.default.removeItem(at: legacyLaunchAgentURL)
        }

        guard isAppBundle else { return }

        let service = SMAppService.mainApp
        if enabled {
            if service.status != .enabled {
                try service.register()
            }
        } else {
            if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            }
        }
    }

    static func openLoginItemsSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.LoginItems-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.users"
        ]
        for raw in urls {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return
            }
        }
    }
}

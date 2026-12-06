import Foundation
import ServiceManagement

/// Manages macOS Login Item registration via `SMAppService.mainApp` (macOS 13+).
@MainActor
final class LaunchAtLoginManager: ObservableObject {
    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var statusDescription: String = ""
    @Published private(set) var lastError: String?

    var isSupportedBundle: Bool {
        Bundle.main.bundleURL.pathExtension.lowercased() == "app"
    }

    init() {
        refresh()
    }

    func refresh() {
        guard isSupportedBundle else {
            isEnabled = false
            statusDescription = "Run from DuckyKeyboardMod.app to enable Launch at Login"
            return
        }

        let status = SMAppService.mainApp.status
        switch status {
        case .enabled:
            isEnabled = true
            statusDescription = "Enabled in System Settings → Login Items"
        case .requiresApproval:
            isEnabled = false
            statusDescription = "Requires approval in System Settings → Login Items"
        case .notRegistered:
            isEnabled = false
            statusDescription = "Disabled"
        case .notFound:
            isEnabled = false
            statusDescription = "App bundle not registered"
        @unknown default:
            isEnabled = false
            statusDescription = "Unknown status"
        }
    }

    func setEnabled(_ enable: Bool) {
        guard isSupportedBundle else {
            refresh()
            return
        }

        do {
            if enable {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        refresh()
    }
}

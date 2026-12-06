import AppKit
import DuckyCore
import SwiftUI

@MainActor
final class AppState {
    static let shared = AppState()

    let controller: KeyboardMapperController
    let launchAtLogin: LaunchAtLoginManager
    let popoverUIState: PopoverUIState

    private init() {
        self.controller = KeyboardMapperController()
        self.launchAtLogin = LaunchAtLoginManager()
        self.popoverUIState = PopoverUIState()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep the app strictly in the macOS menu bar without a Dock icon.
        NSApp.setActivationPolicy(.accessory)
        // Start USB hot-plug watcher and perform initial Ducky One scan immediately on launch.
        AppState.shared.controller.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppState.shared.controller.handleApplicationWillTerminate()
    }
}

@main
struct DuckyKeyboardModApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var controller = AppState.shared.controller
    @ObservedObject private var launchAtLogin = AppState.shared.launchAtLogin
    @ObservedObject private var popoverUIState = AppState.shared.popoverUIState

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(
                controller: controller,
                launchAtLogin: launchAtLogin,
                uiState: popoverUIState
            )
        } label: {
            MenuBarIconLabel(status: controller.status)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarIconLabel: View {
    let status: MappingStatus

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbolName)
                .symbolRenderingMode(.monochrome)
            if let badge = badgeText {
                Text(badge)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
            }
        }
        .help(status.headline)
    }

    private var symbolName: String {
        switch status {
        case .duckyDetectedMapped:
            return "keyboard.fill"
        case .duckyDetectedUnmapped:
            return "keyboard"
        case .error:
            return "keyboard.badge.exclamationmark"
        case .scanning, .noDuckyDetected:
            return "keyboard"
        }
    }

    private var badgeText: String? {
        switch status {
        case .duckyDetectedMapped:
            return "⌘"
        case .duckyDetectedUnmapped:
            return "PC"
        case .scanning, .noDuckyDetected, .error:
            return nil
        }
    }
}

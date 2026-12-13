import AppKit
import SwiftUI

enum AppBuildInfo {
    static var displayName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? "Ducky Mac Mapper"
    }

    static var shortVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? "1.0.0"
    }

    static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
            ?? "dev"
    }

    static var versionLabel: String {
        "Version \(shortVersion) (Build \(buildNumber))"
    }

    static func loadAboutGraphic() -> NSImage? {
        if let url = Bundle.main.url(forResource: "AboutGraphic", withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return nil
    }
}

@MainActor
final class AboutWindowController {
    static let shared = AboutWindowController()

    private var window: NSWindow?

    private init() {}

    func show() {
        if let existing = window {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let hostingController = NSHostingController(rootView: AboutView { [weak self] in
            self?.window?.close()
        })

        let win = NSWindow(contentViewController: hostingController)
        win.title = "About \(AppBuildInfo.displayName)"
        win.styleMask = [.titled, .closable, .fullSizeContentView]
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.standardWindowButton(.miniaturizeButton)?.isHidden = true
        win.standardWindowButton(.zoomButton)?.isHidden = true
        win.setContentSize(NSSize(width: 440, height: 430))
        win.center()

        self.window = win
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }
}

struct AboutView: View {
    let onClose: () -> Void

    private let aboutGraphic = AppBuildInfo.loadAboutGraphic()

    var body: some View {
        VStack(spacing: 0) {
            // Hero Graphic Banner
            ZStack(alignment: .bottomLeading) {
                if let image = aboutGraphic {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 440, height: 215)
                        .clipped()
                } else {
                    LinearGradient(
                        colors: [
                            Color(red: 0.11, green: 0.13, blue: 0.21),
                            Color(red: 0.06, green: 0.07, blue: 0.12)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(width: 440, height: 215)
                    .overlay(
                        Image(systemName: "keyboard.fill")
                            .font(.system(size: 64))
                            .foregroundStyle(Color.yellow.opacity(0.85))
                    )
                }

                // Bottom readability scrim
                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.68)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 92)

                // App icon + title overlaid cleanly on banner bottom
                HStack(spacing: 12) {
                    if let icon = NSApp.applicationIconImage {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 54, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(AppBuildInfo.displayName)
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)

                        Text(AppBuildInfo.versionLabel)
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.white.opacity(0.18)))
                            .foregroundStyle(Color.white.opacity(0.95))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
            }
            .frame(width: 440, height: 215)

            // Details Body
            VStack(alignment: .leading, spacing: 14) {
                Text("Automatically detects USB Ducky One keyboards and applies a scoped PC-to-Mac HID key mapping — leaving Apple Magic Keyboards and built-in Mac keyboards untouched.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 8) {
                    AboutFeatureRow(
                        icon: "cable.connector.horizontal",
                        title: "Instant USB Hot-Plug Detection",
                        subtitle: "Native IOKit IOHIDEventService watcher + sleep/wake recovery"
                    )
                    AboutFeatureRow(
                        icon: "command",
                        title: "Per-Device PC → Mac & Media Shortcuts",
                        subtitle: "Swaps Alt/⌘, Fn+PgUp/PgDn for selected audio volume, and Fn+↑ for Mission Control"
                    )
                    AboutFeatureRow(
                        icon: "keyboard",
                        title: "Built for All Ducky One Series",
                        subtitle: "Supports all One 2 models (DKON1887 TKL, Full, RGB, SF, Mini, Mecha, Pro) plus One & One 3"
                    )
                }

                Divider()

                HStack {
                    Text("Native Swift · macOS 13+")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)

                    Spacer()

                    Button("Done") {
                        onClose()
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding(18)
        }
        .frame(width: 440)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct AboutFeatureRow: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 22, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.accentColor.opacity(0.12))
                )

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }
}

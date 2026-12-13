import AppKit
import DuckyCore
import SwiftUI

@MainActor
final class PopoverUIState: ObservableObject {
    @Published var showMappingOptions = true
    @Published var showDiagnostics = false
    @Published var copiedCommand = false
}

struct MenuBarPopoverView: View {
    @ObservedObject var controller: KeyboardMapperController
    @ObservedObject var launchAtLogin: LaunchAtLoginManager
    @ObservedObject var uiState: PopoverUIState

    var body: some View {
        VStack(spacing: 0) {
            headerSection

            Divider()

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 12) {
                    deviceStatusCard
                    primaryControlsCard
                    mappingOptionsSection
                    diagnosticsSection
                }
                .padding(14)
            }
            .frame(maxHeight: 500)

            Divider()

            footerBar
        }
        .frame(width: 350)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            launchAtLogin.refresh()
        }
    }

    // MARK: - Header (Pinned Top Bar with Mac / PC Toggle)

    private var headerSection: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(statusAccentColor.opacity(0.16))
                        .frame(width: 34, height: 34)
                    Image(systemName: controller.status.isMapped ? "keyboard.fill" : "keyboard")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(statusAccentColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text("Ducky Mac Mapper")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("b\(AppBuildInfo.buildNumber)")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                    }

                    HStack(spacing: 5) {
                        Circle()
                            .fill(statusAccentColor)
                            .frame(width: 7, height: 7)
                        Text(controller.status.headline)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Button {
                    Task { await controller.refreshDevices(reason: "Manual refresh") }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.borderless)
                .help("Rescan USB keyboards")
            }

            // Always-visible pinned Mac / PC mode toggle right in the toolbar popover header
            HStack(spacing: 8) {
                Picker("Keyboard Mode", selection: $controller.isMappingEnabled) {
                    Text("⌘ Mac Mode").tag(true)
                    Text("PC Mode").tag(false)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.regular)

                Toggle("", isOn: $controller.isMappingEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help(controller.isMappingEnabled ? "Switch to PC Mode" : "Switch to Mac Mode")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: - Detected Device Card

    private var deviceStatusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let error = controller.lastError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if !controller.detectedDuckyKeyboards.isEmpty {
                ForEach(controller.detectedDuckyKeyboards) { device in
                    HStack(alignment: .center, spacing: 8) {
                        Image(systemName: "cable.connector.horizontal")
                            .font(.system(size: 13))
                            .foregroundStyle(statusAccentColor)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.productName)
                                .font(.system(size: 12.5, weight: .semibold))
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                Text("USB")
                                Text("•")
                                Text(device.hardwareIdentifier)
                                    .fontDesign(.monospaced)
                                if !device.serviceRegistryIDs.isEmpty {
                                    Text("•")
                                    Text("\(device.serviceRegistryIDs.count) HID \(device.serviceRegistryIDs.count == 1 ? "iface" : "ifaces")")
                                }
                            }
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Text(controller.mappedDeviceIDs.contains(device.id) ? "MAC" : "PC")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                Capsule()
                                    .fill(controller.mappedDeviceIDs.contains(device.id) ? Color.green.opacity(0.18) : Color.orange.opacity(0.18))
                            )
                            .foregroundStyle(controller.mappedDeviceIDs.contains(device.id) ? Color.green : Color.orange)
                    }
                }

                Divider()

                ModifierPreviewStrip(
                    isMapped: controller.status.isMapped,
                    swapLeftAltCmd: controller.settings.swapLeftAltAndCommand
                )
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Image(systemName: "cable.connector.slash")
                            .font(.system(size: 18))
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Waiting for Ducky One on USB")
                                .font(.system(size: 12, weight: .medium))
                            Text("Plug in your Ducky One keyboard via USB. PC-to-Mac mapping applies automatically without affecting Apple keyboards.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if !controller.unmatchedUSBKeyboards.isEmpty {
                        Divider()
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Other USB HID Keyboards Connected")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)

                            ForEach(controller.unmatchedUSBKeyboards) { kb in
                                HStack(spacing: 6) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(kb.productName)
                                            .font(.system(size: 11, weight: .medium))
                                            .lineLimit(1)
                                        Text("\(kb.hardwareIdentifier)\(kb.manufacturer.map { " · \($0)" } ?? "")")
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Button("Map") {
                                        controller.approveCustomKeyboard(kb)
                                    }
                                    .font(.system(size: 10, weight: .medium))
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                    .help("Always recognize and map \(kb.productName) (\(kb.hardwareIdentifier))")
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Primary Controls

    private var primaryControlsCard: some View {
        Toggle(isOn: $controller.settings.autoMapOnConnect) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Auto-switch to Mac Mode on USB connect")
                    .font(.system(size: 11.5, weight: .medium))
                Text("Automatically apply Mac layout on plug-in & wake")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Mapping Options

    private var mappingOptionsSection: some View {
        DisclosureGroup(isExpanded: $uiState.showMappingOptions) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Swap Left Alt ↔ Left ⌘ Command (Win)", isOn: $controller.settings.swapLeftAltAndCommand)
                    .font(.system(size: 11.5))

                Toggle("Swap Right Alt ↔ Right ⌘ Command (Win)", isOn: $controller.settings.swapRightAltAndCommand)
                    .font(.system(size: 11.5))

                Divider()

                VStack(alignment: .leading, spacing: 2) {
                    Toggle("Home / End → Volume Up / Down", isOn: $controller.settings.mapFnPageUpDownToVolume)
                        .font(.system(size: 11.5))
                    Text("SF: Fn+PgUp/PgDn · Mini: Fn+[/'] · TKL/Full: Home/End")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 20)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Toggle("Fn + ↑ / F19 → Mission Control", isOn: $controller.settings.mapFnUpArrowToMissionControl)
                        .font(.system(size: 11.5))
                        .help("Triggers Mission Control on Fn+↑ or F19 (zero-permission Carbon hotkey for Ducky Macro bindings)")

                    Text(controller.isNativeMissionControlActive
                         ? "Active · Zooms out all windows across all displays"
                         : "Zooms out all windows across all displays")
                        .font(.system(size: 10))
                        .foregroundStyle(controller.isNativeMissionControlActive ? .green : .secondary)
                        .padding(.leading, 20)
                }

                Divider()

                Toggle("PrtSc / ScrLk / Pause → F13 / F14 / F15", isOn: $controller.settings.mapPrintScreenClusterToF13F15)
                    .font(.system(size: 11.5))

                Toggle("Swap ISO § / ± ↔ ` / ~", isOn: $controller.settings.swapIsoSectionAndGrave)
                    .font(.system(size: 11.5))

                Divider()

                HStack {
                    Text("Menu (App) Key")
                        .font(.system(size: 11.5))
                    Spacer()
                    Picker("", selection: $controller.settings.menuKeyBehavior) {
                        ForEach(MenuKeyBehavior.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(width: 145)
                }

                HStack {
                    Text("Caps Lock")
                        .font(.system(size: 11.5))
                    Spacer()
                    Picker("", selection: $controller.settings.capsLockBehavior) {
                        ForEach(CapsLockBehavior.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(width: 145)
                }

                Divider()

                Toggle("Match any Ducky USB keyboard (not just One)", isOn: $controller.settings.matchAnyDuckyUSBKeyboard)
                    .font(.system(size: 11.5))

                HStack {
                    Spacer()
                    Button("Reset Defaults") {
                        controller.settings = MappingSettings()
                    }
                    .font(.system(size: 10.5))
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.top, 2)
            }
            .padding(.top, 8)
            .controlSize(.small)
        } label: {
            HStack {
                Text("PC → Mac Mapping Rules")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(controller.activeRules.count)")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - System & Diagnostics

    private var diagnosticsSection: some View {
        DisclosureGroup(isExpanded: $uiState.showDiagnostics) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(
                        "Launch at Login",
                        isOn: Binding(
                            get: { launchAtLogin.isEnabled },
                            set: { launchAtLogin.setEnabled($0) }
                        )
                    )
                    .disabled(!launchAtLogin.isSupportedBundle)
                    .font(.system(size: 11.5))

                    if !launchAtLogin.statusDescription.isEmpty {
                        Text(launchAtLogin.statusDescription)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }

                    Toggle("Restore PC layout when quitting app", isOn: $controller.settings.restorePCMappingOnQuit)
                        .font(.system(size: 11.5))
                }
                .controlSize(.small)

                Divider()

                VStack(alignment: .leading, spacing: 4) {
                    Text("Connected Keyboards (\(controller.allKeyboards.count))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)

                    if controller.allKeyboards.isEmpty {
                        Text("None detected")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(controller.allKeyboards) { kb in
                            let reason = controller.matchReason(for: kb)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 4) {
                                    Image(systemName: reason.isMatch ? "checkmark.circle.fill" : "minus.circle")
                                        .font(.system(size: 10))
                                        .foregroundStyle(reason.isMatch ? .green : .secondary)
                                    Text(kb.productName)
                                        .font(.system(size: 11, weight: .medium))
                                        .lineLimit(1)
                                    Spacer()
                                    if kb.isUSB {
                                        if controller.isCustomApproved(kb) {
                                            Button("Remove") {
                                                controller.removeCustomKeyboard(kb)
                                            }
                                            .font(.system(size: 9.5))
                                            .buttonStyle(.bordered)
                                            .controlSize(.mini)
                                        } else if !reason.isMatch {
                                            Button("Map") {
                                                controller.approveCustomKeyboard(kb)
                                            }
                                            .font(.system(size: 9.5))
                                            .buttonStyle(.bordered)
                                            .controlSize(.mini)
                                        }
                                    }
                                    Text(kb.transport)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                Text("\(kb.hardwareIdentifier)\(kb.manufacturer.map { " · \($0)" } ?? "") · \(reason.description)")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                                    .padding(.leading, 14)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                if let cmd = controller.equivalentDiagnosticCommand() {
                    Divider()
                    HStack {
                        Text("Active hidutil Command")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(uiState.copiedCommand ? "Copied!" : "Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(cmd, forType: .string)
                            uiState.copiedCommand = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                uiState.copiedCommand = false
                            }
                        }
                        .font(.system(size: 10.5))
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }

                if !controller.eventLog.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Recent Activity")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)

                        ForEach(controller.eventLog.prefix(6)) { entry in
                            HStack(alignment: .top, spacing: 5) {
                                Text(Self.timeFormatter.string(from: entry.timestamp))
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                Text(entry.message)
                                    .font(.system(size: 10))
                                    .foregroundStyle(entry.isError ? .red : .secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .padding(.top, 8)
        } label: {
            Text("System & Diagnostics")
                .font(.system(size: 12, weight: .semibold))
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 8) {
            if let syncDate = controller.lastSyncDate {
                Text("Synced \(Self.timeFormatter.string(from: syncDate))")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            } else {
                Text(AppBuildInfo.versionLabel)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("About") {
                AboutWindowController.shared.show()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    // MARK: - Helpers

    private var mappingSubtitle: String {
        if !controller.isMappingEnabled {
            return "Native PC layout"
        }
        if controller.activeRules.isEmpty {
            return "No rules selected"
        }
        return "\(controller.activeRules.count) rules active"
    }

    private var statusAccentColor: Color {
        switch controller.status {
        case .duckyDetectedMapped:
            return .green
        case .duckyDetectedUnmapped:
            return .orange
        case .error:
            return .red
        case .scanning, .noDuckyDetected:
            return .secondary
        }
    }

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df
    }()
}

// MARK: - Visual Bottom-Row Modifier Strip

private struct ModifierPreviewStrip: View {
    let isMapped: Bool
    let swapLeftAltCmd: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Left Bottom Row")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)

            HStack(spacing: 4) {
                KeycapBadge(pcLabel: "Ctrl", activeLabel: "⌃ Ctrl", isSwapped: false)
                KeycapBadge(
                    pcLabel: "Win",
                    activeLabel: (isMapped && swapLeftAltCmd) ? "⌥ Opt" : "⌘ Win",
                    isSwapped: isMapped && swapLeftAltCmd
                )
                KeycapBadge(
                    pcLabel: "Alt",
                    activeLabel: (isMapped && swapLeftAltCmd) ? "⌘ Cmd" : "⌥ Alt",
                    isSwapped: isMapped && swapLeftAltCmd
                )
                KeycapBadge(pcLabel: "Space", activeLabel: "Space", isSwapped: false, isWide: true)
            }
        }
    }
}

private struct KeycapBadge: View {
    let pcLabel: String
    let activeLabel: String
    let isSwapped: Bool
    var isWide: Bool = false

    var body: some View {
        VStack(spacing: 1) {
            Text(activeLabel)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(isSwapped ? Color.accentColor : Color.primary)
            Text(pcLabel)
                .font(.system(size: 8.5))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: isWide ? .infinity : 64)
        .padding(.vertical, 4)
        .padding(.horizontal, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSwapped ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(isSwapped ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.12), lineWidth: 1)
        )
    }
}

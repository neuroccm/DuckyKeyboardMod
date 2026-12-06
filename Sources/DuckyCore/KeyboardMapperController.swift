import Combine
import Foundation

public struct ActivityLogEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let message: String
    public let isError: Bool

    public init(id: UUID = UUID(), timestamp: Date = Date(), message: String, isError: Bool = false) {
        self.id = id
        self.timestamp = timestamp
        self.message = message
        self.isError = isError
    }
}

public enum MappingStatus: Equatable, Sendable {
    case scanning
    case noDuckyDetected
    case duckyDetectedMapped(count: Int)
    case duckyDetectedUnmapped(count: Int)
    case error(String)

    public var headline: String {
        switch self {
        case .scanning:
            return "Scanning USB devices…"
        case .noDuckyDetected:
            return "No Ducky One USB Detected"
        case .duckyDetectedMapped(let count):
            return count == 1 ? "Ducky Connected · Mac Mapped" : "\(count) Ducky Keyboards · Mac Mapped"
        case .duckyDetectedUnmapped(let count):
            return count == 1 ? "Ducky Connected · PC Layout" : "\(count) Ducky Keyboards · PC Layout"
        case .error:
            return "Mapping Error"
        }
    }

    public var isMapped: Bool {
        if case .duckyDetectedMapped = self { return true }
        return false
    }

    public var isConnected: Bool {
        switch self {
        case .duckyDetectedMapped, .duckyDetectedUnmapped:
            return true
        default:
            return false
        }
    }
}

/// Central controller coordinating USB Ducky One keyboard detection and PC-to-Mac HID mapping.
@MainActor
public final class KeyboardMapperController: ObservableObject {
    @Published public private(set) var allKeyboards: [HIDKeyboardDevice] = []
    @Published public private(set) var detectedDuckyKeyboards: [HIDKeyboardDevice] = []
    @Published public private(set) var mappedDeviceIDs: Set<String> = []
    @Published public private(set) var status: MappingStatus = .scanning
    @Published public private(set) var lastError: String?
    @Published public private(set) var lastSyncDate: Date?
    @Published public private(set) var eventLog: [ActivityLogEntry] = []
    @Published public private(set) var isAccessibilityTrusted: Bool = false
    @Published public private(set) var isNativeMissionControlActive: Bool = false

    /// Master switch for applying PC→Mac mappings while a Ducky One USB keyboard is connected.
    @Published public var isMappingEnabled: Bool {
        didSet {
            guard oldValue != isMappingEnabled else { return }
            let enabled = isMappingEnabled
            Task { [weak self] in
                await self?.applyCurrentMappingState(reason: enabled ? "User enabled Mac mapping" : "User paused Mac mapping")
            }
        }
    }

    @Published public var settings: MappingSettings {
        didSet {
            guard oldValue != settings else { return }
            settings.save(to: userDefaults)
            let scopeChanged = oldValue.matchAnyDuckyUSBKeyboard != settings.matchAnyDuckyUSBKeyboard
            let rulesChanged = oldValue.activeRules(useF19ForMissionControl: isNativeMissionControlActive)
                != settings.activeRules(useF19ForMissionControl: isNativeMissionControlActive)
                || oldValue.mapFnDeleteToMissionControl != settings.mapFnDeleteToMissionControl
            let autoMapTurnedOn = !oldValue.autoMapOnConnect && settings.autoMapOnConnect

            Task { [weak self] in
                guard let self else { return }
                if scopeChanged {
                    await self.refreshDevices(reason: "Updated device match scope")
                } else if autoMapTurnedOn && !self.detectedDuckyKeyboards.isEmpty && !self.isMappingEnabled {
                    self.isMappingEnabled = true
                } else if rulesChanged && self.isMappingEnabled && !self.detectedDuckyKeyboards.isEmpty {
                    await self.applyCurrentMappingState(reason: "Updated key mapping rules")
                } else if !self.settings.mapFnDeleteToMissionControl {
                    self.reconcileMissionControlMonitor()
                }
            }
        }
    }

    private let backend: KeyboardHIDBackend
    private let watcher: DeviceEventMonitor
    private let matcher: DuckyDeviceMatcher
    private let missionControlMonitor: MissionControlHotkeyMonitoring
    private let missionControlLauncher: @Sendable () -> Void
    private let userDefaults: UserDefaults

    private var hasStarted = false
    private var accessibilityPollTask: Task<Void, Never>?
    private let maxLogEntries = 40

    public init(
        backend: KeyboardHIDBackend = HIDUtilBackend(),
        watcher: DeviceEventMonitor = IOKitUSBDeviceWatcher(),
        matcher: DuckyDeviceMatcher = DuckyDeviceMatcher(),
        missionControlMonitor: MissionControlHotkeyMonitoring = CGEventMissionControlMonitor(),
        missionControlLauncher: @escaping @Sendable () -> Void = { CGEventMissionControlMonitor.launchMissionControl() },
        userDefaults: UserDefaults = .standard
    ) {
        self.backend = backend
        self.watcher = watcher
        self.matcher = matcher
        self.missionControlMonitor = missionControlMonitor
        self.missionControlLauncher = missionControlLauncher
        self.userDefaults = userDefaults

        let loadedSettings = MappingSettings.load(from: userDefaults)
        self.settings = loadedSettings
        self.isMappingEnabled = loadedSettings.autoMapOnConnect
        self.isAccessibilityTrusted = missionControlMonitor.isAccessibilityTrusted
    }

    public var activeRules: [KeyMappingRule] {
        settings.activeRules(useF19ForMissionControl: isNativeMissionControlActive)
    }

    public var primaryDuckyKeyboard: HIDKeyboardDevice? {
        detectedDuckyKeyboards.first
    }

    public func matchReason(for device: HIDKeyboardDevice) -> DuckyMatchReason {
        matcher.evaluate(device, matchAnyDucky: settings.matchAnyDuckyUSBKeyboard)
    }

    public func equivalentDiagnosticCommand() -> String? {
        guard let device = primaryDuckyKeyboard else { return nil }
        let rules = isMappingEnabled ? activeRules : []
        return backend.equivalentCommand(rules: rules, device: device)
    }

    /// Refreshes Accessibility trust state and upgrades/downgrades the Mission Control trigger if it changed.
    public func refreshAccessibilityStatus() {
        let trusted = missionControlMonitor.isAccessibilityTrusted
        let previousActive = isNativeMissionControlActive
        isAccessibilityTrusted = trusted
        reconcileMissionControlMonitor()

        if previousActive != isNativeMissionControlActive && !detectedDuckyKeyboards.isEmpty && isMappingEnabled && settings.mapFnDeleteToMissionControl {
            Task { [weak self] in
                await self?.applyCurrentMappingState(reason: trusted ? "Accessibility granted — activated native Mission Control" : "Accessibility revoked — switched to HID fallback")
            }
        }
    }

    /// Prompts macOS Accessibility permission and polls briefly so the trigger activates as soon as the user enables it.
    public func requestAccessibilityPermission() {
        let alreadyTrusted = missionControlMonitor.requestAccessibilityPermission()
        isAccessibilityTrusted = alreadyTrusted
        if alreadyTrusted {
            refreshAccessibilityStatus()
            return
        }

        accessibilityPollTask?.cancel()
        accessibilityPollTask = Task { [weak self] in
            for _ in 0..<30 {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled, let self else { return }
                if self.missionControlMonitor.isAccessibilityTrusted {
                    self.refreshAccessibilityStatus()
                    return
                }
            }
        }
    }

    /// Starts real-time IOKit USB monitoring and performs an immediate initial scan.
    public func start() {
        guard !hasStarted else { return }
        hasStarted = true

        watcher.start { [weak self] event in
            Task { @MainActor [weak self] in
                await self?.refreshDevices(reason: event.rawValue)
            }
        }

        Task { [weak self] in
            await self?.refreshDevices(reason: "Initial USB scan")
        }
    }

    public func stop() {
        guard hasStarted else { return }
        hasStarted = false
        accessibilityPollTask?.cancel()
        accessibilityPollTask = nil
        watcher.stop()
        missionControlMonitor.stop()
        isNativeMissionControlActive = false
    }

    /// Re-enumerates connected keyboards, detects USB Ducky One devices, and reconciles mapping state.
    public func refreshDevices(reason: String = "Manual refresh") async {
        do {
            let keyboards = try await backend.listAllKeyboards()
            let previousDuckyByID = Dictionary(uniqueKeysWithValues: detectedDuckyKeyboards.map { ($0.id, $0) })
            let previousDuckyIDs = Set(previousDuckyByID.keys)
            let matched = keyboards.filter {
                matcher.isMatch($0, matchAnyDucky: settings.matchAnyDuckyUSBKeyboard)
            }
            let currentDuckyIDs = Set(matched.map(\.id))

            let currentAllByID = Dictionary(uniqueKeysWithValues: keyboards.map { ($0.id, $0) })

            // Clean up tracked mapped IDs for disconnected or newly unmatched devices.
            let removedIDs = previousDuckyIDs.subtracting(currentDuckyIDs)
            for removedID in removedIDs {
                let wasMapped = mappedDeviceIDs.remove(removedID) != nil
                if wasMapped, let stillConnected = currentAllByID[removedID] {
                    try? await backend.clearMapping(from: stillConnected)
                    appendLog("Cleared mapping from \(stillConnected.productName) (outside match scope)")
                } else if let oldDevice = previousDuckyByID[removedID] {
                    appendLog("Disconnected: \(oldDevice.productName)")
                }
            }

            let newlyAdded = matched.filter { !previousDuckyIDs.contains($0.id) }
            let servicesChanged = matched.contains { device in
                guard let previous = previousDuckyByID[device.id] else { return false }
                return previous.serviceRegistryIDs != device.serviceRegistryIDs
            }
            for device in newlyAdded {
                appendLog("Detected USB Ducky keyboard: \(device.productName) (\(device.hardwareIdentifier))")
            }

            allKeyboards = keyboards
            detectedDuckyKeyboards = matched
            lastSyncDate = Date()
            lastError = nil

            if matched.isEmpty {
                mappedDeviceIDs.removeAll()
                reconcileMissionControlMonitor()
                status = .noDuckyDetected
                if !previousDuckyIDs.isEmpty || reason == "Initial USB scan" {
                    appendLog("No Ducky One USB keyboard connected (\(reason))")
                }
                return
            }

            // If auto-map is enabled and a new keyboard appeared (or system woke), ensure mapping is enabled.
            if settings.autoMapOnConnect && (!newlyAdded.isEmpty || reason == DeviceMonitorEvent.systemDidWake.rawValue || reason == "Initial USB scan") {
                if !isMappingEnabled {
                    isMappingEnabled = true
                    return // didSet triggers applyCurrentMappingState
                }
            }

            let isUnrelatedHIDChurn = newlyAdded.isEmpty
                && !servicesChanged
                && (reason == DeviceMonitorEvent.hidDeviceConnected.rawValue || reason == DeviceMonitorEvent.hidDeviceDisconnected.rawValue)

            if isUnrelatedHIDChurn && isMappingEnabled && !activeRules.isEmpty && currentDuckyIDs.isSubset(of: mappedDeviceIDs) {
                var allStillActive = true
                for device in matched {
                    let active = (try? await backend.readActiveMappingStatus(for: device)) ?? false
                    if !active {
                        allStillActive = false
                        break
                    }
                }
                if allStillActive {
                    reconcileMissionControlMonitor()
                    status = .duckyDetectedMapped(count: matched.count)
                    return
                }
            }

            await applyCurrentMappingState(reason: reason)
        } catch {
            let message = error.localizedDescription
            lastError = message
            status = .error(message)
            appendLog("Scan error (\(reason)): \(message)", isError: true)
        }
    }

    /// Applies or clears the active PC-to-Mac mapping across all currently detected USB Ducky keyboards.
    public func applyCurrentMappingState(reason: String) async {
        guard !detectedDuckyKeyboards.isEmpty else {
            mappedDeviceIDs.removeAll()
            reconcileMissionControlMonitor()
            status = .noDuckyDetected
            return
        }

        // Reconcile the Mission Control event tap FIRST so `activeRules` chooses `.f19` vs `.missionControl`.
        reconcileMissionControlMonitor()
        let rules = activeRules

        do {
            if isMappingEnabled && !rules.isEmpty {
                for device in detectedDuckyKeyboards {
                    try await backend.applyMapping(rules, to: device)
                    mappedDeviceIDs.insert(device.id)
                }
                status = .duckyDetectedMapped(count: detectedDuckyKeyboards.count)
                lastError = nil
                lastSyncDate = Date()
                appendLog("Applied \(rules.count) PC→Mac key rules to \(detectedDuckyKeyboards.map(\.productName).joined(separator: ", ")) (\(reason))")
            } else {
                for device in detectedDuckyKeyboards {
                    try await backend.clearMapping(from: device)
                    mappedDeviceIDs.remove(device.id)
                }
                status = .duckyDetectedUnmapped(count: detectedDuckyKeyboards.count)
                lastError = nil
                lastSyncDate = Date()
                appendLog("Restored default PC key layout on \(detectedDuckyKeyboards.map(\.productName).joined(separator: ", ")) (\(reason))")
            }
        } catch {
            let message = error.localizedDescription
            lastError = message
            status = .error(message)
            appendLog("Mapping failed (\(reason)): \(message)", isError: true)
        }
    }

    /// Synchronously clears active mappings before app termination when `restorePCMappingOnQuit` is enabled.
    public func handleApplicationWillTerminate() {
        stop()
        guard settings.restorePCMappingOnQuit else { return }
        for device in detectedDuckyKeyboards where mappedDeviceIDs.contains(device.id) {
            try? backend.clearMappingSync(from: device)
        }
        mappedDeviceIDs.removeAll()
    }

    private func reconcileMissionControlMonitor() {
        let trusted = missionControlMonitor.isAccessibilityTrusted
        isAccessibilityTrusted = trusted

        let shouldRun = !detectedDuckyKeyboards.isEmpty
            && isMappingEnabled
            && settings.mapFnDeleteToMissionControl
            && trusted

        if shouldRun {
            let launcher = missionControlLauncher
            let started = missionControlMonitor.start {
                launcher()
            }
            isNativeMissionControlActive = started
        } else {
            missionControlMonitor.stop()
            isNativeMissionControlActive = false
        }
    }

    private func appendLog(_ message: String, isError: Bool = false) {
        eventLog.insert(ActivityLogEntry(message: message, isError: isError), at: 0)
        if eventLog.count > maxLogEntries {
            eventLog.removeLast(eventLog.count - maxLogEntries)
        }
    }
}

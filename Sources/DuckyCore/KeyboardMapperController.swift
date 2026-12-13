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
    @Published public private(set) var isNativeMissionControlActive: Bool = false

    /// Master switch for applying PC→Mac mappings while a Ducky One USB keyboard is connected.
    @Published public var isMappingEnabled: Bool {
        didSet {
            guard oldValue != isMappingEnabled else { return }
            let enabled = isMappingEnabled
            enqueueOperation { controller in
                await controller.applyCurrentMappingState(reason: enabled ? "User enabled Mac mapping" : "User paused Mac mapping")
            }
        }
    }

    @Published public var settings: MappingSettings {
        didSet {
            guard oldValue != settings else { return }
            settings.save(to: userDefaults)
            let scopeChanged = oldValue.matchAnyDuckyUSBKeyboard != settings.matchAnyDuckyUSBKeyboard
                || Set(oldValue.customHardwareIDs) != Set(settings.customHardwareIDs)
            let rulesChanged = oldValue.activeRules() != settings.activeRules()
            let missionControlChanged = oldValue.mapFnUpArrowToMissionControl != settings.mapFnUpArrowToMissionControl
            let autoMapTurnedOn = !oldValue.autoMapOnConnect && settings.autoMapOnConnect

            enqueueOperation { controller in
                if scopeChanged {
                    await controller.refreshDevices(reason: "Updated device match scope")
                } else if autoMapTurnedOn && !controller.detectedDuckyKeyboards.isEmpty && !controller.isMappingEnabled {
                    controller.isMappingEnabled = true
                } else if rulesChanged && controller.isMappingEnabled && !controller.detectedDuckyKeyboards.isEmpty {
                    await controller.applyCurrentMappingState(reason: "Updated key mapping rules")
                } else if missionControlChanged {
                    controller.reconcileMissionControlMonitor()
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
    private var serializedTask: Task<Void, Never>?
    private let maxLogEntries = 40

    public init(
        backend: KeyboardHIDBackend = HIDUtilBackend(),
        watcher: DeviceEventMonitor = IOKitUSBDeviceWatcher(),
        matcher: DuckyDeviceMatcher = DuckyDeviceMatcher(),
        missionControlMonitor: MissionControlHotkeyMonitoring = CarbonMissionControlMonitor(),
        missionControlLauncher: @escaping @Sendable () -> Void = { CarbonMissionControlMonitor.launchMissionControl() },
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
    }

    public var activeRules: [KeyMappingRule] {
        settings.activeRules()
    }

    public var primaryDuckyKeyboard: HIDKeyboardDevice? {
        detectedDuckyKeyboards.first
    }

    public func matchReason(for device: HIDKeyboardDevice) -> DuckyMatchReason {
        matcher.evaluate(
            device,
            matchAnyDucky: settings.matchAnyDuckyUSBKeyboard,
            customHardwareIDs: Set(settings.customHardwareIDs)
        )
    }

    public func isCustomApproved(_ device: HIDKeyboardDevice) -> Bool {
        guard device.isUSB else { return false }
        let pair = DuckyDeviceMatcher.HardwareIDPair(vendorID: device.vendorID, productID: device.productID)
        return settings.customHardwareIDs.contains(pair)
    }

    /// Manually approves a connected USB keyboard's `(VendorID, ProductID)` so it is always recognized and mapped.
    /// Non-USB devices (such as Bluetooth Apple Magic Keyboards or built-in SPI keyboards) are ignored.
    public func approveCustomKeyboard(_ device: HIDKeyboardDevice) {
        guard device.isUSB else { return }
        let pair = DuckyDeviceMatcher.HardwareIDPair(vendorID: device.vendorID, productID: device.productID)
        guard !settings.customHardwareIDs.contains(pair) else { return }
        settings.customHardwareIDs.append(pair)
        appendLog("Added custom USB keyboard \(device.productName) (\(device.hardwareIdentifier))")
    }

    /// Removes a previously user-approved `(VendorID, ProductID)` and restores its PC layout if no longer auto-matched.
    public func removeCustomKeyboard(_ device: HIDKeyboardDevice) {
        let pair = DuckyDeviceMatcher.HardwareIDPair(vendorID: device.vendorID, productID: device.productID)
        guard settings.customHardwareIDs.contains(pair) else { return }
        settings.customHardwareIDs.removeAll { $0 == pair }
        appendLog("Removed custom USB keyboard \(device.productName) (\(device.hardwareIdentifier))")
    }

    /// Unmatched USB keyboards currently connected (useful for one-click manual approval if an exotic VID/PID appears).
    public var unmatchedUSBKeyboards: [HIDKeyboardDevice] {
        allKeyboards.filter { kb in
            kb.isUSB && !matchReason(for: kb).isMatch
        }
    }

    public func equivalentDiagnosticCommand() -> String? {
        guard let device = primaryDuckyKeyboard else { return nil }
        let rules = isMappingEnabled ? activeRules : []
        return backend.equivalentCommand(rules: rules, device: device)
    }

    /// Starts real-time IOKit USB monitoring and performs an immediate initial scan.
    public func start() {
        guard !hasStarted else { return }
        hasStarted = true

        watcher.start { [weak self] event in
            Task { @MainActor [weak self] in
                self?.enqueueOperation { controller in
                    await controller.refreshDevices(reason: event.rawValue)
                }
            }
        }

        enqueueOperation { controller in
            await controller.refreshDevices(reason: "Initial USB scan")
        }
    }

    public func stop() {
        guard hasStarted else { return }
        hasStarted = false
        serializedTask?.cancel()
        serializedTask = nil
        watcher.stop()
        missionControlMonitor.stop()
        isNativeMissionControlActive = false
    }

    private func enqueueOperation(_ work: @escaping @MainActor (KeyboardMapperController) async -> Void) {
        let previous = serializedTask
        serializedTask = Task { @MainActor [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled else { return }
            await work(self)
        }
    }

    /// Re-enumerates connected keyboards, detects USB Ducky One devices, and reconciles mapping state.
    public func refreshDevices(reason: String = "Manual refresh") async {
        do {
            let keyboards = try await backend.listAllKeyboards()
            let previousDuckyByID = Dictionary(uniqueKeysWithValues: detectedDuckyKeyboards.map { ($0.id, $0) })
            let previousDuckyIDs = Set(previousDuckyByID.keys)
            let customIDs = Set(settings.customHardwareIDs)
            let matched = keyboards.filter {
                matcher.isMatch(
                    $0,
                    matchAnyDucky: settings.matchAnyDuckyUSBKeyboard,
                    customHardwareIDs: customIDs
                )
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

            if isUnrelatedHIDChurn {
                if isMappingEnabled && !activeRules.isEmpty && currentDuckyIDs.isSubset(of: mappedDeviceIDs) {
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
                } else if !isMappingEnabled && mappedDeviceIDs.isEmpty {
                    reconcileMissionControlMonitor()
                    status = .duckyDetectedUnmapped(count: matched.count)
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

        // Reconcile the Mission Control hotkey/Fn+Up monitor before applying HID key rules.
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
        let shouldRun = !detectedDuckyKeyboards.isEmpty
            && isMappingEnabled
            && settings.mapFnUpArrowToMissionControl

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

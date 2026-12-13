import Foundation
import Testing
@testable import DuckyCore

private final class MockHIDBackend: KeyboardHIDBackend, @unchecked Sendable {
    private let lock = NSLock()
    var keyboards: [HIDKeyboardDevice] = []
    var appliedMappings: [String: [KeyMappingRule]] = [:]
    var applyCallCount = 0
    var clearCallCount = 0
    var clearSyncCallCount = 0
    var activeStatusByDeviceID: [String: Bool] = [:]
    var nextError: Error?

    func listAllKeyboards() async throws -> [HIDKeyboardDevice] {
        try lock.withLock {
            if let err = nextError { throw err }
            return keyboards
        }
    }

    func applyMapping(_ rules: [KeyMappingRule], to device: HIDKeyboardDevice) async throws {
        try lock.withLock {
            if let err = nextError { throw err }
            applyCallCount += 1
            appliedMappings[device.id] = rules
            activeStatusByDeviceID[device.id] = !rules.isEmpty
        }
    }

    func clearMapping(from device: HIDKeyboardDevice) async throws {
        try lock.withLock {
            if let err = nextError { throw err }
            clearCallCount += 1
            appliedMappings[device.id] = []
            activeStatusByDeviceID[device.id] = false
        }
    }

    func clearMappingSync(from device: HIDKeyboardDevice) throws {
        try lock.withLock {
            if let err = nextError { throw err }
            clearSyncCallCount += 1
            appliedMappings[device.id] = []
            activeStatusByDeviceID[device.id] = false
        }
    }

    func readActiveMappingStatus(for device: HIDKeyboardDevice) async throws -> Bool {
        lock.withLock {
            activeStatusByDeviceID[device.id] ?? false
        }
    }

    func equivalentCommand(rules: [KeyMappingRule], device: HIDKeyboardDevice) -> String {
        HIDUtilBackend().equivalentCommand(rules: rules, device: device)
    }
}

private final class MockDeviceWatcher: DeviceEventMonitor, @unchecked Sendable {
    var started = false
    private var handler: (@Sendable (DeviceMonitorEvent) -> Void)?

    func start(onEvent: @escaping @Sendable (DeviceMonitorEvent) -> Void) {
        started = true
        handler = onEvent
    }

    func stop() {
        started = false
        handler = nil
    }

    func emit(_ event: DeviceMonitorEvent) {
        handler?(event)
    }
}

private final class MockMissionControlMonitor: MissionControlHotkeyMonitoring, @unchecked Sendable {
    var shouldSucceedStart: Bool
    private(set) var isRunning = false
    private var triggerHandler: (@Sendable () -> Void)?

    init(shouldSucceedStart: Bool = true) {
        self.shouldSucceedStart = shouldSucceedStart
    }

    @discardableResult
    func start(onTrigger: @escaping @Sendable () -> Void) -> Bool {
        guard shouldSucceedStart else { return false }
        isRunning = true
        triggerHandler = onTrigger
        return true
    }

    func stop() {
        isRunning = false
        triggerHandler = nil
    }

    func simulateF19Trigger() {
        triggerHandler?()
    }
}

@Suite("KeyboardMapperController")
@MainActor
struct KeyboardMapperControllerTests {
    private let duckyDevice = HIDKeyboardDevice(
        productName: "Ducky One2 SF RGB",
        vendorID: 0x0416,
        productID: 0x0123,
        locationID: 0x131120,
        transport: "USB",
        serviceRegistryIDs: [0x100008ed0, 0x100008ed6]
    )

    private let magicKeyboard = HIDKeyboardDevice(
        productName: "Houman’s Magic Keyboard",
        vendorID: 0x004C,
        productID: 0x0322,
        locationID: 0x7b03af54,
        transport: "Bluetooth",
        serviceRegistryIDs: [0x100008e91]
    )

    private func makeDefaults() throws -> (UserDefaults, String) {
        let suite = "com.duckykeyboardmod.controllertests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (defaults, suite)
    }

    @Test("Auto-maps ONLY the USB Ducky keyboard on connect, avoids redundant churn, and updates cleanly on unplug")
    func autoMapsOnlyDuckyUSBKeyboardOnConnectAndRestoresOnDisconnect() async throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let backend = MockHIDBackend()
        let watcher = MockDeviceWatcher()
        backend.keyboards = [magicKeyboard]

        let controller = KeyboardMapperController(
            backend: backend,
            watcher: watcher,
            missionControlMonitor: MockMissionControlMonitor(shouldSucceedStart: true),
            userDefaults: defaults
        )

        await controller.refreshDevices(reason: "Initial USB scan")
        #expect(controller.status == .noDuckyDetected)
        #expect(controller.detectedDuckyKeyboards.isEmpty)
        #expect(backend.applyCallCount == 0)

        // Plug in Ducky One2 SF RGB over USB
        backend.keyboards = [magicKeyboard, duckyDevice]
        await controller.refreshDevices(reason: DeviceMonitorEvent.hidDeviceConnected.rawValue)

        #expect(controller.status == .duckyDetectedMapped(count: 1))
        #expect(controller.detectedDuckyKeyboards == [duckyDevice])
        #expect(backend.applyCallCount == 1)
        #expect(backend.appliedMappings[duckyDevice.id] == controller.activeRules)
        #expect(backend.appliedMappings[magicKeyboard.id] == nil)

        // Unrelated USB HID event while Ducky is still active & verified should not re-apply
        await controller.refreshDevices(reason: DeviceMonitorEvent.hidDeviceConnected.rawValue)
        #expect(backend.applyCallCount == 1)

        // If macOS dropped UserKeyMapping unexpectedly, next event recovers it
        backend.activeStatusByDeviceID[duckyDevice.id] = false
        await controller.refreshDevices(reason: DeviceMonitorEvent.hidDeviceConnected.rawValue)
        #expect(backend.applyCallCount == 2)

        // Unplug Ducky keyboard
        backend.keyboards = [magicKeyboard]
        await controller.refreshDevices(reason: DeviceMonitorEvent.hidDeviceDisconnected.rawValue)

        #expect(controller.status == .noDuckyDetected)
        #expect(controller.detectedDuckyKeyboards.isEmpty)
        #expect(controller.mappedDeviceIDs.isEmpty)
    }

    @Test("Manual toggle pauses/resumes mapping and quit restores PC layout when enabled")
    func manualToggleAndQuitRestoration() async throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let backend = MockHIDBackend()
        let watcher = MockDeviceWatcher()
        backend.keyboards = [duckyDevice]

        let controller = KeyboardMapperController(
            backend: backend,
            watcher: watcher,
            missionControlMonitor: MockMissionControlMonitor(shouldSucceedStart: true),
            userDefaults: defaults
        )

        await controller.refreshDevices(reason: "Initial USB scan")
        #expect(controller.status == .duckyDetectedMapped(count: 1))

        controller.isMappingEnabled = false
        await controller.applyCurrentMappingState(reason: "Test pause")
        #expect(controller.status == .duckyDetectedUnmapped(count: 1))
        let clearCountAfterPause = backend.clearCallCount
        #expect(clearCountAfterPause >= 1)

        // Unrelated USB HID churn while paused should not redundantly re-clear or spam logs
        await controller.refreshDevices(reason: DeviceMonitorEvent.hidDeviceConnected.rawValue)
        #expect(controller.status == .duckyDetectedUnmapped(count: 1))
        #expect(backend.clearCallCount == clearCountAfterPause)

        controller.isMappingEnabled = true
        await controller.applyCurrentMappingState(reason: "Test resume")
        #expect(controller.status == .duckyDetectedMapped(count: 1))

        controller.handleApplicationWillTerminate()
        #expect(backend.clearSyncCallCount == 1)
        #expect(controller.mappedDeviceIDs.isEmpty)
    }

    @Test("Narrowing match scope clears mapping from previously mapped non-One Ducky keyboard")
    func narrowingMatchScopeClearsPreviouslyMappedDevice() async throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let shine7 = HIDKeyboardDevice(
            productName: "Ducky Shine 7",
            vendorID: 0x04D9,
            productID: 0x0299,
            locationID: 777,
            transport: "USB"
        )
        let backend = MockHIDBackend()
        let watcher = MockDeviceWatcher()
        backend.keyboards = [shine7]

        let settings = MappingSettings(matchAnyDuckyUSBKeyboard: true)
        settings.save(to: defaults)

        let controller = KeyboardMapperController(
            backend: backend,
            watcher: watcher,
            missionControlMonitor: MockMissionControlMonitor(shouldSucceedStart: true),
            userDefaults: defaults
        )

        await controller.refreshDevices(reason: "Initial USB scan")
        #expect(controller.status == .duckyDetectedMapped(count: 1))

        controller.settings.matchAnyDuckyUSBKeyboard = false
        await controller.refreshDevices(reason: "Updated device match scope")
        #expect(controller.status == .noDuckyDetected)
        #expect(backend.clearCallCount >= 1)
        #expect(backend.appliedMappings[shine7.id] == [])
    }

    @Test("Surfaces backend errors gracefully without crashing")
    func backendErrorSurfacesGracefully() async throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let backend = MockHIDBackend()
        backend.nextError = HIDBackendError.commandFailed(exitCode: 1, stderr: "simulated failure")

        let controller = KeyboardMapperController(
            backend: backend,
            watcher: MockDeviceWatcher(),
            missionControlMonitor: MockMissionControlMonitor(shouldSucceedStart: true),
            userDefaults: defaults
        )

        await controller.refreshDevices(reason: "Initial USB scan")
        if case .error(let msg) = controller.status {
            #expect(msg.contains("simulated failure"))
        } else {
            Issue.record("Expected .error status, got \(controller.status)")
        }
        #expect(controller.lastError != nil)
    }

    @Test("Re-applies mapping if a second HID keyboard interface arrives late for the same USB keyboard")
    func reappliesWhenSecondHIDInterfaceAppears() async throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let backend = MockHIDBackend()
        let firstInterfaceOnly = HIDKeyboardDevice(
            productName: "Ducky One2 SF RGB",
            vendorID: 0x0416,
            productID: 0x0123,
            locationID: 0x131120,
            transport: "USB",
            serviceRegistryIDs: [0x100008ed0]
        )
        backend.keyboards = [firstInterfaceOnly]

        let controller = KeyboardMapperController(
            backend: backend,
            watcher: MockDeviceWatcher(),
            missionControlMonitor: MockMissionControlMonitor(shouldSucceedStart: true),
            userDefaults: defaults
        )

        await controller.refreshDevices(reason: "Initial USB scan")
        #expect(backend.applyCallCount == 1)

        // Second HID interface (NKRO) enumerates slightly later on the same LocationID
        backend.keyboards = [duckyDevice]
        await controller.refreshDevices(reason: DeviceMonitorEvent.hidDeviceConnected.rawValue)
        #expect(backend.applyCallCount == 2)
    }

    @Test("Fn+Up Mission Control monitor activates on connect, leaves Insert untouched, and stops on disconnect")
    func missionControlNativeMonitorLifecycleAndFallback() async throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let backend = MockHIDBackend()
        backend.keyboards = [duckyDevice]
        let mcMonitor = MockMissionControlMonitor(shouldSucceedStart: true)

        final class Counter: @unchecked Sendable {
            var count = 0
        }
        let launchCounter = Counter()

        let controller = KeyboardMapperController(
            backend: backend,
            watcher: MockDeviceWatcher(),
            missionControlMonitor: mcMonitor,
            missionControlLauncher: { launchCounter.count += 1 },
            userDefaults: defaults
        )

        // Activates Mission Control monitor automatically on connect, without touching Insert
        await controller.refreshDevices(reason: "Initial USB scan")
        #expect(controller.isNativeMissionControlActive)
        #expect(mcMonitor.isRunning)
        #expect(backend.appliedMappings[duckyDevice.id]?.contains(where: { $0.source == .insert }) == false)
        #expect(backend.appliedMappings[duckyDevice.id]?.contains(KeyMappingRule(source: .home, destination: .volumeUp)) == true)
        #expect(backend.appliedMappings[duckyDevice.id]?.contains(KeyMappingRule(source: .end, destination: .volumeDown)) == true)

        mcMonitor.simulateF19Trigger()
        #expect(launchCounter.count == 1)

        // Unplugging Ducky stops the monitor cleanly
        backend.keyboards = []
        await controller.refreshDevices(reason: DeviceMonitorEvent.hidDeviceDisconnected.rawValue)
        #expect(!controller.isNativeMissionControlActive)
        #expect(!mcMonitor.isRunning)
    }

    @Test("Custom USB keyboard approval maps unrecognized USB keyboards, ignores Bluetooth, and cleanly restores on removal")
    func customUSBKeyboardApprovalLifecycle() async throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let customUSB = HIDKeyboardDevice(
            productName: "Custom Mechanical Keyboard",
            manufacturer: "OEM",
            vendorID: 0x1234,
            productID: 0x5678,
            locationID: 999,
            transport: "USB",
            serviceRegistryIDs: [0x100009999]
        )
        let backend = MockHIDBackend()
        backend.keyboards = [magicKeyboard, customUSB]

        let controller = KeyboardMapperController(
            backend: backend,
            watcher: MockDeviceWatcher(),
            missionControlMonitor: MockMissionControlMonitor(shouldSucceedStart: true),
            userDefaults: defaults
        )

        await controller.refreshDevices(reason: "Initial USB scan")
        #expect(controller.status == .noDuckyDetected)
        #expect(controller.unmatchedUSBKeyboards == [customUSB])

        // Non-USB Bluetooth keyboard cannot be custom-approved
        controller.approveCustomKeyboard(magicKeyboard)
        #expect(controller.settings.customHardwareIDs.isEmpty)

        // Approving the USB keyboard matches and maps it
        controller.approveCustomKeyboard(customUSB)
        await controller.refreshDevices(reason: "Updated device match scope")
        #expect(controller.isCustomApproved(customUSB))
        #expect(controller.matchReason(for: customUSB) == .customApprovedUSBID)
        #expect(controller.status == .duckyDetectedMapped(count: 1))
        #expect(backend.appliedMappings[customUSB.id] == controller.activeRules)
        #expect(backend.appliedMappings[magicKeyboard.id] == nil)

        // Removing custom approval clears its mapping and restores PC layout
        controller.removeCustomKeyboard(customUSB)
        await controller.refreshDevices(reason: "Updated device match scope")
        #expect(!controller.isCustomApproved(customUSB))
        #expect(controller.status == .noDuckyDetected)
        #expect(backend.appliedMappings[customUSB.id] == [])
    }

    @Test("Live read-only IOKit IOUSBHostDevice enumeration succeeds on macOS")
    func liveReadOnlyIOUSBEnumerationSucceeds() {
        let devices = IOUSBMetadataReader.readConnectedUSBDevices()
        #expect(!devices.isEmpty)
    }

    @Test("Live zero-permission Carbon RegisterEventHotKey succeeds on macOS")
    func liveCarbonHotKeyRegistrationSucceeds() {
        let monitor = CarbonMissionControlMonitor()
        #expect(monitor.start {})
        #expect(monitor.isRunning)
        monitor.stop()
        #expect(!monitor.isRunning)
    }

    @Test("Live read-only hidutil enumeration succeeds on macOS")
    func liveReadOnlyHIDUtilEnumerationSucceeds() async throws {
        let backend = HIDUtilBackend()
        let keyboards = try await backend.listAllKeyboards()
        #expect(keyboards.count >= 0)
    }
}

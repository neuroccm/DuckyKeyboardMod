import AppKit
import Carbon
import Foundation

/// Abstraction over macOS global hotkey monitoring for Ducky `Fn + Del` → Mission Control.
public protocol MissionControlHotkeyMonitoring: AnyObject {
    var isRunning: Bool { get }

    @discardableResult
    func start(onTrigger: @escaping @Sendable () -> Void) -> Bool
    func stop()
}

/// Registers a zero-permission macOS Carbon global hotkey for `F19` (`kVK_F19 = 80`),
/// which `hidutil` maps exclusively on the connected USB Ducky keyboard from `Fn + Del` (`Insert`).
/// Requires no Accessibility or Input Monitoring permissions and survives ad-hoc rebuilds.
public final class CarbonMissionControlMonitor: MissionControlHotkeyMonitoring, @unchecked Sendable {
    /// Four-char signature `'DKMC'` (Ducky Mission Control).
    private static let hotKeySignature: OSType = 0x444B4D43
    private static let hotKeyIdentifier: UInt32 = 1

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRef: EventHotKeyRef?
    private var onTrigger: (@Sendable () -> Void)?

    public var isRunning: Bool {
        hotKeyRef != nil
    }

    public init() {}

    deinit {
        stop()
    }

    @discardableResult
    public func start(onTrigger: @escaping @Sendable () -> Void) -> Bool {
        if hotKeyRef != nil {
            self.onTrigger = onTrigger
            return true
        }

        self.onTrigger = onTrigger

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let refcon = Unmanaged.passUnretained(self).toOpaque()

        let handler: EventHandlerUPP = { _, eventRef, userData in
            guard let eventRef, let userData else {
                return OSStatus(eventNotHandledErr)
            }

            var incomingID = EventHotKeyID()
            let status = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &incomingID
            )

            guard status == noErr,
                  incomingID.signature == CarbonMissionControlMonitor.hotKeySignature,
                  incomingID.id == CarbonMissionControlMonitor.hotKeyIdentifier else {
                return OSStatus(eventNotHandledErr)
            }

            let monitor = Unmanaged<CarbonMissionControlMonitor>.fromOpaque(userData).takeUnretainedValue()
            monitor.fireTrigger()
            return noErr
        }

        var installedHandler: EventHandlerRef?
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            handler,
            1,
            &eventSpec,
            refcon,
            &installedHandler
        )

        guard installStatus == noErr, let installedHandler else {
            self.onTrigger = nil
            return false
        }

        var registeredHotKey: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.hotKeySignature, id: Self.hotKeyIdentifier)
        let registerStatus = RegisterEventHotKey(
            UInt32(kVK_F19),
            0,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &registeredHotKey
        )

        guard registerStatus == noErr, let registeredHotKey else {
            RemoveEventHandler(installedHandler)
            self.onTrigger = nil
            return false
        }

        eventHandlerRef = installedHandler
        hotKeyRef = registeredHotKey
        return true
    }

    public func stop() {
        if let hotKey = hotKeyRef {
            UnregisterEventHotKey(hotKey)
            hotKeyRef = nil
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
        onTrigger = nil
    }

    private func fireTrigger() {
        guard let callback = onTrigger else { return }
        DispatchQueue.main.async {
            callback()
        }
    }

    /// Launches/toggles macOS Mission Control (all windows zoomed out across all displays).
    public static func launchMissionControl() {
        let appURL = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.openApplication(at: appURL, configuration: config) { _, _ in }
    }
}

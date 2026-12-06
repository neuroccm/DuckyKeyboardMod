import AppKit
import Carbon
import Foundation

/// Abstraction over macOS hotkey monitoring for `Fn + Up Arrow` → Mission Control.
public protocol MissionControlHotkeyMonitoring: AnyObject {
    var isRunning: Bool { get }

    @discardableResult
    func start(onTrigger: @escaping @Sendable () -> Void) -> Bool
    func stop()
}

/// Monitors for `Fn + Up Arrow` (tracking explicit hardware `Fn` (`kVK_Function = 63`) key state
/// combined with `Up Arrow` (`kVK_UpArrow = 126`) so plain `Up Arrow` is never affected) and also
/// registers a zero-permission Carbon global hotkey for `F19` (`kVK_F19 = 80`) for keyboards using
/// hardware macros. Launches macOS Mission Control (all windows zoomed out across all displays).
public final class CarbonMissionControlMonitor: MissionControlHotkeyMonitoring, @unchecked Sendable {
    /// Four-char signature `'DKMC'` (Ducky Mission Control).
    private static let hotKeySignature: OSType = 0x444B4D43
    private static let hotKeyIdentifier: UInt32 = 1

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRef: EventHotKeyRef?
    private var globalEventMonitor: Any?
    private var localEventMonitor: Any?
    private var isHardwareFnHeld = false
    private var onTrigger: (@Sendable () -> Void)?

    public var isRunning: Bool {
        hotKeyRef != nil || globalEventMonitor != nil
    }

    public init() {}

    deinit {
        stop()
    }

    @discardableResult
    public func start(onTrigger: @escaping @Sendable () -> Void) -> Bool {
        if isRunning {
            self.onTrigger = onTrigger
            return true
        }

        self.onTrigger = onTrigger
        self.isHardwareFnHeld = false

        // 1) Zero-permission Carbon global hotkey (F19) for Ducky Macro Fn+Up -> F19 bindings.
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
        if InstallEventHandler(
            GetApplicationEventTarget(),
            handler,
            1,
            &eventSpec,
            refcon,
            &installedHandler
        ) == noErr, let installedHandler {
            var registeredHotKey: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: Self.hotKeySignature, id: Self.hotKeyIdentifier)
            if RegisterEventHotKey(
                UInt32(kVK_F19),
                0,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &registeredHotKey
            ) == noErr, let registeredHotKey {
                eventHandlerRef = installedHandler
                hotKeyRef = registeredHotKey
            } else {
                RemoveEventHandler(installedHandler)
            }
        }

        // 2) Listen for explicit hardware Fn (kVK_Function = 63) held + Up Arrow (kVK_UpArrow = 126)
        //    or Fn + Up translated to Page Up (kVK_PageUp = 116 while hardware Fn is held).
        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
            self?.handleNSEvent(event)
        }
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
            guard let self else { return event }
            return self.handleNSEvent(event) ? nil : event
        }

        return isRunning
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
        if let monitor = globalEventMonitor {
            NSEvent.removeMonitor(monitor)
            globalEventMonitor = nil
        }
        if let monitor = localEventMonitor {
            NSEvent.removeMonitor(monitor)
            localEventMonitor = nil
        }
        isHardwareFnHeld = false
        onTrigger = nil
    }

    /// Evaluates an `NSEvent` for `Fn + Up Arrow`. Returns `true` when Mission Control was triggered.
    @discardableResult
    private func handleNSEvent(_ event: NSEvent) -> Bool {
        if event.type == .flagsChanged {
            if Int(event.keyCode) == kVK_Function {
                isHardwareFnHeld = event.modifierFlags.contains(.function)
            } else if !event.modifierFlags.contains(.function) {
                isHardwareFnHeld = false
            }
            return false
        }

        guard event.type == .keyDown, !event.isARepeat else {
            return false
        }

        let code = Int(event.keyCode)
        let disallowedModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
        let hasOtherModifiers = !event.modifierFlags.intersection(disallowedModifiers).isEmpty

        if isHardwareFnHeld && !hasOtherModifiers && (code == kVK_UpArrow || code == kVK_PageUp) {
            fireTrigger()
            return true
        }

        return false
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

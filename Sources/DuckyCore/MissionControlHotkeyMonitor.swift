import AppKit
import ApplicationServices
import Foundation

/// Abstraction over macOS `CGEventTap` monitoring for the dedicated Ducky `Fn + Del` → Mission Control trigger.
public protocol MissionControlHotkeyMonitoring: AnyObject {
    var isAccessibilityTrusted: Bool { get }
    var isRunning: Bool { get }

    @discardableResult
    func start(onTrigger: @escaping @Sendable () -> Void) -> Bool
    func stop()
    @discardableResult
    func requestAccessibilityPermission() -> Bool
}

/// Intercepts the dedicated `F19` keycode (`kVK_F19 = 80`) mapped exclusively on the Ducky USB keyboard
/// from `Fn + Del` (`Insert`), swallows it so focused apps ignore it, and launches native macOS Mission Control.
public final class CGEventMissionControlMonitor: MissionControlHotkeyMonitoring, @unchecked Sendable {
    /// Carbon virtual keycode for F19 (`kVK_F19`).
    public static let triggerVirtualKeyCode: Int64 = 80

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var onTrigger: (@Sendable () -> Void)?

    public var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    public var isRunning: Bool {
        eventTap != nil
    }

    public init() {}

    deinit {
        stop()
    }

    @discardableResult
    public func requestAccessibilityPermission() -> Bool {
        let promptKey = "AXTrustedCheckOptionPrompt" as CFString
        let options = [promptKey: kCFBooleanTrue!] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    @discardableResult
    public func start(onTrigger: @escaping @Sendable () -> Void) -> Bool {
        if eventTap != nil {
            self.onTrigger = onTrigger
            return true
        }

        guard isAccessibilityTrusted else {
            return false
        }

        self.onTrigger = onTrigger

        let eventsMask: CGEventMask =
            (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else {
                return Unmanaged.passUnretained(event)
            }
            let monitor = Unmanaged<CGEventMissionControlMonitor>.fromOpaque(userInfo).takeUnretainedValue()
            return monitor.handleEvent(type: type, event: event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventsMask,
            callback: callback,
            userInfo: refcon
        ) else {
            self.onTrigger = nil
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        runLoopSource = source
        return true
    }

    public func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        onTrigger = nil
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        guard keyCode == CGEventMissionControlMonitor.triggerVirtualKeyCode else {
            return Unmanaged.passUnretained(event)
        }

        if type == .keyDown {
            let isAutorepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if !isAutorepeat, let handler = onTrigger {
                DispatchQueue.main.async {
                    handler()
                }
            }
        }

        // Consume both keyDown (including repeats) and keyUp for the synthetic F19 trigger.
        return nil
    }

    /// Launches macOS Mission Control (all windows zoomed out across all displays).
    public static func launchMissionControl() {
        let appURL = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.openApplication(at: appURL, configuration: config) { _, _ in }
    }
}

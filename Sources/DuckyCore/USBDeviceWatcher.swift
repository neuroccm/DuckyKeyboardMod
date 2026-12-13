import AppKit
import Foundation
import IOKit

public enum DeviceMonitorEvent: String, Sendable {
    case hidDeviceConnected = "USB/HID device connected"
    case hidDeviceDisconnected = "USB/HID device disconnected"
    case systemDidWake = "System woke from sleep"
}

public protocol DeviceEventMonitor: AnyObject {
    func start(onEvent: @escaping @Sendable (DeviceMonitorEvent) -> Void)
    func stop()
}

/// Real-time macOS IOKit watcher for HID device plug/unplug events plus sleep/wake recovery.
/// Uses `IONotificationPort` on `IOHIDEventService` (requires zero Input Monitoring or Accessibility permissions).
public final class IOKitUSBDeviceWatcher: DeviceEventMonitor, @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.duckykeyboardmod.iokit-watcher", qos: .utility)
    private let debounceInterval: TimeInterval

    private var notificationPort: IONotificationPortRef?
    private var matchedIterator: io_iterator_t = 0
    private var terminatedIterator: io_iterator_t = 0
    private var wakeObserver: NSObjectProtocol?

    private var eventHandler: (@Sendable (DeviceMonitorEvent) -> Void)?
    private var pendingDebounceWorkItem: DispatchWorkItem?
    private var pendingEvent: DeviceMonitorEvent?
    private var isRunning = false

    public init(debounceInterval: TimeInterval = 0.25) {
        self.debounceInterval = debounceInterval
    }

    deinit {
        stop()
    }

    public func start(onEvent: @escaping @Sendable (DeviceMonitorEvent) -> Void) {
        queue.sync {
            guard !isRunning else { return }
            isRunning = true
            eventHandler = onEvent
            registerIOKitNotificationsLocked()
            registerWakeNotificationLocked()
        }
    }

    public func stop() {
        queue.sync {
            guard isRunning else { return }
            isRunning = false
            pendingDebounceWorkItem?.cancel()
            pendingDebounceWorkItem = nil
            pendingEvent = nil
            eventHandler = nil

            if let observer = wakeObserver {
                NSWorkspace.shared.notificationCenter.removeObserver(observer)
                wakeObserver = nil
            }

            if matchedIterator != 0 {
                IOObjectRelease(matchedIterator)
                matchedIterator = 0
            }

            if terminatedIterator != 0 {
                IOObjectRelease(terminatedIterator)
                terminatedIterator = 0
            }

            if let port = notificationPort {
                IONotificationPortDestroy(port)
                notificationPort = nil
            }
        }
    }

    // MARK: - Private Setup (must run on `queue`)

    private func registerIOKitNotificationsLocked() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else {
            return
        }
        notificationPort = port
        IONotificationPortSetDispatchQueue(port, queue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()

        let matchedCallback: IOServiceMatchingCallback = { refcon, iterator in
            IOKitUSBDeviceWatcher.drainIterator(iterator)
            guard let refcon else { return }
            let watcher = Unmanaged<IOKitUSBDeviceWatcher>.fromOpaque(refcon).takeUnretainedValue()
            watcher.scheduleEventLocked(.hidDeviceConnected)
        }

        let terminatedCallback: IOServiceMatchingCallback = { refcon, iterator in
            IOKitUSBDeviceWatcher.drainIterator(iterator)
            guard let refcon else { return }
            let watcher = Unmanaged<IOKitUSBDeviceWatcher>.fromOpaque(refcon).takeUnretainedValue()
            watcher.scheduleEventLocked(.hidDeviceDisconnected)
        }

        if let matchDict = IOServiceMatching("IOHIDEventService") {
            let kr = IOServiceAddMatchingNotification(
                port,
                kIOMatchedNotification,
                matchDict,
                matchedCallback,
                refcon,
                &matchedIterator
            )
            if kr == KERN_SUCCESS {
                Self.drainIterator(matchedIterator)
            }
        }

        if let termDict = IOServiceMatching("IOHIDEventService") {
            let kr = IOServiceAddMatchingNotification(
                port,
                kIOTerminatedNotification,
                termDict,
                terminatedCallback,
                refcon,
                &terminatedIterator
            )
            if kr == KERN_SUCCESS {
                Self.drainIterator(terminatedIterator)
            }
        }
    }

    private func registerWakeNotificationLocked() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                // Allow USB hubs ~1s to finish re-enumerating after sleep.
                self.scheduleEventLocked(.systemDidWake, customDelay: 1.0)
            }
        }
    }

    private func scheduleEventLocked(_ event: DeviceMonitorEvent, customDelay: TimeInterval? = nil) {
        guard isRunning else { return }

        // Preserve pending sleep/wake recovery so unrelated HID arrival/removal during wake
        // cannot downgrade `.systemDidWake` or fire prematurely before USB hubs finish enumerating.
        let effectiveEvent: DeviceMonitorEvent
        let delay: TimeInterval
        if pendingEvent == .systemDidWake && event != .systemDidWake {
            effectiveEvent = .systemDidWake
            delay = max(customDelay ?? debounceInterval, 1.0)
        } else {
            effectiveEvent = event
            delay = customDelay ?? debounceInterval
        }

        pendingDebounceWorkItem?.cancel()
        pendingEvent = effectiveEvent

        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.isRunning, let handler = self.eventHandler else { return }
            self.pendingEvent = nil
            handler(effectiveEvent)
        }
        pendingDebounceWorkItem = workItem
        queue.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private static func drainIterator(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 {
            IOObjectRelease(service)
        }
    }
}

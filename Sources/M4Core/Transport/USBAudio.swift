import Foundation
import IOKit
import os

/// Tells when a MOMENTUM 4 is on this Mac's USB-C and switched on.
///
/// USB carries no GAIA, so the controls still need Bluetooth. Never write to
/// the headphones' vendor HID interface: its few known commands switch them
/// off or drop their Bluetooth link (innerpulsenet/mo4, docs/PROTOCOL.md).
enum USBAudio {
    private static let vendorID = 0x3542
    private static let momentum4ProductID = 0x1000
    /// USB class codes for the sound card's control interface.
    private static let audioClass = 1
    private static let audioControlSubclass = 1

    /// Calls `handler` with true when they are plugged in or switched on, and
    /// false when unplugged or switched off. If they are there already, the
    /// first call comes before this returns. Watches for the app's lifetime.
    @MainActor
    static func onChange(_ handler: @escaping @MainActor (Bool) -> Void) {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else {
            log.error("no notification port: USB-C will not be noticed")
            return
        }
        IONotificationPortSetDispatchQueue(port, .main)
        watch(kIOFirstMatchNotification, on: port) { handler(true) }
        watch(kIOTerminatedNotification, on: port) { handler(false) }
    }

    private static let log = Logger(subsystem: "com.agrmohit.momentummenu", category: "usb")

    /// Matches the sound card, not the device: switched off and charging,
    /// they stay on USB without one. Reads macOS's device registry only;
    /// sends the headphones nothing.
    private static func soundCard() -> CFDictionary {
        let match = IOServiceMatching("IOUSBHostInterface") as NSMutableDictionary
        match["IOPropertyMatch"] = [
            "idVendor": vendorID, "idProduct": momentum4ProductID,
            "bInterfaceClass": audioClass, "bInterfaceSubClass": audioControlSubclass,
        ]
        return match
    }

    /// A C callback can capture nothing, so the handler travels in this box.
    private final class Watcher {
        let handler: @MainActor () -> Void
        init(_ handler: @escaping @MainActor () -> Void) { self.handler = handler }
    }

    @MainActor
    private static func watch(_ event: String, on port: IONotificationPortRef,
                              handler: @escaping @MainActor () -> Void) {
        let watcher = Watcher(handler)
        // Retained for good: macOS holds the pointer as long as the app runs.
        let context = Unmanaged.passRetained(watcher).toOpaque()
        var found: io_iterator_t = 0
        let status = IOServiceAddMatchingNotification(port, event, soundCard(), { context, found in
            guard let context else { return }
            let watcher = Unmanaged<Watcher>.fromOpaque(context).takeUnretainedValue()
            // The port delivers on the main queue.
            MainActor.assumeIsolated { USBAudio.report(found, to: watcher) }
        }, context, &found)
        guard status == KERN_SUCCESS else {
            log.error("cannot watch \(event, privacy: .public): \(status)")
            return
        }
        report(found, to: watcher)
    }

    /// Empties `found`, which macOS requires before it sends the next event,
    /// and calls the handler if there was anything in it.
    @MainActor
    private static func report(_ found: io_iterator_t, to watcher: Watcher) {
        var any = false
        while case let service = IOIteratorNext(found), service != IO_OBJECT_NULL {
            IOObjectRelease(service)
            any = true
        }
        if any { watcher.handler() }
    }
}

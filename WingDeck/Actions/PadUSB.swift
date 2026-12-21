import Foundation
import IOKit

/// Nur echte USB-iPads. Die Audio-Schnittstelle existiert vor „Aktivieren“ noch nicht.
final class PadUSB {
    private var port: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private var changed: (() -> Void)?

    private static func matching() -> CFDictionary {
        ["IOProviderClass": "IOUSBHostDevice",
         "IOPropertyMatch": ["idVendor": 0x05ac, "USB Product Name": "iPad"]] as CFDictionary
    }

    static func count() -> Int {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching(), &iterator) == KERN_SUCCESS else { return 0 }
        defer { IOObjectRelease(iterator) }
        return drain(iterator)
    }

    private static func drain(_ iterator: io_iterator_t) -> Int {
        var count = 0
        while true {
            let device = IOIteratorNext(iterator)
            guard device != 0 else { return count }
            count += 1
            IOObjectRelease(device)
        }
    }

    func start(_ changed: @escaping () -> Void) {
        stop()
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        self.changed = changed
        IONotificationPortSetDispatchQueue(port, .main)
        for notification in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let status = IOServiceAddMatchingNotification(port, notification, Self.matching(), { pointer, iterator in
                guard let pointer else { return }
                MainActor.assumeIsolated {
                    let source = Unmanaged<PadUSB>.fromOpaque(pointer).takeUnretainedValue()
                    if PadUSB.drain(iterator) > 0 { source.changed?() }
                }
            }, Unmanaged.passUnretained(self).toOpaque(), &iterator)
            if status == KERN_SUCCESS {
                iterators.append(iterator)
                _ = Self.drain(iterator)
            }
        }
        changed()
    }

    func stop() {
        changed = nil
        for iterator in iterators { IOObjectRelease(iterator) }
        iterators.removeAll()
        if let port { IONotificationPortDestroy(port) }
        port = nil
    }
}

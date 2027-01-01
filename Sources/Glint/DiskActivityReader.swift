import Foundation
import GlintCore
import IOKit
import IOKit.storage

enum DiskActivityReader {
    static func counters() -> [UInt64: DiskCounters.Bytes] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"),
                                           &iterator) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }

        var devices: [UInt64: DiskCounters.Bytes] = [:]
        while case let driver = IOIteratorNext(iterator), driver != 0 {
            defer { IOObjectRelease(driver) }
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(driver, &id) == KERN_SUCCESS,
                  let stats = IORegistryEntryCreateCFProperty(driver, kIOBlockStorageDriverStatisticsKey as CFString,
                                                              kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
                  let read = stats[kIOBlockStorageDriverStatisticsBytesReadKey] as? UInt64,
                  let write = stats[kIOBlockStorageDriverStatisticsBytesWrittenKey] as? UInt64 else { continue }
            devices[id] = (read, write)
        }
        return devices
    }
}

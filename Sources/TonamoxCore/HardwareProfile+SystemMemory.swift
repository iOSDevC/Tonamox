import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// This process's memory and the whole device's at one moment. A figure the system does not give is `nil`.
public struct SystemMemoryReading: Sendable, Equatable {
    /// The app's `phys_footprint`. It leaves out clean pages of mapped files.
    public let footprintBytes: Int?
    /// ``HardwareProfile/availableMemoryBytes()``.
    public let availableBytes: Int?
    /// Pages of the whole device that cannot be reclaimed, the GPU's in use among them.
    public let wiredBytes: Int?
    /// Free pages of the whole device, speculative ones included.
    public let freeBytes: Int?

    public static func current() -> SystemMemoryReading {
        current(pages: HardwareProfile.hostMemoryPages())
    }

    static func current(pages: vm_statistics64_data_t?) -> SystemMemoryReading {
        let pageSize = Int(sysconf(_SC_PAGESIZE))
        return SystemMemoryReading(footprintBytes: HardwareProfile.physicalFootprintBytes(),
                                   availableBytes: HardwareProfile.availableMemoryBytes(),
                                   wiredBytes: pages.map { Int($0.wire_count) * pageSize },
                                   freeBytes: pages.map { Int($0.free_count) * pageSize })
    }
}

extension HardwareProfile {
    /// The kernel's page counts for the whole device; `nil` when it refuses, which a sandboxed app has to expect.
    nonisolated static func hostMemoryPages() -> vm_statistics64_data_t? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        // Each call adds a reference to the port.
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        return result == KERN_SUCCESS ? stats : nil
    }
}

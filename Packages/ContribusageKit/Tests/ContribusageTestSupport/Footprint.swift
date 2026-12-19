import Darwin
import Testing

/// The process's physical footprint and its peak so far, in MB. Throws when `task_info` fails, so the memory checks
/// cannot pass on made-up numbers.
public func footprint() throws -> (now: Int, peak: Int) {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    try #require(result == KERN_SUCCESS, "task_info failed: \(result)")
    return (Int(info.phys_footprint) / 1_000_000, Int(info.ledger_phys_footprint_peak) / 1_000_000)
}

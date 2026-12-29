import Foundation
import Darwin
import IOKit.ps

/// Valeurs en direct de l'onglet Santé.
final class Gauges {
    private var last: (busy: Double, total: Double)?
    private let host = mach_host_self()

    func read() -> [String: Any] {
        var cpu = 0
        var info = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let k = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &n) } }
        if k == KERN_SUCCESS {
            let t = info.cpu_ticks, busy = Double(t.0) + Double(t.1) + Double(t.3), total = busy + Double(t.2)
            if let l = last, total > l.total { cpu = Int(max(0, min(100, (busy - l.busy) * 100 / (total - l.total)))) }
            last = (busy, total)
        }
        var mem = 0
        var vm = vm_statistics64(), m = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let k2 = withUnsafeMutablePointer(to: &vm) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(m)) { host_statistics64(host, HOST_VM_INFO64, $0, &m) } }
        if k2 == KERN_SUCCESS {
            // Même calcul que « Mémoire utilisée » du Moniteur d'activité : applis, réservée, compressée.
            let pages = Double(vm.internal_page_count) - Double(vm.purgeable_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)
            mem = Int(max(0, min(100, pages * Double(getpagesize()) * 100 / Double(ProcessInfo.processInfo.physicalMemory))))
        }
        var disk = 0
        if let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]),
           let f = v.volumeAvailableCapacityForImportantUsage, let t = v.volumeTotalCapacity, t > 0 { disk = max(0, 100 - Int(f * 100 / Int64(t))) }
        var bat = -1, charging = false
        let blob = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        for s in IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef] {
            if let d = IOPSGetPowerSourceDescription(blob, s)?.takeUnretainedValue() as? [String: Any], d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType {
                bat = d[kIOPSCurrentCapacityKey] as? Int ?? -1; charging = d[kIOPSIsChargingKey] as? Bool ?? false
            }
        }
        return ["cpu": cpu, "mem": mem, "disk": disk, "bat": bat, "charging": charging]
    }
}

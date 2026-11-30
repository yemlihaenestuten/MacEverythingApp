import Foundation
import Combine
import Darwin

final class SystemMonitor: ObservableObject {
    static let shared = SystemMonitor()
    @Published var cpu: Double = 0
    @Published var ramUsed: Double = 0
    @Published var ramTotal: Double = 0
    @Published var title = ""
    private var prev: host_cpu_load_info?
    private var timer: Timer?

    func start() {
        tick()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
 
    private func tick() {
        cpu = readCPU()
        readRAM()
        let ramPct = ramTotal > 0 ? ramUsed / ramTotal * 100 : 0
        let temp = TemperatureService.shared.temp.map { "  \(Int($0.rounded()))°C" } ?? ""
        title = "CPU \(Int(cpu.rounded()))%  RAM \(Int(ramPct.rounded()))%\(temp)"
    }

    private func readCPU() -> Double {
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        var info = host_cpu_load_info()
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard r == KERN_SUCCESS else { return cpu }
        defer { prev = info }
        guard let p = prev else { return 0 }
        let user = Double(info.cpu_ticks.0 &- p.cpu_ticks.0)
        let sys  = Double(info.cpu_ticks.1 &- p.cpu_ticks.1)
        let idle = Double(info.cpu_ticks.2 &- p.cpu_ticks.2)
        let nice = Double(info.cpu_ticks.3 &- p.cpu_ticks.3)
        let total = user + sys + idle + nice
        return total > 0 ? (user + sys + nice) / total * 100 : 0
    }

    private func readRAM() {
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        var s = vm_statistics64()
        let r = withUnsafeMutablePointer(to: &s) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard r == KERN_SUCCESS else { return }
        let page = Double(vm_kernel_page_size)
        ramTotal = Double(ProcessInfo.processInfo.physicalMemory)
        ramUsed = Double(UInt64(s.active_count) + UInt64(s.wire_count) + UInt64(s.compressor_page_count)) * page
    }
}

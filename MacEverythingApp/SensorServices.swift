import Foundation
import Combine
import Darwin

/// Sıcaklık: sol ve sağ hava akışı sensörlerinin ortalaması (SMC: TaLP, TaRF).
final class TemperatureService: ObservableObject {
    static let shared = TemperatureService()

    @Published private(set) var temp: Double?
    private var timer: Timer?
    private let queue = DispatchQueue(label: "omnibar.temperature", qos: .utility)

    func start() {
        guard timer == nil else { return }
        refresh()
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        queue.async { [weak self] in
            let vals = ["TaLP", "TaRF"]
                .compactMap { SMC.shared.double($0) }
                .filter { $0 > 5 && $0 < 120 }
            let avg = vals.isEmpty ? nil : vals.reduce(0, +) / Double(vals.count)
            DispatchQueue.main.async { self?.temp = avg }
        }
    }
}

final class DiskService: ObservableObject {
    static let shared = DiskService()

    @Published private(set) var usedGB: Double = 0
    @Published private(set) var totalGB: Double = 0
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        refresh()
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        let url = URL(fileURLWithPath: "/")
        guard let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey,
                                                        .volumeAvailableCapacityForImportantUsageKey]),
              let total = v.volumeTotalCapacity,
              let free = v.volumeAvailableCapacityForImportantUsage else { return }
        totalGB = Double(total) / 1e9
        usedGB = Double(Int64(total) - free) / 1e9
    }
}

final class NetworkService: ObservableObject {
    static let shared = NetworkService()

    @Published private(set) var down: Double = 0     // bayt/sn
    @Published private(set) var up: Double = 0
    private var last: [String: (UInt32, UInt32)] = [:]
    private var lastTime: Date?
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        tick()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    static func format(_ bps: Double) -> String {
        let units = ["B/s", "KB/s", "MB/s", "GB/s"]
        var v = bps
        var i = 0
        while v >= 1000 && i < units.count - 1 { v /= 1000; i += 1 }
        return String(format: i == 0 ? "%.0f" : "%.1f", v) + " " + units[i]
    }

    private func tick() {
        let now = Date()
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0, let first = ifap else { return }
        defer { freeifaddrs(ifap) }

        var cur: [String: (UInt32, UInt32)] = [:]
        var drx: UInt64 = 0
        var dtx: UInt64 = 0
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let ptr = p {
            let ifa = ptr.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
               (ifa.ifa_flags & UInt32(IFF_UP)) != 0,
               (ifa.ifa_flags & UInt32(IFF_LOOPBACK)) == 0,
               let data = ifa.ifa_data {
                let d = data.assumingMemoryBound(to: if_data.self).pointee
                let name = String(cString: ifa.ifa_name)
                cur[name] = (d.ifi_ibytes, d.ifi_obytes)
                if let l = last[name] {
                    drx += UInt64(d.ifi_ibytes &- l.0)
                    dtx += UInt64(d.ifi_obytes &- l.1)
                }
            }
            p = ifa.ifa_next
        }
        if let lt = lastTime {
            let dt = max(now.timeIntervalSince(lt), 0.001)
            down = Double(drx) / dt
            up = Double(dtx) / dt
        }
        last = cur
        lastTime = now
    }
}

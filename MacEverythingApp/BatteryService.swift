import Foundation
import IOKit
import IOKit.ps
import Combine

struct BatteryInfo {
    var percent: Int
    var isCharging: Bool
    var onAC: Bool
    var minutes: Int?
    var cycles: Int?
    var tempC: Double?
    var healthPercent: Int?
    var watts: Double?

    var stateText: String {
        if isCharging { return T("Şarj oluyor", "Charging") }
        return onAC ? T("Şarj bağlı", "Plugged in") : T("Pil kullanımı", "On battery")
    }

    var timeText: String? {
        if let m = minutes {
            let s = T("\(m / 60) sa \(m % 60) dk", "\(m / 60) h \(m % 60) min")
            return isCharging ? T("Dolmasına ~\(s)", "Full in ~\(s)") : T("Kalan süre ~\(s)", "~\(s) left")
        }
        return (!onAC && !isCharging) ? T("Kalan süre hesaplanıyor…", "Calculating time left…") : nil
    }

    var powerText: String? {
        guard let w = watts else { return nil }
        return "\(onAC ? T("Adaptör", "Adapter") : T("Tüketim", "Draw")): \(String(format: "%.1f", w)) W"
    }
}

final class BatteryService: ObservableObject {
    static let shared = BatteryService()
    static let plausibleCeilingMinutes = 24 * 60

    @Published private(set) var info: BatteryInfo?
    private var timer: Timer?

    private struct Extra {
        var cycles: Int?
        var temp: Double?
        var health: Int?
        var watts: Double?
    }

    func start() {
        guard timer == nil else { return }
        refresh()
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        guard let snap = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snap)?.takeRetainedValue() as? [CFTypeRef] else {
            info = nil
            return
        }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(snap, ps)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }

            let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            let mx = max(d[kIOPSMaxCapacityKey] as? Int ?? 100, 1)
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue

            var minutes: Int?
            if charging {
                if let v = d[kIOPSTimeToFullChargeKey] as? Int, v > 0 { minutes = v }
            } else if !onAC {
                let s = IOPSGetTimeRemainingEstimate()
                if s > 0 { minutes = Int(s / 60) }
            }
            if let m = minutes, m > Self.plausibleCeilingMinutes { minutes = nil }

            let x = smartBattery(onAC: onAC)
            info = BatteryInfo(percent: cur * 100 / mx, isCharging: charging, onAC: onAC,
                               minutes: minutes, cycles: x.cycles, tempC: x.temp,
                               healthPercent: x.health, watts: x.watts)
            return
        }
        info = nil
    }

    private func smartBattery(onAC: Bool) -> Extra {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard svc != 0 else { return Extra() }
        defer { IOObjectRelease(svc) }

        func prop(_ key: String) -> CFTypeRef? {
            IORegistryEntryCreateCFProperty(svc, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        func num(_ key: String) -> NSNumber? { prop(key) as? NSNumber }

        var e = Extra()
        e.cycles = num("CycleCount")?.intValue
        e.temp = num("Temperature").map { $0.doubleValue / 100 }

        // Sağlık: yerleşmiş kapasite / tasarım kapasitesi. Normalize edilmiş MaxCapacity (100) kullanılmıyor.
        // Yeni macOS sürümlerinde bu değerler üst düzeyde değil "BatteryData" sözlüğünün içinde duruyor.
        let batteryData = prop("BatteryData") as? [String: Any]
        func capacity(_ key: String) -> Double? {
            let v = num(key)?.doubleValue ?? (batteryData?[key] as? NSNumber)?.doubleValue
            return (v ?? 0) > 0 ? v : nil
        }
        if let design = capacity("DesignCapacity"),
           let current = capacity("NominalChargeCapacity") ?? capacity("AppleRawMaxCapacity") ?? capacity("FullChargeCapacity") {
            e.health = Int(min(100, current / design * 100).rounded())
        }

        // Güç: adaptördeyken sistem girişi, pildeyken deşarj akımı × gerilim.
        if onAC, let tele = prop("PowerTelemetryData") as? [String: Any],
           let v = (tele["SystemPowerIn"] as? NSNumber)?.doubleValue, v > 0 {
            e.watts = v > 500 ? v / 1000 : v
        } else if let volt = num("Voltage")?.doubleValue, volt > 0,
                  let amp = num("InstantAmperage")?.int64Value {
            let w = abs(Double(amp)) * volt / 1_000_000
            if w > 0.05 && w < 400 { e.watts = w }
        }
        return e
    }
}

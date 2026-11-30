import AppKit
import Combine

/// Şarjdan çekildikten sonra ekranın açık kaldığı toplam süreyi izler.
/// Fişe takılınca sıfırlanır; ekran uyurken durur, uyanınca devam eder.
final class ScreenTimeService {
    static let shared = ScreenTimeService()

    private var bag = Set<AnyCancellable>()
    private var unpluggedAt: Date?
    private var isScreenOn = true
    private var accumulated: TimeInterval = 0
    private var resumedAt: Date?
    private var started = false

    func start() {
        guard !started else { return }
        started = true

        if let info = BatteryService.shared.info, !info.onAC { beginTracking() }

        BatteryService.shared.$info
            .compactMap { $0?.onAC }
            .removeDuplicates()
            .sink { [weak self] onAC in
                onAC ? self?.stopTracking() : self?.beginTracking()
            }
            .store(in: &bag)

        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.screenOff() }
        nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.screenOff() }
        nc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.screenOn() }
        nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.screenOn() }
    }

    private func beginTracking() {
        unpluggedAt = Date()
        accumulated = 0
        resumedAt = isScreenOn ? Date() : nil
    }

    private func stopTracking() {
        if isScreenOn, let r = resumedAt { accumulated += Date().timeIntervalSince(r) }
        resumedAt = nil
        unpluggedAt = nil
    }

    private func screenOff() {
        guard isScreenOn else { return }
        isScreenOn = false
        if unpluggedAt != nil, let r = resumedAt { accumulated += Date().timeIntervalSince(r) }
        resumedAt = nil
    }

    private func screenOn() {
        guard !isScreenOn else { return }
        isScreenOn = true
        if unpluggedAt != nil { resumedAt = Date() }
    }

    /// Şarjdan çekiliyken geçen ekran açık süresi (saniye). Fişteyken nil.
    var elapsedSeconds: Int? {
        guard unpluggedAt != nil else { return nil }
        var total = accumulated
        if isScreenOn, let r = resumedAt { total += Date().timeIntervalSince(r) }
        return Int(total)
    }

    static func format(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        return String(format: "%d:%02d", h, m)
    }
}

import Foundation
import Combine

final class ScreenOffTimer: ObservableObject {
    static let shared = ScreenOffTimer()
    @Published private(set) var isScheduled = false
    @Published private(set) var fireDate: Date?
    @Published var message: String?
    private var timer: Timer?

    func schedule(hours: Double) {
        cancel()
        let date = Date().addingTimeInterval(hours * 3600)
        fireDate = date
        isScheduled = true
        message = nil
        let t = Timer(timeInterval: hours * 3600, repeats: false) { [weak self] _ in
            self?.fireNow()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        isScheduled = false
        fireDate = nil
    }

    func fireNow() {
        cancel()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["displaysleepnow"]
        do {
            try p.run()
        } catch {
            message = T("Ekran kapatılamadı: \(error.localizedDescription)", "Could not turn off the display: \(error.localizedDescription)")
        }
    }
}

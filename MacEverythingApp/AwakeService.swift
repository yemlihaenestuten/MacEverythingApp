import Foundation
import Combine
import IOKit.pwr_mgt

final class AwakeService: ObservableObject {
    static let shared = AwakeService()
    @Published private(set) var isActive = false
    @Published private(set) var endDate: Date?
    private var displayID: IOPMAssertionID = 0
    private var systemID: IOPMAssertionID = 0
    private var timer: Timer?

    func start(duration: TimeInterval?) {
        stop()
        let name = "MacEverythingApp keep awake" as CFString
        let level = IOPMAssertionLevel(kIOPMAssertionLevelOn)
        let r1 = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, level, name, &displayID)
        let r2 = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString, level, name, &systemID)
        guard r1 == kIOReturnSuccess, r2 == kIOReturnSuccess else { stop(); return }
        isActive = true
        if let d = duration {
            endDate = Date().addingTimeInterval(d)
            let t = Timer(timeInterval: d, repeats: false) { [weak self] _ in self?.stop() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        if displayID != 0 { IOPMAssertionRelease(displayID); displayID = 0 }
        if systemID != 0 { IOPMAssertionRelease(systemID); systemID = 0 }
        isActive = false; endDate = nil
    }
}

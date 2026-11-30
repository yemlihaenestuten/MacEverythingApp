import AppKit
import SwiftUI
import Combine
import IOKit.pwr_mgt

final class CleaningLock: ObservableObject {
    static let shared = CleaningLock()

    @Published private(set) var isLocked = false
    @Published private(set) var remaining = 0
    @Published private(set) var total = 1
    @Published var message: String?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var timer: Timer?
    private var endDate = Date()
    private var assertionID: IOPMAssertionID = 0
    private var overlays: [NSPanel] = []
    private var escStart: Date?

    func lock(seconds: Int) {
        guard !isLocked else { return }
        guard AXIsProcessTrusted() else {
            WindowManager.ensureAccess()
            message = T("Erişilebilirlik izni gerekli", "Accessibility permission required")
            return
        }
        message = nil

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return nil }
            let svc = Unmanaged<CleaningLock>.fromOpaque(refcon).takeUnretainedValue()
            return svc.handle(type: type, event: event)
        }
        guard let t = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: ~CGEventMask(0),
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            message = T("Giriş kilidi oluşturulamadı (Giriş İzleme izni gerekebilir)", "Could not lock input (Input Monitoring permission may be needed)")
            CGRequestListenEventAccess()
            return
        }
        tap = t
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        source = src
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)

        total = max(seconds, 1)
        remaining = seconds
        endDate = Date().addingTimeInterval(Double(seconds))
        escStart = nil
        isLocked = true

        var id: IOPMAssertionID = 0
        IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                    "MacEverythingApp temizlik modu" as CFString, &id)
        assertionID = id

        showOverlays()

        let tm = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(tm, forMode: .common)
        timer = tm
    }

    func unlock() {
        guard isLocked else { return }
        if let t = tap {
            CGEvent.tapEnable(tap: t, enable: false)
            CFMachPortInvalidate(t)
        }
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        tap = nil
        source = nil
        timer?.invalidate()
        timer = nil
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        overlays.forEach { $0.orderOut(nil) }
        overlays = []
        isLocked = false
        remaining = 0
    }

    private func tick() {
        let r = Int(ceil(endDate.timeIntervalSinceNow))
        if r <= 0 {
            unlock()
        } else if r != remaining {
            remaining = r
        }
    }

    /// Tüm giriş olaylarını yutar. Esc'ye 5 saniye basılı tutmak acil çıkıştır.
    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return nil
        }
        if type == .keyDown || type == .keyUp,
           event.getIntegerValueField(.keyboardEventKeycode) == 53 {
            if type == .keyUp {
                escStart = nil
            } else {
                let now = Date()
                if let s = escStart {
                    if now.timeIntervalSince(s) >= 5 {
                        DispatchQueue.main.async { self.unlock() }
                    }
                } else {
                    escStart = now
                }
            }
        }
        return nil
    }

    private func showOverlays() {
        overlays = NSScreen.screens.map { screen in
            let p = NSPanel(contentRect: screen.frame,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered,
                            defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.level = .screenSaver
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            p.contentView = NSHostingView(rootView: CleaningOverlayView())
            p.setFrame(screen.frame, display: true)
            p.orderFrontRegardless()
            return p
        }
    }
}

struct CleaningOverlayView: View {
    @ObservedObject private var lock = CleaningLock.shared

    private var timeText: String {
        String(format: "%d:%02d", lock.remaining / 60, lock.remaining % 60)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.92)
            VStack(spacing: 14) {
                Image(systemName: "keyboard").font(.system(size: 44))
                Text(T("Temizlik modu", "Cleaning mode")).font(.title)
                Text(timeText)
                    .font(.system(size: 72, weight: .semibold, design: .monospaced))
                Text(T("Klavye ve trackpad kilitli. Süre dolunca otomatik açılır.", "Keyboard and trackpad are locked. They unlock automatically when time runs out."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                ProgressView(value: Double(lock.total - lock.remaining), total: Double(lock.total))
                    .frame(width: 320)
                Text(T("Acil çıkış: Esc tuşuna 5 saniye basılı tutun", "Emergency exit: hold Esc for 5 seconds"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.white)
        }
        .ignoresSafeArea()
    }
}

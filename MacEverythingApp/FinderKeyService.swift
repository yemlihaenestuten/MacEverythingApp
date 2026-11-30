import AppKit
import ApplicationServices
import Combine
import CoreGraphics

enum FinderPref {
    static let enabled = "finder.enabled"
    static let returnOpens = "finder.returnOpens"
    static let f2Rename = "finder.f2Rename"
    static let ctrlC = "finder.ctrlC"
    static let ctrlV = "finder.ctrlV"
    static let ctrlX = "finder.ctrlX"
    static let ctrlZ = "finder.ctrlZ"
    static let backspace = "finder.backspace"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            enabled: false, returnOpens: true, f2Rename: true, ctrlC: true,
            ctrlV: true, ctrlX: true, ctrlZ: true, backspace: true
        ])
    }
}

final class FinderKeyService: ObservableObject {
    static let shared = FinderKeyService()

    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: FinderPref.enabled)
            if isEnabled && !AXIsProcessTrusted() { WindowManager.ensureAccess() }
            sync()
        }
    }
    @Published private(set) var status = T("Kapalı", "Off")
    /// Açık ve sorunsuz çalışıyor mu (durum metni dile göre değiştiği için ayrı tutulur).
    @Published private(set) var isRunning = false

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var timer: Timer?
    private var pendingCut = false
    private var askedListenAccess = false
    private let marker: Int64 = 0x4F4D4E49

    // İzin isteme denemesi için ayrı, kısa süreli yakalayıcı.
    private var probeTap: CFMachPort?
    private var probeSource: CFRunLoopSource?
    private var probeTimer: Timer?

    private init() {
        isEnabled = UserDefaults.standard.bool(forKey: FinderPref.enabled)
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.sync() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        sync()
    }

    private func sync() {
        let trusted = AXIsProcessTrusted()
        if isEnabled && trusted {
            if tap == nil { createTap() }
        } else if tap != nil {
            destroyTap()
        }
        let running = tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false
        let s: String
        if !isEnabled { s = T("Kapalı", "Off") }
        else if !trusted { s = T("Erişilebilirlik izni bekleniyor", "Waiting for Accessibility permission") }
        else if running { s = T("Etkin", "Active") }
        else { s = T("Başlatılamadı (Giriş İzleme izni gerekebilir)", "Could not start (Input Monitoring permission may be needed)") }
        if status != s { status = s }
        let ok = isEnabled && trusted && running
        if isRunning != ok { isRunning = ok }
    }

    private func createTap() {
        let mask = CGEventMask(1) << CGEventType.keyDown.rawValue
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let svc = Unmanaged<FinderKeyService>.fromOpaque(refcon).takeUnretainedValue()
            return svc.handle(type: type, event: event)
        }
        guard let t = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            if !askedListenAccess {
                askedListenAccess = true
                CGRequestListenEventAccess()
            }
            return
        }
        tap = t
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        source = src
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
    }

    private func destroyTap() {
        if let t = tap {
            CGEvent.tapEnable(tap: t, enable: false)
            CFMachPortInvalidate(t)
        }
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        tap = nil
        source = nil
    }

    /// Finder kısayolları kapalı olsa bile, gerçek bir olay yakalayıcıyı birkaç
    /// saniye açık tutar. macOS'un Giriş İzleme iznini uygulamayı listeye ekleyecek
    /// şekilde kaydetmesi için anlık oluşturup kapatmak yetmiyor, yakalayıcının
    /// gerçekten bir süre etkin kalması gerekiyor.
    func requestListenEventPermission() {
        guard tap == nil, probeTap == nil else { return }
        _ = CGRequestListenEventAccess()

        let mask = CGEventMask(1) << CGEventType.keyDown.rawValue
        guard let t = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, _, event, _ in Unmanaged.passUnretained(event) },
            userInfo: nil
        ) else { return }

        probeTap = t
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        probeSource = src
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)

        probeTimer?.invalidate()
        let pt = Timer(timeInterval: 2.5, repeats: false) { [weak self] _ in
            self?.stopProbe()
        }
        RunLoop.main.add(pt, forMode: .common)
        probeTimer = pt
    }

    private func stopProbe() {
        if let t = probeTap {
            CGEvent.tapEnable(tap: t, enable: false)
            CFMachPortInvalidate(t)
        }
        if let s = probeSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        probeTap = nil
        probeSource = nil
        probeTimer = nil
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return pass
        }
        guard type == .keyDown else { return pass }
        if event.getIntegerValueField(.eventSourceUserData) == marker { return pass }
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else { return pass }

        let key = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let mods = event.flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
        let d = UserDefaults.standard

        switch key {
        case 36, 76:   // Return / keypad Enter → Cmd+Down (aç)
            guard d.bool(forKey: FinderPref.returnOpens), mods.isEmpty, !isEditingText() else { break }
            inject(key: 125, flags: .maskCommand)
            return nil

        case 120:      // F2 → Return (yeniden adlandır)
            guard d.bool(forKey: FinderPref.f2Rename), mods.isEmpty, !isEditingText() else { break }
            inject(key: 36, flags: [])
            return nil

        case 51:       // Backspace → Cmd+Backspace (Çöp Sepeti)
            guard d.bool(forKey: FinderPref.backspace), mods.isEmpty, !isEditingText() else { break }
            inject(key: 51, flags: .maskCommand)
            return nil

        case 8:        // Ctrl+C → Cmd+C
            guard d.bool(forKey: FinderPref.ctrlC), mods == .maskControl, !isEditingText() else { break }
            pendingCut = false
            inject(key: 8, flags: .maskCommand)
            return nil

        case 7:        // Ctrl+X → Cmd+C ve kesildi olarak işaretle
            guard d.bool(forKey: FinderPref.ctrlX), mods == .maskControl, !isEditingText() else { break }
            pendingCut = true
            inject(key: 8, flags: .maskCommand)
            return nil

        case 9:        // Ctrl+V → Cmd+V veya kesildiyse Cmd+Opt+V (taşı)
            guard d.bool(forKey: FinderPref.ctrlV), mods == .maskControl, !isEditingText() else { break }
            if pendingCut {
                pendingCut = false
                inject(key: 9, flags: [.maskCommand, .maskAlternate])
            } else {
                inject(key: 9, flags: .maskCommand)
            }
            return nil

        case 6:        // Ctrl+Z → Cmd+Z
            guard d.bool(forKey: FinderPref.ctrlZ), mods == .maskControl, !isEditingText() else { break }
            inject(key: 6, flags: .maskCommand)
            return nil

        default:
            break
        }
        return pass
    }

    private func isEditingText() -> Bool {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return false }
        let appElement = AXUIElementCreateApplication(pid)

        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused else { return false }
        let element = focused as! AXUIElement

        var roleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success,
              let role = roleRef as? String else { return false }

        return role == (kAXTextFieldRole as String)
            || role == (kAXTextAreaRole as String)
            || role == (kAXComboBoxRole as String)
    }

    private func inject(key: CGKeyCode, flags: CGEventFlags) {
        guard let src = CGEventSource(stateID: .hidSystemState) else { return }
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: down)
            e?.flags = flags
            e?.setIntegerValueField(.eventSourceUserData, value: marker)
            e?.post(tap: .cgSessionEventTap)
        }
    }
}

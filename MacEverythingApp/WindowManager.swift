import AppKit
import ApplicationServices

final class FocusTracker {
    static let shared = FocusTracker()
    private(set) var lastApp: NSRunningApplication?

    func start() {
        let me = ProcessInfo.processInfo.processIdentifier
        if let a = NSWorkspace.shared.frontmostApplication, a.processIdentifier != me { lastApp = a }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] n in
            guard let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  a.processIdentifier != me else { return }
            self?.lastApp = a
        }
    }
}

enum WindowLayout: String, CaseIterable, Identifiable {
    case leftHalf, rightHalf, topHalf, bottomHalf, maximize, fullScreen, center

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leftHalf: return "Sola yaslı yarım ekran"
        case .rightHalf: return "Sağa yaslı yarım ekran"
        case .topHalf: return "Üst yarım"
        case .bottomHalf: return "Alt yarım"
        case .maximize: return "Ekranı kapla"
        case .fullScreen: return "Tam ekran (macOS)"
        case .center: return "Ortala"
        }
    }

    /// Menüdeki düğme simgesi.
    var symbol: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.filled"
        case .rightHalf: return "rectangle.righthalf.filled"
        case .topHalf: return "rectangle.tophalf.filled"
        case .bottomHalf: return "rectangle.bottomhalf.filled"
        case .maximize: return "rectangle.inset.filled"
        case .fullScreen: return "arrow.up.left.and.arrow.down.right"
        case .center: return "rectangle.center.inset.filled"
        }
    }

    var shortTitle: String {
        switch self {
        case .leftHalf: return "Sol"
        case .rightHalf: return "Sağ"
        case .topHalf: return "Üst"
        case .bottomHalf: return "Alt"
        case .maximize: return "Kapla"
        case .fullScreen: return "Tam ekran"
        case .center: return "Orta"
        }
    }
}

enum WindowManager {
    private static var promptedThisLaunch = false

    /// İzin yoksa macOS izin penceresini oturum başına en fazla bir kez açar; her kısayolda ve
    /// panodan yapıştırmada tekrar tekrar sormasın. `force` yalnızca kullanıcı düğmeye basınca.
    @discardableResult
    static func ensureAccess(force: Bool = false) -> Bool {
        if AXIsProcessTrusted() { return true }
        guard force || !promptedThisLaunch else { return false }
        promptedThisLaunch = true
        return AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    @discardableResult
    static func apply(_ layout: WindowLayout) -> String {
        guard AXIsProcessTrusted() else {
            ensureAccess()
            return "Erişilebilirlik izni yok"
        }
        guard let app = targetApp() else { return "Hedef uygulama bulunamadı" }
        let name = app.localizedName ?? "?"
        let axApp = AXUIElementCreateApplication(app.processIdentifier)

        var winRef: CFTypeRef?
        var lastErr = AXError.success
        for a in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            let r = attrE(axApp, a)
            if let v = r.value { winRef = v; break }
            lastErr = r.error
        }
        if winRef == nil {
            let r = attrE(axApp, kAXWindowsAttribute)
            if let arr = r.value as? [AXUIElement], let first = arr.first {
                winRef = first
            } else {
                lastErr = r.error
            }
        }
        guard let ref = winRef else {
            var msg: String
            if lastErr == .success || lastErr == .noValue {
                msg = "\(name): açık pencere yok"
            } else {
                msg = "\(name): pencere alınamadı (AX hata \(lastErr.rawValue))"
            }
            if SandboxCheck.isSandboxed { msg += " · App Sandbox açık" }
            return msg
        }
        let win = ref as! AXUIElement

        if layout == .fullScreen {
            let cur = (attr(win, "AXFullScreen") as? Bool) ?? false
            let err = AXUIElementSetAttributeValue(win, "AXFullScreen" as CFString, NSNumber(value: !cur))
            return err == .success ? "\(name): tamam" : "\(name): tam ekran ayarlanamadı (\(err.rawValue))"
        }

        guard let pos = point(win), let size = size(win) else { return "\(name): pencere boyutu okunamadı" }

        // AX koordinatları sol üstten başlar. Cocoa koordinatları sol alttan başlar.
        let primaryH = NSScreen.screens[0].frame.height
        let cocoaRect = CGRect(x: pos.x, y: primaryH - (pos.y + size.height), width: size.width, height: size.height)
        let screen = NSScreen.screens.max { a, b in
            area(a.frame.intersection(cocoaRect)) < area(b.frame.intersection(cocoaRect))
        } ?? NSScreen.main ?? NSScreen.screens[0]
        let vf = screen.visibleFrame

        let target: CGRect
        switch layout {
        case .leftHalf:
            target = CGRect(x: vf.minX, y: vf.minY, width: floor(vf.width / 2), height: vf.height)
        case .rightHalf:
            target = CGRect(x: vf.minX + floor(vf.width / 2), y: vf.minY, width: vf.width - floor(vf.width / 2), height: vf.height)
        case .topHalf:
            target = CGRect(x: vf.minX, y: vf.minY + floor(vf.height / 2), width: vf.width, height: vf.height - floor(vf.height / 2))
        case .bottomHalf:
            target = CGRect(x: vf.minX, y: vf.minY, width: vf.width, height: floor(vf.height / 2))
        case .maximize:
            target = vf
        case .center:
            let w = min(size.width, vf.width), h = min(size.height, vf.height)
            target = CGRect(x: vf.midX - w / 2, y: vf.midY - h / 2, width: w, height: h)
        case .fullScreen:
            return "tamam"
        }

        let axOrigin = CGPoint(x: target.minX, y: primaryH - target.maxY)
        let e1 = setSize(win, target.size)
        let e2 = setPoint(win, axOrigin)
        setSize(win, target.size)   // bazı pencereler ilk boyutu kısıtlıyor
        if e1 == .success && e2 == .success { return "\(name): tamam" }
        return "\(name): pencere ayarlanamadı (boyut \(e1.rawValue) konum \(e2.rawValue))"
    }

    private static func targetApp() -> NSRunningApplication? {
        let me = ProcessInfo.processInfo.processIdentifier
        if let f = NSWorkspace.shared.frontmostApplication, f.processIdentifier != me { return f }
        return FocusTracker.shared.lastApp
    }

    private static func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : r.width * r.height }

    private static func attrE(_ el: AXUIElement, _ name: String) -> (value: CFTypeRef?, error: AXError) {
        var ref: CFTypeRef?
        let e = AXUIElementCopyAttributeValue(el, name as CFString, &ref)
        return (e == .success ? ref : nil, e)
    }

    private static func attr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        attrE(el, name).value
    }

    private static func point(_ el: AXUIElement) -> CGPoint? {
        guard let r = attr(el, kAXPositionAttribute), CFGetTypeID(r) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(r as! AXValue, .cgPoint, &p) ? p : nil
    }

    private static func size(_ el: AXUIElement) -> CGSize? {
        guard let r = attr(el, kAXSizeAttribute), CFGetTypeID(r) == AXValueGetTypeID() else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(r as! AXValue, .cgSize, &s) ? s : nil
    }

    @discardableResult
    private static func setPoint(_ el: AXUIElement, _ p: CGPoint) -> AXError {
        var p = p
        guard let v = AXValueCreate(.cgPoint, &p) else { return .failure }
        return AXUIElementSetAttributeValue(el, kAXPositionAttribute as CFString, v)
    }

    @discardableResult
    private static func setSize(_ el: AXUIElement, _ s: CGSize) -> AXError {
        var s = s
        guard let v = AXValueCreate(.cgSize, &s) else { return .failure }
        return AXUIElementSetAttributeValue(el, kAXSizeAttribute as CFString, v)
    }
}

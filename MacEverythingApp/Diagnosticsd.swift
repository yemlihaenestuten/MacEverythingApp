import Foundation
import ApplicationServices

enum SandboxCheck {
    static var isSandboxed: Bool {
        ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
    }
}

enum Diagnostics {
    static func header() -> String {
        var s = "App Sandbox: \(SandboxCheck.isSandboxed ? "AÇIK (kapatılmalı)" : "kapalı")\n"
        s += "Erişilebilirlik izni: \(AXIsProcessTrusted())\n"
        s += "Uygulama yolu: \(Bundle.main.bundlePath)\n"
        s += "Ana dizin: \(NSHomeDirectory())\n"
        return s
    }
}

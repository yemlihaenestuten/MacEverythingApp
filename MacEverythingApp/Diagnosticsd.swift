import Foundation
import ApplicationServices

enum SandboxCheck {
    static var isSandboxed: Bool {
        ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
    }
}

enum Diagnostics {
    static func header() -> String {
        var s = "App Sandbox: \(SandboxCheck.isSandboxed ? "ON (must be off)" : "off")\n"
        s += "Accessibility: \(AXIsProcessTrusted())\n"
        s += "App path: \(Bundle.main.bundlePath)\n"
        s += "Home: \(NSHomeDirectory())\n"
        return s
    }
}

import Foundation
import AppKit
import Combine

struct FanReading: Identifiable, Equatable {
    let id: Int
    var rpm: Double
    var min: Double
    var max: Double
    var forced: Bool
}

enum FanState {
    case unknown
    case smcError(String)
    case noFans
    case fans
}

enum FanCommand: String {
    case full
    case auto
}

final class FanService: ObservableObject {
    static let shared = FanService()

    @Published private(set) var state: FanState = .unknown
    @Published private(set) var fans: [FanReading] = []
    @Published private(set) var busy = false
    @Published private(set) var message: String?
    @Published private(set) var helperReady = false
    @Published private(set) var helperMessage: String?
    private var timer: Timer?
    private var limits: [Int: (min: Double, max: Double)] = [:]   // fan başına değişmeyen alt/üst devir
    private var fanCount: Int?
    private var ticks = 0

    private static var cancelledText: String { T("İptal edildi", "Cancelled") }
    private static let helperApp = "/usr/local/libexec/MacEverythingAppFan.app"
    private static let sudoersFile = "/etc/sudoers.d/maceverythingapp-fan"
    private static var helperExe: String {
        helperApp + "/Contents/MacOS/" + (Bundle.main.executableURL?.lastPathComponent ?? "MyApp")
    }

    func start() {
        guard timer == nil else { return }
        refresh()
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        // Yardımcının kurulu olup olmadığı nadiren değişir: ~30 saniyede bir bakmak yeter
        // (kurma/kaldırma işlemleri ayrıca hemen denetler).
        if ticks % 10 == 0 { checkHelper() }
        ticks += 1
        let smc = SMC.shared
        guard smc.isOpen else {
            let note = SandboxCheck.isSandboxed ? T(" · App Sandbox açık", " · App Sandbox is on") : ""
            state = .smcError((smc.openError ?? T("SMC açılamadı", "Could not open SMC")) + note)
            fans = []
            return
        }
        // Fan sayısı ve alt/üst devir sınırları değişmez: bir kez okunur. Her turda yalnızca anlık devir ve mod.
        if fanCount == nil {
            guard smc.double("#KEY") != nil else {
                state = .smcError(T("anahtarlar okunamadı", "could not read keys"))
                fans = []
                return
            }
            fanCount = Int(smc.double("FNum") ?? 0)
        }
        guard let n = fanCount, n > 0 else {
            state = .noFans
            fans = []
            return
        }
        var list: [FanReading] = []
        for i in 0..<n {
            guard let ac = smc.double("F\(i)Ac") else { continue }
            if limits[i] == nil { limits[i] = (smc.double("F\(i)Mn") ?? 0, smc.double("F\(i)Mx") ?? 0) }
            list.append(FanReading(id: i, rpm: ac, min: limits[i]?.min ?? 0, max: limits[i]?.max ?? 0,
                                   forced: (smc.fanMode(i) ?? 0) == 1))
        }
        // Değer değişmediyse yayınlama: gözlemleyen görünümler boşuna yeniden çizilmesin.
        if list != fans { fans = list }
        if case .fans = state {} else { state = .fans }
    }

    private func checkHelper() {
        let fm = FileManager.default
        let ok = fm.isExecutableFile(atPath: Self.helperExe) && fm.fileExists(atPath: Self.sudoersFile)
        if helperReady != ok { helperReady = ok }
    }

    // MARK: - Fan komutları

    func apply(_ cmd: FanCommand) {
        guard !busy else { return }
        busy = true
        message = nil
        let viaSudo = helperReady
        DispatchQueue.global(qos: .userInitiated).async {
            var result = viaSudo ? FanService.runSudo(cmd) : FanService.runPrivileged(cmd)

            // SMC modu komuttan birkaç saniye sonra güncellenebiliyor. Asıl durumu doğrula.
            if result.text != Self.cancelledText {
                let deadline = Date().addingTimeInterval(5)
                while Date() < deadline {
                    let forced = FanService.anyFanForced()
                    if (cmd == .auto && !forced) || (cmd == .full && forced) {
                        result = (true, result.text)
                        break
                    }
                    Thread.sleep(forTimeInterval: 0.3)
                }
            }

            DispatchQueue.main.async {
                self.busy = false
                self.message = result.ok ? nil : result.text
                self.refresh()
            }
        }
    }

    private static func anyFanForced() -> Bool {
        let smc = SMC.shared
        let n = Int(smc.double("FNum") ?? 0)
        return (0..<n).contains { (smc.fanMode($0) ?? 0) == 1 }
    }

    func copyDiagnostics() {
        let text = Diagnostics.header() + SMC.shared.diagnostics()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: - Yardımcı kurulumu

    func installHelper() {
        guard !busy else { return }
        let user = NSUserName()
        guard user.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil else {
            helperMessage = T("Kullanıcı adı desteklenmiyor", "User name not supported")
            return
        }
        busy = true
        helperMessage = nil
        let app = Bundle.main.bundlePath
        let dst = Self.helperApp
        let exe = Self.helperExe
        let sudoers = Self.sudoersFile
        let rule = "\(user) ALL=(root) NOPASSWD: \(exe) --fan-cli full, \(exe) --fan-cli auto"
        let steps = [
            "mkdir -p /usr/local/libexec",
            "rm -rf \"\(dst)\"",
            "/usr/bin/ditto \"\(app)\" \"\(dst)\"",
            "chown -R root:wheel \"\(dst)\"",
            "chmod -R go-w \"\(dst)\"",
            "TMP=$(mktemp /tmp/maceverythingapp-sudoers.XXXXXX)",
            "printf '%s\\n' '\(rule)' > \"$TMP\"",
            "chown root:wheel \"$TMP\"",
            "chmod 0440 \"$TMP\"",
            "/usr/sbin/visudo -cf \"$TMP\"",
            "install -m 0440 -o root -g wheel \"$TMP\" \(sudoers)",
            "rm -f \"$TMP\""
        ]
        DispatchQueue.global(qos: .userInitiated).async {
            let r = FanService.runAdmin(steps.joined(separator: " && ") + " 2>&1")
            DispatchQueue.main.async {
                self.busy = false
                self.helperMessage = r.ok ? nil : r.text
                self.checkHelper()
            }
        }
    }

    func removeHelper() {
        guard !busy else { return }
        busy = true
        helperMessage = nil
        let cmd = "rm -f \(Self.sudoersFile) && rm -rf \"\(Self.helperApp)\" 2>&1"
        DispatchQueue.global(qos: .userInitiated).async {
            let r = FanService.runAdmin(cmd)
            DispatchQueue.main.async {
                self.busy = false
                self.helperMessage = r.ok ? nil : r.text
                self.checkHelper()
            }
        }
    }

    // MARK: - Çalıştırma

    private static func runSudo(_ cmd: FanCommand) -> (ok: Bool, text: String) {
        let r = run("/usr/bin/sudo", ["-n", helperExe, "--fan-cli", cmd.rawValue])
        if r.status == 0 { return (true, r.text) }
        if r.text.lowercased().contains("password") {
            return (false, T("Yardımcı parola istiyor. Ayarlar'dan yeniden kurun.", "The helper asks for a password. Reinstall it in Settings."))
        }
        return (false, r.text.isEmpty ? T("Bilinmeyen hata", "Unknown error") : r.text)
    }

    private static func runPrivileged(_ cmd: FanCommand) -> (ok: Bool, text: String) {
        guard let exe = Bundle.main.executablePath else { return (false, T("Uygulama yolu bulunamadı", "App path not found")) }
        return runAdmin("\"\(exe)\" --fan-cli \(cmd.rawValue) 2>&1")
    }

    private static func runAdmin(_ shell: String) -> (ok: Bool, text: String) {
        let escaped = shell
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escaped)\" with administrator privileges"
        let r = run("/usr/bin/osascript", ["-e", script])
        if r.status == 0 { return (true, r.text) }
        if r.text.contains("-128") { return (false, cancelledText) }
        return (false, r.text.isEmpty ? T("Bilinmeyen hata", "Unknown error") : r.text)
    }

    private static func run(_ path: String, _ args: [String]) -> (status: Int32, text: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (p.terminationStatus, text)
    }
}

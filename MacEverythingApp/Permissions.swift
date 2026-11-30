// MacEverythingApp — Permissions.swift
//
// Uygulamanın kullandığı tüm macOS izinleri tek yerde: durumu okur, izni doğru sistem çağrısıyla ister
// (macOS uygulamayı ilgili listeye ancak böyle ekler) ve ilgili Sistem Ayarları sayfasını açar.
// Tam Disk Erişimi'ne macOS hiçbir uygulamanın kendini eklemesine izin vermez; orada uygulama Finder'da
// seçili gösterilir, listeye sürüklemek yeter.

import AppKit
import Combine
import IOKit.hid
import ServiceManagement

enum AppPermission: String, CaseIterable, Identifiable {
    case accessibility, inputMonitoring, systemAudio, fullDisk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accessibility: return T("Erişilebilirlik", "Accessibility")
        case .inputMonitoring: return T("Giriş İzleme", "Input Monitoring")
        case .systemAudio: return T("Sistem Sesi Kaydı", "System Audio Recording")
        case .fullDisk: return T("Tam Disk Erişimi", "Full Disk Access")
        }
    }

    var purpose: String {
        switch self {
        case .accessibility: return T("Pencere yerleştirme, Finder kısayolları ve temizlik modu klavye kilidi.", "Window layouts, Finder shortcuts and the cleaning-mode keyboard lock.")
        case .inputMonitoring: return T("Finder kısayolları (Return, F2, Backspace, Ctrl+C/V/X/Z) ve temizlik modu.", "Finder shortcuts (Return, F2, Backspace, Ctrl+C/V/X/Z) and cleaning mode.")
        case .systemAudio: return T("Uygulama başına ses (bir uygulamayı susturma, sesini kısma). Ses kaydedilmez.", "Per-app volume (mute or lower an app). Nothing is recorded.")
        case .fullDisk: return T("Temizleyicinin Çöp Sepeti'ni ve korunan önbellek klasörlerini temizleyebilmesi.", "Lets the cleaner empty the Trash and clean protected cache folders.")
        }
    }

    var settingsURL: URL {
        let anchor: String
        switch self {
        case .accessibility: anchor = "Privacy_Accessibility"
        case .inputMonitoring: anchor = "Privacy_ListenEvent"
        case .systemAudio: anchor = "Privacy_ScreenCapture"   // "Yalnızca Sistem Sesi Kaydı" bu sayfada
        case .fullDisk: anchor = "Privacy_AllFiles"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }

    /// Sistem Sesi izninin son denemedeki sonucu. Uygulamanın imzası değiştiği için eski kayıt ("v1")
    /// geçersiz sayılır; yoksa izin yokken "Verildi" görünürdü.
    private static let audioKey = "permission.systemAudio.ok.v2"

    /// macOS uygulamanın kendini listeye eklemesine izin veriyor mu?
    var canSelfRegister: Bool { self != .fullDisk }

    enum Status { case granted, denied, unknown }

    var status: Status {
        switch self {
        case .accessibility:
            return AXIsProcessTrusted() ? .granted : .denied
        case .inputMonitoring:
            switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
            case kIOHIDAccessTypeGranted: return .granted
            case kIOHIDAccessTypeDenied: return .denied
            default: return .unknown
            }
        case .systemAudio:
            // macOS bu izin için önceden sorgulama sunmuyor; son denemenin sonucu saklanır.
            switch UserDefaults.standard.object(forKey: Self.audioKey) as? Bool {
            case true?: return .granted
            case false?: return .denied
            default: return .unknown
            }
        case .fullDisk:
            // Yalnızca Tam Disk Erişimi olan uygulamaların okuyabildiği bir sistem dosyası.
            let probe = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db")
            return FileManager.default.isReadableFile(atPath: probe.path) ? .granted : .denied
        }
    }

    /// İzni ister. Erişilebilirlik / Giriş İzleme / Sistem Sesi için bu çağrı uygulamayı listeye ekler
    /// (kapalı anahtarla) ve macOS'un izin penceresini açar.
    func request() {
        switch self {
        case .accessibility:
            WindowManager.ensureAccess(force: true)
        case .inputMonitoring:
            // IOHIDRequestAccess uygulamayı Giriş İzleme listesine güvenilir şekilde ekler; ek olarak gerçek
            // bir dinleyici birkaç saniye açık tutulur (bazı macOS sürümleri listeyi buna göre günceller).
            _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
            FinderKeyService.shared.requestListenEventPermission()
        case .systemAudio:
            if #available(macOS 14.4, *) {
                let ok = AudioMixerService.shared.requestSystemAudioPermission()
                UserDefaults.standard.set(ok, forKey: Self.audioKey)
            }
        case .fullDisk:
            // Korunan dosyayı okumayı denemek bazı sürümlerde uygulamayı listeye (kapalı) ekler.
            _ = status
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        }
        NSWorkspace.shared.open(settingsURL)
    }
}

/// Uygulamanın nereden çalıştığı. Xcode'dan başlatılan bir uygulama için macOS, Giriş İzleme ve
/// Sistem Sesi Kaydı gibi izinleri uygulama adına değil Xcode adına sorar; uygulama bu listelere hiç
/// girmez. Ayrıca Xcode'un derleme klasörü her derlemede değişebildiği için izinler ve otomatik başlatma
/// kalıcı olmaz. Çözüm: uygulamayı /Applications'a kurup oradan açmak.
enum AppLocation {
    static var bundleURL: URL { Bundle.main.bundleURL }

    static var launchedByXcode: Bool {
        let env = ProcessInfo.processInfo.environment
        return CommandLine.arguments.contains("-NSDocumentRevisionsDebugMode")
            || env["__XCODE_BUILT_PRODUCTS_DIR_PATHS"] != nil || env["XCODE_RUNNING_FOR_PREVIEWS"] != nil
    }

    static var inBuildFolder: Bool { bundleURL.path.contains("/DerivedData/") || bundleURL.path.contains("/Build/Products/") }

    static var inApplications: Bool {
        bundleURL.deletingLastPathComponent().path == "/Applications"
            || bundleURL.deletingLastPathComponent().path == NSHomeDirectory() + "/Applications"
    }

    /// İzinlerin uygulama adına doğru kaydedilmesi için bir şey yapılması gerekiyor mu?
    static var needsInstall: Bool { launchedByXcode || inBuildFolder || !inApplications }

    static let installedURL = URL(fileURLWithPath: "/Applications").appendingPathComponent(Bundle.main.bundleURL.lastPathComponent)

    /// Bu kopyayı /Applications'a kurar (eski kopya Çöp Sepeti'ne gider), oradan açar ve bu kopyayı kapatır.
    static func installAndRelaunch() -> String? {
        let fm = FileManager.default
        let dest = installedURL
        let tmp = dest.deletingLastPathComponent().appendingPathComponent(".\(dest.lastPathComponent).yeni-\(UUID().uuidString)")
        do {
            try fm.copyItem(at: bundleURL, to: tmp)
            if fm.fileExists(atPath: dest.path) {
                var trashed: NSURL?
                try fm.trashItem(at: dest, resultingItemURL: &trashed)
            }
            try fm.moveItem(at: tmp, to: dest)
        } catch {
            try? fm.removeItem(at: tmp)
            return T("Kurulamadı: \(error.localizedDescription)", "Could not install: \(error.localizedDescription)")
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: dest, configuration: cfg) { _, error in
            DispatchQueue.main.async {
                if error == nil { NSApp.terminate(nil) }
            }
        }
        return nil
    }
}

/// Oturum açılınca otomatik başlatma (Sistem Ayarları → Genel → Oturum Açma Öğeleri).
final class LoginItem: ObservableObject {
    static let shared = LoginItem()
    private static let autoKey = "loginItem.autoRegistered"
    private static let wantedKey = "loginItem.wanted"

    @Published private(set) var status: SMAppService.Status = SMAppService.mainApp.status

    var isEnabled: Bool { status == .enabled }
    var needsApproval: Bool { status == .requiresApproval }

    var statusText: String {
        switch status {
        case .enabled: return T("Açık: Mac açılınca uygulama kendiliğinden başlar", "On: the app starts automatically when you log in")
        case .requiresApproval: return T("Onay bekliyor: Oturum Açma Öğeleri'nde anahtarı açın", "Needs approval: turn it on in Login Items")
        case .notRegistered: return T("Kapalı", "Off")
        case .notFound: return T("Bulunamadı: uygulamayı /Applications'a taşıyıp yeniden açın", "Not found: move the app to /Applications and open it again")
        @unknown default: return T("Bilinmiyor", "Unknown")
        }
    }

    /// İlk açılışta bir kez kendini ekler; kullanıcı sonra kapatırsa bir daha zorlamaz.
    func registerOnFirstLaunch() {
        let d = UserDefaults.standard
        guard d.bool(forKey: Self.autoKey) else {
            d.set(true, forKey: Self.autoKey)
            set(true)
            return
        }
        // Uygulama başka bir konuma taşındıysa (ör. /Applications'a kuruldu) kaydı yeni konuma yenile.
        if d.bool(forKey: Self.wantedKey), SMAppService.mainApp.status != .enabled { set(true) } else { refresh() }
    }

    func set(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.wantedKey)
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Oturum açma öğesi ayarlanamadı: \(error.localizedDescription)")
        }
        refresh()
    }

    func refresh() { status = SMAppService.mainApp.status }

    func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}

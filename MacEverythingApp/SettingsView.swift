import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label(T("Genel", "General"), systemImage: "gearshape") }
            NotchSettings().tabItem { Label(T("Çentik", "Notch"), systemImage: "rectangle.topthird.inset.filled") }
            WindowSettings().tabItem { Label(T("Pencere", "Window"), systemImage: "macwindow") }
            FinderSettings().tabItem { Label("Finder", systemImage: "folder") }
            FanSettings().tabItem { Label("Fan", systemImage: "fan") }
        }
        .frame(width: 520, height: 520)
        .relocalizing()
    }
}

private func note(_ text: String) -> some View {
    Text(text).font(.footnote).foregroundStyle(.secondary)
}

struct GeneralSettings: View {
    @ObservedObject private var login = LoginItem.shared
    @AppStorage("menubar.batteryTime") private var menuBarBatteryTime = false
    @ObservedObject private var lang = Lang.shared

    var body: some View {
        Form {
            Section(T("Dil", "Language")) {
                Picker(T("Uygulama dili", "App language"), selection: $lang.choice) {
                    ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                }
                note(T("Sistem dili Türkçe ise Türkçe, değilse İngilizce kullanılır.", "Turkish if your system language is Turkish, otherwise English."))
            }
            Section(T("Başlangıç", "Startup")) {
                Toggle(T("Oturum açılınca başlat", "Launch at login"), isOn: Binding(get: { login.isEnabled }, set: { login.set($0) }))
                note(login.statusText)
                if login.needsApproval {
                    Button(T("Oturum Açma Öğeleri'ni aç", "Open Login Items")) { login.openSettings() }
                }
            }
            Section(T("Menü çubuğu", "Menu bar")) {
                Toggle(T("Pil süresini göster", "Show battery time"), isOn: $menuBarBatteryTime)
                note(T("Pildeyken kalan süre, şarj olurken dolmasına kalan süre görünür.", "Time left on battery, time to full while charging."))
            }
            Section(T("İzinler", "Permissions")) {
                Button(T("İzinleri göster ve düzenle…", "Show and edit permissions…")) { OnboardingWindow.shared.show() }
                note(T("Erişilebilirlik, Giriş İzleme, Sistem Sesi Kaydı ve Tam Disk Erişimi.", "Accessibility, Input Monitoring, System Audio Recording and Full Disk Access."))
            }
        }
        .formStyle(.grouped)
        .onAppear { login.refresh() }
    }
}

struct NotchSettings: View {
    @AppStorage(NotchPref.enabled) private var enabled = true
    @AppStorage(NotchPref.hover) private var hover = true
    @AppStorage(NotchPref.animations) private var animations = true
    @AppStorage(NotchPref.haptics) private var haptics = true

    var body: some View {
        Form {
            Section {
                Toggle(T("Çentik panelini etkinleştir", "Enable the notch panel"), isOn: $enabled)
                Group {
                    Toggle(T("İmleç üzerine gelince aç", "Open on hover"), isOn: $hover)
                    Toggle(T("Esnek yay animasyonu", "Springy animation"), isOn: $animations)
                    Toggle(T("Dokunsal geri bildirim", "Haptic feedback"), isOn: $haptics)
                }
                .disabled(!enabled)
            } footer: {
                note(T("Panel, çentiğe tıklayınca veya üzerine dosya sürükleyince de açılır.", "The panel also opens when you click the notch or drag a file onto it."))
            }
        }
        .formStyle(.grouped)
    }
}

struct WindowSettings: View {
    @ObservedObject private var shortcuts = WindowShortcuts.shared

    var body: some View {
        Form {
            Section {
                ForEach(WindowLayout.allCases) { layout in
                    HStack(alignment: .top) {
                        Label(layout.title, systemImage: layout.symbol)
                        Spacer()
                        ShortcutRecorder(layout: layout)
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    note(T("Son tetiklenme: ", "Last triggered: ") + shortcuts.lastEvent)
                    note(T("Cmd veya Ctrl içeren bir kombinasyon seçin. Ctrl+Opt+ok tuşları çakışmaz; Ctrl+ok macOS'un kendi kısayollarıyla çakışır.", "Choose a combination with Cmd or Ctrl. Ctrl+Opt+arrow keys are free; Ctrl+arrow clashes with macOS's own shortcuts."))
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct FinderSettings: View {
    @ObservedObject private var finder = FinderKeyService.shared
    @AppStorage(FinderPref.returnOpens) private var returnOpens = true
    @AppStorage(FinderPref.f2Rename) private var f2Rename = true
    @AppStorage(FinderPref.ctrlC) private var ctrlC = true
    @AppStorage(FinderPref.ctrlV) private var ctrlV = true
    @AppStorage(FinderPref.ctrlX) private var ctrlX = true
    @AppStorage(FinderPref.ctrlZ) private var ctrlZ = true
    @AppStorage(FinderPref.backspace) private var backspace = true

    var body: some View {
        Form {
            Section {
                Toggle(T("Finder kısayollarını etkinleştir", "Enable Finder shortcuts"), isOn: $finder.isEnabled)
                note(T("Durum: ", "Status: ") + finder.status)
            }
            Section(T("Kısayollar", "Shortcuts")) {
                Toggle(T("Return dosyayı veya klasörü açsın", "Return opens the file or folder"), isOn: $returnOpens)
                Toggle(T("F2 yeniden adlandırsın", "F2 renames"), isOn: $f2Rename)
                Toggle(T("Control+C kopyalasın", "Control+C copies"), isOn: $ctrlC)
                Toggle(T("Control+V yapıştırsın", "Control+V pastes"), isOn: $ctrlV)
                Toggle(T("Control+X kessin", "Control+X cuts"), isOn: $ctrlX)
                Toggle(T("Control+Z geri alsın", "Control+Z undoes"), isOn: $ctrlZ)
                Toggle(T("Backspace seçimi Çöp Sepeti'ne taşısın", "Backspace moves the selection to the Trash"), isOn: $backspace)
            }
            .disabled(!finder.isEnabled)
        }
        .formStyle(.grouped)
    }
}

struct FanSettings: View {
    @ObservedObject private var fan = FanService.shared

    var body: some View {
        Form {
            Section {
                LabeledContent(T("Parolasız fan kontrolü", "Password-free fan control"), value: fan.helperReady ? T("Kurulu", "Installed") : T("Kurulu değil", "Not installed"))
                HStack {
                    Button(fan.helperReady ? T("Yeniden kur", "Reinstall") : T("Yardımcıyı kur (bir kez parola)", "Install helper (password once)")) { fan.installHelper() }
                    if fan.helperReady { Button(T("Kaldır", "Remove")) { fan.removeHelper() } }
                    if fan.busy { ProgressView().controlSize(.small) }
                }
                .disabled(fan.busy)
                if let m = fan.helperMessage { Text(m).font(.footnote).foregroundStyle(.red) }
            } footer: {
                note(T("Yardımcı kurulmazsa fan modunu her değiştirdiğinizde yönetici parolası sorulur. Kurulum, uygulamanın bir kopyasını /usr/local/libexec altına koyar ve yalnızca fan Otomatik ve Tam güç komutları için parolasız izin tanımlar. Uygulamayı güncelleyince yeniden kurun.", "Without the helper, macOS asks for an administrator password each time you change the fan mode. Setup puts a copy of the app in /usr/local/libexec and allows only the fan Auto and Full speed commands without a password. Reinstall it after updating the app."))
            }
        }
        .formStyle(.grouped)
    }
}

final class SettingsWindow {
    static let shared = SettingsWindow()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        window?.title = T("MacEverythingApp Ayarları", "MacEverythingApp Settings")
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

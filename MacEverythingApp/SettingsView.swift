import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("Genel", systemImage: "gearshape") }
            NotchSettings().tabItem { Label("Çentik", systemImage: "rectangle.topthird.inset.filled") }
            WindowSettings().tabItem { Label("Pencere", systemImage: "macwindow") }
            FinderSettings().tabItem { Label("Finder", systemImage: "folder") }
            FanSettings().tabItem { Label("Fan", systemImage: "fan") }
        }
        .frame(width: 520, height: 470)
    }
}

private func note(_ text: String) -> some View {
    Text(text).font(.footnote).foregroundStyle(.secondary)
}

struct GeneralSettings: View {
    @ObservedObject private var login = LoginItem.shared
    @AppStorage("menubar.batteryTime") private var menuBarBatteryTime = false

    var body: some View {
        Form {
            Section("Başlangıç") {
                Toggle("Oturum açılınca başlat", isOn: Binding(get: { login.isEnabled }, set: { login.set($0) }))
                note(login.statusText)
                if login.needsApproval {
                    Button("Oturum Açma Öğeleri'ni aç") { login.openSettings() }
                }
            }
            Section("Menü çubuğu") {
                Toggle("Pil süresini göster", isOn: $menuBarBatteryTime)
                note("Pildeyken kalan süre, şarj olurken dolmasına kalan süre görünür.")
            }
            Section("İzinler") {
                Button("İzinleri göster ve düzenle…") { OnboardingWindow.shared.show() }
                note("Erişilebilirlik, Giriş İzleme, Sistem Sesi Kaydı ve Tam Disk Erişimi.")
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
                Toggle("Çentik panelini etkinleştir", isOn: $enabled)
                Group {
                    Toggle("İmleç üzerine gelince aç", isOn: $hover)
                    Toggle("Esnek yay animasyonu", isOn: $animations)
                    Toggle("Dokunsal geri bildirim", isOn: $haptics)
                }
                .disabled(!enabled)
            } footer: {
                note("Panel, çentiğe tıklayınca veya üzerine dosya sürükleyince de açılır.")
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
                    note("Son tetiklenme: \(shortcuts.lastEvent)")
                    note("Cmd veya Ctrl içeren bir kombinasyon seçin. Ctrl+Opt+ok tuşları çakışmaz; Ctrl+ok macOS'un kendi kısayollarıyla çakışır.")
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
                Toggle("Finder kısayollarını etkinleştir", isOn: $finder.isEnabled)
                note("Durum: \(finder.status)")
            }
            Section("Kısayollar") {
                Toggle("Return dosyayı veya klasörü açsın", isOn: $returnOpens)
                Toggle("F2 yeniden adlandırsın", isOn: $f2Rename)
                Toggle("Control+C kopyalasın", isOn: $ctrlC)
                Toggle("Control+V yapıştırsın", isOn: $ctrlV)
                Toggle("Control+X kessin", isOn: $ctrlX)
                Toggle("Control+Z geri alsın", isOn: $ctrlZ)
                Toggle("Backspace seçimi Çöp Sepeti'ne taşısın", isOn: $backspace)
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
                LabeledContent("Parolasız fan kontrolü", value: fan.helperReady ? "Kurulu" : "Kurulu değil")
                HStack {
                    Button(fan.helperReady ? "Yeniden kur" : "Yardımcıyı kur (bir kez parola)") { fan.installHelper() }
                    if fan.helperReady { Button("Kaldır") { fan.removeHelper() } }
                    if fan.busy { ProgressView().controlSize(.small) }
                }
                .disabled(fan.busy)
                if let m = fan.helperMessage { Text(m).font(.footnote).foregroundStyle(.red) }
            } footer: {
                note("Yardımcı kurulmazsa fan modunu her değiştirdiğinizde yönetici parolası sorulur. Kurulum, uygulamanın bir kopyasını /usr/local/libexec altına koyar ve yalnızca fan Otomatik ve Tam güç komutları için parolasız izin tanımlar. Uygulamayı güncelleyince yeniden kurun.")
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
            w.title = "MacEverythingApp Ayarları"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

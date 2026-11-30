import AppKit
import Combine
import SwiftUI

final class OnboardingWindow {
    static let shared = OnboardingWindow()
    private var window: NSWindow?

    private var hasCompleted: Bool {
        UserDefaults.standard.bool(forKey: "onboarding.completed")
    }

    func showIfNeeded() {
        guard !hasCompleted else { return }
        show()
    }

    func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: OnboardingView().relocalizing()))
            w.styleMask = [.titled, .closable, .resizable]
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 520, height: 560)
            w.center()
            window = w
        }
        window?.title = T("MacEverythingApp İzinleri", "MacEverythingApp Permissions")
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func markCompleted() {
        UserDefaults.standard.set(true, forKey: "onboarding.completed")
    }

    func close() {
        window?.performClose(nil)
    }
}

struct OnboardingView: View {
    @State private var statuses: [AppPermission: AppPermission.Status] = [:]
    @ObservedObject private var login = LoginItem.shared
    @State private var installError: String?
    @ObservedObject private var fan = FanService.shared
    private let pollTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private func refresh() {
        for p in AppPermission.allCases { statuses[p] = p.status }
        login.refresh()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(T("İzinler", "Permissions"))
                    .font(.title2.bold())
                Text(T("Hepsi isteğe bağlı; vermediğiniz iznin özelliği çalışmaz, gerisi çalışır.", "All optional: a feature whose permission you skip won't work, everything else will."))
                    .font(.callout)
                    .foregroundStyle(.secondary)

                if AppLocation.needsInstall {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(AppLocation.launchedByXcode ? T("Uygulama Xcode'dan çalışıyor", "The app is running from Xcode") : T("Uygulama geçici bir klasörden çalışıyor", "The app is running from a temporary folder"),
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.headline)
                            .foregroundStyle(.orange)
                        Text(T("Bu durumda macOS, Giriş İzleme ve Sistem Sesi Kaydı izinlerini uygulama yerine Xcode adına soruyor; uygulama bu listelere hiç eklenmiyor. Otomatik başlatma da kalıcı olmuyor. Uygulamayı Uygulamalar klasörüne kurup oradan açın, sonra izinleri buradan verin.", "In this case macOS asks for Input Monitoring and System Audio Recording on behalf of Xcode instead of the app, so the app never appears in those lists, and launch at login does not stick. Install the app to the Applications folder, open it from there, then grant permissions here."))
                            .font(.footnote)
                        HStack {
                            Button(T("Uygulamalar klasörüne kur ve oradan aç", "Install to Applications and open from there")) {
                                installError = AppLocation.installAndRelaunch()
                            }
                            .buttonStyle(.borderedProminent)
                            if let e = installError { Text(e).font(.footnote).foregroundStyle(.red) }
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.14)))
                }

                ForEach(AppPermission.allCases) { perm in
                    let st = statuses[perm] ?? .unknown
                    permissionRow(
                        title: perm.title,
                        detail: perm.purpose,
                        statusOK: st == .unknown ? nil : st == .granted,
                        statusText: st == .granted ? T("Verildi", "Granted") : (st == .denied ? T("Verilmedi", "Not granted") : T("Elle kontrol edin", "Check manually"))
                    ) {
                        // Verilmiş izinde yapılacak bir şey yok; satır yalnızca durumu gösterir.
                        if st != .granted {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Button(perm.canSelfRegister ? T("İzin ver", "Grant") : T("Ayarları aç ve uygulamayı göster", "Open Settings and reveal the app")) { perm.request() }
                                if perm.canSelfRegister { Button(T("Ayarlar sayfası", "Settings page")) { NSWorkspace.shared.open(perm.settingsURL) } }
                            }
                            Text(perm.canSelfRegister
                                 ? T("Uygulama listeye kendini ekler; açılan sayfada yanındaki anahtarı açın.", "The app adds itself to the list; turn on its switch on the page that opens.")
                                 : T("macOS bu listeye uygulamaların kendini eklemesine izin vermiyor: Finder'da seçili duran MacEverythingApp'i listeye sürükleyip anahtarı açın.", "macOS doesn't let apps add themselves to this list: drag MacEverythingApp (selected in Finder) into the list and turn on its switch."))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        }
                    }
                }

                permissionRow(
                    title: T("Fan kontrolü (isteğe bağlı)", "Fan control (optional)"),
                    detail: T("Otomatik/Tam güç düğmelerini parolasız kullanmak için bir kerelik kurulum.", "One-time setup to switch between Auto and Full speed without a password."),
                    statusOK: fan.helperReady,
                    statusText: fan.helperReady ? T("Kurulu", "Installed") : T("Kurulu değil", "Not installed")
                ) {
                    VStack(alignment: .leading, spacing: 6) {
                        Button(fan.helperReady ? T("Yeniden kur", "Reinstall") : T("Yardımcıyı kur", "Install helper")) { fan.installHelper() }
                            .disabled(fan.busy)
                        if let m = fan.helperMessage {
                            Text(m).font(.footnote).foregroundStyle(.red)
                        }
                    }
                }

                permissionRow(
                    title: T("Oturum açılınca başlat", "Launch at login"),
                    detail: T("Mac açıldığında uygulama menü çubuğunda kendiliğinden başlar.", "The app starts in the menu bar when you log in."),
                    statusOK: login.isEnabled,
                    statusText: login.isEnabled ? T("Açık", "On") : T("Kapalı", "Off")
                ) {
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(T("Oturum açılınca başlat", "Launch at login"), isOn: Binding(get: { login.isEnabled }, set: { login.set($0) }))
                        Text(login.statusText).font(.footnote).foregroundStyle(.secondary)
                        if login.needsApproval {
                            Button(T("Oturum Açma Öğeleri'ni aç", "Open Login Items")) { login.openSettings() }
                        }
                    }
                }

                Text(T("İzinler uygulamanın konumuna ve imzasına bağlıdır: uygulamayı taşır, yeniden adlandırır ya da yeni bir sürüm kurarsanız macOS izinleri yeniden isteyebilir.", "Permissions are tied to the app's location and signature: if you move or rename the app, or install a differently signed build, macOS may ask again."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                HStack {
                    Spacer()
                    Button(T("Bitti", "Done")) {
                        OnboardingWindow.shared.markCompleted()
                        OnboardingWindow.shared.close()
                    }
                    .keyboardShortcut(.defaultAction)
                }
                .padding(.top, 8)
            }
            .padding(24)
        }
        .frame(width: 520, height: 640)
        .onAppear(perform: refresh)
        .onReceive(pollTimer) { _ in refresh() }
    }

    @ViewBuilder
    private func permissionRow<Content: View>(
        title: String, detail: String, statusOK: Bool?, statusText: String,
        @ViewBuilder actions: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                HStack(spacing: 4) {
                    if let ok = statusOK {
                        Image(systemName: ok ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(ok ? .green : .secondary)
                    }
                    Text(statusText).font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(detail).font(.caption).foregroundStyle(.secondary)
            actions()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
    }
}

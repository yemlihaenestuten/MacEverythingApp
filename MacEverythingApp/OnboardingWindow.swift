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
            let w = NSWindow(contentViewController: NSHostingController(rootView: OnboardingView()))
            w.title = "MacEverythingApp İzinleri"
            w.styleMask = [.titled, .closable, .resizable]
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 520, height: 560)
            w.center()
            window = w
        }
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
                Text("İzinler")
                    .font(.title2.bold())
                Text("Hepsi isteğe bağlı; vermediğiniz iznin özelliği çalışmaz, gerisi çalışır.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                if AppLocation.needsInstall {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(AppLocation.launchedByXcode ? "Uygulama Xcode'dan çalışıyor" : "Uygulama geçici bir klasörden çalışıyor",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.headline)
                            .foregroundStyle(.orange)
                        Text("Bu durumda macOS, Giriş İzleme ve Sistem Sesi Kaydı izinlerini uygulama yerine Xcode adına soruyor; uygulama bu listelere hiç eklenmiyor. Otomatik başlatma da kalıcı olmuyor. Uygulamayı Uygulamalar klasörüne kurup oradan açın, sonra izinleri buradan verin.")
                            .font(.footnote)
                        HStack {
                            Button("Uygulamalar klasörüne kur ve oradan aç") {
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
                        statusText: st == .granted ? "Verildi" : (st == .denied ? "Verilmedi" : "Elle kontrol edin")
                    ) {
                        // Verilmiş izinde yapılacak bir şey yok; satır yalnızca durumu gösterir.
                        if st != .granted {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Button(perm.canSelfRegister ? "İzin ver" : "Ayarları aç ve uygulamayı göster") { perm.request() }
                                if perm.canSelfRegister { Button("Ayarlar sayfası") { NSWorkspace.shared.open(perm.settingsURL) } }
                            }
                            Text(perm.canSelfRegister
                                 ? "Uygulama listeye kendini ekler; açılan sayfada yanındaki anahtarı açın."
                                 : "macOS bu listeye uygulamaların kendini eklemesine izin vermiyor: Finder'da seçili duran MacEverythingApp'i listeye sürükleyip anahtarı açın.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        }
                    }
                }

                permissionRow(
                    title: "Fan kontrolü (isteğe bağlı)",
                    detail: "Otomatik/Tam güç düğmelerini parolasız kullanmak için bir kerelik kurulum.",
                    statusOK: fan.helperReady,
                    statusText: fan.helperReady ? "Kurulu" : "Kurulu değil"
                ) {
                    VStack(alignment: .leading, spacing: 6) {
                        Button(fan.helperReady ? "Yeniden kur" : "Yardımcıyı kur") { fan.installHelper() }
                            .disabled(fan.busy)
                        if let m = fan.helperMessage {
                            Text(m).font(.footnote).foregroundStyle(.red)
                        }
                    }
                }

                permissionRow(
                    title: "Oturum açılınca başlat",
                    detail: "Mac açıldığında uygulama menü çubuğunda kendiliğinden başlar.",
                    statusOK: login.isEnabled,
                    statusText: login.isEnabled ? "Açık" : "Kapalı"
                ) {
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle("Oturum açılınca başlat", isOn: Binding(get: { login.isEnabled }, set: { login.set($0) }))
                        Text(login.statusText).font(.footnote).foregroundStyle(.secondary)
                        if login.needsApproval {
                            Button("Oturum Açma Öğeleri'ni aç") { login.openSettings() }
                        }
                    }
                }

                Text("İzinler uygulamanın konumuna ve imzasına bağlıdır: uygulamayı taşır, yeniden adlandırır ya da yeni bir sürüm kurarsanız macOS izinleri yeniden isteyebilir.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                HStack {
                    Spacer()
                    Button("Bitti") {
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

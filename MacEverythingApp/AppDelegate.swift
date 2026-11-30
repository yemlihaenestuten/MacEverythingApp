import AppKit
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var bag = Set<AnyCancellable>()
    private var shownLines: [String] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        FinderPref.registerDefaults()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let b = statusItem.button {
            b.title = ""
            b.imagePosition = .imageOnly
            b.image = MenuBarRenderer.image(lines: ["CPU –", "RAM –"])
            b.target = self
            b.action = #selector(toggle)
        }

        popover.behavior = .transient
        let menu = NSHostingController(
            rootView: MenuView()
                .environmentObject(AwakeService.shared)
                .environmentObject(SystemMonitor.shared)
                .environmentObject(ClipboardService.shared)
                .environmentObject(FinderKeyService.shared)
                .environmentObject(BatteryService.shared)
                .environmentObject(FanService.shared)
                .environmentObject(TemperatureService.shared)
                .environmentObject(DiskService.shared)
                .environmentObject(NetworkService.shared)
                .relocalizing()
        )
        // Menü içeriği kadar yer kaplasın ("Özel" alanı açılınca kendiliğinden büyür).
        menu.sizingOptions = [.preferredContentSize]
        popover.contentViewController = menu

        SystemMonitor.shared.$title
            .combineLatest(BatteryService.shared.$info)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, info in
                let m = SystemMonitor.shared
                let ramPct = m.ramTotal > 0 ? m.ramUsed / m.ramTotal * 100 : 0

                var l1 = "CPU \(Int(m.cpu.rounded()))%"
                if let t = TemperatureService.shared.temp { l1 += "  \(Int(t.rounded()))°C" }

                var l2 = "RAM \(Int(ramPct.rounded()))%"
                if UserDefaults.standard.bool(forKey: "menubar.batteryTime"), let info {
                    // Şarj olurken kalan süre yerine dolmasına kalan süre.
                    if let mins = info.minutes {
                        l2 += String(format: info.isCharging ? T("  Dolma %d:%02d", "  Full %d:%02d") : T("  Pil %d:%02d", "  Batt %d:%02d"), mins / 60, mins % 60)
                    } else if info.onAC && !info.isCharging {
                        l2 += T("  Pil dolu", "  Batt full")
                    } else {
                        // macOS süreyi hesaplarken (fişe takınca/çekince ilk dakika) yer tutucu göster.
                        l2 += info.isCharging ? T("  Dolma --:--", "  Full --:--") : T("  Pil --:--", "  Batt --:--")
                    }
                }

                var lines = [l1, l2]
                let freeGB = DiskService.shared.totalGB - DiskService.shared.usedGB
                if let secs = ScreenTimeService.shared.elapsedSeconds {
                    lines.append(T("Açık \(ScreenTimeService.format(secs))  Boş \(Int(freeGB))GB", "On \(ScreenTimeService.format(secs))  Free \(Int(freeGB))GB"))
                } else if let info {
                    // Fişteyken "şarjdan çekileli ekran açık" süresi yok; yerine şarj yüzdesi.
                    lines.append(T("Şarj %\(info.percent)  Boş \(Int(freeGB))GB", "Charge \(info.percent)%  Free \(Int(freeGB))GB"))
                }
                // Değerler değişmediyse görüntüyü yeniden üretme.
                guard let self, lines != self.shownLines else { return }
                self.shownLines = lines
                self.statusItem.button?.image = MenuBarRenderer.image(lines: lines)
            }
            .store(in: &bag)

        TemperatureService.shared.start()
        SystemMonitor.shared.start()
        DiskService.shared.start()
        NetworkService.shared.start()
        ScreenTimeService.shared.start()

        FocusTracker.shared.start()
        ClipboardService.shared.onBeforePaste = { [weak self] in
            self?.popover.performClose(nil)
        }
        ClipboardService.shared.start()

        FinderKeyService.shared.start()
        WindowShortcuts.shared.start()
        FanService.shared.start()
        ShelfController.shared.start()

        LoginItem.shared.registerOnFirstLaunch()
        // Geçici klasörden/Xcode'dan çalışıyorsa izinler doğru kaydedilemez: izin ekranını uyarıyla göster.
        if AppLocation.needsInstall { OnboardingWindow.shared.show() } else { OnboardingWindow.shared.showIfNeeded() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        AudioMixerService.shared.stopAll()
    }

    @objc private func toggle() {
        guard let b = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            MixerAnchor.window = popover.contentViewController?.view.window
        }
    }
}

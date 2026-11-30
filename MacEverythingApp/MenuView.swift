import SwiftUI

struct MenuView: View {
    @EnvironmentObject var awake: AwakeService
    @EnvironmentObject var mon: SystemMonitor
    @EnvironmentObject var clip: ClipboardService
    @EnvironmentObject var finder: FinderKeyService
    @EnvironmentObject var battery: BatteryService
    @EnvironmentObject var fan: FanService
    @EnvironmentObject var temps: TemperatureService
    @EnvironmentObject var disk: DiskService
    @EnvironmentObject var net: NetworkService
    @ObservedObject private var cleaning = CleaningLock.shared
    @ObservedObject private var screenOff = ScreenOffTimer.shared
    @State private var awakeHours = ""
    @State private var showAwakeCustom = false
    @State private var screenOffHours = ""
    @State private var showScreenOffCustom = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            statsSection
            Divider()
            fanSection
            Divider()
            awakeSection
            Divider()
            screenOffSection
            Divider()
            windowSection
            Divider()
            cleaningSection
            Divider()
            finderSection
            Divider()
            clipboardSection
            Divider()
            footer
        }
        .controlSize(.small)
        .padding(14)
        .frame(width: 320)
    }

    // MARK: - Yardımcılar

    /// Bölüm başlığı: solda ad, sağda durum ya da düğmeler.
    private func header<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.subheadline.bold()).fixedSize()
            Spacer(minLength: 4)
            trailing()
        }
    }

    private func status(_ text: String) -> some View {
        Text(text).font(.caption2).monospacedDigit().foregroundStyle(.secondary)
    }

    private func clock(_ seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// "1,5" ya da "1.5" gibi saat girişini okur; sınır dışıysa nil.
    private func hours(_ text: String, max: Double) -> Double? {
        let s = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let h = Double(s), h > 0, h <= max else { return nil }
        return h
    }

    private func countdown(to date: Date) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            status(clock(max(0, Int(date.timeIntervalSince(ctx.date).rounded(.up)))))
        }
    }

    /// Saat girilen küçük satır ("Özel" seçilince açılır).
    private func hoursField(_ text: Binding<String>, max: Double, start: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 6) {
            TextField(T("saat (ör. 1,5)", "hours (e.g. 1.5)"), text: text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 110)
                .onSubmit { if let h = hours(text.wrappedValue, max: max) { start(h) } }
            Button(T("Başlat", "Start")) { if let h = hours(text.wrappedValue, max: max) { start(h) } }
                .disabled(hours(text.wrappedValue, max: max) == nil)
        }
    }

    private func meter(_ label: String, value: Double, total: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).monospacedDigit()
            ProgressView(value: min(max(value, 0), max(total, 1)), total: max(total, 1)).frame(height: 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Menüyü kapatıp bir işlem yapar (pencere açan ya da ekranı kaplayan işlemler için).
    private func closeMenu() { ClipboardService.shared.onBeforePaste?() }

    // MARK: - Sistem özeti

    @ViewBuilder private var statsSection: some View {
        let gb = 1_073_741_824.0
        HStack(spacing: 12) {
            meter(T("CPU %\(Int(mon.cpu.rounded()))", "CPU \(Int(mon.cpu.rounded()))%"), value: mon.cpu, total: 100)
            meter(String(format: "RAM %.1f/%.0f GB", mon.ramUsed / gb, mon.ramTotal / gb), value: mon.ramUsed, total: mon.ramTotal)
        }
        HStack(spacing: 12) {
            meter(String(format: "Disk %.0f/%.0f GB", disk.usedGB, disk.totalGB), value: disk.usedGB, total: disk.totalGB)
            if let b = battery.info {
                meter(T("Pil %\(b.percent)", "Battery \(b.percent)%") + " · \(b.stateText)", value: Double(b.percent), total: 100)
            }
        }
        VStack(alignment: .leading, spacing: 2) {
            status(networkLine)
            if let line = batteryLine { status(line) }
            if let b = battery.info, !b.onAC {
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    if let s = ScreenTimeService.shared.elapsedSeconds {
                        status(T("Şarjdan çekileli ekran açık: ", "Screen on since unplugged: ") + ScreenTimeService.format(s))
                    }
                }
            }
        }
    }

    private var networkLine: String {
        var parts = ["↓ \(NetworkService.format(net.down))", "↑ \(NetworkService.format(net.up))"]
        if let t = temps.temp { parts.append("\(Int(t.rounded()))°C") }
        return parts.joined(separator: " · ")
    }

    private var batteryLine: String? {
        guard let b = battery.info else { return nil }
        let parts = [b.timeText, b.powerText, b.healthPercent.map { T("Sağlık %\($0)", "Health \($0)%") }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: - Fan

    @ViewBuilder private var fanSection: some View {
        switch fan.state {
        case .unknown:
            header("Fan") { status("…") }
        case .noFans:
            header("Fan") { status(T("Bu Mac'te fan yok", "This Mac has no fan")) }
        case .smcError(let e):
            header("Fan") { Button(T("Tanı kopyala", "Copy diagnostics")) { fan.copyDiagnostics() } }
            status(e)
        case .fans:
            let forced = fan.fans.contains { $0.forced }
            header("Fan") {
                status(fan.fans.map { "\(Int($0.rpm))" }.joined(separator: " / ") + " " + T("dev/dk", "rpm"))
                if fan.busy { ProgressView().controlSize(.mini) }
                Picker(T("Fan modu", "Fan mode"), selection: Binding(
                    get: { forced ? FanCommand.full : .auto },
                    set: { fan.apply($0) }
                )) {
                    Text(T("Otomatik", "Auto")).tag(FanCommand.auto)
                    Text(T("Tam güç", "Full speed")).tag(FanCommand.full)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .disabled(fan.busy)
            }
            if let m = fan.message { Text(m).font(.caption2).foregroundStyle(.red) }
        }
    }

    // MARK: - Uyanık tutma

    @ViewBuilder private var awakeSection: some View {
        header(T("Uyanık tut", "Keep awake")) {
            if !awake.isActive { status(T("Kapalı", "Off")) }
            else if let end = awake.endDate { countdown(to: end) }
            else { status(T("Süresiz", "Indefinitely")) }
        }
        HStack(spacing: 5) {
            Button(T("30 dk", "30 min")) { awake.start(duration: 1800) }
            Button(T("1 sa", "1 h")) { awake.start(duration: 3600) }
            Button(T("2 sa", "2 h")) { awake.start(duration: 7200) }
            Button(T("Süresiz", "Indefinitely")) { awake.start(duration: nil) }
            Button(T("Özel…", "Custom…")) { showAwakeCustom.toggle() }
            if awake.isActive {
                Spacer(minLength: 0)
                Button(T("Kapat", "Turn off")) { awake.stop() }
            }
        }
        if showAwakeCustom {
            hoursField($awakeHours, max: 72) { h in
                awake.start(duration: h * 3600)
                showAwakeCustom = false
                awakeHours = ""
            }
        }
    }

    // MARK: - Ekranı kapat

    @ViewBuilder private var screenOffSection: some View {
        header(T("Ekranı kapat", "Display off")) {
            if screenOff.isScheduled, let d = screenOff.fireDate { countdown(to: d) }
            Button(T("Şimdi", "Now")) { screenOff.fireNow() }
            Button(T("Zamanla…", "Schedule…")) { showScreenOffCustom.toggle() }
            if screenOff.isScheduled { Button(T("Vazgeç", "Cancel")) { screenOff.cancel() } }
        }
        if showScreenOffCustom {
            hoursField($screenOffHours, max: 24) { h in
                screenOff.schedule(hours: h)
                showScreenOffCustom = false
                screenOffHours = ""
            }
        }
        if let m = screenOff.message { Text(m).font(.caption2).foregroundStyle(.red) }
    }

    // MARK: - Pencere

    @ViewBuilder private var windowSection: some View {
        header(T("Pencere", "Window")) { status(T("öndeki pencereyi yerleştirir", "arranges the front window")) }
        HStack(spacing: 5) {
            ForEach(WindowLayout.allCases) { layout in
                Button { WindowManager.apply(layout) } label: {
                    Image(systemName: layout.symbol).frame(maxWidth: .infinity)
                }
                .help(layout.title)
                .accessibilityLabel(layout.title)
            }
        }
    }

    // MARK: - Temizlik modu

    @ViewBuilder private var cleaningSection: some View {
        header(T("Temizlik modu", "Cleaning mode")) {
            ForEach([30, 60, 120], id: \.self) { seconds in
                Button(seconds < 60 ? T("\(seconds) sn", "\(seconds) s") : T("\(seconds / 60) dk", "\(seconds / 60) min")) {
                    closeMenu()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { CleaningLock.shared.lock(seconds: seconds) }
                }
            }
        }
        .help(T("Klavyeyi ve trackpad'i silmek için seçilen süre boyunca kilitler", "Locks the keyboard and trackpad for the chosen time so you can wipe them"))
        if let m = cleaning.message { Text(m).font(.caption2).foregroundStyle(.red) }
    }

    // MARK: - Finder kısayolları

    @ViewBuilder private var finderSection: some View {
        header(T("Finder kısayolları", "Finder shortcuts")) {
            // Açıkken yalnızca sorun varsa durum yaz ("izin bekleniyor" gibi).
            if finder.isEnabled && !finder.isRunning {
                Text(finder.status).font(.caption2).foregroundStyle(.orange).lineLimit(2)
            }
            Toggle(T("Finder kısayolları", "Finder shortcuts"), isOn: $finder.isEnabled)
                .toggleStyle(.switch)
                .labelsHidden()
        }
    }

    // MARK: - Pano geçmişi

    private func icon(_ k: ClipItem.Kind) -> String {
        switch k {
        case .text: return "text.alignleft"
        case .link: return "link"
        case .file: return "doc"
        case .image: return "photo"
        }
    }

    @ViewBuilder private var clipboardSection: some View {
        header(T("Pano geçmişi", "Clipboard history")) {
            if !clip.items.isEmpty { Button(T("Temizle", "Clear")) { clip.clear() } }
        }
        if clip.items.isEmpty {
            status(T("Henüz bir şey kopyalanmadı", "Nothing copied yet"))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(clip.items.prefix(20)) { item in clipRow(item) }
                }
            }
            .frame(maxHeight: 176)
        }
    }

    /// Tıklayınca yalnızca panoya kopyalar; yapıştırmayı kullanıcı ⌘V ile yapar.
    private func clipRow(_ item: ClipItem) -> some View {
        Button {
            clip.copy(item)
            closeMenu()
        } label: {
            HStack(spacing: 6) {
                if item.kind == .image, let t = ClipImageStore.thumbnail(named: item.text, maxSide: 56) {
                    Image(nsImage: t).resizable().scaledToFit()
                        .frame(width: 28, height: 20)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                    Text(T("Görsel", "Image")).foregroundStyle(.secondary)
                } else {
                    Image(systemName: icon(item.kind)).frame(width: 28).foregroundStyle(.secondary)
                    Text(item.kind == .file ? fileNames(item.text) : item.text.replacingOccurrences(of: "\n", with: " "))
                        .lineLimit(1).truncationMode(item.kind == .text ? .tail : .middle)
                }
                Spacer(minLength: 0)
            }
            .font(.callout)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(T("Panoya kopyala", "Copy to clipboard"))
    }

    private func fileNames(_ paths: String) -> String {
        let names = paths.split(separator: "\n").map { URL(fileURLWithPath: String($0)).lastPathComponent }
        return names.count > 1 ? "\(names[0]) +\(names.count - 1)" : (names.first ?? paths)
    }

    // MARK: - Alt satır

    @ViewBuilder private var footer: some View {
        HStack(spacing: 6) {
            Button { SoundMixerController.shared.toggle(relativeTo: MixerAnchor.window) } label: {
                Label(T("Ses", "Sound"), systemImage: "speaker.wave.2")
            }
            Button { closeMenu(); CleanerWindow.shared.show() } label: {
                Label(T("Temizleyici", "Cleaner"), systemImage: "sparkles")
            }
            Spacer(minLength: 0)
            Button { closeMenu(); SettingsWindow.shared.show() } label: {
                Label(T("Ayarlar", "Settings"), systemImage: "gearshape")
            }
            Button { NSApp.terminate(nil) } label: {
                Image(systemName: "power")
            }
            .help(T("MacEverythingApp'ten çık", "Quit MacEverythingApp"))
        }
    }
}

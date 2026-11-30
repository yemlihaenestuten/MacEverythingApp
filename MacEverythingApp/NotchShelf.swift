import AppKit
import SwiftUI
import Combine
import UniformTypeIdentifiers

enum NotchPref {
    static let enabled = "notch.enabled"
    static let hover = "notch.hover"
    static let animations = "notch.animations"
    static let haptics = "notch.haptics"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [enabled: true, hover: true, animations: true, haptics: true])
    }
}

final class ShelfModel: ObservableObject {
    static let shared = ShelfModel()
    private static let storeKey = "shelf.items"

    /// Raftaki dosyalar. Uygulama yeniden başlayınca da kalır (yalnızca yollar saklanır).
    @Published var items: [URL] = [] {
        didSet { UserDefaults.standard.set(items.map(\.path), forKey: Self.storeKey) }
    }
    @Published var isTargeted = false
    @Published var expanded = false
    @Published var notchSize = CGSize(width: 190, height: 32)
    /// Panel penceresi ekranda mı? İçerik yalnızca o zaman oluşturulur; kapalıyken sistem değerleri
    /// değiştikçe (2 saniyede bir) görünmeyen paneli yeniden çizmek boşa iş.
    @Published var mounted = false

    init() {
        let saved = UserDefaults.standard.stringArray(forKey: Self.storeKey) ?? []
        items = saved.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func add(_ urls: [URL]) {
        // Aynı dosya farklı yazımlarla (sondaki "/" gibi) iki kez eklenmesin.
        for u in urls.map(\.standardizedFileURL) where u.isFileURL && !items.contains(u) { items.append(u) }
    }
    func remove(_ u: URL) { items.removeAll { $0 == u } }
    func clear() { items = [] }

    /// Silinmiş ya da başka yere taşınmış dosyaları raftan düşürür.
    func prune() {
        let alive = items.filter { FileManager.default.fileExists(atPath: $0.path) }
        if alive.count != items.count { items = alive }
    }
}

final class NotchPanel: NSPanel {
    init() {
        super.init(contentRect: .zero,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class ShelfController {
    static let shared = ShelfController()
    static let panelSize = CGSize(width: 680, height: 358)

    private struct Geometry { let screen: NSScreen; let notch: CGRect }

    private let panel = NotchPanel()
    private var timer: Timer?
    private var windowShown = false
    private var hoverSince: Date?
    private var leftSince: Date?
    private var wasPressed = false
    private var dragCountAtPress = 0
    private var hideWork: DispatchWorkItem?
    private var cachedGeometry: Geometry?

    func start() {
        NotchPref.registerDefaults()

        BatteryService.shared.start()

        let host = NSHostingView(
            rootView: NotchShelfView()
                .relocalizing()
                .environmentObject(ShelfModel.shared)
                .environmentObject(BatteryService.shared)
                .environmentObject(ClipboardService.shared)
                .environmentObject(AwakeService.shared)
                .environmentObject(TemperatureService.shared)
                .environmentObject(FanService.shared)
                .environmentObject(SystemMonitor.shared)
                .environmentObject(DiskService.shared)
                .environmentObject(NetworkService.shared))
        host.sizingOptions = []
        panel.contentView = host

        // Ekran düzeni değişince (harici ekran, çözünürlük) çentik konumu yeniden hesaplanır.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.cachedGeometry = nil }

        let t = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in self?.poll() }
        t.tolerance = 0.02
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func geometry() -> Geometry {
        if let g = cachedGeometry { return g }
        let g = computeGeometry()
        cachedGeometry = g
        return g
    }

    private func computeGeometry() -> Geometry {
        if let s = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }),
           let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea {
            let w = s.frame.width - l.width - r.width
            let h = s.safeAreaInsets.top
            return Geometry(screen: s,
                            notch: CGRect(x: s.frame.midX - w / 2, y: s.frame.maxY - h, width: w, height: h))
        }
        let s = NSScreen.screens[0]
        let h = max(NSStatusBar.system.thickness, 24)
        return Geometry(screen: s,
                        notch: CGRect(x: s.frame.midX - 90, y: s.frame.maxY - h, width: 180, height: h))
    }

    private func panelFrame(_ g: Geometry) -> CGRect {
        let size = Self.panelSize
        var x = g.screen.frame.midX - size.width / 2
        x = max(g.screen.frame.minX, min(x, g.screen.frame.maxX - size.width))
        var y = g.screen.frame.maxY - size.height
        y = max(g.screen.frame.minY, min(y, g.screen.frame.maxY - size.height))
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    private func poll() {
        let d = UserDefaults.standard
        let model = ShelfModel.shared
        guard d.bool(forKey: NotchPref.enabled) else {
            if model.expanded { collapse() }
            return
        }

        let g = geometry()
        let mouse = NSEvent.mouseLocation
        let pressed = NSEvent.pressedMouseButtons & 1 != 0
        let justPressed = pressed && !wasPressed
        let dragPB = NSPasteboard(name: .drag)
        if justPressed { dragCountAtPress = dragPB.changeCount }
        wasPressed = pressed

        // Panel kapalıyken imleç çentiğin bulunduğu üst şeritte değilse yapılacak iş yok.
        // Zamanlayıcı saniyede ~12 kez çalıştığı için boştaki yükü bu erken çıkış belirliyor.
        if !model.expanded && mouse.y < g.notch.minY - 20 {
            hoverSince = nil
            return
        }
        let fileDrag = pressed
            && dragPB.changeCount != dragCountAtPress
            && dragPB.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])

        let dragZone = g.notch.insetBy(dx: -40, dy: -14)
        let hoverZone = g.notch.insetBy(dx: -6, dy: -4)
        let frame = panelFrame(g)

        if !model.expanded {
            if fileDrag && dragZone.contains(mouse) {
                expand(g)
            } else if justPressed && hoverZone.contains(mouse) {
                expand(g)
            } else if !pressed && d.bool(forKey: NotchPref.hover) && hoverZone.contains(mouse) {
                let since = hoverSince ?? Date()
                hoverSince = since
                if Date().timeIntervalSince(since) > 0.25 { expand(g) }
            } else {
                hoverSince = nil
            }
        } else {
            let inside = frame.insetBy(dx: -14, dy: -14).contains(mouse) || dragZone.contains(mouse)
            if inside || pressed {
                leftSince = nil
            } else {
                let since = leftSince ?? Date()
                leftSince = since
                if Date().timeIntervalSince(since) > 0.4 { collapse() }
            }
        }
    }

    private func expand(_ g: Geometry) {
        hideWork?.cancel()
        hideWork = nil
        let model = ShelfModel.shared
        model.notchSize = g.notch.size
        model.prune()
        model.mounted = true
        if !windowShown {
            panel.setFrame(panelFrame(g), display: true)
            panel.alphaValue = 1
            panel.orderFrontRegardless()
            windowShown = true
        }
        hoverSince = nil
        leftSince = nil
        DispatchQueue.main.async { model.expanded = true }
        BatteryService.shared.refresh()

        if UserDefaults.standard.bool(forKey: NotchPref.haptics) {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
    }

    func collapse() {
        let model = ShelfModel.shared
        guard model.expanded else { return }
        model.expanded = false
        leftSince = nil
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hideWork = nil
            guard !ShelfModel.shared.expanded else { return }
            self.hidePanel()
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: work)
    }

    private func hidePanel() {
        panel.orderOut(nil)
        windowShown = false
        ShelfModel.shared.mounted = false
    }
}

struct NotchShelfView: View {
    @EnvironmentObject var shelf: ShelfModel

    @AppStorage(NotchPref.animations) private var springy = true

    private static let W = ShelfController.panelSize.width
    private static let H = ShelfController.panelSize.height

    var body: some View {
        let exp = shelf.expanded
        let radius: CGFloat = exp ? 30 : 10
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)
        // Ayar kapalıysa yaylanma olmadan, kısa ve düz bir geçiş.
        let anim: Animation = springy ? .spring(response: 0.45, dampingFraction: 0.66) : .easeOut(duration: 0.18)

        ZStack(alignment: .top) {
            if shelf.mounted {
                NotchContent()
                    .frame(width: Self.W, height: Self.H, alignment: .top)
                    .opacity(exp ? 1 : 0)
            }
        }
        .frame(width: exp ? Self.W : shelf.notchSize.width,
               height: exp ? Self.H : shelf.notchSize.height,
               alignment: .top)
        .background(shape.fill(Color.black))
        .clipShape(shape)
        .overlay(shape.stroke(Color.accentColor, lineWidth: shelf.isTargeted ? 2 : 0))
        .frame(width: Self.W, height: Self.H, alignment: .top)
        .animation(anim, value: shelf.expanded)
        .onDrop(of: [.fileURL], isTargeted: $shelf.isTargeted) { providers in
            for p in providers {
                _ = p.loadDataRepresentation(for: .fileURL) { data, _ in
                    guard let data, let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                    DispatchQueue.main.async { shelf.add([url]) }
                }
            }
            return true
        }
        .environment(\.colorScheme, .dark)
    }

}

/// Açık panelin içeriği. Sistem servislerini yalnızca bu görünüm gözlemler.
private struct NotchContent: View {
    @EnvironmentObject var shelf: ShelfModel
    @EnvironmentObject var battery: BatteryService
    @EnvironmentObject var clip: ClipboardService
    @EnvironmentObject var awake: AwakeService
    @EnvironmentObject var temps: TemperatureService
    @EnvironmentObject var fan: FanService
    @EnvironmentObject var mon: SystemMonitor
    @EnvironmentObject var disk: DiskService
    @EnvironmentObject var net: NetworkService

    var body: some View {
        VStack(spacing: 10) {
            Color.clear.frame(height: shelf.notchSize.height)
            HStack(alignment: .top, spacing: 16) {
                leftColumn.frame(width: 190, alignment: .topLeading)
                clipCard.frame(maxWidth: .infinity, alignment: .topLeading)
            }
            shelfStrip
            toggles
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 14)
        .foregroundStyle(.white)
    }

    // MARK: - Sol sütun: sistem özeti + pil

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            systemMiniStats
            Divider().overlay(Color.white.opacity(0.15))
            batteryCard
        }
    }

    private var systemMiniStats: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("CPU \(Int(mon.cpu.rounded()))%  RAM \(mon.ramUsed / 1_073_741_824, specifier: "%.1f")/\(mon.ramTotal / 1_073_741_824, specifier: "%.0f")GB")
            Text("Disk \(disk.usedGB, specifier: "%.0f")/\(disk.totalGB, specifier: "%.0f")GB")
            Text("↓\(NetworkService.format(net.down)) ↑\(NetworkService.format(net.up))")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private var batteryCard: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let b = battery.info {
                HStack(spacing: 6) {
                    Image(systemName: b.isCharging ? "bolt.fill" : batterySymbol(b.percent))
                    Text(T("%\(b.percent)", "\(b.percent)%")).font(.title3.bold())
                }
                Text(b.stateText)
                if let t = b.timeText { Text(t) }
                if let p = b.powerText { Text(p) }
                if let h = b.healthPercent { Text(T("Sağlık: %\(h)", "Health: \(h)%")) }
                if let t = tempText(b) { Text(t) }
            } else {
                Text(T("Batarya yok", "No battery"))
            }
        }
        .font(.caption2)
    }

    private func batterySymbol(_ percent: Int) -> String {
        switch percent {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }

    private func tempText(_ b: BatteryInfo) -> String? {
        var parts: [String] = []
        if let t = b.tempC { parts.append(T("Pil", "Battery") + " \(Int(t.rounded()))°") }
        if let c = temps.temp { parts.append("\(Int(c.rounded()))°") }
        return parts.isEmpty ? nil : T("Sıcaklık: ", "Temperature: ") + parts.joined(separator: " · ")
    }

    // MARK: - Pano geçmişi

    private var clipCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(T("Pano geçmişi", "Clipboard history")).font(.caption.bold())
                Spacer()
                if !clip.items.isEmpty { headerButton(T("Temizle", "Clear")) { clip.clear() } }
            }
            if clip.items.isEmpty {
                Text(T("Henüz bir şey kopyalanmadı", "Nothing copied yet"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 78, alignment: .center)
            } else {
                ClipHistoryStrip()
                    .frame(height: 78)
            }
        }
    }

    // MARK: - Raf

    private var shelfStrip: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(T("Raf", "Shelf")).font(.caption.bold())
                if !shelf.items.isEmpty {
                    Text(T("\(shelf.items.count) dosya", "\(shelf.items.count) files")).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                if !shelf.items.isEmpty { headerButton(T("Temizle", "Clear")) { shelf.clear() } }
            }
            if shelf.items.isEmpty {
                Text(T("Dosyaları çentiğe sürükleyip bırakın", "Drag files onto the notch"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 46)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(shelf.items, id: \.self) { url in
                            ShelfItemView(url: url)
                        }
                    }
                }
                .frame(height: 62)
            }
        }
        .frame(height: 78, alignment: .top)
    }

    // MARK: - Hızlı anahtarlar

    private var toggles: some View {
        HStack(spacing: 8) {
            quickToggle("cup.and.saucer.fill", T("Uyanık", "Awake"), awake.isActive) {
                if awake.isActive { awake.stop() } else { awake.start(duration: nil) }
            }
            quickToggle("wind", "Fan", isFanForced) {
                fan.apply(isFanForced ? .auto : .full)
            }
            quickToggle("speaker.wave.2.fill", T("Ses", "Sound"), false) {
                ShelfController.shared.collapse()
                SoundMixerController.shared.toggle()
            }
            quickToggle("sparkles", T("Temizleyici", "Cleaner"), false) {
                ShelfController.shared.collapse()
                CleanerWindow.shared.show()
            }
        }
    }

    /// Bölüm başlığının sağındaki küçük metin düğmesi.
    private func headerButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.caption2)
            .foregroundStyle(.secondary)
    }

    private var isFanForced: Bool {
        fan.fans.contains { $0.forced }
    }

    private func quickToggle(_ icon: String, _ title: String, _ on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 13))
                Text(title).font(.caption2)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(on ? Color.accentColor.opacity(0.85) : Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }
}

struct ClipHistoryStrip: View {
    @EnvironmentObject var clip: ClipboardService
    @State private var page = 0
    private let cardWidth: CGFloat = 104
    private let cardSpacing: CGFloat = 8
    private let arrowWidth: CGFloat = 26

    private var items: [ClipItem] { Array(clip.items.prefix(20)) }

    private func perPage(for width: CGFloat) -> Int {
        let available = width - arrowWidth * 2
        let slot = cardWidth + cardSpacing
        return max(1, Int((available / slot).rounded(.down)))
    }

    private func pages(_ perPage: Int) -> [[ClipItem]] {
        guard !items.isEmpty else { return [] }
        return stride(from: 0, to: items.count, by: perPage).map {
            Array(items[$0..<min($0 + perPage, items.count)])
        }
    }

    var body: some View {
        GeometryReader { geo in
            let n = perPage(for: geo.size.width)
            let pgs = pages(n)
            let safePage = min(page, max(0, pgs.count - 1))

            HStack(spacing: 4) {
                Button { page = max(0, safePage - 1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.plain)
                    .frame(width: arrowWidth)
                    .disabled(safePage == 0)
                    .opacity(pgs.count > 1 ? 1 : 0)

                HStack(spacing: cardSpacing) {
                    if safePage < pgs.count {
                        ForEach(pgs[safePage]) { item in ClipCardView(item: item) }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button { page = min(max(pgs.count - 1, 0), safePage + 1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.plain)
                    .frame(width: arrowWidth)
                    .disabled(safePage >= pgs.count - 1)
                    .opacity(pgs.count > 1 ? 1 : 0)
            }
            .onChange(of: clip.items.count) { _, _ in
                if page > 0, page >= pgs.count { page = max(0, pgs.count - 1) }
            }
        }
    }
}

struct ClipCardView: View {
    let item: ClipItem

    var body: some View {
        Button {
            ClipboardService.shared.copy(item)   // yalnızca kopyala; ⌘V ile istenen yere yapıştırılır
            ShelfController.shared.collapse()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                preview
                    .frame(width: 92, height: 44)
                    .clipped()
                Text(caption)
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
            .padding(6)
            .frame(width: 104)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .help(T("Panoya kopyala", "Copy to clipboard"))
    }

    @ViewBuilder private var preview: some View {
        switch item.kind {
        case .image:
            if let t = ClipImageStore.thumbnail(named: item.text, maxSide: 92) {
                Image(nsImage: t).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Image(systemName: "photo").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .file:
            Image(systemName: "doc.fill")
                .font(.system(size: 18))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .text, .link:
            Text(item.text)
                .font(.caption2)
                .lineLimit(3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var caption: String {
        switch item.kind {
        case .image: return T("Görsel", "Image")
        case .file:
            let first = item.text.split(separator: "\n").first.map(String.init)
            return first.map { URL(fileURLWithPath: $0).lastPathComponent } ?? T("Dosya", "File")
        case .link: return T("Bağlantı", "Link")
        case .text: return T("Metin", "Text")
        }
    }
}

struct ShelfItemView: View {
    @EnvironmentObject var shelf: ShelfModel
    let url: URL
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 3) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 32, height: 32)
            Text(url.lastPathComponent)
                .font(.caption2)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 60)
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
        .overlay(
            FileDragHandle(
                url: url,
                onMoved: { shelf.remove(url) },
                onClick: { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            )
        )
        .overlay(alignment: .topTrailing) {
            // Sürükleme katmanının üstünde durur; dosyaya dokunmaz, yalnızca raftan çıkarır.
            if hovering {
                Button { shelf.remove(url) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.white, .black.opacity(0.6))
                }
                .buttonStyle(.plain)
                .padding(2)
                .help(T("Raftan kaldır (dosya silinmez)", "Remove from shelf (the file is not deleted)"))
            }
        }
        .onHover { hovering = $0 }
        .help(url.lastPathComponent + T(" — tıkla: Finder'da göster, sürükle: taşı veya kopyala", " — click: show in Finder, drag: move or copy"))
        .contextMenu { Button(T("Raftan kaldır", "Remove from shelf")) { shelf.remove(url) } }
    }
}

/// Bir dosyayı Finder'dan sürükler gibi sürüklemeyi sağlar. Taşıma mı kopyalama mı olacağına hedef karar
/// verir (aynı diskte Finder taşır, başka diskte kopyalar) ve işi hedef yapar.
/// Bu görünüm dosyayı ASLA kendisi silmez: hedef "taşıdım" dese bile dosyaya dokunulmaz, yalnızca dosya
/// gerçekten yerinden gittiyse raftan düşürülür.
final class FileDragNSView: NSView, NSDraggingSource {
    var fileURL: URL?
    var onMoved: (() -> Void)?
    var onClick: (() -> Void)?
    private var mouseDownLocation: NSPoint?

    override func mouseDown(with event: NSEvent) {
        mouseDownLocation = event.locationInWindow
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownLocation, let url = fileURL else { return }
        let dx = event.locationInWindow.x - start.x
        let dy = event.locationInWindow.y - start.y
        guard (dx * dx + dy * dy) > 16 else { return }
        mouseDownLocation = nil

        // NSURL, dosya sürüklemenin tüm standart türlerini sağlar (eski uygulamalar dahil).
        let dragItem = NSDraggingItem(pasteboardWriter: url as NSURL)
        let iconSize: CGFloat = 48
        dragItem.setDraggingFrame(
            NSRect(x: (bounds.width - iconSize) / 2, y: (bounds.height - iconSize) / 2,
                  width: iconSize, height: iconSize),
            contents: NSWorkspace.shared.icon(forFile: url.path)
        )
        beginDraggingSession(with: [dragItem], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        if mouseDownLocation != nil { onClick?() }
        mouseDownLocation = nil
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .move, .link, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragFinished()
    }

    /// Sürükleme bittiğinde: dosya yerinden gittiyse (hedef taşıdıysa) raftan düşür; duruyorsa dokunma.
    func dragFinished() {
        guard let url = fileURL else { return }
        // Hedef taşımayı bitirene kadar kısa bir pay bırak, sonra dosya hâlâ yerinde mi diye bak.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            if !FileManager.default.fileExists(atPath: url.path) { self?.onMoved?() }
        }
    }
}

struct FileDragHandle: NSViewRepresentable {
    let url: URL
    let onMoved: () -> Void
    let onClick: () -> Void

    func makeNSView(context: Context) -> FileDragNSView {
        let v = FileDragNSView()
        v.fileURL = url
        v.onMoved = onMoved
        v.onClick = onClick
        return v
    }

    func updateNSView(_ nsView: FileDragNSView, context: Context) {
        nsView.fileURL = url
        nsView.onMoved = onMoved
        nsView.onClick = onClick
    }
}

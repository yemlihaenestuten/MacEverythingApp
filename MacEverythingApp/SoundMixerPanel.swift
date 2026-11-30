import AppKit
import SwiftUI

enum MixerAnchor {
    static var window: NSWindow?
}

final class SoundMixerController: NSObject, NSWindowDelegate {
    static let shared = SoundMixerController()
    private var panel: NSPanel?
    private let width: CGFloat = 340
    private let height: CGFloat = 500

    func toggle(relativeTo anchor: NSWindow? = nil) {
        if let p = panel, p.isVisible {
            p.orderOut(nil)
            stopPolling()
            return
        }
        show(relativeTo: anchor)
    }

    private func show(relativeTo anchor: NSWindow?) {
        let p: NSPanel
        if let existing = panel {
            p = existing
        } else {
            let newPanel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                   styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
            newPanel.isFloatingPanel = true
            newPanel.level = .floating
            newPanel.isReleasedWhenClosed = false
            newPanel.minSize = NSSize(width: 300, height: 400)
            newPanel.contentViewController = NSHostingController(rootView: SoundMixerView().relocalizing())
            newPanel.delegate = self
            panel = newPanel
            p = newPanel
        }

        var origin = NSPoint(x: 100, y: 100)
        if let a = anchor, let screen = a.screen ?? NSScreen.main {
            let af = a.frame
            var x = af.minX - width - 8
            if x < screen.frame.minX { x = af.maxX + 8 }
            let y = af.maxY - height
            origin = NSPoint(x: x, y: max(y, screen.frame.minY))
        } else if let screen = NSScreen.main {
            origin = NSPoint(x: screen.frame.midX - width / 2, y: screen.frame.maxY - height - 40)
        }
        p.title = T("Ses Karıştırıcısı", "Sound Mixer")
        p.setFrame(NSRect(origin: origin, size: p.frame.size), display: false)
        SystemVolumeService.shared.start()
        AudioMixerService.shared.start()
        p.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { stopPolling() }

    /// Pencere görünmüyorken ses düzeyini ve çalan uygulamaları yoklamaya gerek yok.
    private func stopPolling() {
        SystemVolumeService.shared.stop()
        AudioMixerService.shared.stopIfIdle()
    }
}

struct SoundMixerView: View {
    @ObservedObject private var master = SystemVolumeService.shared
    @ObservedObject private var mixer = AudioMixerService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                AudioMixerService.shared.stopAll()
            } label: {
                Label(T("Acil Durdur — tüm ses motorlarını kapat", "Emergency stop — turn off all audio engines"), systemImage: "stop.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(T("Sistem sesi", "System volume")).font(.subheadline.bold())
                    Spacer()
                    Button { master.toggleMute() } label: {
                        Image(systemName: master.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .foregroundStyle(master.isMuted ? .red : .primary)
                    }
                    .buttonStyle(.plain)
                    Text("%\(Int(master.volume * 100))")
                        .font(.caption)
                        .frame(width: 36, alignment: .trailing)
                }
                Slider(value: Binding(
                    get: { Double(master.volume) },
                    set: { master.setVolume(Float($0)) }
                ), in: 0...1)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))

            Divider()

            if #available(macOS 14.4, *) {
                Text(T("Uygulamalar", "Apps")).font(.subheadline).foregroundStyle(.secondary)
                if mixer.apps.isEmpty {
                    Text(T("Henüz ses çalan bir uygulama algılanmadı", "No app playing audio yet"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(mixer.apps) { app in
                                let muted = mixer.mutedKeys.contains(app.id)
                                let vol = mixer.volumes[app.id] ?? 1
                                let idle = app.processObjectIDs.isEmpty
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 8) {
                                        if let icon = app.icon {
                                            Image(nsImage: icon).resizable().frame(width: 22, height: 22)
                                        } else {
                                            Image(systemName: "app").frame(width: 22, height: 22)
                                        }
                                        Text(app.name).font(.caption.bold()).lineLimit(1)
                                        if idle {
                                            Text(T("çalmıyor", "not playing")).font(.caption2).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Button { mixer.toggleMute(app) } label: {
                                            Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                                .font(.caption)
                                                .foregroundStyle(muted ? .red : .secondary)
                                        }
                                        .buttonStyle(.plain)
                                        Text("%\(Int(vol * 100))")
                                            .font(.caption2)
                                            .frame(width: 32, alignment: .trailing)
                                    }
                                    Slider(value: Binding(
                                        get: { Double(vol) },
                                        set: { mixer.setVolume(Float($0), for: app) }
                                    ), in: 0...1)
                                    if let s = mixer.statusText[app.id] {
                                        Text(s).font(.caption2).foregroundStyle(.orange)
                                    }
                                }
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                                .opacity(idle ? 0.7 : 1)
                            }
                        }
                    }
                }
                Text(T("Kaydırıcıyı ilk hareket ettirdiğinizde yarım saniye kadar kısa bir kesinti olabilir. Uzun süre sessiz kalırsa Acil Durdur'a basın.", "The first time you move a slider there may be a short gap of about half a second. If audio stays silent, press Emergency stop."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text(T("Uygulama başına ses kontrolü için macOS 14.4 ve üzeri gerekiyor.", "Per-app volume requires macOS 14.4 or later."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let err = mixer.errorMessage {
                Text(err).font(.caption).foregroundStyle(.red)
            }
        }
        .padding(14)
        .frame(minWidth: 300, maxWidth: .infinity, minHeight: 400, maxHeight: .infinity)
    }
}

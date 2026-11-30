import AppKit
import SwiftUI

struct CleanerView: View {
    @ObservedObject private var cleaner = CleanerService.shared
    @State private var confirmingEmptyTrash = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Sistem Temizleyici").font(.title3.bold())
                Spacer()
                Button("Tara") { cleaner.scan() }.disabled(cleaner.isScanning)
            }
            Text("Yalnızca kendiliğinden yeniden oluşan önbellek ve günlük klasörlerini tarar. macOS'un kendi servislerinin önbelleklerine (Apple hesabı, iCloud) dokunmaz. Silinenler Çöp Sepeti'ne taşınır, kalıcı silinmez.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if cleaner.isScanning {
                HStack { ProgressView().controlSize(.small); Text("Taranıyor…").font(.caption) }
            }

            if cleaner.categories.isEmpty && !cleaner.isScanning {
                Text("Taramak için 'Tara' düğmesine basın.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(cleaner.categories) { cat in
                            HStack {
                                Toggle(isOn: Binding(
                                    get: { cat.selected },
                                    set: { _ in cleaner.toggle(cat.id) }
                                )) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(cat.title).font(.caption.bold())
                                        Text("\(cat.itemCount) öğe").font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Text(CleanerService.format(cat.sizeBytes)).font(.caption)
                            }
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                        }
                    }
                }

                HStack {
                    Button("Tümünü seç") { cleaner.selectAll(true) }
                    Button("Hiçbirini seçme") { cleaner.selectAll(false) }
                    Spacer()
                    Text("Seçili: \(CleanerService.format(cleaner.selectedTotalBytes))").font(.caption.bold())
                }

                Button {
                    cleaner.cleanSelected()
                } label: {
                    Label("Seçilenleri Çöp Sepeti'ne taşı", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(cleaner.isCleaning || !cleaner.categories.contains { $0.selected })
            }

            Divider()

            if confirmingEmptyTrash {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Çöp Sepeti kalıcı olarak boşaltılacak. Bu işlem geri alınamaz.")
                        .font(.caption).foregroundStyle(.red)
                    HStack {
                        Button("Vazgeç") { confirmingEmptyTrash = false }
                        Button("Evet, kalıcı olarak boşalt") {
                            cleaner.emptyTrashPermanently()
                            confirmingEmptyTrash = false
                        }
                        .foregroundStyle(.red)
                    }
                }
            } else {
                Button("Çöp Sepeti'ni kalıcı olarak boşalt") { confirmingEmptyTrash = true }
                    .foregroundStyle(.red)
            }

            if cleaner.isCleaning {
                HStack { ProgressView().controlSize(.small); Text("İşleniyor…").font(.caption) }
            }
            if let m = cleaner.resultMessage {
                Text(m).font(.caption).foregroundStyle(.green)
            }
        }
        .padding(16)
        .frame(minWidth: 380, maxWidth: .infinity, minHeight: 460, maxHeight: .infinity)
        .onAppear {
            if cleaner.categories.isEmpty { cleaner.scan() }
        }
    }
}

final class CleanerWindow {
    static let shared = CleanerWindow()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: CleanerView()))
            w.title = "Sistem Temizleyici"
            w.styleMask = [.titled, .closable, .resizable]
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 380, height: 460)
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

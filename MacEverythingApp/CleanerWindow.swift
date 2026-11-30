import AppKit
import SwiftUI

struct CleanerView: View {
    @ObservedObject private var cleaner = CleanerService.shared
    @State private var confirmingEmptyTrash = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(T("Sistem Temizleyici", "System Cleaner")).font(.title3.bold())
                Spacer()
                Button(T("Tara", "Scan")) { cleaner.scan() }.disabled(cleaner.isScanning)
            }
            Text(T("Yalnızca kendiliğinden yeniden oluşan önbellek ve günlük klasörlerini tarar. macOS'un kendi servislerinin önbelleklerine (Apple hesabı, iCloud) dokunmaz. Silinenler Çöp Sepeti'ne taşınır, kalıcı silinmez.", "Scans only cache and log folders that rebuild themselves. It never touches macOS's own service caches (Apple Account, iCloud). Removed items go to the Trash, not deleted permanently."))
                .font(.caption)
                .foregroundStyle(.secondary)

            if cleaner.isScanning {
                HStack { ProgressView().controlSize(.small); Text(T("Taranıyor…", "Scanning…")).font(.caption) }
            }

            if cleaner.categories.isEmpty && !cleaner.isScanning {
                Text(T("Taramak için 'Tara' düğmesine basın.", "Press 'Scan' to start."))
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
                                        Text(T("\(cat.itemCount) öğe", "\(cat.itemCount) items")).font(.caption2).foregroundStyle(.secondary)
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
                    Button(T("Tümünü seç", "Select all")) { cleaner.selectAll(true) }
                    Button(T("Hiçbirini seçme", "Select none")) { cleaner.selectAll(false) }
                    Spacer()
                    Text(T("Seçili: ", "Selected: ") + CleanerService.format(cleaner.selectedTotalBytes)).font(.caption.bold())
                }

                Button {
                    cleaner.cleanSelected()
                } label: {
                    Label(T("Seçilenleri Çöp Sepeti'ne taşı", "Move selected to Trash"), systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(cleaner.isCleaning || !cleaner.categories.contains { $0.selected })
            }

            Divider()

            if confirmingEmptyTrash {
                VStack(alignment: .leading, spacing: 6) {
                    Text(T("Çöp Sepeti kalıcı olarak boşaltılacak. Bu işlem geri alınamaz.", "The Trash will be emptied permanently. This cannot be undone."))
                        .font(.caption).foregroundStyle(.red)
                    HStack {
                        Button(T("Vazgeç", "Cancel")) { confirmingEmptyTrash = false }
                        Button(T("Evet, kalıcı olarak boşalt", "Yes, empty permanently")) {
                            cleaner.emptyTrashPermanently()
                            confirmingEmptyTrash = false
                        }
                        .foregroundStyle(.red)
                    }
                }
            } else {
                Button(T("Çöp Sepeti'ni kalıcı olarak boşalt", "Empty Trash permanently")) { confirmingEmptyTrash = true }
                    .foregroundStyle(.red)
            }

            if cleaner.isCleaning {
                HStack { ProgressView().controlSize(.small); Text(T("İşleniyor…", "Working…")).font(.caption) }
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
            let w = NSWindow(contentViewController: NSHostingController(rootView: CleanerView().relocalizing()))
            w.styleMask = [.titled, .closable, .resizable]
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 380, height: 460)
            w.center()
            window = w
        }
        window?.title = T("Sistem Temizleyici", "System Cleaner")
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

import Foundation
import Combine

struct CleanCategory: Identifiable {
    let id: String
    let title: String
    let path: URL
    var sizeBytes: Int64 = 0
    var itemCount: Int = 0
    var selected: Bool = false
}

final class CleanerService: ObservableObject {
    static let shared = CleanerService()

    @Published private(set) var categories: [CleanCategory] = []
    @Published private(set) var isScanning = false
    @Published private(set) var isCleaning = false
    @Published var resultMessage: String?

    private let queue = DispatchQueue(label: "omnibar.cleaner", qos: .utility)

    static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(bytes, 0), countStyle: .file)
    }

    private func candidatePaths() -> [(id: String, title: String, path: URL)] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            ("caches", T("Uygulama önbellekleri", "App caches"), home.appendingPathComponent("Library/Caches")),
            ("logs", T("Günlük dosyaları", "Log files"), home.appendingPathComponent("Library/Logs")),
            ("xcode-derived", "Xcode DerivedData", home.appendingPathComponent("Library/Developer/Xcode/DerivedData")),
            ("xcode-ios-support", "Xcode iOS Device Support", home.appendingPathComponent("Library/Developer/Xcode/iOS DeviceSupport")),
            ("xcode-watchos-support", "Xcode watchOS Device Support", home.appendingPathComponent("Library/Developer/Xcode/watchOS DeviceSupport")),
            ("xcode-tvos-support", "Xcode tvOS Device Support", home.appendingPathComponent("Library/Developer/Xcode/tvOS DeviceSupport")),
            ("simulator-caches", T("Simülatör önbellekleri", "Simulator caches"), home.appendingPathComponent("Library/Developer/CoreSimulator/Caches"))
        ]
    }

    /// macOS'un kendi servislerine ait önbellekler (Apple hesabı, iCloud, anahtar zinciri eşitleme vb.).
    /// Bunlar silinirse sistem hesaplarda yeniden oturum açılmasını isteyebiliyor; kazanılan yer de küçük.
    /// Bu yüzden ne taranır ne silinir.
    static func isProtected(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        let systemFolders: Set<String> = ["CloudKit", "GeoServices", "FamilyCircle", "familycircled", "PassKit",
                                          "Metadata", "askpermissiond", "icloudmailagent"]
        return name.hasPrefix("com.apple.") || systemFolders.contains(name)
    }

    /// Bir kategoride temizlenebilecek öğeler (korunanlar hariç).
    private static func cleanableChildren(of dir: URL, fm: FileManager) -> [URL] {
        ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { !isProtected($0) }
    }

    func scan() {
        guard !isScanning else { return }
        isScanning = true
        resultMessage = nil
        let candidates = candidatePaths()
        queue.async { [weak self] in
            guard let self else { return }
            let fm = FileManager.default
            var results: [CleanCategory] = []
            for c in candidates {
                guard fm.fileExists(atPath: c.path.path) else { continue }
                // Boyut yalnızca gerçekten silinecek öğelerden hesaplanır; gösterilen sayı temizlenenle aynı olsun.
                let children = Self.cleanableChildren(of: c.path, fm: fm)
                let size = children.reduce(Int64(0)) { $0 + Self.itemSize($1, fm: fm) }
                results.append(CleanCategory(id: c.id, title: c.title, path: c.path,
                                             sizeBytes: size, itemCount: children.count, selected: false))
            }
            DispatchQueue.main.async {
                self.categories = results
                self.isScanning = false
            }
        }
    }

    private static func folderSize(_ url: URL, fm: FileManager) -> Int64 {
        guard let enumerator = fm.enumerator(at: url,
                                             includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isDirectoryKey],
                                             options: [], errorHandler: nil) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .isDirectoryKey]),
                  values.isDirectory != true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }

    private static func itemSize(_ url: URL, fm: FileManager) -> Int64 {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if isDir.boolValue { return folderSize(url, fm: fm) }
        let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey])
        return Int64(values?.totalFileAllocatedSize ?? 0)
    }

    func toggle(_ id: String) {
        guard let i = categories.firstIndex(where: { $0.id == id }) else { return }
        categories[i].selected.toggle()
    }

    func selectAll(_ on: Bool) {
        for i in categories.indices { categories[i].selected = on }
    }

    var selectedTotalBytes: Int64 {
        categories.filter(\.selected).reduce(0) { $0 + $1.sizeBytes }
    }

    /// Seçili klasörlerin içindeki öğeleri Çöp Sepeti'ne taşır. Klasörlerin kendisi silinmez,
    /// yalnızca içindekiler — böylece uygulamalar önbellek klasörünü tekrar bulup yeniden doldurabilir.
    func cleanSelected() {
        guard !isCleaning else { return }
        let targets = categories.filter(\.selected)
        guard !targets.isEmpty else { return }
        isCleaning = true
        resultMessage = nil
        queue.async { [weak self] in
            guard let self else { return }
            let fm = FileManager.default
            var freed: Int64 = 0
            var failed = 0
            for cat in targets {
                for child in Self.cleanableChildren(of: cat.path, fm: fm) {
                    let size = Self.itemSize(child, fm: fm)
                    do {
                        try fm.trashItem(at: child, resultingItemURL: nil)
                        freed += size
                    } catch {
                        failed += 1
                    }
                }
            }
            DispatchQueue.main.async {
                self.isCleaning = false
                self.resultMessage = failed > 0
                    ? T("\(Self.format(freed)) temizlendi, \(failed) öğe kilitli olduğu için atlandı. Çöp Sepeti'ne taşındı.", "Cleaned \(Self.format(freed)); \(failed) locked items were skipped. Moved to the Trash.")
                    : T("\(Self.format(freed)) temizlendi. Öğeler Çöp Sepeti'ne taşındı, geri alınabilir.", "Cleaned \(Self.format(freed)). Items were moved to the Trash and can be restored.")
                self.scan()
            }
        }
    }

    /// Kalıcı ve geri alınamaz. Yalnızca kullanıcının çift onayından sonra çağrılmalı.
    func emptyTrashPermanently() {
        guard !isCleaning else { return }
        isCleaning = true
        resultMessage = nil
        queue.async { [weak self] in
            guard let self else { return }
            let fm = FileManager.default
            let trash = fm.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
            var freed: Int64 = 0
            var failed = 0
            if let children = try? fm.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil) {
                for child in children {
                    let size = Self.itemSize(child, fm: fm)
                    do {
                        try fm.removeItem(at: child)
                        freed += size
                    } catch {
                        failed += 1
                    }
                }
            }
            DispatchQueue.main.async {
                self.isCleaning = false
                self.resultMessage = failed > 0
                    ? T("Çöp Sepeti boşaltıldı (\(Self.format(freed))), \(failed) öğe silinemedi.", "Trash emptied (\(Self.format(freed))); \(failed) items could not be deleted.")
                    : T("Çöp Sepeti kalıcı olarak boşaltıldı (\(Self.format(freed))).", "Trash permanently emptied (\(Self.format(freed))).")
            }
        }
    }
}

import Combine
import Foundation
import SwiftUI

/// Arayüz dili: sistem dili (Türkçe ise Türkçe, değilse İngilizce) ya da elle seçilen dil.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, turkish, english
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return T("Sistem dili", "System language")
        case .turkish: return "Türkçe"
        case .english: return "English"
        }
    }
}

/// Seçili dil. Değişince kök görünümler yeniden kurulur (`.id(lang.choice)`), menü çubuğu da yenilenir.
final class Lang: ObservableObject {
    static let shared = Lang()
    nonisolated static let key = "app.language"

    @Published var choice: AppLanguage {
        didSet { UserDefaults.standard.set(choice.rawValue, forKey: Self.key) }
    }

    private init() {
        choice = AppLanguage(rawValue: UserDefaults.standard.string(forKey: Self.key) ?? "") ?? .system
    }

    /// Arka plan iş parçacıklarından da çağrılır; yalnızca UserDefaults okur.
    nonisolated static var isTurkish: Bool {
        switch AppLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system {
        case .turkish: return true
        case .english: return false
        case .system: return Locale.preferredLanguages.first?.lowercased().hasPrefix("tr") ?? false
        }
    }
}

/// Metnin Türkçe ve İngilizce hâli; o anki dile göre biri döner.
nonisolated func T(_ tr: String, _ en: String) -> String {
    Lang.isTurkish ? tr : en
}

/// Dil değişince görünüm ağacını baştan kurar; böylece tüm metinler yeni dilde yeniden üretilir.
private struct Relocalizing: ViewModifier {
    @ObservedObject private var lang = Lang.shared
    func body(content: Content) -> some View { content.id(lang.choice) }
}

extension View {
    /// Pencere ve panel kök görünümlerine uygulanır.
    func relocalizing() -> some View { modifier(Relocalizing()) }
}

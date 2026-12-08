import SwiftUI

/// Общие настройки показа, доступные на всех экранах.
@MainActor
final class AppSettings: ObservableObject {
    private static let key = "uncensoredOnly"

    /// Показывать только треки, у которых есть версия без цензуры.
    @Published var uncensoredOnly: Bool {
        didSet { UserDefaults.standard.set(uncensoredOnly, forKey: Self.key) }
    }

    init() {
        uncensoredOnly = UserDefaults.standard.bool(forKey: Self.key)
    }

    /// Применяет фильтр к списку треков.
    func filter(_ songs: [Song]) -> [Song] {
        uncensoredOnly ? songs.filter(\.isRestored) : songs
    }
}

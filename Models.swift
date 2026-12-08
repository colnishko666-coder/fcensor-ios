import Foundation

/// Одна запись подмены: ссылка на файл без цензуры.
struct ReplacementEntry: Hashable {
    let url: URL
    let durationMs: Int
}

/// Метаданные трека из базы замен.
struct TrackMeta: Hashable {
    var title: String
    var artists: [String]
    var cover: String?
    var lyricsURL: URL?
}

/// Альбом, который есть только в базе замен (удалён из каталога или собран вручную).
struct RestoredAlbum: Identifiable, Hashable {
    let id: String
    var title: String
    var artists: [String]
    var cover: String?
    var year: Int?
    var trackIDs: [String]

    var artistLine: String {
        artists.isEmpty ? "Неизвестный исполнитель" : artists.joined(separator: ", ")
    }
}

/// Альбом для списков.
struct Album: Identifiable, Hashable {
    let id: String
    var title: String
    var artists: [String]
    var cover: String?
    var year: Int?
    var trackCount: Int
    /// true — альбом восстановлен из базы, в каталоге его нет.
    var isRestored: Bool

    var artistLine: String {
        artists.isEmpty ? "Неизвестный исполнитель" : artists.joined(separator: ", ")
    }
}

/// Трек, готовый к показу и проигрыванию.
struct Song: Identifiable, Hashable {
    let id: String
    var title: String
    var version: String?
    var artists: [String]
    var albumTitle: String?
    var cover: String?
    var durationMs: Int
    var replacementURL: URL?
    var inCatalog: Bool

    var displayTitle: String {
        guard let version, !version.isEmpty else { return title }
        return "\(title) (\(version))"
    }

    var artistLine: String {
        artists.isEmpty ? "Неизвестный исполнитель" : artists.joined(separator: ", ")
    }

    /// Звук играет из базы замен (оригинальная версия).
    var isRestored: Bool { replacementURL != nil }

    var duration: TimeInterval { Double(durationMs) / 1000 }
}

/// Превращает coverUri Яндекса или путь в базе в ссылку на картинку нужного размера.
func coverLink(_ raw: String?, size: Int) -> URL? {
    guard var s = raw, !s.isEmpty else { return nil }
    if !s.contains("://") { s = "https://" + s }
    if s.contains("%%") { s = s.replacingOccurrences(of: "%%", with: "\(size)x\(size)") }
    return URL(string: s)
}

enum LoadState: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)

    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }
}

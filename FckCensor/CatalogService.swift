import Foundation

/// Каталог: поиск по Яндекс Музыке и по базе замен, сборка списков и альбомов.
@MainActor
final class CatalogService: ObservableObject {
    @Published private(set) var state: LoadState = .idle
    @Published private(set) var songs: [Song] = []
    @Published private(set) var errorText: String?

    private let ym = YandexMusic.shared
    private var database: ReplacementDatabase

    init(database: ReplacementDatabase) {
        self.database = database
    }

    func attach(database: ReplacementDatabase) {
        self.database = database
    }

    func clear() {
        songs = []
        errorText = nil
    }

    // MARK: - Поиск

    /// Ищет и в каталоге, и в базе замен, объединяя результаты по id трека.
    func search(_ text: String) async {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            songs = []
            state = .loaded
            return
        }
        state = .loading
        errorText = nil

        var catalogSongs: [Song] = []
        do {
            let result = try await ym.search(query)
            catalogSongs = (result.tracks?.results ?? []).compactMap { track in
                let id = (track.realId ?? track.id)?.value ?? ""
                return track.toSong(replacement: database.entry(for: id))
            }
        } catch {
            // Каталог может быть недоступен — остаётся локальная база.
            errorText = (error as? YandexMusic.YMError)?.text ?? "Каталог недоступен"
        }

        // Добавляем записи из базы, которых нет в результатах каталога.
        let known = Set(catalogSongs.map(\.id))
        let restored = database.searchLocal(query).filter { !known.contains($0.id) }

        songs = catalogSongs + restored
        state = songs.isEmpty && errorText != nil ? .failed(errorText ?? "нет результатов") : .loaded
    }

    // MARK: - База замен

    /// Кандидаты из базы без обращения к каталогу: базовый список для вкладки «База».
    func databaseSongs() -> [Song] {
        var out: [Song] = []
        for (id, entry) in database.replacements {
            let meta = database.meta(for: id)
            out.append(Song(
                id: id,
                title: meta?.title.isEmpty == false ? meta!.title : "Трек \(id)",
                version: nil,
                artists: meta?.artists ?? [],
                albumTitle: nil,
                cover: meta?.cover,
                durationMs: entry.durationMs,
                replacementURL: entry.url,
                inCatalog: false
            ))
        }
        return out.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    // MARK: - Альбом

    /// Трек-лист альбома: из каталога, если он доступен, иначе из базы.
    func albumTracks(id: String) async -> [Song] {
        if let restored = database.album(byID: id) {
            var out: [Song] = []
            for trackID in restored.trackIDs {
                if let song = database.songFromDatabase(id: trackID) {
                    var s = song
                    if s.cover == nil { s.cover = restored.cover }
                    if s.albumTitle == nil { s.albumTitle = restored.title }
                    if s.artists.isEmpty { s.artists = restored.artists }
                    out.append(s)
                } else if let meta = database.meta(for: trackID) {
                    out.append(Song(id: trackID, title: meta.title, version: nil,
                                    artists: meta.artists, albumTitle: restored.title,
                                    cover: meta.cover ?? restored.cover, durationMs: 0,
                                    replacementURL: nil, inCatalog: false))
                }
            }
            if !out.isEmpty { return out }
        }

        do {
            let album = try await ym.album(id: id)
            let ids = (album.volumes ?? []).flatMap { $0 }.compactMap { $0.id?.value }
            let tracks = try await ym.tracks(ids: ids)
            return tracks.compactMap { track in
                let tid = (track.realId ?? track.id)?.value ?? ""
                var song = track.toSong(replacement: database.entry(for: tid))
                if song?.albumTitle == nil { song?.albumTitle = album.title }
                return song
            }
        } catch {
            return []
        }
    }

    /// Альбомы, которые есть только в базе замен.
    func restoredAlbums() -> [Album] {
        database.albums.map {
            Album(id: $0.id, title: $0.title, artists: $0.artists, cover: $0.cover,
                  year: $0.year, trackCount: $0.trackIDs.count, isRestored: true)
        }
    }
}

import Foundation

/// Клиент публичного API Яндекс Музыки. Без входа: доступны каталог, поиск,
/// метаданные треков и альбомов. Звук из каталога не скачивается,
/// поэтому играют только версии из базы замен.
actor YandexMusic {
    static let shared = YandexMusic()

    private let base = "https://api.music.yandex.net"
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.httpAdditionalHeaders = [
            "User-Agent": "FckCensor-iOS/1.0",
            "Accept": "application/json",
        ]
        session = URLSession(configuration: config)
    }

    // MARK: - Поиск

    struct SearchPage: Decodable {
        let result: SearchResult
        struct SearchResult: Decodable {
            let tracks: Tracks?
            let albums: Albums?
            let artists: Artists?
        }
        struct Tracks: Decodable {
            let total: Int?
            let results: [Track]?
        }
        struct Albums: Decodable {
            let total: Int?
            let results: [AlbumDTO]?
        }
        struct Artists: Decodable {
            let results: [Artist]?
        }
    }

    struct Artist: Decodable, Hashable {
        let id: JSONID?
        let name: String
    }

    struct JSONID: Decodable, Hashable, CustomStringConvertible {
        let value: String
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let s = try? c.decode(String.self) { value = s }
            else if let n = try? c.decode(Int.self) { value = String(n) }
            else { value = "" }
        }
        var description: String { value }
    }

    struct Track: Decodable {
        let id: JSONID?
        let realId: JSONID?
        let title: String?
        let version: String?
        let durationMs: Int?
        let available: Bool?
        let coverUri: String?
        let artists: [Artist]?
        let albums: [AlbumBrief]?
    }

    struct AlbumBrief: Decodable {
        let id: JSONID?
        let title: String?
        let coverUri: String?
    }

    struct AlbumDTO: Decodable {
        let id: JSONID?
        let title: String?
        let coverUri: String?
        let year: Int?
        let trackCount: Int?
        let artists: [Artist]?
        let error: String?
    }

    struct SearchResponse: Decodable {
        let result: SearchPage.SearchResult
    }

    struct TracksResponse: Decodable {
        let result: [Track]
    }

    struct AlbumResponse: Decodable {
        let result: AlbumFull
    }

    struct AlbumFull: Decodable {
        let id: JSONID?
        let title: String?
        let coverUri: String?
        let year: Int?
        let trackCount: Int?
        let artists: [Artist]?
        let volumes: [[VolumeItem]]?
        let error: String?
    }

    struct VolumeItem: Decodable {
        let id: JSONID?
    }

    /// Общий поиск: треки, альбомы и исполнители одним запросом.
    func search(_ text: String, page: Int = 0) async throws -> SearchPage.SearchResult {
        var comps = URLComponents(string: base + "/search")!
        comps.queryItems = [
            .init(name: "text", value: text),
            .init(name: "type", value: "all"),
            .init(name: "page", value: String(page)),
        ]
        return try await get(comps.url!, as: SearchResponse.self).result
    }

    /// Поиск только треков.
    func searchTracks(_ text: String, page: Int = 0) async throws -> [Track] {
        var comps = URLComponents(string: base + "/search")!
        comps.queryItems = [
            .init(name: "text", value: text),
            .init(name: "type", value: "track"),
            .init(name: "page", value: String(page)),
        ]
        let page: SearchPage = try await get(comps.url!, as: SearchPage.self)
        return page.result.tracks?.results ?? []
    }

    /// Метаданные нескольких треков сразу.
    func tracks(ids: [String]) async throws -> [Track] {
        guard !ids.isEmpty else { return [] }
        var comps = URLComponents(string: base + "/tracks")!
        comps.queryItems = [.init(name: "track-ids", value: ids.joined(separator: ","))]
        return try await get(comps.url!, as: TracksResponse.self).result
    }

    /// Альбом вместе с трек-листом.
    func album(id: String) async throws -> AlbumFull {
        let url = URL(string: base + "/albums/\(id)/with-tracks")!
        return try await get(url, as: AlbumResponse.self).result
    }

    // MARK: - Сеть

    private func get<T: Decodable>(_ url: URL, as type: T.Type) async throws -> T {
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse else { throw YMError.network }
        guard http.statusCode == 200 else { throw YMError.http(http.statusCode) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    enum YMError: Error {
        case network
        case http(Int)

        var text: String {
            switch self {
            case .network: return "нет связи с Яндекс Музыкой"
            case .http(let code): return "Яндекс ответил HTTP \(code)"
            }
        }
    }
}

// MARK: - Преобразование в модели приложения

extension YandexMusic.Track {
    func toSong(replacement: ReplacementEntry?) -> Song? {
        guard let id = (realId ?? self.id)?.value, !id.isEmpty else { return nil }
        return Song(
            id: id,
            title: title ?? "Без названия",
            version: version,
            artists: (artists ?? []).map(\.name),
            albumTitle: albums?.first?.title,
            cover: coverUri ?? albums?.first?.coverUri,
            durationMs: durationMs ?? 0,
            replacementURL: replacement?.url,
            inCatalog: available ?? true
        )
    }
}

extension YandexMusic.AlbumFull {
    func toAlbum(replacementCount: Int) -> Album? {
        guard let id = self.id?.value, !id.isEmpty else { return nil }
        let restored = (error != nil)
        return Album(
            id: id,
            title: title ?? "Без названия",
            artists: (artists ?? []).map(\.name),
            cover: coverUri,
            year: year,
            trackCount: volumes?.reduce(0) { $0 + $1.count } ?? trackCount ?? 0,
            isRestored: restored
        )
    }
}

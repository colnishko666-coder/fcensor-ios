import Foundation

/// База замен FkCensorData: соответствие «id трека → файл без цензуры»,
/// метаданные треков и альбомы, которых нет в каталоге.
@MainActor
final class ReplacementDatabase: ObservableObject {
    /// Адрес базы. Тот же, что у десктопной F_ckCensor.
    static let listURL = URL(string: "https://raw.githubusercontent.com/fcensor-data/FkCensorData/refs/heads/main/list_v2.json")!

    @Published private(set) var replacements: [String: ReplacementEntry] = [:]
    @Published private(set) var meta: [String: TrackMeta] = [:]
    @Published private(set) var albums: [RestoredAlbum] = []
    @Published private(set) var state: LoadState = .idle
    @Published private(set) var updatedAt: Date?
    @Published private(set) var errorText: String?

    /// Короткая ревизия содержимого — чтобы не перегенерировать списки зря.
    private var revision: String = ""
    private var cacheURL: URL { Self.documents.appendingPathComponent("list_v2.cache.json") }
    private var stampURL: URL { Self.documents.appendingPathComponent("list_v2.stamp") }

    private static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    var replacedCount: Int { replacements.count }
    var restoredAlbumCount: Int { albums.count }

    // MARK: - Загрузка

    /// Читает кэш с диска, затем обновляет базу из сети.
    func load() async {
        if state == .idle {
            if let cached = try? Data(contentsOf: cacheURL) {
                let stamp = (try? String(contentsOf: stampURL, encoding: .utf8)) ?? ""
                adopt(cached, stamp: stamp)
            }
        }
        await refresh()
    }

    func refresh() async {
        if state != .loading { state = .loading }
        do {
            var request = URLRequest(url: Self.listURL)
            request.timeoutInterval = 30
            request.setValue("FckCensor-iOS", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw DatabaseError.http(http.statusCode)
            }
            let stamp = Self.stamp(for: data)
            adopt(data, stamp: stamp)
            try? data.write(to: cacheURL, options: .atomic)
            try? stamp.write(to: stampURL, atomically: true, encoding: .utf8)
            state = .loaded
            errorText = nil
        } catch {
            if replacements.isEmpty {
                state = .failed(Self.message(for: error))
                errorText = Self.message(for: error)
            } else {
                // Старая база остаётся рабочей: показываем её и предупреждаем.
                state = .loaded
                errorText = "Не удалось обновить базу: \(Self.message(for: error))"
            }
        }
    }

    private func adopt(_ data: Data, stamp: String) {
        guard stamp != revision else { return }
        do {
            let parsed = try DatabaseParser.parse(data)
            replacements = parsed.replacements
            meta = parsed.meta
            albums = parsed.albums
            revision = stamp
            updatedAt = Date()
        } catch {
            if replacements.isEmpty {
                state = .failed(Self.message(for: error))
                errorText = Self.message(for: error)
            }
        }
    }

    // MARK: - Поиск по базе

    /// Локальный поиск: по названию трека и исполнителю.
    func searchLocal(_ query: String, limit: Int = 200) -> [Song] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        var out: [Song] = []
        for (id, m) in meta {
            guard let entry = replacements[id], !m.title.isEmpty else { continue }
            let haystack = (m.title + " " + m.artists.joined(separator: " ")).lowercased()
            guard haystack.contains(q) else { continue }
            out.append(Song(id: id, title: m.title, version: nil, artists: m.artists,
                            albumTitle: nil, cover: m.cover, durationMs: entry.durationMs,
                            replacementURL: entry.url, inCatalog: false))
            if out.count >= limit { break }
        }
        return out.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func entry(for id: String) -> ReplacementEntry? { replacements[id] }
    func meta(for id: String) -> TrackMeta? { meta[id] }

    /// Собирает Song из записи базы, когда метаданных каталога нет.
    func songFromDatabase(id: String) -> Song? {
        guard let entry = replacements[id] else { return nil }
        let m = meta[id]
        return Song(id: id, title: m?.title ?? "Трек \(id)", version: nil,
                    artists: m?.artists ?? [], albumTitle: nil, cover: m?.cover,
                    durationMs: entry.durationMs, replacementURL: entry.url, inCatalog: false)
    }

    func album(byID id: String) -> RestoredAlbum? {
        albums.first { $0.id == id }
    }

    // MARK: - Ошибки

    private static func stamp(for data: Data) -> String {
        "\(data.count)-\(data.hashValue)"
    }

    private static func message(for error: Error) -> String {
        if let e = error as? DatabaseError { return e.text }
        let ns = error as NSError
        switch ns.code {
        case NSURLErrorNotConnectedToInternet: return "нет интернета"
        case NSURLErrorTimedOut: return "сервер не ответил вовремя"
        default: return "ошибка сети"
        }
    }
}

enum DatabaseError: Error {
    case http(Int)
    case format

    var text: String {
        switch self {
        case .http(let code): return "HTTP \(code)"
        case .format: return "формат базы изменился"
        }
    }
}

// MARK: - Разбор list_v2.json

enum DatabaseParser {
    struct Parsed {
        var replacements: [String: ReplacementEntry]
        var meta: [String: TrackMeta]
        var albums: [RestoredAlbum]
    }

    /// Повторяет разбор из веб-версии: хранилища источников по порядку,
    /// при совпадении id побеждает первая запись.
    static func parse(_ data: Data) throws -> Parsed {
        guard
            let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let sources = root["sources"] as? [[String: Any]]
        else { throw DatabaseError.format }

        var replacements: [String: ReplacementEntry] = [:]
        var meta: [String: TrackMeta] = [:]
        var albums: [RestoredAlbum] = []

        for source in sources {
            if let tracks = source["tracks"] as? [String: Any] {
                for (id, value) in tracks {
                    guard let t = value as? [String: Any] else { continue }
                    var m = TrackMeta(title: t["title"] as? String ?? "", artists: [], cover: t["coverUri"] as? String)
                    if let artists = t["artists"] as? [[String: Any]] {
                        m.artists = artists.compactMap { $0["name"] as? String }
                    }
                    if let fc = t["__fckCensor"] as? [String: Any], let lyrics = fc["lyrics"] as? String {
                        m.lyricsURL = normalized(lyrics)
                    }
                    meta[id] = m
                }
            }

            if let list = source["albums"] as? [String: Any] {
                for (id, value) in list {
                    guard let a = value as? [String: Any] else { continue }
                    var ids: [String] = []
                    if let volumes = a["volumes"] as? [[Any]] {
                        for volume in volumes {
                            for item in volume {
                                if let num = item as? Int { ids.append(String(num)) }
                                else if let n = item as? NSNumber { ids.append(n.stringValue) }
                                else if let d = item as? [String: Any], let tid = stringID(d["id"]) { ids.append(tid) }
                            }
                        }
                    }
                    let artists = (a["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
                    let year: Int? = {
                        if let y = a["year"] as? Int { return y }
                        if let date = a["releaseDate"] as? String, date.count >= 4 { return Int(date.prefix(4)) }
                        return nil
                    }()
                    albums.append(RestoredAlbum(
                        id: id,
                        title: a["title"] as? String ?? "Альбом \(id)",
                        artists: artists,
                        cover: a["coverUri"] as? String,
                        year: year,
                        trackIDs: ids
                    ))
                }
            }

            let storages = source["tracksStorages"] as? [[String: Any]] ?? []
            for storage in storages {
                let template = storage["urlTemplate"] as? String
                if let tracks = storage["tracks"] as? [String: Any] {
                    for (id, value) in tracks {
                        guard replacements[id] == nil else { continue }
                        if let url = replacementURL(from: value, template: template, id: id) {
                            replacements[id] = ReplacementEntry(url: url, durationMs: duration(of: value))
                        }
                    }
                }
                if let trackIDs = storage["trackIds"] as? [Any], let template {
                    for item in trackIDs {
                        let entry = item as? [String: Any]
                        let id = stringID(entry?["id"]) ?? stringID(item)
                        guard let id, !id.isEmpty, replacements[id] == nil else { continue }
                        var raw = template.replacingOccurrences(of: "%%", with: id)
                        if !raw.contains("://") { raw = "https://" + raw }
                        if let v = entry?["v"] as? String {
                            raw += (raw.contains("?") ? "&" : "?") + "v=" + v
                        }
                        guard let url = URL(string: raw) else { continue }
                        let duration = entry?["durationMs"] as? Int ?? 0
                        replacements[id] = ReplacementEntry(url: url, durationMs: duration)
                    }
                }
            }
        }

        albums.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        return Parsed(replacements: replacements, meta: meta, albums: albums)
    }

    private static func replacementURL(from value: Any, template: String?, id: String) -> URL? {
        if let s = value as? String {
            var raw = s
            if !raw.contains("://"), let template { raw = template.replacingOccurrences(of: "%%", with: raw) }
            if !raw.contains("://") { raw = "https://" + raw }
            return URL(string: raw)
        }
        if let d = value as? [String: Any] {
            var raw: String?
            if let s = d["url"] as? String {
                raw = s.contains("://") ? s : (template?.replacingOccurrences(of: "%%", with: s) ?? s)
            } else if let n = d["id"] { raw = template?.replacingOccurrences(of: "%%", with: stringID(n) ?? "") }
            guard var s = raw else { return nil }
            if !s.contains("://") { s = "https://" + s }
            if let v = d["v"] as? String { s += (s.contains("?") ? "&" : "?") + "v=" + v }
            return URL(string: s)
        }
        if let n = value as? NSNumber, let template {
            return URL(string: "https://" + template.replacingOccurrences(of: "%%", with: n.stringValue))
        }
        return nil
    }

    private static func duration(of value: Any) -> Int {
        (value as? [String: Any])?["durationMs"] as? Int ?? 0
    }

    private static func stringID(_ value: Any?) -> String? {
        switch value {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        case let i as Int: return String(i)
        default: return nil
        }
    }

    private static func normalized(_ raw: String) -> URL? {
        var s = raw
        if !s.contains("://") { s = "https://" + s }
        return URL(string: s)
    }
}

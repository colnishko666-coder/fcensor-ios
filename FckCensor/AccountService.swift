import Foundation

/// Аккаунт Яндекса: профиль, «Мне нравится», плейлисты.
@MainActor
final class AccountService: ObservableObject {
    @Published private(set) var token: String?
    @Published private(set) var profile: Profile?
    @Published private(set) var likes: [Song] = []
    @Published private(set) var playlists: [Playlist] = []
    @Published private(set) var state: LoadState = .idle
    @Published private(set) var errorText: String?

    private let base = "https://api.music.yandex.net"
    private let tokenKey = "yandex-oauth-token"
    private weak var database: ReplacementDatabase?

    struct Profile: Hashable {
        var uid: String
        var name: String
        var login: String?
        var avatar: String?
        var hasPlus: Bool
    }

    struct Playlist: Identifiable, Hashable {
        let id: String
        let kind: Int
        let ownerUID: String
        let title: String
        let trackCount: Int
        let cover: String?
    }

    init() {
        token = Keychain.read(tokenKey)
    }

    func attach(database: ReplacementDatabase) {
        self.database = database
    }

    var isLoggedIn: Bool { token != nil }

    // MARK: - Вход и выход

    func signIn(token newToken: String) async {
        token = newToken
        Keychain.save(newToken, for: tokenKey)
        await refreshAll()
    }

    func signOut() {
        token = nil
        profile = nil
        likes = []
        playlists = []
        state = .idle
        errorText = nil
        Keychain.delete(tokenKey)
    }

    /// Синхронизация: профиль, «Мне нравится», плейлисты.
    func refreshAll() async {
        guard token != nil else { return }
        if state != .loading { state = .loading }
        errorText = nil
        do {
            let p = try await loadProfile()
            profile = p
            async let liked = loadLikes(uid: p.uid)
            async let lists = loadPlaylists(uid: p.uid)
            likes = (try? await liked) ?? []
            playlists = (try? await lists) ?? []
            state = .loaded
        } catch {
            state = .failed(Self.message(error))
            errorText = Self.message(error)
        }
    }

    // MARK: - Профиль

    private func loadProfile() async throws -> Profile {
        let json = try await get("/account/status")
        guard let result = json["result"] as? [String: Any],
              let account = result["account"] as? [String: Any],
              let uid = Self.string(account["uid"]) else {
            throw AccountError.format
        }
        let name = (account["displayName"] as? String)
            ?? (account["fullName"] as? String)
            ?? (account["login"] as? String)
            ?? "Профиль"

        var plus = false
        if let p = result["plus"] as? [String: Any] {
            plus = p["hasPlus"] as? Bool ?? false
        }

        return Profile(uid: uid, name: name,
                       login: account["login"] as? String,
                       avatar: account["avatarUrl"] as? String,
                       hasPlus: plus)
    }

    // MARK: - Лайки и плейлисты

    private func loadLikes(uid: String) async throws -> [Song] {
        let json = try await get("/users/\(uid)/likes/tracks")
        guard let result = json["result"] as? [String: Any],
              let library = result["library"] as? [String: Any],
              let refs = library["tracks"] as? [[String: Any]] else { return [] }
        let ids = refs.compactMap { Self.string($0["id"]) }
        return try await songs(ids: ids)
    }

    private func loadPlaylists(uid: String) async throws -> [Playlist] {
        let json = try await get("/users/\(uid)/playlists/list")
        guard let result = json["result"] as? [[String: Any]] else { return [] }
        return result.compactMap { item in
            guard let kind = item["kind"] as? Int else { return nil }
            let owner = (item["owner"] as? [String: Any]).flatMap { Self.string($0["uid"]) } ?? uid
            let cover = (item["cover"] as? [String: Any])?["uri"] as? String
            return Playlist(
                id: "\(owner)-\(kind)",
                kind: kind,
                ownerUID: owner,
                title: item["title"] as? String ?? "Плейлист",
                trackCount: item["trackCount"] as? Int ?? 0,
                cover: cover
            )
        }
    }

    /// Треки плейлиста.
    func tracks(in playlist: Playlist) async -> [Song] {
        do {
            let json = try await get("/users/\(playlist.ownerUID)/playlists/\(playlist.kind)")
            guard let result = json["result"] as? [String: Any],
                  let refs = result["tracks"] as? [[String: Any]] else { return [] }
            let ids = refs.compactMap { Self.string($0["id"]) }
            return try await songs(ids: ids)
        } catch {
            return []
        }
    }

    /// Метаданные треков пачками, с подстановкой файлов из базы.
    private func songs(ids: [String]) async throws -> [Song] {
        guard !ids.isEmpty else { return [] }
        var out: [Song] = []
        var index = 0
        while index < ids.count {
            let chunk = Array(ids[index ..< min(index + 100, ids.count)])
            index += 100
            let json = try await get("/tracks?track-ids=\(chunk.joined(separator: ","))")
            guard let result = json["result"] as? [[String: Any]] else { continue }
            for item in result {
                if let song = Self.song(from: item, database: database) { out.append(song) }
            }
        }
        return out
    }

    // MARK: - Сеть

    private func get(_ path: String) async throws -> [String: Any] {
        guard let token else { throw AccountError.notAuthorized }
        guard let url = URL(string: base + path) else { throw AccountError.format }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("FckCensor-iOS/1.0", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AccountError.network }
        if http.statusCode == 401 { throw AccountError.expired }
        guard http.statusCode == 200 else { throw AccountError.http(http.statusCode) }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AccountError.format
        }
        return json
    }

    // MARK: - Преобразование

    @MainActor
    static func song(from item: [String: Any], database: ReplacementDatabase?) -> Song? {
        guard let id = string(item["realId"] ?? item["id"]), !id.isEmpty else { return nil }
        let artists = (item["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
        let album = (item["albums"] as? [[String: Any]])?.first
        let cover = (item["coverUri"] as? String) ?? (album?["coverUri"] as? String)
        let replacement = database?.entry(for: id)
        return Song(
            id: id,
            title: item["title"] as? String ?? "Без названия",
            version: item["version"] as? String,
            artists: artists,
            albumTitle: album?["title"] as? String,
            cover: cover,
            durationMs: item["durationMs"] as? Int ?? 0,
            replacementURL: replacement?.url,
            inCatalog: item["available"] as? Bool ?? true
        )
    }

    static func string(_ value: Any?) -> String? {
        switch value {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        default: return nil
        }
    }

    static func message(_ error: Error) -> String {
        guard let e = error as? AccountError else { return "ошибка сети" }
        return e.text
    }
}

enum AccountError: Error {
    case notAuthorized, expired, network, format
    case http(Int)

    var text: String {
        switch self {
        case .notAuthorized: return "нужно войти в аккаунт"
        case .expired: return "вход истёк — войди заново"
        case .network: return "нет связи с Яндекс Музыкой"
        case .format: return "неожиданный ответ Яндекса"
        case .http(let code): return "Яндекс ответил HTTP \(code)"
        }
    }
}

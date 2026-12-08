import SwiftUI

/// Главная: приветствие, поиск, фильтр «только без цензуры», альбомы и треки.
struct HomeScreen: View {
    @EnvironmentObject private var database: ReplacementDatabase
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var catalog = CatalogService(database: ReplacementDatabase())

    @State private var query = ""
    @State private var attached = false
    @State private var results: [Song] = []
    @State private var searching = false
    @State private var searchError: String?
    @State private var albums: [Album] = []
    @State private var featured: [Song] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    greeting
                    SearchField(text: $query, placeholder: "Трек, исполнитель, альбом") {
                        runSearch()
                    }
                    filterRow

                    if !query.isEmpty {
                        resultsBlock
                    } else {
                        albumsBlock
                        featuredBlock
                        databaseLink
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 2)
                .padding(.bottom, 26)
            }
            .scrollIndicators(.hidden)
            .background(AuroraBackground())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        DatabaseScreen()
                    } label: {
                        Image(systemName: "externaldrive.fill")
                    }
                }
            }
        }
        .miniPlayer()
        .task(id: database.replacedCount) {
            if !attached {
                attached = true
                catalog.attach(database: database)
            }
            guard database.replacedCount > 0 else { return }
            albums = catalog.restoredAlbums()
            featured = Array(catalog.databaseSongs().filter(\.isRestored).shuffled().prefix(14))
        }
    }

    // MARK: - Шапка

    private var greeting: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(greetingText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("FckCensor")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.brand)
            Text("\(database.replacedCount) треков без цензуры · \(database.restoredAlbumCount) альбомов")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 4)
    }

    private var greetingText: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Доброе утро"
        case 12..<18: return "Добрый день"
        case 18..<23: return "Добрый вечер"
        default: return "Доброй ночи"
        }
    }

    private var filterRow: some View {
        HStack(spacing: 10) {
            FilterChip(title: "Только без цензуры",
                       icon: "checkmark.seal",
                       isOn: $settings.uncensoredOnly)
            Spacer()
            if searching { ProgressView().controlSize(.small) }
        }
    }

    // MARK: - Результаты поиска

    private var resultsBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Результаты").font(.headline)
            if let searchError {
                Text(searchError).font(.caption).foregroundStyle(.orange)
            }
            let shown = settings.filter(results)
            if shown.isEmpty {
                Text(searching
                     ? "Ищу…"
                     : (settings.uncensoredOnly
                        ? "Без цензуры ничего не нашлось. Выключи фильтр, чтобы увидеть весь каталог."
                        : "Ничего не нашлось."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(shown) { song in
                    SongRow(song: song) { player.play(song, queue: shown) }
                }
            }
        }
    }

    // MARK: - Альбомы

    private var albumsBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Восстановленные альбомы").font(.headline)
                Spacer()
                NavigationLink("Все") { RestoredAlbumsScreen() }
                    .font(.caption.weight(.semibold))
            }
            if albums.isEmpty {
                Text(database.state == .loading ? "Загружаю базу…" : "База пуста — обнови её в настройках.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(albums.prefix(12)) { album in
                            NavigationLink {
                                AlbumScreen(album: album)
                            } label: {
                                AlbumCard(album: album)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollClipDisabled()
            }
        }
    }

    private var featuredBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Послушать без цензуры").font(.headline)
                Spacer()
                if !featured.isEmpty {
                    Button {
                        if let first = featured.first {
                            player.play(first, queue: featured)
                        }
                    } label: {
                        Label("Играть", systemImage: "play.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
            if featured.isEmpty {
                Text("Пока нечего показать.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(featured.prefix(8)) { song in
                    SongRow(song: song) { player.play(song, queue: featured) }
                }
            }
        }
    }

    private var databaseLink: some View {
        NavigationLink {
            DatabaseScreen()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "externaldrive.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Вся база замен").font(.subheadline.weight(.semibold))
                    Text("Поиск по всем \(database.replacedCount) записям")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .glassCard(corner: 16)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Поиск

    private func runSearch() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            results = []
            return
        }
        searching = true
        searchError = nil
        Task {
            await catalog.search(text)
            results = catalog.songs
            searchError = catalog.errorText
            searching = false
        }
    }
}

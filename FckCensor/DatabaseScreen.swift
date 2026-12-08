import SwiftUI

/// База замен: сколько записей, обновление, локальный поиск.
struct DatabaseScreen: View {
    @EnvironmentObject private var database: ReplacementDatabase
    @EnvironmentObject private var player: PlayerService
    @StateObject private var catalog = CatalogService(database: ReplacementDatabase())

    @State private var query = ""
    @State private var attached = false
    @State private var refreshing = false
    @State private var showAlbums = false

    private var results: [Song] {
        query.isEmpty ? [] : database.searchLocal(query)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        stat("Треков", "\(database.replacedCount)")
                        Divider()
                        stat("Альбомов", "\(database.restoredAlbumCount)")
                    }
                    .padding(.vertical, 6)
                }

                Section {
                    Button {
                        Task {
                            refreshing = true
                            await database.refresh()
                            refreshing = false
                        }
                    } label: {
                        HStack {
                            Label("Обновить базу", systemImage: "arrow.clockwise")
                            Spacer()
                            if refreshing { ProgressView() }
                        }
                    }
                    .disabled(refreshing)

                    if let date = database.updatedAt {
                        LabeledContent("Обновлено", value: date.formatted(date: .abbreviated, time: .shortened))
                    }
                    if let error = database.errorText {
                        Text(error).font(.caption).foregroundStyle(.orange)
                    }
                    NavigationLink {
                        RestoredAlbumsScreen()
                    } label: {
                        Label("Восстановленные альбомы", systemImage: "square.stack")
                    }
                } header: {
                    Text("База замен")
                } footer: {
                    Text("База FkCensorData — те же записи, что у десктопной версии.")
                }

                if !results.isEmpty {
                    Section("Найдено в базе") {
                        ForEach(results) { song in
                            SongRow(song: song) { player.play(song, queue: results) }
                        }
                    }
                }
            }
            .navigationTitle("База")
            .searchable(text: $query, prompt: "Поиск по базе")
            .overlay {
                if query.isEmpty {
                    ContentUnavailableView {
                        Label("Найди по базе", systemImage: "externaldrive")
                    } description: {
                        Text("Ищи по названию или исполнителю.")
                    }
                    .offset(y: 120)
                }
            }
        }
        .task {
            if !attached {
                attached = true
                catalog.attach(database: database)
            }
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.bold().monospacedDigit())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Альбомы, которых нет в каталоге, но которые есть в базе.
struct RestoredAlbumsScreen: View {
    @EnvironmentObject private var database: ReplacementDatabase
    @EnvironmentObject private var player: PlayerService
    @StateObject private var catalog = CatalogService(database: ReplacementDatabase())
    @State private var attached = false

    var body: some View {
        List(catalog.restoredAlbums()) { album in
            NavigationLink {
                AlbumScreen(album: album)
            } label: {
                HStack(spacing: 12) {
                    CoverView(url: coverLink(album.cover, size: 200), size: 54)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(album.title).lineLimit(1)
                        Text(album.artistLine).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        Text("\(album.trackCount) треков").font(.caption).foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .navigationTitle("Альбомы")
        .task {
            if !attached {
                attached = true
                catalog.attach(database: database)
            }
        }
    }
}

/// Экран альбома.
struct AlbumScreen: View {
    let album: Album
    @EnvironmentObject private var player: PlayerService
    @StateObject private var catalog = CatalogService(database: ReplacementDatabase())
    @State private var tracks: [Song] = []
    @State private var loading = true
    @State private var attached = false
    @EnvironmentObject private var database: ReplacementDatabase

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    CoverView(url: coverLink(album.cover, size: 400), size: 96, corner: 12)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(album.title).font(.headline)
                        Text(album.artistLine).font(.subheadline).foregroundStyle(.secondary)
                        Text("\(album.year.map(String.init) ?? "—") · \(tracks.count) треков")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                }
                .padding(.vertical, 6)
                Button {
                    if let first = tracks.first { player.play(first, queue: tracks) }
                } label: {
                    Label("Слушать", systemImage: "play.fill")
                }
                .disabled(tracks.isEmpty)
            }

            Section {
                if loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if tracks.isEmpty {
                    Text("Треки не загрузились").foregroundStyle(.secondary)
                } else {
                    ForEach(tracks) { song in
                        SongRow(song: song) { player.play(song, queue: tracks) }
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !attached {
                attached = true
                catalog.attach(database: database)
            }
            tracks = await catalog.albumTracks(id: album.id)
            loading = false
        }
    }
}

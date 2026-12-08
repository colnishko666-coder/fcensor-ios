import SwiftUI

/// База замен: статистика, обновление и локальный поиск.
/// Показывается внутри стека «Главной», поэтому своего NavigationStack не имеет.
struct DatabaseScreen: View {
    @EnvironmentObject private var database: ReplacementDatabase
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var settings: AppSettings

    @State private var query = ""
    @State private var refreshing = false

    private var results: [Song] {
        guard !query.isEmpty else { return [] }
        return settings.filter(database.searchLocal(query))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                statsCard
                SearchField(text: $query, placeholder: "Поиск по базе") {}

                HStack(spacing: 10) {
                    FilterChip(title: "Только без цензуры",
                               icon: "checkmark.seal",
                               isOn: $settings.uncensoredOnly)
                    Spacer()
                }

                if query.isEmpty {
                    NavigationLink {
                        RestoredAlbumsScreen()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "square.stack.3d.up.fill")
                                .foregroundStyle(Theme.accent)
                            Text("Восстановленные альбомы")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .glassCard(corner: 16)
                    }
                    .buttonStyle(.plain)
                } else if results.isEmpty {
                    Text("В базе ничего не нашлось.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                } else {
                    Text("Найдено: \(results.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(results) { song in
                        SongRow(song: song) { player.play(song, queue: results) }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(AuroraBackground())
        .navigationTitle("База замен")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var statsCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 0) {
                stat("Треков", "\(database.replacedCount)")
                Rectangle().fill(Theme.stroke).frame(width: 1, height: 38)
                stat("Альбомов", "\(database.restoredAlbumCount)")
            }

            Button {
                Task {
                    refreshing = true
                    await database.refresh()
                    refreshing = false
                }
            } label: {
                HStack(spacing: 8) {
                    if refreshing {
                        ProgressView().controlSize(.small).tint(.white)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text(refreshing ? "Обновляю…" : "Обновить базу")
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(Theme.brand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .disabled(refreshing)

            if let date = database.updatedAt {
                Text("Обновлено \(date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if let error = database.errorText {
                Text(error).font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(16)
        .glassCard(corner: 20)
        .padding(.top, 6)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.title2.weight(.bold).monospacedDigit())
                .foregroundStyle(Theme.brand)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Альбомы, которых нет в каталоге, но которые есть в базе.
struct RestoredAlbumsScreen: View {
    @EnvironmentObject private var database: ReplacementDatabase
    @StateObject private var catalog = CatalogService(database: ReplacementDatabase())
    @State private var attached = false
    @State private var albums: [Album] = []

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(albums) { album in
                    NavigationLink {
                        AlbumScreen(album: album)
                    } label: {
                        HStack(spacing: 12) {
                            CoverView(url: coverLink(album.cover, size: 200), size: 56, corner: 12)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(album.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Text(album.artistLine)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Text("\(album.trackCount) треков")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary.opacity(0.8))
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(AuroraBackground())
        .navigationTitle("Альбомы")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !attached {
                attached = true
                catalog.attach(database: database)
            }
            albums = catalog.restoredAlbums()
        }
    }
}

/// Экран альбома.
struct AlbumScreen: View {
    let album: Album
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var database: ReplacementDatabase
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var catalog = CatalogService(database: ReplacementDatabase())
    @State private var tracks: [Song] = []
    @State private var loading = true
    @State private var attached = false

    private var shown: [Song] { settings.filter(tracks) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 30)
                } else if shown.isEmpty {
                    Text(settings.uncensoredOnly
                         ? "С фильтром «без цензуры» в этом альбоме пусто."
                         : "Треков нет или они недоступны.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(shown) { song in
                        SongRow(song: song) { player.play(song, queue: shown) }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(AuroraBackground())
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

    private var header: some View {
        VStack(spacing: 12) {
            CoverView(url: coverLink(album.cover, size: 600), size: 190, corner: 20)
                .shadow(color: Theme.violet.opacity(0.4), radius: 22, y: 12)
            VStack(spacing: 4) {
                Text(album.title)
                    .font(.title3.weight(.bold))
                    .multilineTextAlignment(.center)
                Text(album.artistLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("\(album.year.map(String.init) ?? "—") · \(tracks.count) треков")
                    .font(.caption)
                    .foregroundStyle(.secondary.opacity(0.8))
            }
            Button {
                let queue = shown.isEmpty ? tracks : shown
                if let first = queue.first { player.play(first, queue: queue) }
            } label: {
                Label("Слушать", systemImage: "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.brand, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .disabled(tracks.isEmpty)
            .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }
}

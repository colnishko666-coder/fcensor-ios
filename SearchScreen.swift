import SwiftUI

/// Поиск по каталогу и базе замен.
struct SearchScreen: View {
    @EnvironmentObject private var database: ReplacementDatabase
    @EnvironmentObject private var player: PlayerService
    @StateObject private var catalog = CatalogService(database: ReplacementDatabase())

    @State private var query = ""
    @State private var attached = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Group {
                if catalog.state == .loading && catalog.songs.isEmpty {
                    ProgressView("Ищу…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if catalog.songs.isEmpty {
                    ContentUnavailableView {
                        Label("Найди трек", systemImage: "magnifyingglass")
                    } description: {
                        Text("Поиск идёт по каталогу Яндекс Музыки и по базе версий без цензуры.")
                    }
                } else {
                    List(catalog.songs) { song in
                        SongRow(song: song) {
                            player.play(song, queue: catalog.songs)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Поиск")
            .searchable(text: $query, prompt: "Трек, исполнитель, альбом")
            .onSubmit(of: .search) { run() }
            .onChange(of: query) { _, value in
                if value.isEmpty { catalog.songs = [] }
            }
            .overlay(alignment: .bottom) {
                if let error = catalog.errorText, !catalog.songs.isEmpty {
                    Text(error)
                        .font(.caption)
                        .padding(8)
                        .background(.thinMaterial, in: Capsule())
                        .padding(.bottom, 8)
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

    private func run() {
        focused = false
        Task { await catalog.search(query) }
    }
}

/// Строка трека в списке.
struct SongRow: View {
    let song: Song
    var action: () -> Void

    @EnvironmentObject private var player: PlayerService

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                CoverView(url: coverLink(song.cover, size: 200), size: 54)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(song.displayTitle)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if song.isRestored {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.caption2)
                                .foregroundStyle(.green)
                        }
                    }
                    Text(song.artistLine)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let album = song.albumTitle, !album.isEmpty {
                        Text(album)
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if song.duration > 0 {
                    Text(timeText(song.duration))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!song.isRestored)
        .opacity(song.isRestored ? 1 : 0.45)
    }

    private func timeText(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

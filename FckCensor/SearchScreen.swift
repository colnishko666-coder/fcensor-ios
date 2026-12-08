import SwiftUI

/// Поиск по каталогу и базе замен.
struct SearchScreen: View {
    @EnvironmentObject private var database: ReplacementDatabase
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var catalog = CatalogService(database: ReplacementDatabase())

    @State private var query = ""
    @State private var attached = false
    @State private var searching = false

    private var shown: [Song] { settings.filter(catalog.songs) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    SearchField(text: $query, placeholder: "Трек, исполнитель, альбом") {
                        run()
                    }

                    HStack(spacing: 10) {
                        FilterChip(title: "Только без цензуры",
                                   icon: "checkmark.seal",
                                   isOn: $settings.uncensoredOnly)
                        Spacer()
                        if searching { ProgressView().controlSize(.small) }
                    }

                    if let error = catalog.errorText, !catalog.songs.isEmpty {
                        Text(error).font(.caption).foregroundStyle(.orange)
                    }

                    if catalog.songs.isEmpty {
                        emptyState
                    } else if shown.isEmpty {
                        Text("С фильтром «без цензуры» ничего не нашлось.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Найдено: \(shown.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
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
            .navigationTitle("Поиск")
            .navigationBarTitleDisplayMode(.inline)
        }
        .miniPlayer()
        .task {
            if !attached {
                attached = true
                catalog.attach(database: database)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "waveform.badge.magnifyingglass")
                .font(.system(size: 44))
                .foregroundStyle(Theme.brand)
            Text("Найди трек")
                .font(.headline)
            Text("Поиск идёт по каталогу Яндекс Музыки и по базе версий без цензуры одновременно.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }

    private func run() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            catalog.clear()
            return
        }
        searching = true
        Task {
            await catalog.search(text)
            searching = false
        }
    }
}

/// Строка трека в списке.
struct SongRow: View {
    let song: Song
    var action: () -> Void

    @EnvironmentObject private var player: PlayerService
    @State private var pressed = false

    private var isCurrent: Bool { player.current?.id == song.id }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    CoverView(url: coverLink(song.cover, size: 200), size: 52, corner: 10)
                    if isCurrent {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(.black.opacity(0.45))
                        EqualizerBars(active: player.isPlaying)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(song.displayTitle)
                            .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                            .foregroundStyle(isCurrent ? Theme.accent : .primary)
                            .lineLimit(1)
                        if song.isRestored {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.caption2)
                                .foregroundStyle(Theme.mint)
                        }
                    }
                    Text(song.artistLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let album = song.albumTitle, !album.isEmpty {
                        Text(album)
                            .font(.caption2)
                            .foregroundStyle(.secondary.opacity(0.75))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if song.duration > 0 {
                    Text(mmss(song.duration))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 7)
            .padding(.horizontal, 10)
            .background {
                if isCurrent {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.violet.opacity(0.12))
                }
            }
            .contentShape(Rectangle())
            .scaleEffect(pressed ? 0.98 : 1)
        }
        .buttonStyle(.plain)
        .disabled(!song.isRestored)
        .opacity(song.isRestored ? 1 : 0.40)
        .animation(.easeOut(duration: 0.15), value: pressed)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in pressed = true }
                .onEnded { _ in pressed = false }
        )
        .contextMenu {
            if song.isRestored {
                Button {
                    player.play(song, queue: [song])
                } label: {
                    Label("Играть", systemImage: "play.fill")
                }
            }
        }
    }
}

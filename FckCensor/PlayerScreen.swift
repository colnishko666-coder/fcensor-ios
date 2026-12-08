import SwiftUI

/// Мини-плеер над таб-баром.
struct MiniPlayerBar: View {
    @EnvironmentObject private var player: PlayerService
    @State private var expanded = false

    var body: some View {
        if let song = player.current {
            Button {
                expanded = true
            } label: {
                HStack(spacing: 10) {
                    CoverView(url: coverLink(song.cover, size: 200), size: 40, corner: 6)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.displayTitle).font(.subheadline).lineLimit(1)
                        Text(song.artistLine).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    if player.isLoading {
                        ProgressView()
                    } else {
                        Button {
                            player.toggle()
                        } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.bar)
            }
            .buttonStyle(.plain)
            .overlay(alignment: .bottom) {
                GeometryReader { geo in
                    Rectangle()
                        .fill(Color.accentColor)
                        .frame(width: geo.size.width * player.progress, height: 2)
                }
                .frame(height: 2)
            }
            .sheet(isPresented: $expanded) {
                PlayerScreen()
            }
        }
    }
}

/// Полноэкранный плеер.
struct PlayerScreen: View {
    @EnvironmentObject private var player: PlayerService
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer(minLength: 8)
                if let song = player.current {
                    CoverView(url: coverLink(song.cover, size: 800), size: 280, corner: 16)
                        .shadow(radius: 12, y: 6)
                    VStack(spacing: 6) {
                        Text(song.displayTitle).font(.title2.bold()).multilineTextAlignment(.center)
                        Text(song.artistLine).font(.subheadline).foregroundStyle(.secondary)
                        if let album = song.albumTitle {
                            Text(album).font(.caption).foregroundStyle(.secondary)
                        }
                        if song.isRestored {
                            Label("Версия без цензуры", systemImage: "checkmark.seal.fill")
                                .font(.caption2)
                                .foregroundStyle(.green)
                        } else {
                            Label("Версии без цензуры нет в базе", systemImage: "exclamationmark.triangle")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }
                    .padding(.horizontal)

                    ProgressView(value: player.progress)
                        .padding(.horizontal, 32)

                    HStack(spacing: 44) {
                        Button { player.playPrevious() } label: {
                            Image(systemName: "backward.fill").font(.title2)
                        }
                        Button { player.toggle() } label: {
                            Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 68))
                        }
                        Button { player.playNext() } label: {
                            Image(systemName: "forward.fill").font(.title2)
                        }
                    }
                    .buttonStyle(.plain)

                    if let error = player.errorText {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                }
                Spacer()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                }
            }
        }
    }
}

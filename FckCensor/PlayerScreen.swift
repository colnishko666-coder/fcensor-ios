import SwiftUI

/// Мини-плеер над таб-баром. Высота фиксирована, чтобы при старте трека
/// он не раздувался на весь экран, а плавно выезжал снизу.
struct MiniPlayerBar: View {
    @EnvironmentObject private var player: PlayerService
    @State private var expanded = false

    private var visible: Bool { player.current != nil }

    var body: some View {
        VStack(spacing: 0) {
            if let song = player.current {
                bar(song)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(height: visible ? 58 : 0)
        .clipped()
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: visible)
    }

    private func bar(_ song: Song) -> some View {
        Button {
            expanded = true
        } label: {
            HStack(spacing: 11) {
                ZStack {
                    CoverView(url: coverLink(song.cover, size: 200), size: 42, corner: 10)
                    if player.isLoading {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(.black.opacity(0.45))
                        ProgressView().tint(.white).controlSize(.small)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(song.displayTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(song.artistLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if player.isPlaying {
                    EqualizerBars(active: true)
                }

                Button {
                    player.toggle()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    player.playNext()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 34, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .glassCard(corner: 16)
            .overlay(alignment: .bottom) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.10))
                        Capsule()
                            .fill(Theme.brand)
                            .frame(width: max(0, geo.size.width * player.progress))
                    }
                }
                .frame(height: 2.5)
                .padding(.horizontal, 20)
                .padding(.bottom, 3)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $expanded) {
            PlayerScreen()
        }
    }
}

/// Полноэкранный плеер.
struct PlayerScreen: View {
    @EnvironmentObject private var player: PlayerService
    @Environment(\.dismiss) private var dismiss
    @State private var dragValue: Double?
    @State private var showQueue = false

    var body: some View {
        ZStack {
            AuroraBackground()

            if let song = player.current {
                backdrop(song)

                VStack(spacing: 0) {
                    header(song)
                    Spacer(minLength: 6)
                    artwork(song)
                    Spacer(minLength: 12)
                    titles(song)
                    scrubber
                    controls
                    Spacer(minLength: 6)
                    if !player.upNext.isEmpty { upNextBlock }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 14)
            }
        }
        .sheet(isPresented: $showQueue) {
            QueueScreen()
        }
    }

    // MARK: - Фон из обложки

    private func backdrop(_ song: Song) -> some View {
        AsyncImage(url: coverLink(song.cover, size: 200)) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Color.clear
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .blur(radius: 70)
        .opacity(0.35)
        .overlay { Color.black.opacity(0.35) }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.6), value: song.id)
    }

    // MARK: - Части

    private func header(_ song: Song) -> some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 38, height: 38)
                    .glassCard(corner: 19)
            }
            .buttonStyle(.plain)

            Spacer()

            VStack(spacing: 1) {
                Text(song.isRestored ? "БЕЗ ЦЕНЗУРЫ" : "ОРИГИНАЛ")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(song.isRestored ? Theme.mint : .secondary)
                if player.isShuffled {
                    Text("перемешано")
                        .font(.caption2)
                        .foregroundStyle(Theme.accent)
                }
            }

            Spacer()

            Button {
                showQueue = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 38, height: 38)
                    .glassCard(corner: 19)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 10)
    }

    private func artwork(_ song: Song) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(Theme.brandSoft)
                .frame(width: 290, height: 290)
                .blur(radius: 40)
                .scaleEffect(player.isPlaying ? 1.05 : 0.94)
                .animation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true),
                           value: player.isPlaying)

            CoverView(url: coverLink(song.cover, size: 800), size: 278, corner: 26)
                .shadow(color: .black.opacity(0.5), radius: 28, y: 18)
                .scaleEffect(player.isPlaying ? 1 : 0.93)
                .animation(.spring(response: 0.55, dampingFraction: 0.75), value: player.isPlaying)
                .overlay(alignment: .bottomTrailing) {
                    if song.isRestored {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 26))
                            .foregroundStyle(Theme.mint)
                            .padding(10)
                            .background(.ultraThinMaterial, in: Circle())
                            .offset(x: 6, y: 6)
                    }
                }
        }
        .frame(height: 296)
    }

    private func titles(_ song: Song) -> some View {
        VStack(spacing: 5) {
            Text(song.displayTitle)
                .font(.title3.weight(.bold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Text(song.artistLine)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let album = song.albumTitle, !album.isEmpty {
                Text(album)
                    .font(.caption2)
                    .foregroundStyle(.secondary.opacity(0.7))
                    .lineLimit(1)
            }
            if let error = player.errorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                    .padding(.top, 3)
            }
        }
        .padding(.horizontal, 10)
    }

    private var scrubber: some View {
        VStack(spacing: 5) {
            GeometryReader { geo in
                let value = dragValue ?? player.progress
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.14))
                        .frame(height: 6)
                    Capsule()
                        .fill(Theme.brand)
                        .frame(width: max(0, geo.size.width * value), height: 6)
                    Circle()
                        .fill(.white)
                        .frame(width: 15, height: 15)
                        .shadow(color: Theme.violet.opacity(0.7), radius: 6)
                        .offset(x: max(0, geo.size.width * value - 7.5))
                }
                .frame(height: 22)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            dragValue = min(max(0, gesture.location.x / geo.size.width), 1)
                        }
                        .onEnded { gesture in
                            let fraction = min(max(0, gesture.location.x / geo.size.width), 1)
                            player.seek(to: fraction)
                            dragValue = nil
                        }
                )
            }
            .frame(height: 22)

            HStack {
                Text(mmss(dragValue.map { $0 * player.duration } ?? player.elapsed))
                Spacer()
                Text(mmss(player.duration))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .padding(.top, 16)
    }

    private var controls: some View {
        HStack(spacing: 0) {
            Button {
                player.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(player.isShuffled ? Theme.accent : .secondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                player.playPrevious()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 26))
                    .frame(width: 52, height: 52)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                player.toggle()
            } label: {
                ZStack {
                    Circle()
                        .fill(Theme.brand)
                        .frame(width: 78, height: 78)
                        .shadow(color: Theme.violet.opacity(0.55), radius: 20, y: 8)
                    if player.isLoading {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(.white)
                            .offset(x: player.isPlaying ? 0 : 2)
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .scaleEffect(player.isPlaying ? 1 : 0.97)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: player.isPlaying)

            Button {
                player.playNext()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 26))
                    .frame(width: 52, height: 52)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                player.cycleRepeat()
            } label: {
                Image(systemName: player.repeatMode.icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(player.repeatMode == .off ? .secondary : Theme.accent)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 14)
    }

    private var upNextBlock: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Далее")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("Вся очередь") { showQueue = true }
                    .font(.caption)
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
            }
            ForEach(player.upNext.prefix(2)) { song in
                Button {
                    player.jump(to: song)
                } label: {
                    HStack(spacing: 10) {
                        CoverView(url: coverLink(song.cover, size: 200), size: 32, corner: 8)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(song.displayTitle).font(.caption).lineLimit(1)
                            Text(song.artistLine).font(.caption2)
                                .foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .glassCard(corner: 16)
        .padding(.top, 12)
    }
}

/// Очередь воспроизведения.
struct QueueScreen: View {
    @EnvironmentObject private var player: PlayerService
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 6) {
                    sectionHeader("Сейчас играет")
                    if let song = player.current {
                        row(song, playing: true)
                    }

                    if !player.upNext.isEmpty {
                        sectionHeader("Далее")
                        ForEach(player.upNext) { song in
                            row(song, playing: false)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(AuroraBackground())
            .navigationTitle("Очередь")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        HStack {
            Text(text)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.top, 10)
        .padding(.horizontal, 6)
    }

    private func row(_ song: Song, playing: Bool) -> some View {
        Button {
            if !playing { player.jump(to: song) }
        } label: {
            HStack(spacing: 10) {
                CoverView(url: coverLink(song.cover, size: 200), size: 42, corner: 9)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.displayTitle)
                        .font(.subheadline)
                        .foregroundStyle(playing ? Theme.accent : .primary)
                        .lineLimit(1)
                    Text(song.artistLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if playing { EqualizerBars(active: player.isPlaying) }
            }
            .padding(6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

import SwiftUI

/// «Моё»: профиль Яндекса, «Мне нравится» и плейлисты.
struct LibraryScreen: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var account: AccountService
    @EnvironmentObject private var database: ReplacementDatabase
    @EnvironmentObject private var settings: AppSettings

    @State private var showLogin = false
    @State private var attached = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if account.isLoggedIn {
                        profileCard
                        filterRow
                        likesBlock
                        playlistsBlock
                    } else {
                        signedOut
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(AuroraBackground())
            .navigationTitle("Моё")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if account.isLoggedIn {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button {
                                Task { await account.refreshAll() }
                            } label: {
                                Label("Обновить", systemImage: "arrow.clockwise")
                            }
                            Button(role: .destructive) {
                                account.signOut()
                            } label: {
                                Label("Выйти", systemImage: "rectangle.portrait.and.arrow.right")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }
            .sheet(isPresented: $showLogin) {
                LoginView(
                    onToken: { token in
                        showLogin = false
                        Task { await account.signIn(token: token) }
                    },
                    onCancel: { showLogin = false }
                )
            }
            .refreshable { await account.refreshAll() }
        }
        .miniPlayer()
        .task {
            if !attached {
                attached = true
                account.attach(database: database)
                if account.isLoggedIn, account.profile == nil {
                    await account.refreshAll()
                }
            }
        }
    }

    // MARK: - Без входа

    private var signedOut: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle().fill(Theme.brandSoft).frame(width: 120, height: 120)
                Image(systemName: "person.crop.circle.badge.questionmark")
                    .font(.system(size: 52))
                    .foregroundStyle(.white)
            }
            .padding(.top, 50)

            Text("Войди в Яндекс")
                .font(.title3.weight(.bold))
            Text("Появятся профиль, «Мне нравится» и плейлисты. Треки с версией без цензуры играют сразу.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 26)

            Button {
                showLogin = true
            } label: {
                Label("Войти", systemImage: "person.badge.key.fill")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 32)
                    .padding(.vertical, 13)
                    .background(Theme.brand, in: Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)

            if case .failed(let text) = account.state {
                Text(text).font(.caption).foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Со входом

    private var profileCard: some View {
        HStack(spacing: 14) {
            avatar
            VStack(alignment: .leading, spacing: 3) {
                Text(account.profile?.name ?? "Профиль").font(.headline)
                if let login = account.profile?.login {
                    Text("@\(login)").font(.caption).foregroundStyle(.secondary)
                }
                if account.profile?.hasPlus == true {
                    Text("Плюс")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Theme.sun.opacity(0.22), in: Capsule())
                        .foregroundStyle(Theme.sun)
                }
            }
            Spacer()
            if account.state == .loading { ProgressView().controlSize(.small) }
        }
        .padding(14)
        .glassCard(corner: 20)
        .padding(.top, 6)
    }

    private var filterRow: some View {
        HStack(spacing: 10) {
            FilterChip(title: "Только без цензуры",
                       icon: "checkmark.seal",
                       isOn: $settings.uncensoredOnly)
            Spacer()
        }
    }

    private var likesBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Мне нравится").font(.headline)
                Spacer()
                Text("\(account.likes.count)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            let shown = settings.filter(account.likes)
            if shown.isEmpty {
                Text(account.state == .loading ? "Загружаю…" : "Пока пусто")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                ForEach(shown.prefix(8)) { song in
                    SongRow(song: song) { player.play(song, queue: shown) }
                }
                if shown.count > 8 {
                    NavigationLink {
                        TrackListScreen(title: "Мне нравится", songs: shown)
                    } label: {
                        Text("Все \(shown.count) треков")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
        }
    }

    private var playlistsBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Плейлисты").font(.headline)
            if account.playlists.isEmpty {
                Text(account.state == .loading ? "Загружаю…" : "Плейлистов нет")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                ForEach(account.playlists) { playlist in
                    NavigationLink {
                        PlaylistScreen(playlist: playlist)
                    } label: {
                        HStack(spacing: 12) {
                            CoverView(url: coverLink(playlist.cover, size: 200), size: 52, corner: 12)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(playlist.title)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                Text("\(playlist.trackCount) треков")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var avatar: some View {
        ZStack {
            Circle().fill(Color.secondary.opacity(0.2))
            if let raw = account.profile?.avatar, let url = coverLink(raw, size: 200) {
                AsyncImage(url: url) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    Image(systemName: "person.fill").foregroundStyle(.secondary)
                }
            } else {
                Image(systemName: "person.fill").foregroundStyle(.secondary)
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(Circle())
    }
}

/// Список треков.
struct TrackListScreen: View {
    let title: String
    let songs: [Song]
    @EnvironmentObject private var player: PlayerService

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(songs) { song in
                    SongRow(song: song) { player.play(song, queue: songs) }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(AuroraBackground())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Треки плейлиста.
struct PlaylistScreen: View {
    let playlist: AccountService.Playlist
    @EnvironmentObject private var account: AccountService
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var settings: AppSettings
    @State private var songs: [Song] = []
    @State private var loading = true

    var body: some View {
        Group {
            if loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if songs.isEmpty {
                PlaceholderView(icon: "music.note.list", title: "Пусто",
                                subtitle: "Треков нет или плейлист недоступен.")
            } else {
                let shown = settings.filter(songs)
                ScrollView {
                    LazyVStack(spacing: 6) {
                        if shown.isEmpty {
                            Text("С фильтром «без цензуры» здесь пусто.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        ForEach(shown) { song in
                            SongRow(song: song) { player.play(song, queue: shown) }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
            }
        }
        .background(AuroraBackground())
        .navigationTitle(playlist.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            songs = await account.tracks(in: playlist)
            loading = false
        }
    }
}

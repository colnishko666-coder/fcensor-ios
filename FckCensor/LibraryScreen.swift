import SwiftUI

/// «Моё»: профиль Яндекса, «Мне нравится» и плейлисты.
struct LibraryScreen: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var account: AccountService
    @EnvironmentObject private var database: ReplacementDatabase

    @State private var showLogin = false
    @State private var attached = false

    var body: some View {
        NavigationStack {
            Group {
                if account.isLoggedIn { accountContent } else { signedOut }
            }
            .navigationTitle("Моё")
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
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.system(size: 54))
                .foregroundStyle(.secondary)
            Text("Войди в Яндекс").font(.title3.bold())
            Text("Появятся профиль, «Мне нравится» и плейлисты. Треки с версией без цензуры будут играть сразу.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)
            Button {
                showLogin = true
            } label: {
                Label("Войти", systemImage: "person.badge.key")
                    .padding(.horizontal, 22)
                    .padding(.vertical, 5)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 6)

            if case .failed(let text) = account.state {
                Text(text).font(.caption).foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Со входом

    private var accountContent: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    avatar
                    VStack(alignment: .leading, spacing: 3) {
                        Text(account.profile?.name ?? "Профиль").font(.headline)
                        if let login = account.profile?.login {
                            Text("@\(login)").font(.caption).foregroundStyle(.secondary)
                        }
                        if account.profile?.hasPlus == true {
                            Text("Плюс")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.yellow.opacity(0.25), in: Capsule())
                        }
                    }
                    Spacer()
                    if account.state == .loading { ProgressView() }
                }
                .padding(.vertical, 4)
            }

            if let error = account.errorText {
                Section {
                    Text(error).font(.caption).foregroundStyle(.orange)
                }
            }

            Section("Мне нравится") {
                if account.likes.isEmpty {
                    Text(account.state == .loading ? "Загружаю…" : "Пока пусто")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(account.likes.prefix(25)) { song in
                        SongRow(song: song) { player.play(song, queue: account.likes) }
                    }
                    if account.likes.count > 25 {
                        NavigationLink("Все \(account.likes.count) треков") {
                            TrackListScreen(title: "Мне нравится", songs: account.likes)
                        }
                    }
                }
            }

            Section("Плейлисты") {
                if account.playlists.isEmpty {
                    Text(account.state == .loading ? "Загружаю…" : "Плейлистов нет")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(account.playlists) { playlist in
                        NavigationLink {
                            PlaylistScreen(playlist: playlist)
                        } label: {
                            HStack(spacing: 12) {
                                CoverView(url: coverLink(playlist.cover, size: 200), size: 46)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(playlist.title).lineLimit(1)
                                    Text("\(playlist.trackCount) треков")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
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
        .frame(width: 54, height: 54)
        .clipShape(Circle())
    }
}

/// Список треков.
struct TrackListScreen: View {
    let title: String
    let songs: [Song]
    @EnvironmentObject private var player: PlayerService

    var body: some View {
        List(songs) { song in
            SongRow(song: song) { player.play(song, queue: songs) }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Треки плейлиста.
struct PlaylistScreen: View {
    let playlist: AccountService.Playlist
    @EnvironmentObject private var account: AccountService
    @EnvironmentObject private var player: PlayerService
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
                List(songs) { song in
                    SongRow(song: song) { player.play(song, queue: songs) }
                }
            }
        }
        .navigationTitle(playlist.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            songs = await account.tracks(in: playlist)
            loading = false
        }
    }
}

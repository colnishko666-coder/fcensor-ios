import SwiftUI

/// «Моё»: недавно игравшее и избранное.
struct LibraryScreen: View {
    @EnvironmentObject private var player: PlayerService
    @State private var recent: [Song] = []
    @State private var favorites: [Song] = []

    var body: some View {
        NavigationStack {
            List {
                Section("Недавно игравшее") {
                    if recent.isEmpty {
                        Text("Пока пусто").foregroundStyle(.secondary)
                    } else {
                        ForEach(recent) { song in
                            SongRow(song: song) { player.play(song, queue: recent) }
                        }
                    }
                }
                Section("Избранное") {
                    if favorites.isEmpty {
                        Text("Добавляй треки в поиске").foregroundStyle(.secondary)
                    } else {
                        ForEach(favorites) { song in
                            SongRow(song: song) { player.play(song, queue: favorites) }
                        }
                    }
                }
            }
            .navigationTitle("Моё")
        }
    }
}

/// Настройки: состояние базы, источник, о программе.
struct SettingsScreen: View {
    @EnvironmentObject private var database: ReplacementDatabase

    @State private var cacheSize: String = "—"
    @State private var clearing = false
    @State private var refreshing = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("База замен") {
                        switch database.state {
                        case .idle: Text("не загружена").foregroundStyle(.secondary)
                        case .loading: ProgressView()
                        case .loaded: Text("готова").foregroundStyle(.green)
                        case .failed(let text): Text(text).foregroundStyle(.red)
                        }
                    }
                    LabeledContent("Треков", value: "\(database.replacedCount)")
                    LabeledContent("Альбомов", value: "\(database.restoredAlbumCount)")
                    if let updated = database.updatedAt {
                        LabeledContent("Обновлено", value: updated.formatted(date: .abbreviated, time: .shortened))
                    }
                    Button {
                        Task {
                            refreshing = true
                            await database.refresh()
                            refreshing = false
                        }
                    } label: {
                        HStack {
                            Label("Обновить сейчас", systemImage: "arrow.clockwise")
                            Spacer()
                            if refreshing { ProgressView() }
                        }
                    }
                    .disabled(refreshing)
                } header: {
                    Text("База")
                } footer: {
                    if let error = database.errorText {
                        Text(error).foregroundStyle(.orange)
                    }
                }

                Section {
                    LabeledContent("Кэш обложек", value: cacheSize)
                    Button(role: .destructive) {
                        clearing = true
                        Task {
                            CacheCleaner.clear()
                            cacheSize = CacheCleaner.sizeText()
                            clearing = false
                        }
                    } label: {
                        HStack {
                            Text("Очистить кэш")
                            Spacer()
                            if clearing { ProgressView() }
                        }
                    }
                } header: {
                    Text("Кэш")
                }

                Section {
                    Text("Приложение играет оригинальные версии треков из открытой базы FkCensorData — той же, что использует десктопная F_ckCensor. Подписка Яндекс Плюс не требуется, но и сам сервис приложение не заменяет: играют только треки, у которых в базе есть файл без цензуры. Звук скачивается и проигрывается локально.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Как это работает")
                }

                Section {
                    LabeledContent("Версия", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                    Link("База FkCensorData", destination: URL(string: "https://github.com/fcensor-data/FkCensorData")!)
                    Link("Оригинальная F_ckCensor", destination: URL(string: "https://github.com/S4YN3X/F_ckCensor")!)
                } header: {
                    Text("О программе")
                }
            }
            .navigationTitle("Настройки")
            .task {
                cacheSize = CacheCleaner.sizeText()
            }
        }
    }
}

enum CacheCleaner {
    static var coversDirectory: URL { ImageCache.directory }

    static func sizeText() -> String {
        let bytes = (try? FileManager.default.contentsOfDirectory(at: coversDirectory, includingPropertiesForKeys: [.fileSizeKey]))?
            .compactMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize }
            .reduce(0, +) ?? 0
        if bytes == 0 { return "пусто" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: coversDirectory)
    }
}

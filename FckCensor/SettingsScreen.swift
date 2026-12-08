import SwiftUI

/// Настройки: состояние базы, аккаунт, кэш, о программе.
struct SettingsScreen: View {
    @EnvironmentObject private var database: ReplacementDatabase
    @EnvironmentObject private var account: AccountService

    @State private var cacheSize: String = "—"
    @State private var clearing = false
    @State private var refreshing = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Состояние") {
                        switch database.state {
                        case .idle: Text("не загружена").foregroundStyle(.secondary)
                        case .loading: ProgressView()
                        case .loaded: Text("готова").foregroundStyle(.green)
                        case .failed(let text): Text(text).foregroundStyle(.red)
                        }
                    }
                    LabeledContent("Треков без цензуры", value: "\(database.replacedCount)")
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
                            Label("Обновить базу", systemImage: "arrow.clockwise")
                            Spacer()
                            if refreshing { ProgressView() }
                        }
                    }
                    .disabled(refreshing)
                } header: {
                    Text("База замен")
                } footer: {
                    if database.replacedCount == 0 {
                        Text("База пуста — играть нечего. Нажми «Обновить базу». Если не помогает, проверь интернет.")
                            .foregroundStyle(.orange)
                    } else if let error = database.errorText {
                        Text(error).foregroundStyle(.orange)
                    }
                }

                Section {
                    if account.isLoggedIn {
                        LabeledContent("Аккаунт", value: account.profile?.name ?? "вход выполнен")
                        LabeledContent("«Мне нравится»", value: "\(account.likes.count)")
                        LabeledContent("Плейлистов", value: "\(account.playlists.count)")
                    } else {
                        Text("Вход не выполнен").foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Яндекс Музыка")
                } footer: {
                    Text("Вход нужен для профиля, «Мне нравится» и плейлистов. Токен хранится в защищённом хранилище телефона.")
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
                    Text("Приложение играет версии без цензуры из открытой базы FkCensorData — той же, что у десктопной F_ckCensor. Треки, у которых в базе нет файла, отмечены серым и не играют.")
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

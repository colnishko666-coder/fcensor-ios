import SwiftUI

/// Настройки: показ, база, аккаунт, кэш, о программе.
struct SettingsScreen: View {
    @EnvironmentObject private var database: ReplacementDatabase
    @EnvironmentObject private var account: AccountService
    @EnvironmentObject private var settings: AppSettings

    @State private var cacheSize: String = "—"
    @State private var clearing = false
    @State private var refreshing = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    block("Показ треков") {
                        Toggle(isOn: $settings.uncensoredOnly) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Только без цензуры")
                                    .font(.subheadline.weight(.medium))
                                Text("В списках останутся лишь треки с версией из базы")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tint(Theme.accent)
                    }

                    block("База замен") {
                        HStack {
                            Text("Состояние").font(.subheadline).foregroundStyle(.secondary)
                            Spacer()
                            stateBadge
                        }
                        line
                        kv("Треков без цензуры", "\(database.replacedCount)")
                        line
                        kv("Альбомов", "\(database.restoredAlbumCount)")
                        if let updated = database.updatedAt {
                            line
                            kv("Обновлено", updated.formatted(date: .abbreviated, time: .shortened))
                        }
                        line
                        Button {
                            Task {
                                refreshing = true
                                await database.refresh()
                                refreshing = false
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if refreshing {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                }
                                Text(refreshing ? "Обновляю…" : "Обновить базу")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                            }
                            .foregroundStyle(Theme.accent)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(refreshing)

                        if let error = database.errorText {
                            Text(error).font(.caption).foregroundStyle(.orange)
                        } else if database.replacedCount == 0 {
                            Text("База пуста — играть нечего. Нажми «Обновить базу».")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }

                    block("Яндекс Музыка") {
                        if account.isLoggedIn {
                            kv("Аккаунт", account.profile?.name ?? "вход выполнен")
                            line
                            kv("«Мне нравится»", "\(account.likes.count)")
                            line
                            kv("Плейлистов", "\(account.playlists.count)")
                        } else {
                            Text("Вход не выполнен — профиль, лайки и плейлисты недоступны.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    block("Кэш") {
                        kv("Обложки", cacheSize)
                        line
                        Button {
                            clearing = true
                            Task {
                                CacheCleaner.clear()
                                cacheSize = CacheCleaner.sizeText()
                                clearing = false
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if clearing { ProgressView().controlSize(.small) }
                                Text("Очистить кэш").font(.subheadline.weight(.medium))
                                Spacer()
                            }
                            .foregroundStyle(.orange)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    block("О программе") {
                        kv("Версия", Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.0")
                        line
                        Link("База FkCensorData", destination: URL(string: "https://github.com/fcensor-data/FkCensorData")!)
                            .font(.subheadline)
                        line
                        Link("Оригинальная F_ckCensor", destination: URL(string: "https://github.com/S4YN3X/F_ckCensor")!)
                            .font(.subheadline)
                        Text("Играет версии без цензуры из открытой базы FkCensorData — той же, что у десктопной F_ckCensor.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(AuroraBackground())
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .task { cacheSize = CacheCleaner.sizeText() }
        }
        .miniPlayer()
    }

    // MARK: - Части

    private var stateBadge: some View {
        Group {
            switch database.state {
            case .idle:
                Text("не загружена").foregroundStyle(.secondary)
            case .loading:
                ProgressView().controlSize(.small)
            case .loaded:
                Text("готова").foregroundStyle(Theme.mint)
            case .failed(let text):
                Text(text).foregroundStyle(.orange)
            }
        }
        .font(.subheadline)
    }

    private var line: some View {
        Rectangle().fill(Theme.stroke).frame(height: 1)
    }

    private func kv(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.subheadline).multilineTextAlignment(.trailing)
        }
    }

    private func block<Content: View>(_ title: String,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(corner: 18)
        }
    }
}

enum CacheCleaner {
    static var coversDirectory: URL { ImageCache.directory }

    static func sizeText() -> String {
        let bytes = (try? FileManager.default.contentsOfDirectory(
            at: coversDirectory, includingPropertiesForKeys: [.fileSizeKey]))?
            .compactMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize }
            .reduce(0, +) ?? 0
        if bytes == 0 { return "пусто" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: coversDirectory)
    }
}

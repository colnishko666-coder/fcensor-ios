import SwiftUI

@main
struct FckCensorApp: App {
    @StateObject private var database = ReplacementDatabase()
    @StateObject private var player = PlayerService()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(database)
                .environmentObject(player)
                .preferredColorScheme(nil)
        }
    }
}

/// Корневой экран: вкладки «Поиск», «База», «Плеер».
struct RootView: View {
    @EnvironmentObject private var database: ReplacementDatabase
    @EnvironmentObject private var player: PlayerService

    var body: some View {
        TabView {
            SearchScreen()
                .tabItem { Label("Поиск", systemImage: "magnifyingglass") }
                .tag(0)
            DatabaseScreen()
                .tabItem { Label("База", systemImage: "externaldrive") }
                .tag(1)
            LibraryScreen()
                .tabItem { Label("Моё", systemImage: "music.note.list") }
                .tag(2)
            SettingsScreen()
                .tabItem { Label("Настройки", systemImage: "gearshape") }
                .tag(3)
        }
        .safeAreaInset(edge: .bottom) {
            MiniPlayerBar()
        }
        .task(id: "boot") {
            await database.load()
        }
    }
}

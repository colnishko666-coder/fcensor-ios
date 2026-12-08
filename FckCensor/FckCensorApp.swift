import SwiftUI

@main
struct FckCensorApp: App {
    @StateObject private var database = ReplacementDatabase()
    @StateObject private var player = PlayerService()
    @StateObject private var account = AccountService()
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(database)
                .environmentObject(player)
                .environmentObject(account)
                .environmentObject(settings)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}

/// Корневой экран: «Главная», «Поиск», «Моё», «Настройки».
struct RootView: View {
    @EnvironmentObject private var database: ReplacementDatabase
    @EnvironmentObject private var account: AccountService

    var body: some View {
        TabView {
            HomeScreen()
                .tabItem { Label("Главная", systemImage: "sparkles") }
                .tag(0)
            SearchScreen()
                .tabItem { Label("Поиск", systemImage: "magnifyingglass") }
                .tag(1)
            LibraryScreen()
                .tabItem { Label("Моё", systemImage: "person.crop.circle") }
                .tag(2)
            SettingsScreen()
                .tabItem { Label("Настройки", systemImage: "slider.horizontal.3") }
                .tag(3)
        }
        .task(id: "boot") {
            await database.load()
            account.attach(database: database)
            if account.isLoggedIn, account.profile == nil {
                await account.refreshAll()
            }
        }
    }
}

extension View {
    /// Мини-плеер внутри экрана: sits above the tab bar, never over it.
    func miniPlayer() -> some View {
        self.safeAreaInset(edge: .bottom, spacing: 0) {
            MiniPlayerBar()
        }
    }
}

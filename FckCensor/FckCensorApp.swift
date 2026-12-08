import SwiftUI

@main
struct FckCensorApp: App {
    @StateObject private var database = ReplacementDatabase()
    @StateObject private var player = PlayerService()
    @StateObject private var account = AccountService()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(database)
                .environmentObject(player)
                .environmentObject(account)
                .preferredColorScheme(nil)
        }
    }
}

/// Корневой экран: вкладки «Поиск», «База», «Моё», «Настройки».
struct RootView: View {
    @EnvironmentObject private var database: ReplacementDatabase
    @EnvironmentObject private var account: AccountService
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
                .tabItem { Label("Моё", systemImage: "person.crop.circle") }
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
            account.attach(database: database)
            if account.isLoggedIn, account.profile == nil {
                await account.refreshAll()
            }
        }
    }
}

import SwiftUI

@main
struct PrivateDomainApp: App {
    @StateObject private var store = TavernStore()

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(store)
                .onOpenURL { url in
                    Task {
                        await store.handleIncomingFileURL(url)
                    }
                }
        }
    }
}

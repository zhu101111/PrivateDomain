import SwiftUI

@main
struct PrivateDomainApp: App {
    @StateObject private var store = TavernStore()

    @State private var coldStudio = false
    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(store)
                .sheet(isPresented: $coldStudio) { StudioView().environmentObject(store) }
                .onOpenURL { url in
                    if url.scheme == "privatedomain", url.host == "studio" {
                        if let name = StudioBridge.incomingName(url) {
                            UserDefaults.standard.set(name, forKey: StudioBridge.incoming)
                        } else if !url.path.isEmpty { return }
                        if StudioPresence.open { NotificationCenter.default.post(name: StudioPresence.arrival, object: nil) }
                        else { coldStudio = true }
                        return
                    }
                    Task {
                        await store.handleIncomingFileURL(url)
                    }
                }
        }
    }
}

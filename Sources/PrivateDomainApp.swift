import SwiftUI

@main
struct PrivateDomainApp: App {
    @StateObject private var store = TavernStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if store.isLoaded {
                    MainTabView()
                        .safeAreaInset(edge: .top) {
                            if store.saveFailed {
                                Button {
                                    store.scheduleSave(immediately: true)
                                } label: {
                                    Label("更改尚未保存，请检查存储空间并点此重试", systemImage: "exclamationmark.triangle.fill")
                                        .font(.footnote.weight(.medium)).padding(10)
                                        .frame(maxWidth: .infinity)
                                        .background(TavoPalette.cardDark).foregroundColor(TavoPalette.lamplight)
                                }
                            }
                        }
                } else if let error = store.loadFailure {
                    WorkspaceRecoveryView(detail: error)
                } else {
                    ZStack {
                        TavoPalette.surfaceDark.ignoresSafeArea()
                        ProgressView("正在打开私人邻域…").preferredColorScheme(.dark)
                    }
                }
            }
                .environmentObject(store)
                .environment(\.avatarStorage, store.storage)
                .onChange(of: phase) { value in
                    if value == .background {
                        Task {
                            let token = UIApplication.shared.beginBackgroundTask(withName: "Save workspace")
                            await store.flushPendingChanges()
                            if token != .invalid { UIApplication.shared.endBackgroundTask(token) }
                        }
                    }
                }
                .onOpenURL { url in
                    Task {
                        await store.handleIncomingFileURL(url)
                    }
                }
        }
    }
}

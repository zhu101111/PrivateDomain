import SwiftUI

struct MainTabView: View {
    @EnvironmentObject private var store: TavernStore
    @State private var selectedTab: Int = 0
    @State private var activeSessionIdToOpen: UUID?

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $selectedTab) {
                ChatListView(externalOpenSessionId: $activeSessionIdToOpen)
                    .tabItem {
                        Label("对话", systemImage: "bubble.left.and.bubble.right.fill")
                    }
                    .tag(0)

                CharacterLibraryView { newSession in
                    activeSessionIdToOpen = newSession.id
                    selectedTab = 0
                }
                .tabItem {
                    Label("角色", systemImage: "person.2.crop.square.stack.fill")
                }
                .tag(1)

                WorkshopHomeView()
                    .tabItem {
                        Label("工坊", systemImage: "sparkles.rectangle.stack.fill")
                    }
                    .tag(2)

                SettingsHomeView()
                    .tabItem {
                        Label("设置", systemImage: "slider.horizontal.3")
                    }
                    .tag(3)
            }

            if let toast = store.toast {
                HStack(spacing: 10) {
                    Image(systemName: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundColor(toast.isError ? .orange : Color(hex: "#4ADE80"))
                    Text(toast.message)
                        .font(.footnote.weight(.medium))
                        .foregroundColor(.white)
                        .lineLimit(3)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(.ultraThinMaterial)
                .background(Color.black.opacity(0.68))
                .clipShape(Capsule())
                .shadow(color: .black.opacity(0.25), radius: 10, x: 0, y: 4)
                .padding(.top, 8)
                .padding(.horizontal, 16)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(99)
            }
        }
    }
}

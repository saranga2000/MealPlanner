import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var preferences: [UserPreferences]
    @EnvironmentObject var appState: AppState
    
    var body: some View {
        Group {
            if preferences.isEmpty {
                OnboardingView()
            } else {
                MainTabView()
            }
        }
    }
}

struct MainTabView: View {
    @State private var selectedTab = 0
    
    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView()
                .tabItem {
                    Label("Calendar", systemImage: selectedTab == 0 ? "calendar.circle.fill" : "calendar")
                }
                .tag(0)

            InventoryView()
                .tabItem {
                    Label("Inventory", systemImage: selectedTab == 1 ? "refrigerator.fill" : "refrigerator")
                }
                .tag(1)

            RecipeBrowserView()
                .tabItem {
                    Label("Recipes", systemImage: selectedTab == 2 ? "book.fill" : "book")
                }
                .tag(2)

            ShoppingListView()
                .tabItem {
                    Label("Shopping", systemImage: selectedTab == 3 ? "cart.fill" : "cart")
                }
                .tag(3)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: selectedTab == 4 ? "gearshape.fill" : "gearshape")
                }
                .tag(4)
        }
        .tint(Color.mpPrimary)
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [UserPreferences.self, InventoryItem.self], inMemory: true)
        .environmentObject(AppState())
}

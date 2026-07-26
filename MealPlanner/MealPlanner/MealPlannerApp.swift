import SwiftUI
import SwiftData

@main
struct MealPlannerApp: App {
    let modelContainer: ModelContainer
    @StateObject private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase
    
    init() {
        do {
            let schema = Schema([
                UserPreferences.self,
                InventoryItem.self,
                Recipe.self,
                RecipeIngredient.self,
                MealPlan.self,
                PlannedMeal.self,
                ShoppingListItem.self
            ])
            let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
            
            // Ensure the Application Support directory exists before initializing ModelContainer
            // This prevents "Failed to stat path" errors in CoreData logs
            let supportDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
            
            do {
                modelContainer = try ModelContainer(for: schema, configurations: [modelConfiguration])
            } catch {
                fatalError("Could not initialize ModelContainer: \(error)")
            }
            performFreshInstallResetIfNeeded()
            let container = modelContainer
            Task { [container] in
                await RecipePreloader.preloadIfNeeded(modelContainer: container)
            }
        } catch {
            fatalError("Could not initialize ModelContainer: \(error)")
        }
    }
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
        }
        .modelContainer(modelContainer)
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                AnalyticsService.track(.appOpened)
            }
        }
    }

    private func performFreshInstallResetIfNeeded() {
        let resetFlag = "didResetLocalData_v3_NutritionFields"
        if !UserDefaults.standard.bool(forKey: resetFlag) {
            DataResetter.wipeAllData(container: modelContainer)
            UserDefaults.standard.set(true, forKey: resetFlag)
        }
    }
}

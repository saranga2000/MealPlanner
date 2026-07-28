import SwiftUI
import SwiftData

// MARK: - Shake Gesture Detection
extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        if motion == .motionShake {
            NotificationCenter.default.post(name: .deviceDidShake, object: nil)
        }
    }
}

extension Notification.Name {
    static let deviceDidShake = Notification.Name("deviceDidShake")
}

struct ShakeDetector: ViewModifier {
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in
                action()
            }
    }
}

extension View {
    func onShake(perform action: @escaping () -> Void) -> some View {
        modifier(ShakeDetector(action: action))
    }
}

@main
struct MealPlannerApp: App {
    let modelContainer: ModelContainer
    @StateObject private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showShakeFeedback = false
    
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
                .onShake {
                    showShakeFeedback = true
                }
                .sheet(isPresented: $showShakeFeedback) {
                    FeedbackView(currentScreen: "Shake Gesture")
                }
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

import Foundation

enum AnalyticsEvent: String {
    // Activation
    case onboardingStarted = "onboarding.started"
    case onboardingCompleted = "onboarding.completed"
    case firstMealPlanGenerated = "mealplan.first_generated"

    // Retention
    case appOpened = "app.opened"
    case weeklyMealPlanGenerated = "mealplan.generated"

    // Monetization
    case instacartButtonTapped = "instacart.button_tapped"
    case instacartURLOpened = "instacart.url_opened"
    case instacartAPIFailed = "instacart.api_failed"

    // Engagement
    case recipeViewed = "recipe.viewed"
    case recipeCreatedManually = "recipe.created_manual"
    case recipeImportedFromURL = "recipe.imported_url"
    case shoppingListGenerated = "shoppinglist.generated"
    case inventoryItemAdded = "inventory.item_added"
    case barcodeScanUsed = "inventory.barcode_scan"
    case cameraScanUsed = "inventory.camera_scan"
}

final class AnalyticsService {
    static func track(_ event: AnalyticsEvent, parameters: [String: String] = [:]) {
        #if DEBUG
        print("[Analytics] \(event.rawValue) \(parameters)")
        #endif
    }
}

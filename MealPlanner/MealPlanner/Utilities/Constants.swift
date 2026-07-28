import Foundation

// MARK: - API Keys
// IMPORTANT: Replace these with your actual API keys before running
// In production, store these securely (Keychain, environment variables, etc.)
struct APIKeys {
    // Local-only version: No external API keys required.
    // The app relies on Apple's local Vision framework and pre-seeded data.
    static let googleVisionAPIKey = ""
    static let spoonacularAPIKey = ""
    static let openAIAPIKey = ""
    static let youtubeAPIKey = ""
}

// MARK: - App Constants
struct AppConstants {
    // App Info
    static let appName = "MealPlanner"
    static let appVersion = "1.0.0"
    
    // Defaults
    static let defaultHouseholdSize = 2
    static let defaultServings = 4
    static let maxRecipesPerGeneration = 5
    static let maxIngredientsPerScan = 20
    
    // Vision API
    static let minConfidenceThreshold: Float = 0.5
    static let lowConfidenceThreshold: Float = 0.7
    
    // UI
    static let animationDuration: Double = 0.3
    static let cornerRadius: CGFloat = 12
    static let chipCornerRadius: CGFloat = 20
    static let shadowRadius: CGFloat = 4
    
    // Colors (referenced by name in Assets)
    static let accentColorName = "AccentColor"
    static let primaryColorName = "PrimaryColor"
    static let secondaryColorName = "SecondaryColor"
}

// MARK: - Feedback
struct FeedbackConfig {
    static let webhookURL = "https://script.google.com/macros/s/AKfycbx4emzoaT1lVQ2gSZMvrl16B0crh5jRuFbKd4v_-QB8EaRZI-pZFBntbvJ7JXPTIOZL/exec"
}

// MARK: - Analytics
struct AnalyticsConfig {
    static let telemetryDeckAppID = ""  // Set after creating TelemetryDeck account
}

// MARK: - Notification Names
extension Notification.Name {
    static let inventoryUpdated = Notification.Name("inventoryUpdated")
    static let mealPlanUpdated = Notification.Name("mealPlanUpdated")
    static let shoppingListUpdated = Notification.Name("shoppingListUpdated")
    static let preferencesUpdated = Notification.Name("preferencesUpdated")
}

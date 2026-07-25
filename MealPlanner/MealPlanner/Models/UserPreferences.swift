import Foundation
import SwiftData

// MARK: - Dietary Type
enum DietaryType: String, Codable, CaseIterable, Identifiable {
    case none = "None"
    case vegetarian = "Vegetarian"
    case vegetarianWithEggs = "Vegetarian + Eggs"
    case vegan = "Vegan"
    case glutenFree = "Gluten-Free"
    case dairyFree = "Dairy-Free"
    
    var id: String { rawValue }
    
    var icon: String {
        switch self {
        case .none: return "fork.knife"
        case .vegetarian: return "leaf"
        case .vegetarianWithEggs: return "leaf.circle"
        case .vegan: return "leaf.fill"
        case .glutenFree: return "wheat.slash"
        case .dairyFree: return "drop.slash"
        }
    }
    
    var description: String {
        switch self {
        case .none: return "No restrictions"
        case .vegetarian: return "No meat, poultry, fish, or eggs"
        case .vegetarianWithEggs: return "No meat, poultry, or fish (eggs allowed)"
        case .vegan: return "No animal products"
        case .glutenFree: return "No gluten-containing ingredients"
        case .dairyFree: return "No dairy products"
        }
    }
    
    var allowsEggs: Bool {
        switch self {
        case .vegetarianWithEggs, .none: return true
        case .vegetarian, .vegan: return false
        case .glutenFree, .dairyFree: return true
        }
    }
}

// MARK: - Cuisine Type
enum CuisineType: String, Codable, CaseIterable, Identifiable {
    case indian = "Indian"
    case italian = "Italian"
    case mexican = "Mexican"
    case thai = "Thai"
    case chinese = "Chinese"
    case japanese = "Japanese"
    case mediterranean = "Mediterranean"
    case american = "American"
    case french = "French"
    case middleEastern = "Middle Eastern"
    case korean = "Korean"
    
    var id: String { rawValue }
    
    var icon: String {
        switch self {
        case .indian: return "🇮🇳"
        case .italian: return "🇮🇹"
        case .mexican: return "🇲🇽"
        case .thai: return "🇹🇭"
        case .chinese: return "🇨🇳"
        case .japanese: return "🇯🇵"
        case .mediterranean: return "🫒"
        case .american: return "🇺🇸"
        case .french: return "🇫🇷"
        case .middleEastern: return "🧆"
        case .korean: return "🇰🇷"
        }
    }
    
    var emoji: String { icon }
}

// MARK: - User Preferences Model
@Model
final class UserPreferences {
    var id: UUID
    var householdSize: Int
    var dietaryRestrictionsRaw: [String]
    var cuisinePreferencesRaw: [String]
    var defaultServings: Int
    var mealsToplan: String // "lunch", "dinner", "both"
    var breakfastEnabled: Bool
    var lunchEnabled: Bool
    var dinnerEnabled: Bool
    var snackEnabled: Bool
    var createdAt: Date
    var updatedAt: Date
    var favoriteRecipeIdsRaw: [String] = []
    
    init(
        householdSize: Int = 2,
        dietaryRestrictions: [DietaryType] = [.none],
        cuisinePreferences: [CuisineType] = [],
        defaultServings: Int = 2,
        mealsToPlan: String = "lunch",
        breakfastEnabled: Bool = false,
        lunchEnabled: Bool = true,
        dinnerEnabled: Bool = true,
        snackEnabled: Bool = false
    ) {
        self.id = UUID()
        self.householdSize = householdSize
        self.dietaryRestrictionsRaw = dietaryRestrictions.map { $0.rawValue }
        self.cuisinePreferencesRaw = cuisinePreferences.map { $0.rawValue }
        self.defaultServings = defaultServings
        self.mealsToplan = mealsToPlan
        self.breakfastEnabled = breakfastEnabled
        self.lunchEnabled = lunchEnabled
        self.dinnerEnabled = dinnerEnabled
        self.snackEnabled = snackEnabled
        self.createdAt = Date()
        self.updatedAt = Date()
        self.favoriteRecipeIdsRaw = []
    }
    
    var dietaryRestrictions: [DietaryType] {
        get {
            dietaryRestrictionsRaw.compactMap { DietaryType(rawValue: $0) }
        }
        set {
            dietaryRestrictionsRaw = newValue.map { $0.rawValue }
            updatedAt = Date()
        }
    }
    
    var cuisinePreferences: [CuisineType] {
        get {
            cuisinePreferencesRaw.compactMap { CuisineType(rawValue: $0) }
        }
        set {
            cuisinePreferencesRaw = newValue.map { $0.rawValue }
            updatedAt = Date()
        }
    }
    
    // Favorite recipes that should be included every week
    var favoriteRecipeIds: [String] {
        get {
            favoriteRecipeIdsRaw
        }
        set {
            favoriteRecipeIdsRaw = newValue
            updatedAt = Date()
        }
    }
}

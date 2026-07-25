import Foundation
import SwiftData

// MARK: - Recipe Source Type
enum RecipeSourceType: String, Codable, CaseIterable {
    case mealDB = "TheMealDB"
    case spoonacular = "Spoonacular"
    case myPlate = "MyPlate"
    case aiGenerated = "AI Generated"
    case userCreated = "User Created"
}

// MARK: - Recipe Ingredient Model
@Model
final class RecipeIngredient {
    var id: UUID
    var name: String
    var amount: Double
    var unit: String
    var aisle: String?
    var isOptional: Bool
    
    @Relationship(inverse: \Recipe.ingredients)
    var recipe: Recipe?
    
    init(
        name: String,
        amount: Double,
        unit: String,
        aisle: String? = nil,
        isOptional: Bool = false
    ) {
        self.id = UUID()
        self.name = name
        self.amount = amount
        self.unit = unit
        self.aisle = aisle
        self.isOptional = isOptional
    }
    
    var displayAmount: String {
        if amount == floor(amount) {
            return "\(Int(amount)) \(unit)"
        } else {
            return String(format: "%.1f %@", amount, unit)
        }
    }
}

// MARK: - Recipe Model
@Model
final class Recipe {
    @Attribute(.unique) var id: String
    var title: String
    var descriptionText: String?
    var imageURL: String?
    var sourceURL: String?
    var sourceTypeRaw: String
    var servings: Int
    var prepTimeMinutes: Int
    var cookTimeMinutes: Int
    var instructions: [String]
    var cuisineTypeRaw: String?
    var dietaryInfoRaw: [String]
    var youtubeVideoId: String?
    var originalJSON: Data?
    var isModified: Bool
    var isFavorite: Bool
    var createdAt: Date
    var updatedAt: Date

    // Nutritional data (per serving, optional)
    var caloriesPerServing: Double?
    var proteinGrams: Double?
    var carbsGrams: Double?
    var fatGrams: Double?

    @Relationship(deleteRule: .cascade)
    var ingredients: [RecipeIngredient]
    
    init(
        id: String = UUID().uuidString,
        title: String,
        description: String? = nil,
        imageURL: String? = nil,
        sourceURL: String? = nil,
        sourceType: RecipeSourceType = .userCreated,
        servings: Int = 4,
        prepTimeMinutes: Int = 15,
        cookTimeMinutes: Int = 30,
        instructions: [String] = [],
        cuisineType: CuisineType? = nil,
        dietaryInfo: [DietaryType] = [],
        youtubeVideoId: String? = nil,
        caloriesPerServing: Double? = nil,
        proteinGrams: Double? = nil,
        carbsGrams: Double? = nil,
        fatGrams: Double? = nil
    ) {
        self.id = id
        self.title = title
        self.descriptionText = description
        self.imageURL = imageURL
        self.sourceURL = sourceURL
        self.sourceTypeRaw = sourceType.rawValue
        self.servings = servings
        self.prepTimeMinutes = prepTimeMinutes
        self.cookTimeMinutes = cookTimeMinutes
        self.instructions = instructions
        self.cuisineTypeRaw = cuisineType?.rawValue
        self.dietaryInfoRaw = dietaryInfo.map { $0.rawValue }
        self.youtubeVideoId = youtubeVideoId
        self.isModified = false
        self.isFavorite = false
        self.createdAt = Date()
        self.updatedAt = Date()
        self.caloriesPerServing = caloriesPerServing
        self.proteinGrams = proteinGrams
        self.carbsGrams = carbsGrams
        self.fatGrams = fatGrams
        self.ingredients = []
    }
    
    var sourceType: RecipeSourceType {
        get {
            RecipeSourceType(rawValue: sourceTypeRaw) ?? .userCreated
        }
        set {
            sourceTypeRaw = newValue.rawValue
        }
    }
    
    var cuisineType: CuisineType? {
        get {
            guard let raw = cuisineTypeRaw else { return nil }
            return CuisineType(rawValue: raw)
        }
        set {
            cuisineTypeRaw = newValue?.rawValue
        }
    }
    
    var dietaryInfo: [DietaryType] {
        get {
            dietaryInfoRaw.compactMap { DietaryType(rawValue: $0) }
        }
        set {
            dietaryInfoRaw = newValue.map { $0.rawValue }
        }
    }
    
    var totalTimeMinutes: Int {
        prepTimeMinutes + cookTimeMinutes
    }
    
    var totalTimeFormatted: String {
        let total = totalTimeMinutes
        if total < 60 {
            return "\(total) min"
        } else {
            let hours = total / 60
            let mins = total % 60
            return mins > 0 ? "\(hours)h \(mins)m" : "\(hours)h"
        }
    }
    
    var hasNutritionalData: Bool {
        caloriesPerServing != nil
    }

    var hasSnapshot: Bool {
        originalJSON != nil
    }
    
    func saveOriginal() {
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(RecipeSnapshot(from: self)) {
            originalJSON = data
        }
    }
    
    func revertToOriginal() {
        guard let data = originalJSON else { return }
        let decoder = JSONDecoder()
        if let snapshot = try? decoder.decode(RecipeSnapshot.self, from: data) {
            snapshot.apply(to: self)
            isModified = false
        }
    }
}

// MARK: - Recipe Snapshot for Revert
struct RecipeSnapshot: Codable {
    let title: String
    let descriptionText: String?
    let servings: Int
    let prepTimeMinutes: Int
    let cookTimeMinutes: Int
    let instructions: [String]
    let ingredients: [IngredientSnapshot]
    let caloriesPerServing: Double?
    let proteinGrams: Double?
    let carbsGrams: Double?
    let fatGrams: Double?

    init(from recipe: Recipe) {
        self.title = recipe.title
        self.descriptionText = recipe.descriptionText
        self.servings = recipe.servings
        self.prepTimeMinutes = recipe.prepTimeMinutes
        self.cookTimeMinutes = recipe.cookTimeMinutes
        self.instructions = recipe.instructions
        self.ingredients = recipe.ingredients.map { IngredientSnapshot(from: $0) }
        self.caloriesPerServing = recipe.caloriesPerServing
        self.proteinGrams = recipe.proteinGrams
        self.carbsGrams = recipe.carbsGrams
        self.fatGrams = recipe.fatGrams
    }

    func apply(to recipe: Recipe) {
        recipe.title = title
        recipe.descriptionText = descriptionText
        recipe.servings = servings
        recipe.prepTimeMinutes = prepTimeMinutes
        recipe.cookTimeMinutes = cookTimeMinutes
        recipe.instructions = instructions
        recipe.caloriesPerServing = caloriesPerServing
        recipe.proteinGrams = proteinGrams
        recipe.carbsGrams = carbsGrams
        recipe.fatGrams = fatGrams
    }
}

struct IngredientSnapshot: Codable {
    let name: String
    let amount: Double
    let unit: String
    let aisle: String?
    let isOptional: Bool
    
    init(from ingredient: RecipeIngredient) {
        self.name = ingredient.name
        self.amount = ingredient.amount
        self.unit = ingredient.unit
        self.aisle = ingredient.aisle
        self.isOptional = ingredient.isOptional
    }
}

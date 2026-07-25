import Foundation
import SwiftData

// MARK: - Ingredient Category
enum IngredientCategory: String, Codable, CaseIterable, Identifiable {
    case produce = "Produce"
    case pantryStaple = "Pantry Staples"
    case dairy = "Dairy"
    case protein = "Protein"
    case grains = "Grains"
    case spices = "Spices"
    case condiments = "Condiments"
    case frozen = "Frozen"
    case other = "Other"
    
    var id: String { rawValue }
    
    var icon: String {
        switch self {
        case .produce: return "🥬"
        case .pantryStaple: return "🥫"
        case .dairy: return "🧀"
        case .protein: return "🥩"
        case .grains: return "🌾"
        case .spices: return "🌶️"
        case .condiments: return "🧂"
        case .frozen: return "🧊"
        case .other: return "📦"
        }
    }
    
    var aisleName: String {
        switch self {
        case .produce: return "Produce"
        case .pantryStaple: return "Pantry"
        case .dairy: return "Dairy"
        case .protein: return "Meat & Seafood"
        case .grains: return "Grains & Bread"
        case .spices: return "Spices & Seasonings"
        case .condiments: return "Condiments"
        case .frozen: return "Frozen"
        case .other: return "Other"
        }
    }
    
    var isPantryStapleByDefault: Bool {
        switch self {
        case .pantryStaple, .spices, .condiments, .grains:
            return true
        default:
            return false
        }
    }
}

// MARK: - Inventory Source Type
enum InventorySourceType: String, Codable {
    case camera = "Camera"
    case ocr = "Receipt OCR"
    case manual = "Manual"
    case voice = "Voice"
}

// MARK: - Inventory Item Model
@Model
final class InventoryItem {
    var id: UUID
    var name: String
    var categoryRaw: String
    var isPantryStaple: Bool
    var confidenceScore: Float?
    var dateAdded: Date
    var expirationDate: Date?
    var sourceTypeRaw: String
    var boundingBox: Data? // Stored as JSON for CGRect
    var quantity: String
    var unit: String
    
    init(
        name: String,
        category: IngredientCategory = .other,
        isPantryStaple: Bool? = nil,
        confidenceScore: Float? = nil,
        sourceType: InventorySourceType = .manual,
        expirationDate: Date? = nil,
        quantity: String = "",
        unit: String = ""
    ) {
        self.id = UUID()
        self.name = name
        self.categoryRaw = category.rawValue
        self.isPantryStaple = isPantryStaple ?? category.isPantryStapleByDefault
        self.confidenceScore = confidenceScore
        self.sourceTypeRaw = sourceType.rawValue
        self.dateAdded = Date()
        self.expirationDate = expirationDate
        self.quantity = quantity
        self.unit = unit
    }
    
    var category: IngredientCategory {
        get {
            IngredientCategory(rawValue: categoryRaw) ?? .other
        }
        set {
            categoryRaw = newValue.rawValue
        }
    }
    
    var sourceType: InventorySourceType {
        get {
            InventorySourceType(rawValue: sourceTypeRaw) ?? .manual
        }
        set {
            sourceTypeRaw = newValue.rawValue
        }
    }
    
    var isLowConfidence: Bool {
        guard let score = confidenceScore else { return false }
        return score < 0.7
    }
    
    var confidencePercentage: Int? {
        guard let score = confidenceScore else { return nil }
        return Int(score * 100)
    }
    
    var isExpired: Bool {
        guard let expDate = expirationDate else { return false }
        return expDate < Date()
    }
}

// MARK: - Recognized Item (for camera scanning, not persisted)
struct RecognizedItem: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var confidence: Float
    var boundingBox: CGRect
    var category: IngredientCategory
    var isSelected: Bool = true
    
    var confidencePercentage: Int {
        Int(confidence * 100)
    }
    
    var isLowConfidence: Bool {
        confidence < 0.7
    }
    
    static func == (lhs: RecognizedItem, rhs: RecognizedItem) -> Bool {
        lhs.id == rhs.id
    }
}

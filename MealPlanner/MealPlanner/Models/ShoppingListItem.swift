import Foundation
import SwiftData

// MARK: - Shopping List Item Model
@Model
final class ShoppingListItem {
    var id: UUID
    var ingredientName: String
    var amount: Double?
    var unit: String?
    var aisle: String?
    var isPurchased: Bool
    var linkedRecipeIds: [String]
    var createdAt: Date
    
    init(
        ingredientName: String,
        amount: Double? = nil,
        unit: String? = nil,
        aisle: String? = nil,
        linkedRecipeIds: [String] = []
    ) {
        self.id = UUID()
        self.ingredientName = ingredientName
        self.amount = amount
        self.unit = unit
        self.aisle = aisle
        self.isPurchased = false
        self.linkedRecipeIds = linkedRecipeIds
        self.createdAt = Date()
    }
    
    var displayAmount: String? {
        guard let amount = amount, let unit = unit else { return nil }
        if amount == floor(amount) {
            return "\(Int(amount)) \(unit)"
        } else {
            return String(format: "%.1f %@", amount, unit)
        }
    }
    
    var recipeCount: Int {
        linkedRecipeIds.count
    }
    
    var recipeCountText: String {
        let count = recipeCount
        return count == 1 ? "1 recipe" : "\(count) recipes"
    }
}

// MARK: - Shopping List Category (for grouping)
struct ShoppingListCategory: Identifiable {
    let id = UUID()
    let name: String
    let icon: String
    var items: [ShoppingListItem]
    
    static func categorize(_ items: [ShoppingListItem]) -> [ShoppingListCategory] {
        let grouped = Dictionary(grouping: items) { item -> String in
            item.aisle ?? "Other"
        }
        
        return grouped.map { (aisle, items) in
            ShoppingListCategory(
                name: aisle,
                icon: iconForAisle(aisle),
                items: items.sorted { $0.ingredientName < $1.ingredientName }
            )
        }.sorted { $0.name < $1.name }
    }
    
    private static func iconForAisle(_ aisle: String) -> String {
        let lowercased = aisle.lowercased()
        if lowercased.contains("produce") || lowercased.contains("vegetable") || lowercased.contains("fruit") {
            return "🥬"
        } else if lowercased.contains("dairy") || lowercased.contains("milk") || lowercased.contains("cheese") {
            return "🧀"
        } else if lowercased.contains("meat") || lowercased.contains("protein") || lowercased.contains("seafood") {
            return "🥩"
        } else if lowercased.contains("bread") || lowercased.contains("bakery") {
            return "🍞"
        } else if lowercased.contains("frozen") {
            return "🧊"
        } else if lowercased.contains("spice") || lowercased.contains("seasoning") {
            return "🌶️"
        } else if lowercased.contains("canned") || lowercased.contains("pantry") {
            return "🥫"
        } else if lowercased.contains("beverage") || lowercased.contains("drink") {
            return "🥤"
        } else {
            return "📦"
        }
    }
}

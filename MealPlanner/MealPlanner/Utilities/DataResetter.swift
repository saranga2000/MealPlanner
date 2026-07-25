import Foundation
import SwiftData

/// Centralized helper to clear local data when preferences change or on fresh installs.
struct DataResetter {
    /// Wipes all user-generated data (inventory, recipes, meal plans, shopping lists).
    static func wipeAllData(container: ModelContainer) {
        let context = ModelContext(container)
        do {
            try context.delete(model: InventoryItem.self)
            try context.delete(model: Recipe.self)
            try context.delete(model: MealPlan.self)
            try context.delete(model: ShoppingListItem.self)
            try context.save()
        } catch {
            // Keep silent in production; better than crashing during startup clean.
            print("DataResetter wipeAllData error: \(error)")
        }
    }
    
    /// Clears generated content that depends on dietary/cuisine preferences, leaving inventory intact.
    static func wipePreferenceDependentData(context: ModelContext) {
        do {
            try context.delete(model: MealPlan.self)
            try context.delete(model: Recipe.self)
            try context.delete(model: ShoppingListItem.self)
            try context.save()
        } catch {
            print("DataResetter wipePreferenceDependentData error: \(error)")
        }
    }
}

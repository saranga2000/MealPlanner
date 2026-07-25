import Foundation

final class ShoppingListService {

    /// Generate a shopping list by diffing meal plan recipe ingredients against current inventory.
    /// Returns items the user needs to buy, grouped by aisle.
    static func generateShoppingList(
        from mealPlan: MealPlan,
        inventory: [InventoryItem]
    ) -> [ShoppingListItem] {
        var ingredientNeeds: [String: (amount: Double?, unit: String?, aisle: String?, recipeIds: [String])] = [:]

        // Collect all needed ingredients from recipes
        for meal in mealPlan.meals {
            guard let recipe = meal.recipe else { continue }

            for ingredient in recipe.ingredients {
                let key = ingredient.name.lowercased()
                guard !key.isEmpty else { continue }

                if var existing = ingredientNeeds[key] {
                    // Add to existing
                    if let existingAmount = existing.amount, let newAmount = ingredient.amount as Double? {
                        existing.amount = existingAmount + newAmount
                    }
                    if !existing.recipeIds.contains(recipe.id) {
                        existing.recipeIds.append(recipe.id)
                    }
                    ingredientNeeds[key] = existing
                } else {
                    // Create new entry
                    ingredientNeeds[key] = (
                        amount: ingredient.amount,
                        unit: ingredient.unit,
                        aisle: ingredient.aisle,
                        recipeIds: [recipe.id]
                    )
                }
            }
        }

        // Filter out items already in inventory
        let inventoryNames = Set(inventory.map { $0.name.lowercased() })

        var shoppingItems: [ShoppingListItem] = []

        for (name, needs) in ingredientNeeds {
            // Skip if in inventory (unless it's produce that might need more)
            if inventoryNames.contains(name) {
                // For now, skip - in future could check quantities
                continue
            }

            let item = ShoppingListItem(
                ingredientName: name.capitalized,
                amount: needs.amount,
                unit: needs.unit,
                aisle: needs.aisle ?? inferAisle(for: name),
                linkedRecipeIds: needs.recipeIds
            )
            shoppingItems.append(item)
        }

        return shoppingItems.sorted { $0.ingredientName < $1.ingredientName }
    }

    /// Infer store aisle from ingredient name using keyword matching.
    static func inferAisle(for ingredientName: String) -> String {
        let lowercased = ingredientName.lowercased()

        // Produce
        let produceKeywords = ["tomato", "onion", "garlic", "pepper", "carrot", "potato", "lettuce",
                               "spinach", "broccoli", "cucumber", "celery", "mushroom", "apple",
                               "banana", "orange", "lemon", "lime", "avocado", "herb", "cilantro",
                               "parsley", "basil", "ginger"]
        if produceKeywords.contains(where: { lowercased.contains($0) }) {
            return "Produce"
        }

        // Dairy
        let dairyKeywords = ["milk", "cheese", "yogurt", "cream", "butter", "egg"]
        if dairyKeywords.contains(where: { lowercased.contains($0) }) {
            return "Dairy"
        }

        // Meat/Protein
        let proteinKeywords = ["chicken", "beef", "pork", "fish", "salmon", "tofu", "turkey"]
        if proteinKeywords.contains(where: { lowercased.contains($0) }) {
            return "Meat & Seafood"
        }

        // Bakery
        let bakeryKeywords = ["bread", "tortilla", "pita", "naan", "roll", "bun"]
        if bakeryKeywords.contains(where: { lowercased.contains($0) }) {
            return "Bakery"
        }

        // Frozen
        let frozenKeywords = ["frozen", "ice cream"]
        if frozenKeywords.contains(where: { lowercased.contains($0) }) {
            return "Frozen"
        }

        return "Pantry"
    }
}

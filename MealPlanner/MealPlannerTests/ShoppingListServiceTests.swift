#if canImport(XCTest)
import XCTest
@testable import MealPlanner

final class ShoppingListServiceTests: XCTestCase {

    func testGenerateShoppingListExcludesInventoryItems() {
        // Recipe needs: Tomatoes, Cream, Rice
        let recipe = Recipe(id: "r1", title: "Test Recipe")
        recipe.ingredients = [
            RecipeIngredient(name: "Tomatoes", amount: 2, unit: "pcs"),
            RecipeIngredient(name: "Cream", amount: 1, unit: "cup"),
            RecipeIngredient(name: "Rice", amount: 2, unit: "cups")
        ]

        let meal = PlannedMeal(date: Date(), mealType: .lunch, recipe: recipe)
        let plan = MealPlan(weekStartDate: Date())
        plan.meals = [meal]

        // Inventory has Tomatoes and Rice
        let inventory = [
            InventoryItem(name: "Tomatoes", category: .produce),
            InventoryItem(name: "Rice", category: .grains)
        ]

        let result = ShoppingListService.generateShoppingList(from: plan, inventory: inventory)

        let names = result.map { $0.ingredientName.lowercased() }
        XCTAssertTrue(names.contains("cream"), "Cream should be in shopping list")
        XCTAssertFalse(names.contains("tomatoes"), "Tomatoes should be excluded (in inventory)")
        XCTAssertFalse(names.contains("rice"), "Rice should be excluded (in inventory)")
    }

    func testGenerateShoppingListCombinesQuantitiesAcrossRecipes() {
        let recipe1 = Recipe(id: "r1", title: "Recipe One")
        recipe1.ingredients = [RecipeIngredient(name: "Onion", amount: 1, unit: "pcs")]

        let recipe2 = Recipe(id: "r2", title: "Recipe Two")
        recipe2.ingredients = [RecipeIngredient(name: "Onion", amount: 2, unit: "pcs")]

        let meal1 = PlannedMeal(date: Date(), mealType: .lunch, recipe: recipe1)
        let meal2 = PlannedMeal(date: Date(), mealType: .dinner, recipe: recipe2)
        let plan = MealPlan(weekStartDate: Date())
        plan.meals = [meal1, meal2]

        let result = ShoppingListService.generateShoppingList(from: plan, inventory: [])

        let onionItems = result.filter { $0.ingredientName.lowercased() == "onion" }
        XCTAssertEqual(onionItems.count, 1, "Should combine into one Onion item")
        XCTAssertEqual(onionItems.first?.amount, 3, "Combined amount should be 3")
    }

    func testGenerateShoppingListAssignsAisles() {
        let recipe = Recipe(id: "r1", title: "Test Recipe")
        recipe.ingredients = [
            RecipeIngredient(name: "Chicken", amount: 500, unit: "g"),
            RecipeIngredient(name: "Milk", amount: 1, unit: "cup"),
            RecipeIngredient(name: "Tomatoes", amount: 3, unit: "pcs")
        ]

        let meal = PlannedMeal(date: Date(), mealType: .dinner, recipe: recipe)
        let plan = MealPlan(weekStartDate: Date())
        plan.meals = [meal]

        let result = ShoppingListService.generateShoppingList(from: plan, inventory: [])

        let aisleMap = Dictionary(uniqueKeysWithValues: result.map { ($0.ingredientName.lowercased(), $0.aisle ?? "") })
        XCTAssertEqual(aisleMap["chicken"], "Meat & Seafood")
        XCTAssertEqual(aisleMap["milk"], "Dairy")
        XCTAssertEqual(aisleMap["tomatoes"], "Produce")
    }

    func testGenerateShoppingListHandlesEmptyMealPlan() {
        let plan = MealPlan(weekStartDate: Date())
        plan.meals = []

        let result = ShoppingListService.generateShoppingList(from: plan, inventory: [])

        XCTAssertTrue(result.isEmpty, "Empty meal plan should produce empty shopping list")
    }

    func testEmptyIngredientNameIsSkipped() {
        let recipe = Recipe(id: "r1", title: "Test Recipe")
        recipe.ingredients = [
            RecipeIngredient(name: "", amount: 1, unit: "cup"),
            RecipeIngredient(name: "Tomatoes", amount: 2, unit: "pcs")
        ]

        let meal = PlannedMeal(date: Date(), mealType: .lunch, recipe: recipe)
        let plan = MealPlan(weekStartDate: Date())
        plan.meals = [meal]

        let result = ShoppingListService.generateShoppingList(from: plan, inventory: [])

        let names = result.map { $0.ingredientName }
        XCTAssertFalse(names.contains(""), "Empty ingredient name should be skipped")
        XCTAssertEqual(result.count, 1, "Only Tomatoes should be in the list")
    }
    func testCaseSensitiveInventoryMatching() {
        let recipe = Recipe(id: "r1", title: "Test Recipe")
        recipe.ingredients = [
            RecipeIngredient(name: "tomatoes", amount: 2, unit: "pcs"),
            RecipeIngredient(name: "Cream", amount: 1, unit: "cup")
        ]

        let meal = PlannedMeal(date: Date(), mealType: .lunch, recipe: recipe)
        let plan = MealPlan(weekStartDate: Date())
        plan.meals = [meal]

        // Inventory has "TOMATOES" in uppercase — should still match
        let inventory = [InventoryItem(name: "TOMATOES", category: .produce)]

        let result = ShoppingListService.generateShoppingList(from: plan, inventory: inventory)

        let names = result.map { $0.ingredientName.lowercased() }
        XCTAssertFalse(names.contains("tomatoes"), "TOMATOES in inventory should match tomatoes in recipe (case-insensitive)")
        XCTAssertTrue(names.contains("cream"), "Cream should still be in the list")
    }
    func testAllItemsInInventoryReturnsEmptyList() {
        let recipe = Recipe(id: "r1", title: "Test Recipe")
        recipe.ingredients = [
            RecipeIngredient(name: "Tomatoes", amount: 2, unit: "pcs"),
            RecipeIngredient(name: "Rice", amount: 1, unit: "cup"),
            RecipeIngredient(name: "Onion", amount: 1, unit: "pcs")
        ]

        let meal = PlannedMeal(date: Date(), mealType: .dinner, recipe: recipe)
        let plan = MealPlan(weekStartDate: Date())
        plan.meals = [meal]

        let inventory = [
            InventoryItem(name: "Tomatoes", category: .produce),
            InventoryItem(name: "Rice", category: .grains),
            InventoryItem(name: "Onion", category: .produce)
        ]

        let result = ShoppingListService.generateShoppingList(from: plan, inventory: inventory)

        XCTAssertTrue(result.isEmpty, "All ingredients in inventory means nothing to buy")
    }
    func testDuplicateIngredientsCombineCorrectly() {
        let recipe1 = Recipe(id: "r1", title: "Recipe One")
        recipe1.ingredients = [RecipeIngredient(name: "Garlic", amount: 3, unit: "cloves")]

        let recipe2 = Recipe(id: "r2", title: "Recipe Two")
        recipe2.ingredients = [RecipeIngredient(name: "Garlic", amount: 2, unit: "cloves")]

        let recipe3 = Recipe(id: "r3", title: "Recipe Three")
        recipe3.ingredients = [RecipeIngredient(name: "garlic", amount: 1, unit: "cloves")]

        let meal1 = PlannedMeal(date: Date(), mealType: .breakfast, recipe: recipe1)
        let meal2 = PlannedMeal(date: Date(), mealType: .lunch, recipe: recipe2)
        let meal3 = PlannedMeal(date: Date(), mealType: .dinner, recipe: recipe3)
        let plan = MealPlan(weekStartDate: Date())
        plan.meals = [meal1, meal2, meal3]

        let result = ShoppingListService.generateShoppingList(from: plan, inventory: [])

        let garlicItems = result.filter { $0.ingredientName.lowercased() == "garlic" }
        XCTAssertEqual(garlicItems.count, 1, "Three garlic entries should combine into one")
        XCTAssertEqual(garlicItems.first?.amount, 6, "Combined garlic amount should be 3+2+1=6")
    }
    func testSpecialCharactersInIngredientName() {
        let recipe = Recipe(id: "r1", title: "Test Recipe")
        recipe.ingredients = [
            RecipeIngredient(name: "Jalapeño", amount: 2, unit: "pcs"),
            RecipeIngredient(name: "Crème fraîche", amount: 1, unit: "cup")
        ]

        let meal = PlannedMeal(date: Date(), mealType: .lunch, recipe: recipe)
        let plan = MealPlan(weekStartDate: Date())
        plan.meals = [meal]

        let result = ShoppingListService.generateShoppingList(from: plan, inventory: [])

        XCTAssertEqual(result.count, 2, "Both special-character ingredients should appear")
        let names = result.map { $0.ingredientName.lowercased() }
        XCTAssertTrue(names.contains("jalapeño"), "Jalapeño should be in the list")
        XCTAssertTrue(names.contains("crème fraîche"), "Crème fraîche should be in the list")
    }
    func testVeryLargeShoppingList() {
        let recipe = Recipe(id: "r1", title: "Big Recipe")
        recipe.ingredients = (1...50).map { i in
            RecipeIngredient(name: "Ingredient\(i)", amount: Double(i), unit: "pcs")
        }

        let meal = PlannedMeal(date: Date(), mealType: .dinner, recipe: recipe)
        let plan = MealPlan(weekStartDate: Date())
        plan.meals = [meal]

        let result = ShoppingListService.generateShoppingList(from: plan, inventory: [])

        XCTAssertEqual(result.count, 50, "All 50 ingredients should be in the shopping list")
    }
}
#endif

#if canImport(XCTest)
import XCTest
import SwiftData
@testable import MealPlanner

@MainActor
final class IntegrationTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext!

    override func setUp() async throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        container = try ModelContainer(
            for: Recipe.self, RecipeIngredient.self, MealPlan.self,
                 PlannedMeal.self, InventoryItem.self, ShoppingListItem.self,
                 UserPreferences.self,
            configurations: config
        )
        context = container.mainContext
    }

    override func tearDown() async throws {
        context = nil
        container = nil
    }

    // MARK: - Test 1

    func testMealPlanToShoppingListFlow() throws {
        // Create 3 recipes with known ingredients
        let recipe1 = Recipe(id: "r1", title: "Paneer Butter Masala", cuisineType: .indian, dietaryInfo: [.vegetarian])
        recipe1.ingredients = [
            RecipeIngredient(name: "Paneer", amount: 200, unit: "g"),
            RecipeIngredient(name: "Tomatoes", amount: 3, unit: "pcs"),
            RecipeIngredient(name: "Cream", amount: 1, unit: "cup"),
            RecipeIngredient(name: "Onion", amount: 1, unit: "pcs")
        ]

        let recipe2 = Recipe(id: "r2", title: "Dal Tadka", cuisineType: .indian, dietaryInfo: [.vegetarian, .vegan])
        recipe2.ingredients = [
            RecipeIngredient(name: "Lentils", amount: 1, unit: "cup"),
            RecipeIngredient(name: "Tomatoes", amount: 2, unit: "pcs"),
            RecipeIngredient(name: "Garlic", amount: 4, unit: "cloves"),
            RecipeIngredient(name: "Cumin", amount: 1, unit: "tsp")
        ]

        let recipe3 = Recipe(id: "r3", title: "Jeera Rice", cuisineType: .indian, dietaryInfo: [.vegetarian, .vegan])
        recipe3.ingredients = [
            RecipeIngredient(name: "Basmati Rice", amount: 2, unit: "cups"),
            RecipeIngredient(name: "Cumin", amount: 1, unit: "tsp"),
            RecipeIngredient(name: "Ghee", amount: 1, unit: "tbsp")
        ]

        let recipes = [recipe1, recipe2, recipe3]
        for r in recipes { context.insert(r) }
        try context.save()

        // Inventory has Tomatoes and Basmati Rice
        let inventory = [
            InventoryItem(name: "Tomatoes", category: .produce),
            InventoryItem(name: "Basmati Rice", category: .grains)
        ]

        // Generate meal plan
        let prefs = UserPreferences(
            householdSize: 2,
            dietaryRestrictions: [.vegetarian],
            cuisinePreferences: [.indian],
            defaultServings: 2,
            breakfastEnabled: false,
            lunchEnabled: true,
            dinnerEnabled: true
        )
        let generatedMeals = MealPlanGeneratorService.generateMealPlan(
            scope: .fullWeek,
            inventory: inventory,
            preferences: prefs,
            weekStart: Date(),
            excludeTitles: [],
            recipes: recipes
        )

        XCTAssertFalse(generatedMeals.isEmpty, "Should generate meals")

        // Bridge: save generated meals into a MealPlan via saveMealPlan
        let mealPlan = try MealPlanGeneratorService.saveMealPlan(
            meals: generatedMeals,
            weekStart: Date(),
            context: context
        )

        // Generate shopping list from that plan
        let shoppingList = ShoppingListService.generateShoppingList(from: mealPlan, inventory: inventory)

        // Shopping list should not be empty (recipes need more than just tomatoes and rice)
        XCTAssertFalse(shoppingList.isEmpty, "Shopping list should contain items not in inventory")

        // Shopping list should NOT contain inventory items
        let shoppingNames = Set(shoppingList.map { $0.ingredientName.lowercased() })
        XCTAssertFalse(shoppingNames.contains("tomatoes"), "Tomatoes are in inventory, should not be on shopping list")
        XCTAssertFalse(shoppingNames.contains("basmati rice"), "Basmati Rice is in inventory, should not be on shopping list")
    }
    // MARK: - Test 2

    func testDietaryFilteringEndToEnd() {
        // 3 vegetarian recipes
        let vegRecipe1 = Recipe(id: "v1", title: "Aloo Gobi", cuisineType: .indian, dietaryInfo: [.vegetarian])
        vegRecipe1.ingredients = [
            RecipeIngredient(name: "Potato", amount: 3, unit: "pcs"),
            RecipeIngredient(name: "Cauliflower", amount: 1, unit: "head"),
            RecipeIngredient(name: "Turmeric", amount: 1, unit: "tsp")
        ]
        let vegRecipe2 = Recipe(id: "v2", title: "Palak Paneer", cuisineType: .indian, dietaryInfo: [.vegetarian])
        vegRecipe2.ingredients = [
            RecipeIngredient(name: "Spinach", amount: 2, unit: "cups"),
            RecipeIngredient(name: "Paneer", amount: 200, unit: "g")
        ]
        let vegRecipe3 = Recipe(id: "v3", title: "Chana Masala", cuisineType: .indian, dietaryInfo: [.vegetarian, .vegan])
        vegRecipe3.ingredients = [
            RecipeIngredient(name: "Chickpeas", amount: 2, unit: "cups"),
            RecipeIngredient(name: "Onion", amount: 1, unit: "pcs")
        ]

        // 2 non-vegetarian recipes
        let nonVeg1 = Recipe(id: "nv1", title: "Chicken Curry", cuisineType: .indian, dietaryInfo: [.none])
        nonVeg1.ingredients = [
            RecipeIngredient(name: "Chicken", amount: 500, unit: "g"),
            RecipeIngredient(name: "Onion", amount: 2, unit: "pcs")
        ]
        let nonVeg2 = Recipe(id: "nv2", title: "Fish Tikka", cuisineType: .indian, dietaryInfo: [.none])
        nonVeg2.ingredients = [
            RecipeIngredient(name: "Fish", amount: 400, unit: "g"),
            RecipeIngredient(name: "Lemon", amount: 1, unit: "pcs")
        ]

        let allRecipes = [vegRecipe1, vegRecipe2, vegRecipe3, nonVeg1, nonVeg2]

        let prefs = UserPreferences(
            householdSize: 2,
            dietaryRestrictions: [.vegetarian],
            cuisinePreferences: [.indian],
            defaultServings: 2,
            breakfastEnabled: false,
            lunchEnabled: true,
            dinnerEnabled: true
        )

        let meals = MealPlanGeneratorService.generateMealPlan(
            scope: .fullWeek,
            inventory: [],
            preferences: prefs,
            weekStart: Date(),
            excludeTitles: [],
            recipes: allRecipes
        )

        XCTAssertFalse(meals.isEmpty, "Should generate vegetarian meals")

        // Every meal should have .vegetarian in its dietaryInfo
        let meatKeywords = ["chicken", "fish", "beef", "pork", "lamb", "turkey", "shrimp", "bacon", "sausage"]
        for meal in meals {
            let ingredientNames = meal.recipe.ingredients.map { $0.name.lowercased() }
            for keyword in meatKeywords {
                XCTAssertFalse(ingredientNames.contains(where: { $0.contains(keyword) }),
                    "Vegetarian plan should not contain '\(keyword)' — found in \(meal.recipe.title)")
            }
        }
    }
    // MARK: - Test 3

    func testCuisineFilteringEndToEnd() {
        // 5 Indian recipes
        let indianRecipes = (1...5).map { i -> Recipe in
            let r = Recipe(id: "ind\(i)", title: "Indian Dish \(i)", cuisineType: .indian, dietaryInfo: [.vegetarian])
            r.ingredients = [RecipeIngredient(name: "Spice \(i)", amount: 1, unit: "tsp")]
            return r
        }
        // 5 Italian recipes
        let italianRecipes = (1...5).map { i -> Recipe in
            let r = Recipe(id: "ita\(i)", title: "Italian Dish \(i)", cuisineType: .italian, dietaryInfo: [.vegetarian])
            r.ingredients = [RecipeIngredient(name: "Herb \(i)", amount: 1, unit: "tsp")]
            return r
        }
        // 5 Mexican recipes
        let mexicanRecipes = (1...5).map { i -> Recipe in
            let r = Recipe(id: "mex\(i)", title: "Mexican Dish \(i)", cuisineType: .mexican, dietaryInfo: [.vegetarian])
            r.ingredients = [RecipeIngredient(name: "Chili \(i)", amount: 1, unit: "tsp")]
            return r
        }

        let allRecipes = indianRecipes + italianRecipes + mexicanRecipes

        // Only allow Indian and Italian
        let prefs = UserPreferences(
            householdSize: 2,
            dietaryRestrictions: [.vegetarian],
            cuisinePreferences: [.indian, .italian],
            defaultServings: 2,
            breakfastEnabled: false,
            lunchEnabled: true,
            dinnerEnabled: true
        )

        let meals = MealPlanGeneratorService.generateMealPlan(
            scope: .fullWeek,
            inventory: [],
            preferences: prefs,
            weekStart: Date(),
            excludeTitles: [],
            recipes: allRecipes
        )

        XCTAssertFalse(meals.isEmpty, "Should generate meals")

        let allowedCuisines: Set<CuisineType> = [.indian, .italian]
        for meal in meals {
            if let cuisine = meal.recipe.cuisineType {
                XCTAssertTrue(allowedCuisines.contains(cuisine),
                    "Cuisine \(cuisine.rawValue) should not appear — only Indian and Italian allowed")
            }
        }

        // Specifically: no Mexican recipes
        let hasMexican = meals.contains { $0.recipe.cuisineType == .mexican }
        XCTAssertFalse(hasMexican, "No Mexican recipes should appear when not in preferences")
    }
    // MARK: - Test 4

    func testInventoryAwarePlanningPrefersAvailableIngredients() {
        // Recipes that share ingredients with inventory
        let recipesWithInventory = (1...5).map { i -> Recipe in
            let r = Recipe(id: "inv\(i)", title: "Inventory Match \(i)", cuisineType: .indian, dietaryInfo: [.vegetarian])
            r.ingredients = [
                RecipeIngredient(name: "Tomatoes", amount: 1, unit: "pcs"),    // in inventory
                RecipeIngredient(name: "Onion", amount: 1, unit: "pcs"),       // in inventory
                RecipeIngredient(name: "Unique\(i)", amount: 1, unit: "cup")   // not in inventory
            ]
            return r
        }
        // Recipes with no inventory overlap
        let recipesWithout = (1...5).map { i -> Recipe in
            let r = Recipe(id: "noinv\(i)", title: "No Match \(i)", cuisineType: .indian, dietaryInfo: [.vegetarian])
            r.ingredients = [
                RecipeIngredient(name: "Exotic\(i)A", amount: 1, unit: "pcs"),
                RecipeIngredient(name: "Exotic\(i)B", amount: 1, unit: "pcs"),
                RecipeIngredient(name: "Exotic\(i)C", amount: 1, unit: "cup")
            ]
            return r
        }

        let allRecipes = recipesWithInventory + recipesWithout
        let inventory = [
            InventoryItem(name: "Tomatoes", category: .produce),
            InventoryItem(name: "Onion", category: .produce),
            InventoryItem(name: "Garlic", category: .produce),
            InventoryItem(name: "Rice", category: .grains),
            InventoryItem(name: "Salt", category: .spices)
        ]

        let prefs = UserPreferences(
            householdSize: 2,
            dietaryRestrictions: [.vegetarian],
            cuisinePreferences: [.indian],
            defaultServings: 2,
            breakfastEnabled: false,
            lunchEnabled: true,
            dinnerEnabled: true
        )

        let meals = MealPlanGeneratorService.generateMealPlan(
            scope: .fullWeek,
            inventory: inventory,
            preferences: prefs,
            weekStart: Date(),
            excludeTitles: [],
            recipes: allRecipes
        )

        XCTAssertFalse(meals.isEmpty, "Should generate meals")

        // At least some meals should have available ingredients
        let hasAvailable = meals.contains { meal in
            meal.recipe.ingredients.contains { $0.isAvailable }
        }
        XCTAssertTrue(hasAvailable, "Plan should leverage at least some available inventory")

        // Check that total available count > 0
        let totalAvailable = meals.flatMap { $0.recipe.ingredients }.filter { $0.isAvailable }.count
        XCTAssertGreaterThan(totalAvailable, 0, "Plan should have some available ingredients from inventory")
    }
    // MARK: - Test 5

    func testShoppingListCombinesQuantitiesAcrossMultipleMeals() {
        // 3 recipes all needing Onion
        let recipe1 = Recipe(id: "c1", title: "Curry")
        recipe1.ingredients = [RecipeIngredient(name: "Onion", amount: 1, unit: "pcs")]

        let recipe2 = Recipe(id: "c2", title: "Stir Fry")
        recipe2.ingredients = [RecipeIngredient(name: "Onion", amount: 2, unit: "pcs")]

        let recipe3 = Recipe(id: "c3", title: "Soup")
        recipe3.ingredients = [RecipeIngredient(name: "Onion", amount: 1, unit: "pcs")]

        let plan = MealPlan(weekStartDate: Date())
        plan.meals = [
            PlannedMeal(date: Date(), mealType: .breakfast, recipe: recipe1),
            PlannedMeal(date: Date(), mealType: .lunch, recipe: recipe2),
            PlannedMeal(date: Date(), mealType: .dinner, recipe: recipe3)
        ]

        let shoppingList = ShoppingListService.generateShoppingList(from: plan, inventory: [])

        let onionItems = shoppingList.filter { $0.ingredientName.lowercased() == "onion" }
        XCTAssertEqual(onionItems.count, 1, "Onion should appear exactly once (combined)")
        XCTAssertEqual(onionItems.first?.amount, 4, "Combined onion amount should be 1+2+1=4")
    }
    // MARK: - Test 6

    func testFullFlowFromPreferencesToShoppingList() throws {
        // Preferences: vegetarian, Indian + Italian, household 4
        let prefs = UserPreferences(
            householdSize: 4,
            dietaryRestrictions: [.vegetarian],
            cuisinePreferences: [.indian, .italian],
            defaultServings: 4,
            breakfastEnabled: false,
            lunchEnabled: true,
            dinnerEnabled: true
        )

        // 10 recipes: mix of cuisines and dietary types
        let r1 = Recipe(id: "f1", title: "Paneer Tikka", cuisineType: .indian, dietaryInfo: [.vegetarian])
        r1.ingredients = [
            RecipeIngredient(name: "Paneer", amount: 250, unit: "g"),
            RecipeIngredient(name: "Bell Pepper", amount: 2, unit: "pcs"),
            RecipeIngredient(name: "Onion", amount: 1, unit: "pcs")
        ]
        let r2 = Recipe(id: "f2", title: "Dal Makhani", cuisineType: .indian, dietaryInfo: [.vegetarian])
        r2.ingredients = [
            RecipeIngredient(name: "Black Lentils", amount: 1, unit: "cup"),
            RecipeIngredient(name: "Tomatoes", amount: 2, unit: "pcs"),
            RecipeIngredient(name: "Cream", amount: 0.5, unit: "cup")
        ]
        let r3 = Recipe(id: "f3", title: "Vegetable Biryani", cuisineType: .indian, dietaryInfo: [.vegetarian])
        r3.ingredients = [
            RecipeIngredient(name: "Rice", amount: 2, unit: "cups"),
            RecipeIngredient(name: "Mixed Vegetables", amount: 2, unit: "cups"),
            RecipeIngredient(name: "Saffron", amount: 1, unit: "pinch")
        ]
        let r4 = Recipe(id: "f4", title: "Chole Bhature", cuisineType: .indian, dietaryInfo: [.vegetarian, .vegan])
        r4.ingredients = [
            RecipeIngredient(name: "Chickpeas", amount: 2, unit: "cups"),
            RecipeIngredient(name: "Onion", amount: 2, unit: "pcs")
        ]
        let r5 = Recipe(id: "f5", title: "Aloo Paratha", cuisineType: .indian, dietaryInfo: [.vegetarian])
        r5.ingredients = [
            RecipeIngredient(name: "Potato", amount: 3, unit: "pcs"),
            RecipeIngredient(name: "Wheat Flour", amount: 2, unit: "cups")
        ]
        let r6 = Recipe(id: "f6", title: "Pasta Primavera", cuisineType: .italian, dietaryInfo: [.vegetarian])
        r6.ingredients = [
            RecipeIngredient(name: "Penne Pasta", amount: 300, unit: "g"),
            RecipeIngredient(name: "Tomatoes", amount: 3, unit: "pcs"),
            RecipeIngredient(name: "Zucchini", amount: 1, unit: "pcs")
        ]
        let r7 = Recipe(id: "f7", title: "Margherita Pizza", cuisineType: .italian, dietaryInfo: [.vegetarian])
        r7.ingredients = [
            RecipeIngredient(name: "Pizza Dough", amount: 1, unit: "ball"),
            RecipeIngredient(name: "Mozzarella", amount: 200, unit: "g"),
            RecipeIngredient(name: "Tomatoes", amount: 2, unit: "pcs")
        ]
        let r8 = Recipe(id: "f8", title: "Chicken Tikka", cuisineType: .indian, dietaryInfo: [.none])
        r8.ingredients = [
            RecipeIngredient(name: "Chicken", amount: 500, unit: "g"),
            RecipeIngredient(name: "Yogurt", amount: 1, unit: "cup")
        ]
        let r9 = Recipe(id: "f9", title: "Tacos al Pastor", cuisineType: .mexican, dietaryInfo: [.none])
        r9.ingredients = [
            RecipeIngredient(name: "Pork", amount: 400, unit: "g"),
            RecipeIngredient(name: "Tortilla", amount: 8, unit: "pcs")
        ]
        let r10 = Recipe(id: "f10", title: "Risotto", cuisineType: .italian, dietaryInfo: [.vegetarian])
        r10.ingredients = [
            RecipeIngredient(name: "Arborio Rice", amount: 1.5, unit: "cups"),
            RecipeIngredient(name: "Parmesan", amount: 100, unit: "g"),
            RecipeIngredient(name: "Onion", amount: 1, unit: "pcs")
        ]

        let allRecipes = [r1, r2, r3, r4, r5, r6, r7, r8, r9, r10]
        for r in allRecipes { context.insert(r) }
        try context.save()

        // Inventory: rice, onions, tomatoes
        let inventory = [
            InventoryItem(name: "Rice", category: .grains),
            InventoryItem(name: "Onion", category: .produce),
            InventoryItem(name: "Tomatoes", category: .produce)
        ]

        // Step 1: Generate meal plan
        let meals = MealPlanGeneratorService.generateMealPlan(
            scope: .fullWeek,
            inventory: inventory,
            preferences: prefs,
            weekStart: Date(),
            excludeTitles: [],
            recipes: allRecipes
        )

        XCTAssertFalse(meals.isEmpty, "Should generate meals")

        // Verify vegetarian + cuisine filters
        let meatKeywords = ["chicken", "pork", "beef", "fish", "lamb"]
        for meal in meals {
            // No meat ingredients
            let ingredientNames = meal.recipe.ingredients.map { $0.name.lowercased() }
            for keyword in meatKeywords {
                XCTAssertFalse(ingredientNames.contains(where: { $0.contains(keyword) }),
                    "Vegetarian plan should not contain '\(keyword)'")
            }
            // Cuisine filter
            if let cuisine = meal.recipe.cuisineType {
                XCTAssertTrue(cuisine == .indian || cuisine == .italian,
                    "Only Indian/Italian expected, got \(cuisine.rawValue)")
            }
        }

        // Step 2: Bridge to shopping list
        let mealPlan = try MealPlanGeneratorService.saveMealPlan(
            meals: meals,
            weekStart: Date(),
            context: context
        )

        let shoppingList = ShoppingListService.generateShoppingList(from: mealPlan, inventory: inventory)

        // Shopping list should exclude inventory items
        let shoppingNames = Set(shoppingList.map { $0.ingredientName.lowercased() })
        XCTAssertFalse(shoppingNames.contains("rice"), "Rice is in inventory")
        XCTAssertFalse(shoppingNames.contains("onion"), "Onion is in inventory")
        XCTAssertFalse(shoppingNames.contains("tomatoes"), "Tomatoes are in inventory")

        // All shopping list items should have aisle assignments
        for item in shoppingList {
            XCTAssertNotNil(item.aisle, "Shopping list item '\(item.ingredientName)' should have an aisle")
            XCTAssertFalse(item.aisle?.isEmpty ?? true, "Aisle should not be empty for '\(item.ingredientName)'")
        }
    }
}
#endif

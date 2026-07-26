#if canImport(XCTest)
import XCTest
@testable import MealPlanner

final class MealPlanGeneratorTests: XCTestCase {
    // Common inventory used across randomized runs
    private let baselineInventory: [InventoryItem] = [
        InventoryItem(name: "Tomatoes", category: .produce),
        InventoryItem(name: "Onion", category: .produce),
        InventoryItem(name: "Garlic", category: .produce),
        InventoryItem(name: "Basmati Rice", category: .grains),
        InventoryItem(name: "Paneer", category: .dairy),
        InventoryItem(name: "Pasta", category: .grains),
        InventoryItem(name: "Bell Pepper", category: .produce),
        InventoryItem(name: "Cheese", category: .dairy)
    ]
    
    func testWeeklyPlanRespectsPreferencesAndOptimizes() {
        for _ in 0..<5 {
            let preferences = randomPreferences()
            let meals = MealPlanGeneratorService.generateMealPlan(
                scope: .fullWeek,
                inventory: baselineInventory,
                preferences: preferences,
                weekStart: Date(),
                excludeTitles: []
            )
            // 1. Dietary compliance: when vegetarian or vegan selected, no eggs allowed
            if preferences.dietaryRestrictions.contains(.vegetarian) || preferences.dietaryRestrictions.contains(.vegan) {
                XCTAssertTrue(meals.allSatisfy { meal in
                    !meal.recipe.ingredients.contains { $0.name.lowercased().contains("egg") }
                }, "Egg ingredient found in vegetarian/vegan plan")
            }
            // 2. Cuisine compliance: any non-nil cuisine should be in selected preferences
            let cuisineSet = Set(preferences.cuisinePreferences.isEmpty ? CuisineType.allCases : preferences.cuisinePreferences)
            XCTAssertTrue(meals.allSatisfy { meal in
                guard let cuisine = meal.recipe.cuisineType else { return true }
                return cuisineSet.contains(cuisine)
            }, "Found meal with cuisine outside preferences")
            // 3. Optimization: each meal should have at least one available ingredient
            XCTAssertTrue(meals.allSatisfy { meal in
                meal.recipe.ingredients.contains(where: { $0.isAvailable })
            }, "Meals should leverage available inventory")
            // 4. No same-day repetition and minimize weekly repetition
            assertNoSameDayRepeats(meals)
            assertWeeklyRepetitionCap(meals, maxPerRecipe: 2)
        }
    }
    
    func testVegetarianNoEggsNeverContainsEggs() {
        let prefs = UserPreferences(
            householdSize: 2,
            dietaryRestrictions: [.vegetarian],
            cuisinePreferences: [.american, .italian]
        )
        let meals = MealPlanGeneratorService.generateMealPlan(
            scope: .fullWeek,
            inventory: baselineInventory,
            preferences: prefs,
            weekStart: Date(),
            excludeTitles: []
        )
        XCTAssertTrue(meals.allSatisfy { meal in
            !meal.recipe.ingredients.contains { $0.name.lowercased().contains("egg") }
        }, "Vegetarian (no eggs) plan should not include eggs")
    }

    func testCuisinePreferencesAreHonoredAndRepeatsAreCapped() {
        let prefs = UserPreferences(
            householdSize: 2,
            dietaryRestrictions: [.none],
            cuisinePreferences: [.japanese],
            defaultServings: 2,
            breakfastEnabled: false,
            lunchEnabled: true,
            dinnerEnabled: true
        )

        let meals = MealPlanGeneratorService.generateMealPlan(
            scope: .fullWeek,
            inventory: baselineInventory,
            preferences: prefs,
            weekStart: Date(),
            excludeTitles: []
        )

        // Cuisine must stay within the selected preference
        let cuisineSet = Set(prefs.cuisinePreferences)
        XCTAssertTrue(meals.allSatisfy { meal in
            guard let cuisine = meal.recipe.cuisineType else { return true }
            return cuisineSet.contains(cuisine)
        }, "Meals should remain within chosen cuisines")

        assertNoSameDayRepeats(meals)
        assertWeeklyRepetitionCap(meals, maxPerRecipe: 2)
    }
    
    func testGenerateMealPlanWithNoMatchingRecipes() {
        // No external recipes passed — generator should use template fallback, not crash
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
            recipes: []   // no external recipes
        )

        // Template fallback produces meals even with no external recipes
        XCTAssertFalse(meals.isEmpty, "Template fallback should produce meals even with no external recipes")
        XCTAssertTrue(meals.allSatisfy { !$0.recipe.title.isEmpty }, "All template meals should have titles")
    }

    func testGenerateMealPlanWithAllMealsDisabled() {
        let prefs = UserPreferences(
            householdSize: 2,
            dietaryRestrictions: [.none],
            cuisinePreferences: [.indian],
            defaultServings: 2,
            breakfastEnabled: false,
            lunchEnabled: false,
            dinnerEnabled: false
        )

        let meals = MealPlanGeneratorService.generateMealPlan(
            scope: .fullWeek,
            inventory: baselineInventory,
            preferences: prefs,
            weekStart: Date(),
            excludeTitles: []
        )

        XCTAssertTrue(meals.isEmpty, "All meals disabled should produce empty plan")
    }

    func testGenerateMealPlanRespectsServingSize() {
        let prefs = UserPreferences(
            householdSize: 4,
            dietaryRestrictions: [.none],
            cuisinePreferences: [.indian],
            defaultServings: 6,
            breakfastEnabled: false,
            lunchEnabled: false,
            dinnerEnabled: true
        )

        let meals = MealPlanGeneratorService.generateMealPlan(
            scope: .singleMeal(Date(), .dinner),
            inventory: baselineInventory,
            preferences: prefs,
            weekStart: Date(),
            excludeTitles: []
        )

        XCTAssertEqual(meals.count, 1, "Single meal scope should produce exactly one meal")
        XCTAssertEqual(meals.first?.servings, 6, "Serving size should match defaultServings from preferences")
    }

    func testInventoryCoverageCalculation() {
        // MealPlanSummary with 3 available + 2 missing = 60%
        let available = [
            GeneratedIngredient(name: "Tomatoes", amount: 1, unit: "pcs", isAvailable: true, category: .produce),
            GeneratedIngredient(name: "Rice", amount: 1, unit: "cup", isAvailable: true, category: .grains),
            GeneratedIngredient(name: "Onion", amount: 1, unit: "pcs", isAvailable: true, category: .produce)
        ]
        let missing = [
            GeneratedIngredient(name: "Cream", amount: 1, unit: "cup", isAvailable: false, category: .dairy),
            GeneratedIngredient(name: "Paneer", amount: 1, unit: "pcs", isAvailable: false, category: .dairy)
        ]

        let summary = MealPlanSummary(
            totalMeals: 1,
            mealsToCoook: 1,
            eatingOutMeals: 0,
            uniqueRecipes: 1,
            availableIngredientsCount: 3,
            missingIngredientsCount: 2,
            availableIngredients: available,
            missingIngredients: missing,
            cuisineCoverage: [.indian: 1],
            totalCalories: nil,
            dailyCalories: [:]
        )

        XCTAssertEqual(summary.inventoryCoverage, 60.0, accuracy: 0.01, "3 available / 5 total = 60%")
    }

    // MARK: - Helpers
    private func randomPreferences() -> UserPreferences {
        let household = Int.random(in: 1...6)
        let dietaryOptions: [[DietaryType]] = [
            [.none],
            [.vegetarian],
            [.vegetarianWithEggs],
            [.vegan]
        ]
        let dietary = dietaryOptions.randomElement() ?? [.none]
        let cuisinesPool = CuisineType.allCases.shuffled()
        let cuisineCount = Int.random(in: 1...min(3, cuisinesPool.count))
        let cuisines = Array(cuisinesPool.prefix(cuisineCount))
        return UserPreferences(
            householdSize: household,
            dietaryRestrictions: dietary,
            cuisinePreferences: cuisines,
            defaultServings: household
        )
    }
    
    private func assertNoSameDayRepeats(_ meals: [GeneratedMeal]) {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: meals) { meal in
            calendar.startOfDay(for: meal.date)
        }
        for (_, dayMeals) in grouped {
            let titles = dayMeals.map { $0.recipe.title.lowercased() }
            let unique = Set(titles)
            XCTAssertEqual(titles.count, unique.count, "Found repeated recipe titles within the same day")
        }
    }

    private func assertWeeklyRepetitionCap(_ meals: [GeneratedMeal], maxPerRecipe: Int) {
        let counts = Dictionary(grouping: meals, by: { $0.recipe.title.lowercased() }).mapValues { $0.count }
        XCTAssertTrue(counts.values.allSatisfy { $0 <= maxPerRecipe }, "Found recipe repeated more than \(maxPerRecipe)x in a week")
    }
}
#endif

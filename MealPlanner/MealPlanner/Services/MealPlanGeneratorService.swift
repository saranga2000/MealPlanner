import Foundation
import SwiftData

// MARK: - Meal Plan Scope
enum MealPlanScope: Equatable {
    case fullWeek
    case singleDay(Date)
    case singleMeal(Date, MealType)
    
    var displayText: String {
        switch self {
        case .fullWeek:
            return "Full Week"
        case .singleDay(let date):
            let formatter = DateFormatter()
            formatter.dateFormat = "EEEE, MMM d"
            return formatter.string(from: date)
        case .singleMeal(let date, let mealType):
            let formatter = DateFormatter()
            formatter.dateFormat = "MMM d"
            return "\(mealType.rawValue) - \(formatter.string(from: date))"
        }
    }
}

// MARK: - Generated Meal
struct GeneratedMeal: Identifiable, Equatable {
    let id = UUID()
    var date: Date
    var mealType: MealType
    var recipe: GeneratedRecipe
    var servings: Int
    var isConfirmed: Bool = false
    
    static func == (lhs: GeneratedMeal, rhs: GeneratedMeal) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - Generated Recipe
struct GeneratedRecipe: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let description: String
    let cuisineType: CuisineType?
    let dietaryInfo: [DietaryType]
    let sourceType: RecipeSourceType
    let sourceURL: String?
    let prepTimeMinutes: Int
    let cookTimeMinutes: Int
    let servings: Int
    let ingredients: [GeneratedIngredient]
    let instructions: [String]
    let imageURL: String?
    let isEatingOut: Bool
    let caloriesPerServing: Double?

    init(
        title: String,
        description: String = "",
        cuisineType: CuisineType? = nil,
        dietaryInfo: [DietaryType] = [],
        sourceType: RecipeSourceType = .aiGenerated,
        sourceURL: String? = nil,
        prepTimeMinutes: Int = 0,
        cookTimeMinutes: Int = 0,
        servings: Int = 2,
        ingredients: [GeneratedIngredient] = [],
        instructions: [String] = [],
        imageURL: String? = nil,
        isEatingOut: Bool = false,
        caloriesPerServing: Double? = nil
    ) {
        self.title = title
        self.description = description
        self.cuisineType = cuisineType
        self.dietaryInfo = dietaryInfo
        self.sourceType = sourceType
        self.sourceURL = sourceURL
        self.prepTimeMinutes = prepTimeMinutes
        self.cookTimeMinutes = cookTimeMinutes
        self.servings = servings
        self.ingredients = ingredients
        self.instructions = instructions
        self.imageURL = imageURL
        self.isEatingOut = isEatingOut
        self.caloriesPerServing = caloriesPerServing
    }
    
    var totalTimeMinutes: Int { prepTimeMinutes + cookTimeMinutes }
    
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
    
    static func == (lhs: GeneratedRecipe, rhs: GeneratedRecipe) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - Generated Ingredient
struct GeneratedIngredient: Identifiable, Equatable, Hashable {
    let id: UUID
    let name: String
    let amount: Double
    let unit: String
    var isAvailable: Bool
    var category: IngredientCategory
    
    init(name: String, amount: Double, unit: String, isAvailable: Bool = false, category: IngredientCategory) {
        self.id = UUID()
        self.name = name
        self.amount = amount
        self.unit = unit
        self.isAvailable = isAvailable
        self.category = category
    }
        var displayAmount: String {
        if amount == floor(amount) {
            return "\(Int(amount)) \(unit)"
        } else {
            return String(format: "%.1f %@", amount, unit)
        }
    }
}

// MARK: - Meal Plan Summary
struct MealPlanSummary {
    let totalMeals: Int
    let mealsToCoook: Int
    let eatingOutMeals: Int
    let uniqueRecipes: Int
    let availableIngredientsCount: Int
    let missingIngredientsCount: Int
    let availableIngredients: [GeneratedIngredient]
    let missingIngredients: [GeneratedIngredient]
    let cuisineCoverage: [CuisineType: Int]
    let totalCalories: Double?
    let dailyCalories: [Date: Double]

    var inventoryCoverage: Double {
        let total = availableIngredientsCount + missingIngredientsCount
        guard total > 0 else { return 0 }
        return Double(availableIngredientsCount) / Double(total) * 100
    }

    var averageDailyCalories: Double? {
        guard !dailyCalories.isEmpty else { return nil }
        let total = dailyCalories.values.reduce(0, +)
        return total / Double(dailyCalories.count)
    }
}

// MARK: - Meal Plan Generator Service
final class MealPlanGeneratorService {
    
    // Track used recipes to avoid repetition
    private static var usedRecipeTitles: Set<String> = []
    static var generatedTemplateCache: [String: [RecipeTemplate]] = [:]
    static let minimumTemplatePoolSize = 21
    
    // MARK: - Generate Meal Plan
    
    static func generateMealPlan(
        scope: MealPlanScope,
        inventory: [InventoryItem],
        preferences: UserPreferences,
        weekStart: Date,
        excludeTitles: Set<String> = [],
        favoriteRecipes: [Recipe] = [],
        recipes: [Recipe] = []
    ) -> [GeneratedMeal] {
        let inventoryNames = Set(inventory.map { $0.name.lowercased() })
        let cuisines = preferences.cuisinePreferences.isEmpty ? CuisineType.allCases : preferences.cuisinePreferences
        let dietary = preferences.dietaryRestrictions
        let allowedCuisines = cuisines
        let maxOccurrencesPerWeek = 2
        let mealsPerDay = (preferences.breakfastEnabled ? 1 : 0) + (preferences.lunchEnabled ? 1 : 0) + (preferences.dinnerEnabled ? 1 : 0)
        let totalMealsNeeded: Int
        switch scope {
        case .fullWeek:
            totalMealsNeeded = mealsPerDay * 7
        case .singleDay:
            totalMealsNeeded = mealsPerDay
        case .singleMeal:
            totalMealsNeeded = 1
        }
        let maxUniqueTarget = max(0, totalMealsNeeded - 2)
        
        var meals: [GeneratedMeal] = []
        var localUsedTitles = excludeTitles
        var usageCounts: [String: Int] = Dictionary(uniqueKeysWithValues: excludeTitles.map { ($0.lowercased(), 1) })

        func recordUsage(_ title: String) {
            localUsedTitles.insert(title)
            usageCounts[title.lowercased(), default: 0] += 1
        }
        
        switch scope {
        case .fullWeek:
            // Reset for new week generation
            usedRecipeTitles.removeAll()
            usedRecipeTitles = excludeTitles
            
            let days = daysInWeek(from: weekStart)
            for (index, day) in days.enumerated() {
                var dayUsedTitles: Set<String> = []
                let dayCuisine = cuisines[index % cuisines.count]
                // Add breakfast (simpler)
                // Add breakfast (simpler)
                if preferences.breakfastEnabled {
                    let forceNewTitle = localUsedTitles.count < maxUniqueTarget
                    // Strict same-day exclusion: Add dayUsedTitles to exclude list
                    let strictExcludes = localUsedTitles.union(dayUsedTitles)
                    let protected = dayUsedTitles.union(forceNewTitle ? localUsedTitles : [])
                    
                    let recipe = generateBreakfastRecipe(
                        cuisine: dayCuisine,
                        dietary: dietary,
                        inventory: inventoryNames,
                        servings: preferences.defaultServings,
                        excludeTitles: strictExcludes,
                        protectedTitles: protected,
                        requireUnique: forceNewTitle,
                        usageCounts: usageCounts,
                        maxWeeklyOccurrences: maxOccurrencesPerWeek,
                        favoriteRecipes: favoriteRecipes,
                        allRecipes: recipes
                    )
                    dayUsedTitles.insert(recipe.title)
                    recordUsage(recipe.title)
                    meals.append(GeneratedMeal(
                        date: day,
                        mealType: .breakfast,
                        recipe: recipe,
                        servings: preferences.defaultServings
                    ))
                }
                
                // Add lunch
                if preferences.lunchEnabled {
                    let forceNewTitle = localUsedTitles.count < maxUniqueTarget
                    // Strict same-day exclusion: Add dayUsedTitles to exclude list
                    let strictExcludes = localUsedTitles.union(dayUsedTitles)
                    let protected = dayUsedTitles.union(forceNewTitle ? localUsedTitles : [])
                    
                    let recipe = generateRecipe(
                        for: .lunch,
                        cuisine: dayCuisine,
                        dietary: dietary,
                        inventory: inventoryNames,
                        servings: preferences.defaultServings,
                        excludeTitles: strictExcludes,
                        protectedTitles: protected,
                        requireUnique: forceNewTitle,
                        allowedCuisines: allowedCuisines,
                        usageCounts: usageCounts,
                        maxWeeklyOccurrences: maxOccurrencesPerWeek,
                        favoriteRecipes: favoriteRecipes,
                        allRecipes: recipes
                    )
                    dayUsedTitles.insert(recipe.title)
                    recordUsage(recipe.title)
                    meals.append(GeneratedMeal(
                        date: day,
                        mealType: .lunch,
                        recipe: recipe,
                        servings: preferences.defaultServings
                    ))
                }
                
                // Add dinner
                if preferences.dinnerEnabled {
                    let forceNewTitle = localUsedTitles.count < maxUniqueTarget
                    // Strict same-day exclusion: Add dayUsedTitles to exclude list
                    let strictExcludes = localUsedTitles.union(dayUsedTitles)
                    let protected = dayUsedTitles.union(forceNewTitle ? localUsedTitles : [])
                    
                    let recipe = generateRecipe(
                        for: .dinner,
                        cuisine: dayCuisine,
                        dietary: dietary,
                        inventory: inventoryNames,
                        servings: preferences.defaultServings,
                        excludeTitles: strictExcludes,
                        protectedTitles: protected,
                        requireUnique: forceNewTitle,
                        allowedCuisines: allowedCuisines,
                        usageCounts: usageCounts,
                        maxWeeklyOccurrences: maxOccurrencesPerWeek,
                        favoriteRecipes: favoriteRecipes,
                        allRecipes: recipes
                    )
                    dayUsedTitles.insert(recipe.title)
                    recordUsage(recipe.title)
                    meals.append(GeneratedMeal(
                        date: day,
                        mealType: .dinner,
                        recipe: recipe,
                        servings: preferences.defaultServings
                    ))
                }
            }
            
        case .singleDay(let date):
            let cuisineIndex = Calendar.current.component(.day, from: date) % cuisines.count
            let cuisine = cuisines[cuisineIndex]
            var dayUsedTitles: Set<String> = []
            
            if preferences.breakfastEnabled {
                let forceNewTitle = localUsedTitles.count < maxUniqueTarget
                let protected = dayUsedTitles.union(forceNewTitle ? localUsedTitles : [])
                let recipe = generateBreakfastRecipe(
                    cuisine: cuisine,
                    dietary: dietary,
                    inventory: inventoryNames,
                    servings: preferences.defaultServings,
                    excludeTitles: localUsedTitles,
                    protectedTitles: protected,
                    requireUnique: forceNewTitle,
                    usageCounts: usageCounts,
                    maxWeeklyOccurrences: maxOccurrencesPerWeek,
                    favoriteRecipes: favoriteRecipes,
                    allRecipes: recipes
                )
                dayUsedTitles.insert(recipe.title)
                recordUsage(recipe.title)
                meals.append(GeneratedMeal(
                    date: date,
                    mealType: .breakfast,
                    recipe: recipe,
                    servings: preferences.defaultServings
                ))
            }
            
            if preferences.lunchEnabled {
                let forceNewTitle = localUsedTitles.count < maxUniqueTarget
                let protected = dayUsedTitles.union(forceNewTitle ? localUsedTitles : [])
                let recipe = generateRecipe(
                    for: .lunch,
                    cuisine: cuisine,
                    dietary: dietary,
                    inventory: inventoryNames,
                    servings: preferences.defaultServings,
                    excludeTitles: localUsedTitles,
                    protectedTitles: protected,
                    requireUnique: forceNewTitle,
                    allowedCuisines: allowedCuisines,
                    usageCounts: usageCounts,
                    maxWeeklyOccurrences: maxOccurrencesPerWeek,
                    favoriteRecipes: favoriteRecipes,
                    allRecipes: recipes
                )
                dayUsedTitles.insert(recipe.title)
                recordUsage(recipe.title)
                meals.append(GeneratedMeal(
                    date: date,
                    mealType: .lunch,
                    recipe: recipe,
                    servings: preferences.defaultServings
                ))
            }
            
            if preferences.dinnerEnabled {
                let forceNewTitle = localUsedTitles.count < maxUniqueTarget
                let protected = dayUsedTitles.union(forceNewTitle ? localUsedTitles : [])
                let recipe = generateRecipe(
                    for: .dinner,
                    cuisine: cuisine,
                    dietary: dietary,
                    inventory: inventoryNames,
                    servings: preferences.defaultServings,
                    excludeTitles: localUsedTitles,
                    protectedTitles: protected,
                    requireUnique: forceNewTitle,
                    allowedCuisines: allowedCuisines,
                    usageCounts: usageCounts,
                    maxWeeklyOccurrences: maxOccurrencesPerWeek,
                    favoriteRecipes: favoriteRecipes,
                    allRecipes: recipes
                )
                dayUsedTitles.insert(recipe.title)
                recordUsage(recipe.title)
                meals.append(GeneratedMeal(
                    date: date,
                    mealType: .dinner,
                    recipe: recipe,
                    servings: preferences.defaultServings
                ))
            }
            
        case .singleMeal(let date, let mealType):
            let cuisineIndex = Calendar.current.component(.day, from: date) % cuisines.count
            let cuisine = cuisines[cuisineIndex]
            let forceNewTitle = localUsedTitles.count < maxUniqueTarget
            let protected = forceNewTitle ? localUsedTitles : []
            let recipe: GeneratedRecipe
            if mealType == .breakfast {
                recipe = generateBreakfastRecipe(
                    cuisine: cuisine,
                    dietary: dietary,
                    inventory: inventoryNames,
                    servings: preferences.defaultServings,
                    excludeTitles: localUsedTitles,
                    protectedTitles: protected,
                    requireUnique: forceNewTitle,
                    usageCounts: usageCounts,
                    maxWeeklyOccurrences: maxOccurrencesPerWeek,
                    favoriteRecipes: favoriteRecipes,
                    allRecipes: recipes
                )
            } else {
                recipe = generateRecipe(
                    for: mealType,
                    cuisine: cuisine,
                    dietary: dietary,
                    inventory: inventoryNames,
                    servings: preferences.defaultServings,
                    excludeTitles: localUsedTitles,
                    protectedTitles: protected,
                    requireUnique: forceNewTitle,
                    allowedCuisines: allowedCuisines,
                    usageCounts: usageCounts,
                    maxWeeklyOccurrences: maxOccurrencesPerWeek,
                    favoriteRecipes: favoriteRecipes,
                    allRecipes: recipes
                )
            }
            
            meals.append(GeneratedMeal(
                date: date,
                mealType: mealType,
                recipe: recipe,
                servings: preferences.defaultServings
            ))
            recordUsage(recipe.title)
        }
        
        return meals
    }
    
    // MARK: - Calculate Summary
    
    static func calculateSummary(meals: [GeneratedMeal]) -> MealPlanSummary {
        var allIngredients: [GeneratedIngredient] = []
        var cuisineCounts: [CuisineType: Int] = [:]
        var uniqueRecipeIds = Set<UUID>()
        var eatingOutCount = 0
        var weeklyCalories: Double = 0
        var hasAnyCalories = false
        var dailyCals: [Date: Double] = [:]

        for meal in meals {
            if meal.recipe.isEatingOut {
                eatingOutCount += 1
                continue
            }

            uniqueRecipeIds.insert(meal.recipe.id)
            allIngredients.append(contentsOf: meal.recipe.ingredients)

            if let cuisine = meal.recipe.cuisineType {
                cuisineCounts[cuisine, default: 0] += 1
            }

            if let cal = meal.recipe.caloriesPerServing {
                let mealCal = cal * Double(meal.servings)
                weeklyCalories += mealCal
                hasAnyCalories = true
                let day = Calendar.current.startOfDay(for: meal.date)
                dailyCals[day, default: 0] += mealCal
            }
        }

        // Deduplicate ingredients by name
        var seenNames = Set<String>()
        var uniqueIngredients: [GeneratedIngredient] = []
        for ingredient in allIngredients {
            let key = ingredient.name.lowercased()
            if !seenNames.contains(key) {
                seenNames.insert(key)
                uniqueIngredients.append(ingredient)
            }
        }

        let available = uniqueIngredients.filter { $0.isAvailable }
        let missing = uniqueIngredients.filter { !$0.isAvailable }

        return MealPlanSummary(
            totalMeals: meals.count,
            mealsToCoook: meals.count - eatingOutCount,
            eatingOutMeals: eatingOutCount,
            uniqueRecipes: uniqueRecipeIds.count,
            availableIngredientsCount: available.count,
            missingIngredientsCount: missing.count,
            availableIngredients: available,
            missingIngredients: missing,
            cuisineCoverage: cuisineCounts,
            totalCalories: hasAnyCalories ? weeklyCalories : nil,
            dailyCalories: dailyCals
        )
    }
    
    // MARK: - Save Meal Plan
    
    static func saveMealPlan(
        meals: [GeneratedMeal],
        weekStart: Date,
        context: ModelContext
    ) throws -> MealPlan {
        let mealPlan = MealPlan(weekStartDate: weekStart)
        
        for generatedMeal in meals {
            // Handle eating out meals differently
            if generatedMeal.recipe.isEatingOut {
                let plannedMeal = PlannedMeal(
                    date: generatedMeal.date,
                    mealType: generatedMeal.mealType,
                    servings: 1,
                    recipe: nil,
                    isEatingOut: true
                )
                mealPlan.meals.append(plannedMeal)
                continue
            }
            
            // Create Recipe model
            let recipe = Recipe(
                title: generatedMeal.recipe.title,
                description: generatedMeal.recipe.description,
                imageURL: generatedMeal.recipe.imageURL,
                sourceURL: generatedMeal.recipe.sourceURL,
                sourceType: generatedMeal.recipe.sourceType,
                servings: generatedMeal.recipe.servings,
                prepTimeMinutes: generatedMeal.recipe.prepTimeMinutes,
                cookTimeMinutes: generatedMeal.recipe.cookTimeMinutes,
                instructions: generatedMeal.recipe.instructions,
                cuisineType: generatedMeal.recipe.cuisineType,
                dietaryInfo: generatedMeal.recipe.dietaryInfo,
                caloriesPerServing: generatedMeal.recipe.caloriesPerServing
            )
            
            // Add ingredients
            for ing in generatedMeal.recipe.ingredients {
                let recipeIngredient = RecipeIngredient(
                    name: ing.name,
                    amount: ing.amount,
                    unit: ing.unit
                )
                recipe.ingredients.append(recipeIngredient)
            }
            
            context.insert(recipe)
            
            // Create PlannedMeal
            let plannedMeal = PlannedMeal(
                date: generatedMeal.date,
                mealType: generatedMeal.mealType,
                servings: generatedMeal.servings,
                recipe: recipe,
                isEatingOut: false
            )
            
            mealPlan.meals.append(plannedMeal)
        }
        
        context.insert(mealPlan)
        try context.save()
        
        return mealPlan
    }
    
    // MARK: - Helpers
    
    private static func daysInWeek(from weekStart: Date) -> [Date] {
        (0..<7).compactMap {
            Calendar.current.date(byAdding: .day, value: $0, to: weekStart)
        }
    }

    static func templateCacheKey(cuisine: CuisineType, mealType: MealType, dietary: [DietaryType]) -> String {
        let dietKey = dietaryLabel(dietary)
        return "\(cuisine.rawValue)|\(mealType.rawValue)|\(dietKey)"
    }

    static func dietaryLabel(_ dietary: [DietaryType]) -> String {
        guard !dietary.isEmpty else { return "default" }
        return dietary.map { $0.rawValue }.sorted().joined(separator: ",")
    }

    static func baseIngredients(for dietary: [DietaryType]) -> [GeneratedIngredient] {
        let isVegan = dietary.contains(.vegan)
        let isVegetarian = isVegan || dietary.contains(.vegetarian) || dietary.contains(.vegetarianWithEggs)
        let isGlutenFree = dietary.contains(.glutenFree)
        let isDairyFree = dietary.contains(.dairyFree) || isVegan

        let grainName = isGlutenFree ? "Quinoa" : "Whole Wheat Pasta"
        let proteinName: String
        if isVegan || isDairyFree { proteinName = "Chickpeas" }
        else if isVegetarian { proteinName = "Paneer" }
        else { proteinName = "Chicken Breast" }

        let ingredients: [GeneratedIngredient] = [
            GeneratedIngredient(name: grainName, amount: 2, unit: "cups", isAvailable: false, category: .grains),
            GeneratedIngredient(name: proteinName, amount: 300, unit: "g", isAvailable: false, category: .protein),
            GeneratedIngredient(name: "Bell Pepper", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Onion", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Garlic", amount: 3, unit: "cloves", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Olive Oil", amount: 2, unit: "tbsp", isAvailable: false, category: .condiments),
            GeneratedIngredient(name: "Salt", amount: 1, unit: "tsp", isAvailable: false, category: .spices),
            GeneratedIngredient(name: "Black Pepper", amount: 0.5, unit: "tsp", isAvailable: false, category: .spices)
        ]
        if isDairyFree || isVegan { return ingredients }
        return ingredients + [GeneratedIngredient(name: "Yogurt", amount: 0.5, unit: "cup", isAvailable: false, category: .dairy)]
    }

    static func generatePlaceholderTemplates(count: Int, cuisine: CuisineType, mealType: MealType, dietary: [DietaryType], startIndex: Int = 1) -> [RecipeTemplate] {
        let dietDescriptor = dietaryLabel(dietary) == "default" ? "" : " (\(dietaryLabel(dietary)))"
        let safeIngredients = baseIngredients(for: dietary)
        return (0..<count).map { offset in
            let number = startIndex + offset
            let title = "\(cuisine.rawValue) \(mealType.rawValue) Recipe #\(number)"
            return RecipeTemplate(
                title: title,
                description: "Auto-generated \(cuisine.rawValue) \(mealType.rawValue.lowercased())\(dietDescriptor)",
                prepTime: 15,
                cookTime: 20,
                ingredients: safeIngredients,
                instructions: [
                    "Prep all ingredients",
                    "Sauté aromatics in oil",
                    "Add protein and cook through",
                    "Add grains and seasonings",
                    "Simmer until flavors combine"
                ]
            )
        }
    }

    static func ensureTemplates(cuisine: CuisineType, mealType: MealType, dietary: [DietaryType], base: [RecipeTemplate]) -> [RecipeTemplate] {
        let key = templateCacheKey(cuisine: cuisine, mealType: mealType, dietary: dietary)
        var templates: [RecipeTemplate] = base
        if let cached = generatedTemplateCache[key] {
            templates.append(contentsOf: cached)
        }
        if templates.count < minimumTemplatePoolSize {
            let needed = minimumTemplatePoolSize - templates.count
            let generated = generatePlaceholderTemplates(
                count: needed,
                cuisine: cuisine,
                mealType: mealType,
                dietary: dietary,
                startIndex: templates.count + 1
            )
            generatedTemplateCache[key] = generated
            templates.append(contentsOf: generated)
        }
        return templates
    }

    private static func normalizedTokens(_ name: String) -> Set<String> {
        let separators = CharacterSet.alphanumerics.inverted
        return Set(name
            .lowercased()
            .components(separatedBy: separators)
            .filter { !$0.isEmpty })
    }

    private static func inventoryContainsIngredient(_ ingredientName: String, inventory: Set<String>) -> Bool {
        let lowerName = ingredientName.lowercased()
        if inventory.contains(lowerName) { return true }
        let nameTokens = normalizedTokens(lowerName)
        for item in inventory {
            if item.contains(lowerName) || lowerName.contains(item) { return true }
            if !nameTokens.isDisjoint(with: normalizedTokens(item)) { return true }
        }
        return false
    }

    private static func availabilityScore(for ingredientName: String, inventory: Set<String>) -> Int {
        let nameTokens = normalizedTokens(ingredientName)
        var best = 0
        for item in inventory {
            let overlap = nameTokens.intersection(normalizedTokens(item)).count
            if overlap > best { best = overlap }
        }
        return best
    }

    private static func ensureIngredientAvailability(_ ingredients: [GeneratedIngredient], inventory: Set<String>) -> [GeneratedIngredient] {
        if ingredients.contains(where: { $0.isAvailable }) { return ingredients }
        guard !ingredients.isEmpty else { return ingredients }
        var updated = ingredients
        let bestIndex = ingredients.enumerated()
            .map { ($0.offset, availabilityScore(for: $0.element.name, inventory: inventory)) }
            .max(by: { $0.1 < $1.1 })?.0 ?? 0
        updated[bestIndex].isAvailable = true
        return updated
    }

    private static func templateContainsEggs(_ template: RecipeTemplate) -> Bool {
        template.ingredients.contains { $0.name.lowercased().contains("egg") }
    }

    private static func templateSatisfiesDietary(_ template: RecipeTemplate, dietary: [DietaryType]) -> Bool {
        let names = template.ingredients.map { $0.name.lowercased() }
        func contains(_ keywords: [String]) -> Bool {
            names.contains { name in keywords.contains { keyword in name.contains(keyword) } }
        }
        let avoidsMeat = dietary.contains(.vegetarian) || dietary.contains(.vegetarianWithEggs) || dietary.contains(.vegan)
        if avoidsMeat && contains(["chicken", "beef", "pork", "fish", "shrimp", "lamb", "bacon", "sausage"]) {
            return false
        }
        let disallowEggs = dietary.contains(.vegan) || dietary.contains(.vegetarian)
        if disallowEggs && contains(["egg"]) {
            return false
        }
        if (dietary.contains(.vegan) || dietary.contains(.dairyFree)) && contains(["milk", "butter", "cheese", "yogurt", "cream", "ghee"])
        {
            return false
        }
        if dietary.contains(.vegan) && contains(["honey"]) {
            return false
        }
        if dietary.contains(.glutenFree) && contains(["wheat", "bread", "pasta", "semolina", "flour"])
        {
            return false
        }
        return true
    }
    
    private static func generateRecipe(
        for mealType: MealType,
        cuisine: CuisineType,
        dietary: [DietaryType],
        inventory: Set<String>,
        servings: Int,
        excludeTitles: Set<String> = [],
        protectedTitles: Set<String> = [],
        requireUnique: Bool = false,
        allowedCuisines: [CuisineType],
        usageCounts: [String: Int],
        maxWeeklyOccurrences: Int,
        favoriteRecipes: [Recipe],
        allRecipes: [Recipe]
    ) -> GeneratedRecipe {
        let favoriteTitles = Set(favoriteRecipes.map { $0.title.lowercased() })
        let protectedLower = Set(protectedTitles.map { $0.lowercased() })
        let excludeLower = Set(excludeTitles.map { $0.lowercased() })
        let softExcludes = excludeLower.subtracting(protectedLower)
        let allowedDietary = dietary.filter { $0 != .none }

        func matchesCuisine(_ recipe: Recipe) -> Bool {
            guard let c = recipe.cuisineType else { return allowedCuisines.isEmpty }
            if allowedCuisines.isEmpty { return true }
            return allowedCuisines.contains(c)
        }

        func matchesDietary(_ recipe: Recipe) -> Bool {
            guard !allowedDietary.isEmpty else { return true }
            let recipeDiets = Set(recipe.dietaryInfo)
            return !recipeDiets.isDisjoint(with: Set(allowedDietary))
        }

        let basePool = allRecipes.filter { matchesCuisine($0) && matchesDietary($0) }
        let pool = basePool.isEmpty ? allRecipes : basePool

        func filtered(recipes: [Recipe], relaxSoft: Bool) -> [Recipe] {
            recipes.filter { recipe in
                let lower = recipe.title.lowercased()
                if protectedLower.contains(lower) { return false }
                if (usageCounts[lower] ?? 0) >= maxWeeklyOccurrences { return false }
                if !relaxSoft && softExcludes.contains(lower) { return false }
                return true
            }
        }

        var candidates = filtered(recipes: pool, relaxSoft: false)
        if candidates.isEmpty {
            candidates = filtered(recipes: pool, relaxSoft: true)
        }
        if candidates.isEmpty {
            candidates = pool.filter { !protectedLower.contains($0.title.lowercased()) }
        }
        if candidates.isEmpty {
            candidates = pool
        }
        if candidates.isEmpty {
            // Fall back to template-based generation
            let templates = getRecipeTemplates(cuisine: cuisine, mealType: mealType, dietary: dietary)
                .filter { templateSatisfiesDietary($0, dietary: dietary) }
            var templateCandidates = templates.filter { t in
                let lower = t.title.lowercased()
                return !protectedLower.contains(lower) && (usageCounts[lower] ?? 0) < maxWeeklyOccurrences
            }
            if templateCandidates.isEmpty {
                templateCandidates = templates.filter { !protectedLower.contains($0.title.lowercased()) }
            }
            if templateCandidates.isEmpty { templateCandidates = templates }
            guard let chosen = templateCandidates.randomElement() else {
                return GeneratedRecipe(title: "No Recipes", description: "", cuisineType: nil, dietaryInfo: [], sourceType: .aiGenerated, servings: servings, ingredients: [], instructions: [])
            }
            var ingredients = chosen.ingredients.map { ing in
                GeneratedIngredient(
                    name: ing.name, amount: ing.amount, unit: ing.unit,
                    isAvailable: inventoryContainsIngredient(ing.name, inventory: inventory),
                    category: ing.category
                )
            }
            ingredients = ensureIngredientAvailability(ingredients, inventory: inventory)
            return GeneratedRecipe(
                title: chosen.title, description: chosen.description,
                cuisineType: cuisine, servings: servings,
                ingredients: ingredients, instructions: chosen.instructions
            )
        }

        func score(_ recipe: Recipe) -> Int {
            let available = recipe.ingredients.filter { ing in
                inventoryContainsIngredient(ing.name, inventory: inventory)
            }.count
            let missing = recipe.ingredients.count - available
            let lower = recipe.title.lowercased()
            var s = available * 5 - missing * 2
            if favoriteTitles.contains(lower) { s += 20 }
            s -= (usageCounts[lower] ?? 0) * 3
            return s
        }

        let scored = candidates.map { ($0, score($0)) }
        let bestScore = scored.map { $0.1 }.max() ?? 0
        let top = scored.filter { $0.1 >= max(bestScore - 4, Int.min) }
        let chosen = top.randomElement()?.0 ?? candidates.randomElement()!

        var ingredients = chosen.ingredients.map { ing -> GeneratedIngredient in
            let category = CategoryInference.inferCategory(from: ing.name)
            var ingredient = GeneratedIngredient(
                name: ing.name,
                amount: ing.amount,
                unit: ing.unit,
                isAvailable: inventoryContainsIngredient(ing.name, inventory: inventory),
                category: category
            )
            return ingredient
        }
        ingredients = ensureIngredientAvailability(ingredients, inventory: inventory)

        let desc = chosen.descriptionText ?? ""
        return GeneratedRecipe(
            title: chosen.title,
            description: desc,
            cuisineType: chosen.cuisineType,
            dietaryInfo: chosen.dietaryInfo,
            sourceType: chosen.sourceType,
            sourceURL: chosen.sourceURL,
            prepTimeMinutes: chosen.prepTimeMinutes,
            cookTimeMinutes: chosen.cookTimeMinutes,
            servings: chosen.servings,
            ingredients: ingredients,
            instructions: chosen.instructions,
            imageURL: chosen.imageURL,
            isEatingOut: false,
            caloriesPerServing: chosen.caloriesPerServing
        )
    }

    private static func generateBreakfastRecipe(
        cuisine: CuisineType,
        dietary: [DietaryType],
        inventory: Set<String>,
        servings: Int,
        excludeTitles: Set<String> = [],
        protectedTitles: Set<String> = [],
        requireUnique: Bool = false,
        usageCounts: [String: Int],
        maxWeeklyOccurrences: Int,
        favoriteRecipes: [Recipe],
        allRecipes: [Recipe]
    ) -> GeneratedRecipe {
        return generateRecipe(
            for: .breakfast,
            cuisine: cuisine,
            dietary: dietary,
            inventory: inventory,
            servings: servings,
            excludeTitles: excludeTitles,
            protectedTitles: protectedTitles,
            requireUnique: requireUnique,
            allowedCuisines: [cuisine],
            usageCounts: usageCounts,
            maxWeeklyOccurrences: maxWeeklyOccurrences,
            favoriteRecipes: favoriteRecipes,
            allRecipes: allRecipes
        )
    }
}

// MARK: - Recipe Templates
struct RecipeTemplate {
    let title: String
    let description: String
    let prepTime: Int
    let cookTime: Int
    let ingredients: [GeneratedIngredient]
    let instructions: [String]
}

func getRecipeTemplates(cuisine: CuisineType, mealType: MealType, dietary: [DietaryType]) -> [RecipeTemplate] {
    let isVegetarian = dietary.contains(.vegetarian) || dietary.contains(.vegetarianWithEggs) || dietary.contains(.vegan)
    
    let base: [RecipeTemplate]
    switch cuisine {
    case .indian:
        base = isVegetarian ? indianVegRecipes : indianRecipes
    case .italian:
        base = isVegetarian ? italianVegRecipes : italianRecipes
    case .mexican:
        base = isVegetarian ? mexicanVegRecipes : mexicanRecipes
    case .chinese:
        base = isVegetarian ? chineseVegRecipes : chineseRecipes
    case .thai:
        base = isVegetarian ? thaiVegRecipes : thaiRecipes
    case .mediterranean:
        base = mediterraneanRecipes
    case .american:
        base = isVegetarian ? americanVegRecipes : americanRecipes
    case .french:
        base = frenchRecipes
    case .korean:
        base = isVegetarian ? koreanVegRecipes : koreanRecipes
    case .japanese:
        base = isVegetarian ? japaneseVegRecipes : japaneseRecipes
    case .middleEastern:
        base = middleEasternRecipes
    }
    return MealPlanGeneratorService.ensureTemplates(
        cuisine: cuisine,
        mealType: mealType,
        dietary: dietary,
        base: base
    )
}

// Map breakfast recipe titles to their associated cuisine so we can honor user preferences.
private let breakfastCuisineMap: [String: CuisineType] = [
    "Masala Omelette": .indian,
    "Scrambled Eggs": .american,
    "French Toast": .french,
    "Poha": .indian,
    "Upma": .indian,
    "Avocado Toast": .american,
    "Idli with Sambar": .indian,
    "Oatmeal with Fruits": .american,
    "Dosa with Chutney": .indian
]

func getBreakfastTemplates(cuisine: CuisineType, dietary: [DietaryType]) -> [RecipeTemplate] {
    let isVegan = dietary.contains(.vegan)
    let isVegetarianNoEggs = dietary.contains(.vegetarian)
    let allowsEggs = !isVegan && !isVegetarianNoEggs
    
    var recipes: [RecipeTemplate] = []
    
    // Egg-based recipes (only if eggs allowed)
    if allowsEggs {
        recipes.append(contentsOf: [
            RecipeTemplate(
                title: "Masala Omelette",
                description: "Fluffy eggs with Indian spices and vegetables",
                prepTime: 5,
                cookTime: 10,
                ingredients: [
                    GeneratedIngredient(name: "Eggs", amount: 3, unit: "pcs", isAvailable: false, category: .protein),
                    GeneratedIngredient(name: "Onion", amount: 0.5, unit: "pcs", isAvailable: false, category: .produce),
                    GeneratedIngredient(name: "Green Chilies", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
                    GeneratedIngredient(name: "Fresh Coriander", amount: 2, unit: "tbsp", isAvailable: false, category: .produce),
                    GeneratedIngredient(name: "Turmeric Powder", amount: 0.25, unit: "tsp", isAvailable: false, category: .spices),
                    GeneratedIngredient(name: "Salt", amount: 1, unit: "pinch", isAvailable: false, category: .spices)
                ],
                instructions: [
                    "Beat eggs with turmeric and salt",
                    "Add chopped onions, chilies, and coriander",
                    "Heat oil in a pan",
                    "Pour egg mixture and cook until set",
                    "Fold and serve hot"
                ]
            ),
            RecipeTemplate(
                title: "Scrambled Eggs",
                description: "Creamy scrambled eggs with herbs",
                prepTime: 5,
                cookTime: 8,
                ingredients: [
                    GeneratedIngredient(name: "Eggs", amount: 3, unit: "pcs", isAvailable: false, category: .protein),
                    GeneratedIngredient(name: "Butter", amount: 1, unit: "tbsp", isAvailable: false, category: .dairy),
                    GeneratedIngredient(name: "Milk", amount: 2, unit: "tbsp", isAvailable: false, category: .dairy),
                    GeneratedIngredient(name: "Salt", amount: 1, unit: "pinch", isAvailable: false, category: .spices),
                    GeneratedIngredient(name: "Black Pepper", amount: 1, unit: "pinch", isAvailable: false, category: .spices),
                    GeneratedIngredient(name: "Chives", amount: 1, unit: "tbsp", isAvailable: false, category: .produce)
                ],
                instructions: [
                    "Beat eggs with milk, salt, and pepper",
                    "Melt butter in a pan over low heat",
                    "Pour egg mixture and stir gently",
                    "Remove from heat while still slightly wet",
                    "Garnish with chives and serve"
                ]
            ),
            RecipeTemplate(
                title: "French Toast",
                description: "Classic French toast with cinnamon",
                prepTime: 5,
                cookTime: 10,
                ingredients: [
                    GeneratedIngredient(name: "Bread", amount: 4, unit: "slices", isAvailable: false, category: .grains),
                    GeneratedIngredient(name: "Eggs", amount: 2, unit: "pcs", isAvailable: false, category: .protein),
                    GeneratedIngredient(name: "Milk", amount: 0.5, unit: "cup", isAvailable: false, category: .dairy),
                    GeneratedIngredient(name: "Cinnamon", amount: 0.5, unit: "tsp", isAvailable: false, category: .spices),
                    GeneratedIngredient(name: "Butter", amount: 2, unit: "tbsp", isAvailable: false, category: .dairy),
                    GeneratedIngredient(name: "Maple Syrup", amount: 2, unit: "tbsp", isAvailable: false, category: .pantryStaple)
                ],
                instructions: [
                    "Whisk eggs, milk, and cinnamon",
                    "Dip bread slices in mixture",
                    "Cook in buttered pan until golden",
                    "Flip and cook other side",
                    "Serve with maple syrup"
                ]
            )
        ])
    }
    
    // Egg-free recipes (for all dietary preferences)
    recipes.append(contentsOf: [
        RecipeTemplate(
            title: "Poha",
            description: "Flattened rice with peanuts and vegetables",
            prepTime: 10,
            cookTime: 15,
            ingredients: [
                GeneratedIngredient(name: "Poha (Flattened Rice)", amount: 2, unit: "cups", isAvailable: false, category: .grains),
                GeneratedIngredient(name: "Onion", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
                GeneratedIngredient(name: "Peanuts", amount: 0.25, unit: "cup", isAvailable: false, category: .pantryStaple),
                GeneratedIngredient(name: "Mustard Seeds", amount: 0.5, unit: "tsp", isAvailable: false, category: .spices),
                GeneratedIngredient(name: "Curry Leaves", amount: 8, unit: "leaves", isAvailable: false, category: .produce),
                GeneratedIngredient(name: "Turmeric Powder", amount: 0.25, unit: "tsp", isAvailable: false, category: .spices),
                GeneratedIngredient(name: "Lemon", amount: 0.5, unit: "pcs", isAvailable: false, category: .produce)
            ],
            instructions: [
                "Rinse poha and set aside",
                "Heat oil, add mustard seeds and curry leaves",
                "Add peanuts and fry until golden",
                "Add onions and sauté",
                "Add poha with turmeric, mix well",
                "Squeeze lemon and serve"
            ]
        ),
        RecipeTemplate(
            title: "Upma",
            description: "Savory semolina porridge with vegetables",
            prepTime: 10,
            cookTime: 20,
            ingredients: [
                GeneratedIngredient(name: "Semolina (Rava)", amount: 1, unit: "cup", isAvailable: false, category: .grains),
                GeneratedIngredient(name: "Onion", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
                GeneratedIngredient(name: "Green Peas", amount: 0.25, unit: "cup", isAvailable: false, category: .produce),
                GeneratedIngredient(name: "Carrots", amount: 0.5, unit: "pcs", isAvailable: false, category: .produce),
                GeneratedIngredient(name: "Mustard Seeds", amount: 0.5, unit: "tsp", isAvailable: false, category: .spices),
                GeneratedIngredient(name: "Curry Leaves", amount: 8, unit: "leaves", isAvailable: false, category: .produce),
                GeneratedIngredient(name: "Ghee", amount: 2, unit: "tbsp", isAvailable: false, category: .dairy)
            ],
            instructions: [
                "Dry roast semolina until fragrant",
                "Heat ghee, add mustard seeds and curry leaves",
                "Add vegetables and sauté",
                "Add water and bring to boil",
                "Add semolina slowly, stirring continuously",
                "Cook until water is absorbed"
            ]
        ),
        RecipeTemplate(
            title: "Avocado Toast",
            description: "Creamy avocado on toasted bread",
            prepTime: 5,
            cookTime: 5,
            ingredients: [
                GeneratedIngredient(name: "Bread", amount: 2, unit: "slices", isAvailable: false, category: .grains),
                GeneratedIngredient(name: "Avocado", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
                GeneratedIngredient(name: "Lemon", amount: 0.5, unit: "pcs", isAvailable: false, category: .produce),
                GeneratedIngredient(name: "Salt", amount: 1, unit: "pinch", isAvailable: false, category: .spices),
                GeneratedIngredient(name: "Red Pepper Flakes", amount: 0.25, unit: "tsp", isAvailable: false, category: .spices)
            ],
            instructions: [
                "Toast bread until golden",
                "Mash avocado with lemon juice and salt",
                "Spread on toast",
                "Sprinkle with red pepper flakes",
                "Serve immediately"
            ]
        ),
        RecipeTemplate(
            title: "Idli with Sambar",
            description: "Steamed rice cakes with lentil soup",
            prepTime: 15,
            cookTime: 25,
            ingredients: [
                GeneratedIngredient(name: "Idli Batter", amount: 2, unit: "cups", isAvailable: false, category: .grains),
                GeneratedIngredient(name: "Toor Dal", amount: 0.5, unit: "cup", isAvailable: false, category: .pantryStaple),
                GeneratedIngredient(name: "Sambar Powder", amount: 2, unit: "tbsp", isAvailable: false, category: .spices),
                GeneratedIngredient(name: "Tamarind", amount: 1, unit: "tbsp", isAvailable: false, category: .condiments),
                GeneratedIngredient(name: "Vegetables", amount: 1, unit: "cup", isAvailable: false, category: .produce),
                GeneratedIngredient(name: "Mustard Seeds", amount: 0.5, unit: "tsp", isAvailable: false, category: .spices)
            ],
            instructions: [
                "Grease idli molds and pour batter",
                "Steam for 10-12 minutes",
                "Cook dal until soft",
                "Add vegetables and sambar powder",
                "Add tamarind water and simmer",
                "Serve idlis with hot sambar"
            ]
        ),
        RecipeTemplate(
            title: "Oatmeal with Fruits",
            description: "Warm oatmeal topped with fresh fruits and nuts",
            prepTime: 5,
            cookTime: 10,
            ingredients: [
                GeneratedIngredient(name: "Oats", amount: 1, unit: "cup", isAvailable: false, category: .grains),
                GeneratedIngredient(name: "Milk", amount: 2, unit: "cups", isAvailable: false, category: .dairy),
                GeneratedIngredient(name: "Banana", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
                GeneratedIngredient(name: "Honey", amount: 1, unit: "tbsp", isAvailable: false, category: .pantryStaple),
                GeneratedIngredient(name: "Almonds", amount: 10, unit: "pcs", isAvailable: false, category: .pantryStaple)
            ],
            instructions: [
                "Bring milk to a boil",
                "Add oats and reduce heat",
                "Cook stirring occasionally for 5 minutes",
                "Top with sliced banana and almonds",
                "Drizzle with honey and serve"
            ]
        ),
        RecipeTemplate(
            title: "Dosa with Chutney",
            description: "Crispy fermented rice crepes with coconut chutney",
            prepTime: 10,
            cookTime: 15,
            ingredients: [
                GeneratedIngredient(name: "Dosa Batter", amount: 2, unit: "cups", isAvailable: false, category: .grains),
                GeneratedIngredient(name: "Coconut", amount: 1, unit: "cup", isAvailable: false, category: .produce),
                GeneratedIngredient(name: "Green Chilies", amount: 2, unit: "pcs", isAvailable: false, category: .produce),
                GeneratedIngredient(name: "Mustard Seeds", amount: 0.5, unit: "tsp", isAvailable: false, category: .spices),
                GeneratedIngredient(name: "Curry Leaves", amount: 8, unit: "leaves", isAvailable: false, category: .produce),
                GeneratedIngredient(name: "Oil", amount: 2, unit: "tbsp", isAvailable: false, category: .pantryStaple)
            ],
            instructions: [
                "Heat a flat pan and spread batter thin",
                "Drizzle oil around edges",
                "Cook until golden and crispy",
                "Blend coconut with chilies for chutney",
                "Temper with mustard seeds and curry leaves",
                "Serve dosa with chutney"
            ]
        )
    ])
    
    let filtered = recipes.filter { template in breakfastCuisineMap[template.title] == cuisine }
    return MealPlanGeneratorService.ensureTemplates(
        cuisine: cuisine,
        mealType: .breakfast,
        dietary: dietary,
        base: filtered
    )
}

// MARK: - Indian Recipes
private let indianVegRecipes: [RecipeTemplate] = [
    RecipeTemplate(
        title: "Paneer Butter Masala",
        description: "Creamy tomato curry with cottage cheese cubes",
        prepTime: 15,
        cookTime: 30,
        ingredients: [
            GeneratedIngredient(name: "Paneer", amount: 250, unit: "g", isAvailable: false, category: .dairy),
            GeneratedIngredient(name: "Tomatoes", amount: 4, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Onion", amount: 2, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Cream", amount: 0.5, unit: "cup", isAvailable: false, category: .dairy),
            GeneratedIngredient(name: "Butter", amount: 3, unit: "tbsp", isAvailable: false, category: .dairy),
            GeneratedIngredient(name: "Garam Masala", amount: 1, unit: "tsp", isAvailable: false, category: .spices),
            GeneratedIngredient(name: "Kashmiri Red Chili", amount: 1, unit: "tsp", isAvailable: false, category: .spices),
            GeneratedIngredient(name: "Ginger Garlic Paste", amount: 1, unit: "tbsp", isAvailable: false, category: .condiments),
            GeneratedIngredient(name: "Basmati Rice", amount: 1.5, unit: "cups", isAvailable: false, category: .grains)
        ],
        instructions: [
            "Blend tomatoes and onions to make puree",
            "Heat butter and sauté ginger garlic paste",
            "Add tomato-onion puree and cook until oil separates",
            "Add spices and cream, simmer for 5 minutes",
            "Add paneer cubes and cook for 5 more minutes",
            "Serve hot with rice or naan"
        ]
    ),
    RecipeTemplate(
        title: "Chana Masala",
        description: "Spiced chickpea curry with aromatic spices",
        prepTime: 10,
        cookTime: 35,
        ingredients: [
            GeneratedIngredient(name: "Chickpeas", amount: 2, unit: "cups", isAvailable: false, category: .pantryStaple),
            GeneratedIngredient(name: "Onion", amount: 2, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Tomatoes", amount: 3, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Chole Masala", amount: 2, unit: "tbsp", isAvailable: false, category: .spices),
            GeneratedIngredient(name: "Ginger", amount: 1, unit: "inch", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Garlic", amount: 4, unit: "cloves", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Green Chilies", amount: 2, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Fresh Coriander", amount: 0.25, unit: "cup", isAvailable: false, category: .produce)
        ],
        instructions: [
            "Soak chickpeas overnight and cook until soft",
            "Sauté onions until golden brown",
            "Add ginger, garlic, and tomatoes",
            "Add chole masala and cook until oil separates",
            "Add cooked chickpeas with some water",
            "Simmer for 15 minutes, garnish with coriander"
        ]
    ),
    RecipeTemplate(
        title: "Dal Tadka",
        description: "Yellow lentils with tempered spices",
        prepTime: 10,
        cookTime: 30,
        ingredients: [
            GeneratedIngredient(name: "Toor Dal", amount: 1, unit: "cup", isAvailable: false, category: .pantryStaple),
            GeneratedIngredient(name: "Onion", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Tomato", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Ghee", amount: 2, unit: "tbsp", isAvailable: false, category: .dairy),
            GeneratedIngredient(name: "Cumin Seeds", amount: 1, unit: "tsp", isAvailable: false, category: .spices),
            GeneratedIngredient(name: "Turmeric", amount: 0.5, unit: "tsp", isAvailable: false, category: .spices),
            GeneratedIngredient(name: "Red Chili Powder", amount: 0.5, unit: "tsp", isAvailable: false, category: .spices),
            GeneratedIngredient(name: "Garlic", amount: 3, unit: "cloves", isAvailable: false, category: .produce)
        ],
        instructions: [
            "Pressure cook dal with turmeric until soft",
            "Heat ghee for tadka",
            "Add cumin seeds and let them splutter",
            "Add garlic, onion, and tomato",
            "Add red chili powder and pour over dal",
            "Serve with rice or roti"
        ]
    ),
    RecipeTemplate(
        title: "Vegetable Biryani",
        description: "Fragrant basmati rice layered with spiced vegetables",
        prepTime: 20,
        cookTime: 45,
        ingredients: [
            GeneratedIngredient(name: "Basmati Rice", amount: 2, unit: "cups", isAvailable: false, category: .grains),
            GeneratedIngredient(name: "Mixed Vegetables", amount: 2, unit: "cups", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Onion", amount: 2, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Yogurt", amount: 0.5, unit: "cup", isAvailable: false, category: .dairy),
            GeneratedIngredient(name: "Biryani Masala", amount: 2, unit: "tbsp", isAvailable: false, category: .spices),
            GeneratedIngredient(name: "Ghee", amount: 3, unit: "tbsp", isAvailable: false, category: .dairy),
            GeneratedIngredient(name: "Saffron", amount: 1, unit: "pinch", isAvailable: false, category: .spices),
            GeneratedIngredient(name: "Mint Leaves", amount: 0.25, unit: "cup", isAvailable: false, category: .produce)
        ],
        instructions: [
            "Soak rice for 30 minutes, parboil with whole spices",
            "Fry onions until golden, add vegetables",
            "Add yogurt and biryani masala, cook for 10 minutes",
            "Layer rice and vegetables in a pot",
            "Add saffron milk and mint, seal and cook on low",
            "Let it rest for 10 minutes before serving"
        ]
    ),
    RecipeTemplate(
        title: "Palak Paneer",
        description: "Cottage cheese in creamy spinach gravy",
        prepTime: 15,
        cookTime: 25,
        ingredients: [
            GeneratedIngredient(name: "Paneer", amount: 200, unit: "g", isAvailable: false, category: .dairy),
            GeneratedIngredient(name: "Spinach", amount: 500, unit: "g", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Onion", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Tomato", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Ginger Garlic Paste", amount: 1, unit: "tbsp", isAvailable: false, category: .condiments),
            GeneratedIngredient(name: "Cream", amount: 2, unit: "tbsp", isAvailable: false, category: .dairy),
            GeneratedIngredient(name: "Cumin Seeds", amount: 1, unit: "tsp", isAvailable: false, category: .spices),
            GeneratedIngredient(name: "Garam Masala", amount: 0.5, unit: "tsp", isAvailable: false, category: .spices)
        ],
        instructions: [
            "Blanch spinach and blend to a smooth paste",
            "Heat oil, add cumin seeds and onion",
            "Add ginger garlic paste and tomato",
            "Add spinach puree and spices",
            "Add paneer cubes and cream",
            "Simmer for 5 minutes and serve"
        ]
    )
]

private let indianRecipes = indianVegRecipes

// MARK: - Italian Recipes
private let italianVegRecipes: [RecipeTemplate] = [
    RecipeTemplate(
        title: "Pasta Primavera",
        description: "Colorful vegetable pasta in garlic olive oil",
        prepTime: 15,
        cookTime: 20,
        ingredients: [
            GeneratedIngredient(name: "Penne Pasta", amount: 300, unit: "g", isAvailable: false, category: .grains),
            GeneratedIngredient(name: "Bell Peppers", amount: 2, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Zucchini", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Cherry Tomatoes", amount: 1, unit: "cup", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Garlic", amount: 4, unit: "cloves", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Olive Oil", amount: 3, unit: "tbsp", isAvailable: false, category: .condiments),
            GeneratedIngredient(name: "Parmesan", amount: 0.5, unit: "cup", isAvailable: false, category: .dairy),
            GeneratedIngredient(name: "Fresh Basil", amount: 0.25, unit: "cup", isAvailable: false, category: .produce)
        ],
        instructions: [
            "Cook pasta according to package directions",
            "Sauté garlic in olive oil until fragrant",
            "Add vegetables and cook until tender-crisp",
            "Toss with pasta and pasta water",
            "Add parmesan and fresh basil",
            "Season and serve immediately"
        ]
    ),
    RecipeTemplate(
        title: "Margherita Pizza",
        description: "Classic tomato, mozzarella, and basil pizza",
        prepTime: 20,
        cookTime: 15,
        ingredients: [
            GeneratedIngredient(name: "Pizza Dough", amount: 1, unit: "ball", isAvailable: false, category: .grains),
            GeneratedIngredient(name: "San Marzano Tomatoes", amount: 1, unit: "can", isAvailable: false, category: .pantryStaple),
            GeneratedIngredient(name: "Fresh Mozzarella", amount: 200, unit: "g", isAvailable: false, category: .dairy),
            GeneratedIngredient(name: "Fresh Basil", amount: 10, unit: "leaves", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Olive Oil", amount: 2, unit: "tbsp", isAvailable: false, category: .condiments),
            GeneratedIngredient(name: "Salt", amount: 1, unit: "tsp", isAvailable: false, category: .spices)
        ],
        instructions: [
            "Preheat oven to highest temperature",
            "Stretch dough into a circle",
            "Spread crushed tomatoes",
            "Add torn mozzarella pieces",
            "Bake until crust is golden",
            "Top with fresh basil and olive oil"
        ]
    )
]

private let italianRecipes = italianVegRecipes

// MARK: - Mexican Recipes
private let mexicanVegRecipes: [RecipeTemplate] = [
    RecipeTemplate(
        title: "Black Bean Tacos",
        description: "Seasoned black beans with fresh toppings",
        prepTime: 15,
        cookTime: 15,
        ingredients: [
            GeneratedIngredient(name: "Black Beans", amount: 2, unit: "cups", isAvailable: false, category: .pantryStaple),
            GeneratedIngredient(name: "Corn Tortillas", amount: 8, unit: "pcs", isAvailable: false, category: .grains),
            GeneratedIngredient(name: "Avocado", amount: 2, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Lime", amount: 2, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Fresh Cilantro", amount: 0.5, unit: "cup", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Cumin", amount: 1, unit: "tsp", isAvailable: false, category: .spices),
            GeneratedIngredient(name: "Salsa", amount: 1, unit: "cup", isAvailable: false, category: .condiments),
            GeneratedIngredient(name: "Queso Fresco", amount: 100, unit: "g", isAvailable: false, category: .dairy)
        ],
        instructions: [
            "Season and warm black beans with cumin",
            "Warm tortillas on a dry pan",
            "Mash avocado with lime and salt",
            "Fill tortillas with beans",
            "Top with guacamole, salsa, cheese, and cilantro",
            "Serve with lime wedges"
        ]
    )
]

private let mexicanRecipes = mexicanVegRecipes

// MARK: - Chinese Recipes
private let chineseVegRecipes: [RecipeTemplate] = [
    RecipeTemplate(
        title: "Vegetable Fried Rice",
        description: "Wok-fried rice with mixed vegetables",
        prepTime: 15,
        cookTime: 15,
        ingredients: [
            GeneratedIngredient(name: "Jasmine Rice", amount: 3, unit: "cups", isAvailable: false, category: .grains),
            GeneratedIngredient(name: "Eggs", amount: 3, unit: "pcs", isAvailable: false, category: .protein),
            GeneratedIngredient(name: "Green Peas", amount: 0.5, unit: "cup", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Carrots", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Green Onions", amount: 4, unit: "stalks", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Soy Sauce", amount: 3, unit: "tbsp", isAvailable: false, category: .condiments),
            GeneratedIngredient(name: "Sesame Oil", amount: 1, unit: "tbsp", isAvailable: false, category: .condiments),
            GeneratedIngredient(name: "Vegetable Oil", amount: 2, unit: "tbsp", isAvailable: false, category: .condiments)
        ],
        instructions: [
            "Use day-old cold rice for best results",
            "Scramble eggs and set aside",
            "Stir-fry vegetables in hot wok",
            "Add rice and break up clumps",
            "Add soy sauce and toss well",
            "Add eggs back, finish with sesame oil"
        ]
    )
]

private let chineseRecipes = chineseVegRecipes

// MARK: - Thai Recipes
private let thaiVegRecipes: [RecipeTemplate] = [
    RecipeTemplate(
        title: "Pad Thai",
        description: "Stir-fried rice noodles with tofu",
        prepTime: 20,
        cookTime: 15,
        ingredients: [
            GeneratedIngredient(name: "Rice Noodles", amount: 200, unit: "g", isAvailable: false, category: .grains),
            GeneratedIngredient(name: "Firm Tofu", amount: 200, unit: "g", isAvailable: false, category: .protein),
            GeneratedIngredient(name: "Bean Sprouts", amount: 2, unit: "cups", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Eggs", amount: 2, unit: "pcs", isAvailable: false, category: .protein),
            GeneratedIngredient(name: "Tamarind Paste", amount: 2, unit: "tbsp", isAvailable: false, category: .condiments),
            GeneratedIngredient(name: "Palm Sugar", amount: 2, unit: "tbsp", isAvailable: false, category: .pantryStaple),
            GeneratedIngredient(name: "Peanuts", amount: 0.25, unit: "cup", isAvailable: false, category: .pantryStaple),
            GeneratedIngredient(name: "Lime", amount: 1, unit: "pcs", isAvailable: false, category: .produce)
        ],
        instructions: [
            "Soak rice noodles until pliable",
            "Make sauce with tamarind, sugar, and soy sauce",
            "Fry tofu until golden",
            "Add noodles and sauce to wok",
            "Push aside and scramble eggs",
            "Toss with bean sprouts, serve with peanuts and lime"
        ]
    )
]

private let thaiRecipes = thaiVegRecipes

// MARK: - Mediterranean Recipes
private let mediterraneanRecipes: [RecipeTemplate] = [
    RecipeTemplate(
        title: "Falafel Bowl",
        description: "Crispy chickpea fritters with hummus and salad",
        prepTime: 30,
        cookTime: 20,
        ingredients: [
            GeneratedIngredient(name: "Chickpeas", amount: 2, unit: "cups", isAvailable: false, category: .pantryStaple),
            GeneratedIngredient(name: "Fresh Parsley", amount: 1, unit: "cup", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Onion", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Garlic", amount: 4, unit: "cloves", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Cumin", amount: 2, unit: "tsp", isAvailable: false, category: .spices),
            GeneratedIngredient(name: "Hummus", amount: 1, unit: "cup", isAvailable: false, category: .condiments),
            GeneratedIngredient(name: "Cucumber", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Tomatoes", amount: 2, unit: "pcs", isAvailable: false, category: .produce)
        ],
        instructions: [
            "Blend chickpeas with herbs and spices",
            "Form into balls and refrigerate",
            "Fry or bake until golden",
            "Prepare fresh salad",
            "Assemble bowl with falafel, hummus, and salad",
            "Drizzle with tahini sauce"
        ]
    )
]

// MARK: - American Recipes
private let americanVegRecipes: [RecipeTemplate] = [
    RecipeTemplate(
        title: "Veggie Burger",
        description: "Hearty black bean burger with all the fixings",
        prepTime: 20,
        cookTime: 15,
        ingredients: [
            GeneratedIngredient(name: "Black Beans", amount: 2, unit: "cups", isAvailable: false, category: .pantryStaple),
            GeneratedIngredient(name: "Breadcrumbs", amount: 0.5, unit: "cup", isAvailable: false, category: .pantryStaple),
            GeneratedIngredient(name: "Onion", amount: 0.5, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Burger Buns", amount: 4, unit: "pcs", isAvailable: false, category: .grains),
            GeneratedIngredient(name: "Lettuce", amount: 4, unit: "leaves", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Tomato", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Cheddar Cheese", amount: 4, unit: "slices", isAvailable: false, category: .dairy),
            GeneratedIngredient(name: "Ketchup", amount: 4, unit: "tbsp", isAvailable: false, category: .condiments)
        ],
        instructions: [
            "Mash beans and mix with breadcrumbs and onion",
            "Form into patties",
            "Pan-fry or grill until crispy",
            "Toast buns",
            "Assemble with cheese, lettuce, tomato",
            "Add condiments and serve"
        ]
    )
]

private let americanRecipes = americanVegRecipes

// MARK: - French Recipes
private let frenchRecipes: [RecipeTemplate] = [
    RecipeTemplate(
        title: "Ratatouille",
        description: "Provençal vegetable stew",
        prepTime: 25,
        cookTime: 45,
        ingredients: [
            GeneratedIngredient(name: "Eggplant", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Zucchini", amount: 2, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Bell Peppers", amount: 2, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Tomatoes", amount: 4, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Onion", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Garlic", amount: 4, unit: "cloves", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Olive Oil", amount: 4, unit: "tbsp", isAvailable: false, category: .condiments),
            GeneratedIngredient(name: "Herbes de Provence", amount: 2, unit: "tsp", isAvailable: false, category: .spices)
        ],
        instructions: [
            "Cut all vegetables into uniform pieces",
            "Sauté onion and garlic",
            "Add peppers and cook for 5 minutes",
            "Add remaining vegetables and herbs",
            "Cover and simmer until tender",
            "Season and serve with crusty bread"
        ]
    )
]

// MARK: - Korean Recipes
private let koreanVegRecipes: [RecipeTemplate] = [
    RecipeTemplate(
        title: "Bibimbap",
        description: "Mixed rice bowl with vegetables and gochujang",
        prepTime: 30,
        cookTime: 20,
        ingredients: [
            GeneratedIngredient(name: "Short Grain Rice", amount: 2, unit: "cups", isAvailable: false, category: .grains),
            GeneratedIngredient(name: "Spinach", amount: 200, unit: "g", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Zucchini", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Carrots", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Bean Sprouts", amount: 1, unit: "cup", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Eggs", amount: 4, unit: "pcs", isAvailable: false, category: .protein),
            GeneratedIngredient(name: "Gochujang", amount: 4, unit: "tbsp", isAvailable: false, category: .condiments),
            GeneratedIngredient(name: "Sesame Oil", amount: 2, unit: "tbsp", isAvailable: false, category: .condiments)
        ],
        instructions: [
            "Cook rice and keep warm",
            "Blanch and season each vegetable separately",
            "Fry eggs sunny-side up",
            "Arrange vegetables on rice in sections",
            "Top with fried egg",
            "Serve with gochujang and sesame oil"
        ]
    )
]

private let koreanRecipes = koreanVegRecipes

// MARK: - Japanese Recipes
private let japaneseVegRecipes: [RecipeTemplate] = [
    RecipeTemplate(
        title: "Vegetable Tempura",
        description: "Light and crispy battered vegetables",
        prepTime: 20,
        cookTime: 15,
        ingredients: [
            GeneratedIngredient(name: "Sweet Potato", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Zucchini", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Eggplant", amount: 0.5, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "All-Purpose Flour", amount: 1, unit: "cup", isAvailable: false, category: .grains),
            GeneratedIngredient(name: "Soy Sauce", amount: 0.25, unit: "cup", isAvailable: false, category: .condiments),
            GeneratedIngredient(name: "Mirin", amount: 2, unit: "tbsp", isAvailable: false, category: .condiments),
            GeneratedIngredient(name: "Japanese Rice", amount: 2, unit: "cups", isAvailable: false, category: .grains),
            GeneratedIngredient(name: "Vegetable Oil", amount: 3, unit: "cups", isAvailable: false, category: .condiments)
        ],
        instructions: [
            "Slice vegetables into thin pieces",
            "Make cold batter with flour and ice water",
            "Heat oil to 350°F",
            "Dip vegetables in batter",
            "Fry until light golden",
            "Serve immediately with tentsuyu dipping sauce"
        ]
    )
]

private let japaneseRecipes = japaneseVegRecipes

// MARK: - Middle Eastern Recipes
private let middleEasternRecipes: [RecipeTemplate] = [
    RecipeTemplate(
        title: "Shakshuka",
        description: "Eggs poached in spiced tomato sauce",
        prepTime: 10,
        cookTime: 25,
        ingredients: [
            GeneratedIngredient(name: "Eggs", amount: 4, unit: "pcs", isAvailable: false, category: .protein),
            GeneratedIngredient(name: "Tomatoes", amount: 6, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Onion", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Bell Pepper", amount: 1, unit: "pcs", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Garlic", amount: 3, unit: "cloves", isAvailable: false, category: .produce),
            GeneratedIngredient(name: "Cumin", amount: 1, unit: "tsp", isAvailable: false, category: .spices),
            GeneratedIngredient(name: "Paprika", amount: 1, unit: "tsp", isAvailable: false, category: .spices),
            GeneratedIngredient(name: "Pita Bread", amount: 4, unit: "pcs", isAvailable: false, category: .grains)
        ],
        instructions: [
            "Sauté onion and pepper until soft",
            "Add garlic and spices",
            "Add chopped tomatoes and simmer",
            "Make wells in sauce and crack eggs",
            "Cover and cook until eggs are set",
            "Serve with warm pita bread"
        ]
    )
]

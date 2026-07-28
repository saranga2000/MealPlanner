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

    // Real dish names per cuisine used when the hand-curated template pool is too small.
    // Built lazily per-cuisine to avoid stack overflow from a single massive dictionary literal.
    private static var dishNames: [CuisineType: [String: [(name: String, desc: String)]]] {
        var result: [CuisineType: [String: [(name: String, desc: String)]]] = [:]
        for cuisine in CuisineType.allCases {
            result[cuisine] = dishNamesForCuisine(cuisine)
        }
        return result
    }
    private static func dishNamesForCuisine(_ cuisine: CuisineType) -> [String: [(name: String, desc: String)]] {
        switch cuisine {
        case .indian: return indianDishNames
        case .italian: return italianDishNames
        case .mexican: return mexicanDishNames
        case .american: return americanDishNames
        case .thai: return thaiDishNames
        case .japanese: return japaneseDishNames
        case .chinese: return chineseDishNames
        case .korean: return koreanDishNames
        case .mediterranean: return mediterraneanDishNames
        case .french: return frenchDishNames
        case .middleEastern: return middleEasternDishNames
        }
    }
    private static let indianDishNames: [String: [(name: String, desc: String)]] = [
            "Lunch": [
                ("Aloo Gobi", "Potato and cauliflower dry curry with turmeric"),
                ("Rajma Masala", "Red kidney bean curry in tomato gravy"),
                ("Baingan Bharta", "Smoky roasted eggplant mash"),
                ("Malai Kofta", "Veggie dumplings in creamy sauce"),
                ("Sambar", "Lentil stew with mixed vegetables"),
                ("Pav Bhaji", "Spiced vegetable mash with buttered rolls"),
                ("Kadai Paneer", "Paneer in spiced bell pepper gravy"),
                ("Chole Bhature", "Spicy chickpea curry with fried bread"),
                ("Mushroom Matar", "Mushrooms and peas in spiced gravy"),
                ("Aloo Matar", "Potato and pea curry"),
                ("Mixed Veg Curry", "Seasonal vegetables in aromatic sauce"),
                ("Bhindi Masala", "Okra stir-fried with onions and spices"),
                ("Methi Thepla", "Fenugreek flatbread with spiced potatoes"),
                ("Jeera Rice & Dal", "Cumin rice served with yellow lentils"),
                ("Vegetable Pulao", "Fragrant rice with mixed vegetables"),
                ("Matar Paneer", "Paneer cubes with green peas in gravy"),
                ("Tofu Tikka Masala", "Spiced tofu in creamy tomato sauce"),
                ("Masoor Dal", "Red lentil curry with tempered spices"),
                ("Dum Aloo", "Baby potatoes in rich spiced gravy"),
                ("Vegetable Korma", "Mixed vegetables in coconut cream sauce"),
            ],
            "Dinner": [
                ("Butter Chicken", "Tender chicken in creamy tomato sauce"),
                ("Lamb Rogan Josh", "Kashmiri lamb curry with aromatic spices"),
                ("Chicken Tikka Masala", "Grilled chicken in spiced tomato gravy"),
                ("Keema Matar", "Minced lamb with green peas"),
                ("Fish Curry", "Fish simmered in coconut and tamarind gravy"),
                ("Prawn Masala", "Prawns in spiced onion-tomato sauce"),
                ("Chicken Biryani", "Fragrant layered rice with spiced chicken"),
                ("Tandoori Chicken", "Yogurt-marinated chicken grilled to char"),
                ("Saag Chicken", "Chicken in spinach and mustard green sauce"),
                ("Dal Makhani", "Black lentils slow-cooked with cream"),
                ("Paneer Tikka", "Grilled paneer with peppers and onions"),
                ("Egg Curry", "Hard-boiled eggs in spiced onion gravy"),
                ("Chicken Korma", "Mild chicken curry with cashew cream"),
                ("Lamb Keema Biryani", "Layered rice with spiced minced lamb"),
                ("Palak Paneer", "Cottage cheese cubes in spinach gravy"),
                ("Vegetable Jalfrezi", "Stir-fried vegetables in tangy sauce"),
                ("Aloo Paratha", "Stuffed potato flatbread with yogurt"),
                ("Chana Masala", "Spicy chickpea curry with ginger"),
                ("Mushroom Do Pyaza", "Mushrooms with double onion gravy"),
                ("Paneer Bhurji", "Scrambled paneer with spiced vegetables"),
            ],
            "Breakfast": [
                ("Poha", "Flattened rice with peanuts and turmeric"),
                ("Upma", "Semolina porridge with vegetables"),
                ("Idli with Sambar", "Steamed rice cakes with lentil stew"),
                ("Dosa with Chutney", "Crispy rice crepe with coconut chutney"),
                ("Masala Omelette", "Spiced egg omelette with onions and chilies"),
                ("Paratha with Curd", "Layered flatbread with yogurt"),
                ("Aloo Puri", "Puffed bread with spiced potato curry"),
                ("Pesarattu", "Green moong dal crepe"),
                ("Medu Vada", "Crispy lentil fritters with sambar"),
                ("Rava Dosa", "Crispy semolina crepe with onions"),
                ("Besan Chilla", "Chickpea flour pancake with vegetables"),
                ("Pongal", "Creamy rice and lentil porridge"),
                ("Misal Pav", "Spicy sprouted lentil curry with bread"),
                ("Sabudana Khichdi", "Tapioca pearls with peanuts and potato"),
                ("Uttapam", "Thick rice pancake with vegetable toppings"),
                ("Bread Pakora", "Spiced batter-fried bread slices"),
                ("Dhokla", "Steamed chickpea flour cake"),
                ("Kanda Poha", "Onion-tempered flattened rice"),
                ("Moong Dal Cheela", "Lentil crepe with paneer filling"),
                ("Curd Rice", "Tempered yogurt rice"),
            ],
        ]
    private static let italianDishNames: [String: [(name: String, desc: String)]] = [
            "Lunch": [
                ("Pasta Primavera", "Penne with seasonal spring vegetables"),
                ("Margherita Pizza", "Classic tomato, mozzarella, and basil pizza"),
                ("Caprese Salad", "Fresh tomato, mozzarella, and basil"),
                ("Minestrone Soup", "Hearty vegetable and pasta soup"),
                ("Bruschetta", "Toasted bread with tomato and basil topping"),
                ("Penne Arrabbiata", "Pasta in spicy tomato sauce"),
                ("Risotto ai Funghi", "Creamy mushroom risotto"),
                ("Gnocchi al Pesto", "Potato dumplings with basil pesto"),
                ("Insalata di Farro", "Farro grain salad with vegetables"),
                ("Focaccia Sandwich", "Herb flatbread with fresh fillings"),
                ("Tortellini in Brodo", "Stuffed pasta in clear broth"),
                ("Panzanella", "Tuscan bread and tomato salad"),
                ("Eggplant Parmigiana", "Baked eggplant with tomato and cheese"),
                ("Cacio e Pepe", "Pasta with pecorino and black pepper"),
                ("Ribollita", "Tuscan bread and vegetable stew"),
                ("Pasta e Fagioli", "Pasta and bean soup"),
                ("Orzo Salad", "Orzo pasta with Mediterranean vegetables"),
                ("Mushroom Crostini", "Toasted bread with sautéed mushrooms"),
                ("Arancini", "Crispy fried risotto balls"),
                ("Spaghetti Aglio e Olio", "Pasta with garlic and olive oil"),
            ],
            "Dinner": [
                ("Spaghetti Carbonara", "Classic Roman pasta with egg and cheese"),
                ("Lasagna Bolognese", "Layered pasta with meat sauce and béchamel"),
                ("Chicken Piccata", "Pan-seared chicken with lemon caper sauce"),
                ("Osso Buco", "Braised veal shanks with gremolata"),
                ("Saltimbocca", "Veal with prosciutto and sage"),
                ("Shrimp Scampi", "Garlic butter shrimp over linguine"),
                ("Chicken Marsala", "Chicken in Marsala wine mushroom sauce"),
                ("Pork Milanese", "Breaded pork cutlet with arugula salad"),
                ("Seafood Risotto", "Creamy rice with mixed seafood"),
                ("Veal Parmigiana", "Breaded veal with tomato and mozzarella"),
                ("Fettuccine Alfredo", "Pasta in creamy parmesan sauce"),
                ("Penne alla Vodka", "Pasta in tomato-cream vodka sauce"),
                ("Tilapia Livornese", "Fish in tomato, olive, and caper sauce"),
                ("Ravioli with Sage Butter", "Stuffed pasta in brown butter sauce"),
                ("Spaghetti alle Vongole", "Pasta with clams in white wine"),
                ("Polenta with Ragu", "Creamy polenta with meat sauce"),
                ("Chicken Cacciatore", "Hunter-style braised chicken"),
                ("Stuffed Bell Peppers", "Peppers filled with rice and meat"),
                ("Tuscan White Bean Stew", "Cannellini beans with rosemary"),
                ("Pappardelle al Cinghiale", "Wide pasta with wild boar sauce"),
            ],
            "Breakfast": [
                ("Frittata", "Italian open-face omelette with vegetables"),
                ("Cornetti con Marmellata", "Italian croissants with jam"),
                ("Ricotta Toast", "Toast with ricotta, honey, and fruit"),
                ("Shakshuka Italiana", "Eggs poached in Italian tomato sauce"),
                ("Granola with Yogurt", "Crunchy granola with Italian yogurt"),
                ("Ciabatta with Prosciutto", "Toasted ciabatta with cured ham"),
                ("Tomato Bruschetta", "Toasted bread with fresh tomatoes"),
                ("Panini Caprese", "Grilled mozzarella and tomato sandwich"),
                ("Espresso Overnight Oats", "Oats soaked in espresso and milk"),
                ("Italian Egg Sandwich", "Fried egg on ciabatta with pesto"),
                ("Biscotti with Coffee", "Almond biscotti with espresso"),
                ("Piadina", "Thin Italian flatbread with cheese"),
                ("Polenta Porridge", "Creamy polenta with honey and fruit"),
                ("Zucchini Fritters", "Crispy zucchini and parmesan fritters"),
                ("Sfogliatella", "Flaky pastry with ricotta filling"),
                ("Crostata", "Italian fruit tart with jam"),
                ("Tramezzino", "Soft crustless Italian sandwich"),
                ("Torta di Riso", "Italian rice pudding cake"),
                ("Focaccia with Olive Oil", "Warm focaccia with herbs"),
                ("Prosciutto and Melon", "Cured ham with fresh cantaloupe"),
            ],
        ]
    private static let mexicanDishNames: [String: [(name: String, desc: String)]] = [
            "Lunch": [
                ("Black Bean Tacos", "Soft tacos with seasoned black beans"),
                ("Chicken Quesadilla", "Grilled tortilla with chicken and cheese"),
                ("Burrito Bowl", "Rice bowl with beans, salsa, and guacamole"),
                ("Elote Salad", "Mexican street corn salad"),
                ("Tostadas", "Crispy tortillas with beans and toppings"),
                ("Pozole Verde", "Green hominy soup with chicken"),
                ("Enchiladas Verdes", "Tortillas in green tomatillo sauce"),
                ("Sopes", "Thick corn bases with beans and toppings"),
                ("Mexican Rice Bowl", "Cilantro-lime rice with pinto beans"),
                ("Torta Mexicana", "Mexican sandwich with avocado and beans"),
                ("Chilaquiles", "Tortilla chips in salsa with toppings"),
                ("Tamales", "Corn dough steamed in husks with filling"),
                ("Molletes", "Open-face bean and cheese on bolillo"),
                ("Flautas", "Rolled crispy tacos with salsa"),
                ("Mexican Chopped Salad", "Romaine with corn, beans, and lime"),
                ("Bean and Cheese Pupusas", "Stuffed corn flatbread"),
                ("Huaraches", "Oval corn cakes with beans and toppings"),
                ("Gorditas", "Thick corn pockets with cheese filling"),
                ("Nopales Salad", "Cactus paddle salad with tomato"),
                ("Corn and Black Bean Soup", "Smoky soup with lime and cilantro"),
            ],
            "Dinner": [
                ("Chicken Fajitas", "Sizzling chicken with peppers and onions"),
                ("Carnitas", "Slow-cooked pulled pork with salsa"),
                ("Fish Tacos", "Crispy battered fish with slaw"),
                ("Mole Poblano", "Chicken in rich chocolate-chili sauce"),
                ("Carne Asada", "Grilled marinated steak with chimichurri"),
                ("Shrimp Tacos", "Grilled shrimp with mango salsa"),
                ("Chile Relleno", "Stuffed poblano pepper with cheese"),
                ("Pollo Asado", "Citrus-marinated grilled chicken"),
                ("Pork Al Pastor", "Pineapple-marinated pork tacos"),
                ("Birria", "Slow-braised spiced beef stew"),
                ("Enchiladas Rojas", "Tortillas in red chili sauce with cheese"),
                ("Chili con Carne", "Hearty beef and bean chili"),
                ("Cochinita Pibil", "Yucatan-style slow-roasted pork"),
                ("Barbacoa", "Slow-cooked beef cheek tacos"),
                ("Steak Burrito", "Flour tortilla with steak and fixings"),
                ("Chicken Tinga", "Shredded chicken in smoky chipotle sauce"),
                ("Pork Tamales", "Steamed corn dough with pork filling"),
                ("Huevos Rancheros", "Eggs on tortilla with ranchero sauce"),
                ("Beef Empanadas", "Baked pastry pockets with seasoned beef"),
                ("Shrimp Aguachile", "Raw shrimp cured in lime and chili"),
            ],
            "Breakfast": [
                ("Chilaquiles", "Tortilla chips in salsa with eggs"),
                ("Huevos Rancheros", "Eggs on tortilla with ranchero sauce"),
                ("Breakfast Burrito", "Scrambled eggs with beans in tortilla"),
                ("Molletes", "Open-face bread with beans and cheese"),
                ("Migas", "Scrambled eggs with crispy tortilla strips"),
                ("Enfrijoladas", "Tortillas dipped in black bean sauce"),
                ("Machaca con Huevo", "Dried beef scrambled with eggs"),
                ("Tamales de Elote", "Sweet corn tamales"),
                ("Atole with Pan Dulce", "Warm corn drink with sweet bread"),
                ("Quesadilla de Queso", "Simple cheese quesadilla"),
                ("Breakfast Tostada", "Crispy tortilla with eggs and salsa"),
                ("Chorizo con Huevo", "Mexican sausage scrambled with eggs"),
                ("Nopales con Huevo", "Cactus with scrambled eggs"),
                ("Papaya con Yogurt", "Fresh papaya with yogurt and granola"),
                ("Sincronizada", "Ham and cheese between two tortillas"),
                ("Licuado de Plátano", "Banana smoothie with cinnamon"),
                ("Frijoles Refritos con Tostada", "Refried beans on crispy tortilla"),
                ("Sopes de Desayuno", "Thick corn cakes with egg topping"),
                ("Pan de Muerto", "Traditional sweet bread"),
                ("Fruit with Chamoy", "Fresh fruit with chili-lime sauce"),
            ],
        ]
    private static let chineseDishNames: [String: [(name: String, desc: String)]] = [
            "Lunch": [
                ("Vegetable Fried Rice", "Wok-fried rice with mixed vegetables"),
                ("Kung Pao Tofu", "Spicy tofu with peanuts and chili"),
                ("Mapo Tofu", "Silken tofu in spicy bean sauce"),
                ("Egg Drop Soup", "Silky egg ribbon soup"),
                ("Vegetable Chow Mein", "Stir-fried noodles with vegetables"),
                ("Sesame Cucumber Salad", "Cool cucumber with sesame dressing"),
                ("Hot and Sour Soup", "Spicy and tangy mushroom soup"),
                ("Spring Rolls", "Crispy vegetable-filled rolls"),
                ("Dan Dan Noodles", "Spicy Sichuan sesame noodles"),
                ("Congee", "Savory rice porridge with toppings"),
                ("Steamed Bao Buns", "Fluffy filled steamed buns"),
                ("Scallion Pancakes", "Flaky pan-fried flatbread"),
                ("Wontons in Chili Oil", "Pork dumplings in spicy sauce"),
                ("Sichuan Green Beans", "Dry-fried beans with garlic"),
                ("Lo Mein", "Soft noodles stir-fried with vegetables"),
                ("Tofu Stir-Fry", "Crispy tofu with garlic sauce"),
                ("Chinese Broccoli", "Stir-fried broccoli with oyster sauce"),
                ("Zha Jiang Mian", "Noodles with bean paste sauce"),
                ("Tomato Egg Stir-Fry", "Silky eggs with fresh tomatoes"),
                ("Mushroom Stir-Fry", "Mixed mushrooms with ginger and soy"),
            ],
            "Dinner": [
                ("Beef and Broccoli", "Tender beef stir-fried with broccoli"),
                ("Kung Pao Chicken", "Spicy chicken with peanuts and chili"),
                ("Sweet and Sour Pork", "Crispy pork in tangy sauce"),
                ("Peking Duck", "Roasted duck with pancakes and hoisin"),
                ("General Tso's Chicken", "Crispy chicken in sweet chili glaze"),
                ("Mongolian Beef", "Beef with scallions in savory sauce"),
                ("Shrimp with Lobster Sauce", "Shrimp in silky egg sauce"),
                ("Moo Shu Pork", "Stir-fried pork with vegetables and pancakes"),
                ("Orange Chicken", "Crispy chicken in citrus glaze"),
                ("Steamed Fish with Ginger", "Whole fish with ginger and scallion"),
                ("Char Siu Pork", "Cantonese BBQ glazed pork"),
                ("Sesame Chicken", "Crispy chicken with sesame glaze"),
                ("Ma La Chicken", "Sichuan numbing-spicy chicken"),
                ("Black Pepper Beef", "Beef stir-fried with black pepper"),
                ("Cantonese Steamed Chicken", "Ginger-scallion steamed chicken"),
                ("Lemon Chicken", "Crispy chicken with lemon sauce"),
                ("Cashew Chicken", "Chicken stir-fried with cashew nuts"),
                ("Twice-Cooked Pork", "Sichuan-style sliced pork belly"),
                ("Salt and Pepper Shrimp", "Crispy shrimp with chili and salt"),
                ("Clay Pot Chicken Rice", "Chicken and rice in clay pot"),
            ],
            "Breakfast": [
                ("Congee with Pork", "Rice porridge with sliced pork"),
                ("Jianbing", "Savory Chinese crepe with egg"),
                ("Steamed Pork Buns", "Fluffy buns with pork filling"),
                ("Scallion Pancakes", "Flaky pan-fried green onion bread"),
                ("Soy Milk with Youtiao", "Warm soy milk with fried dough"),
                ("Tea Eggs", "Hard-boiled eggs steeped in spiced tea"),
                ("Turnip Cake", "Pan-fried radish cake"),
                ("Rice Noodle Roll", "Steamed rice sheet with shrimp"),
                ("Fried Dough Sticks", "Crispy fried breadsticks"),
                ("Egg and Tomato Noodles", "Noodles with egg-tomato sauce"),
                ("Wonton Soup", "Pork wontons in clear broth"),
                ("Steamed Vegetable Buns", "Buns filled with mixed vegetables"),
                ("Black Sesame Porridge", "Sweet black sesame rice porridge"),
                ("Egg Fried Rice", "Simple fried rice with scrambled egg"),
                ("Dan Bing", "Taiwanese egg crepe"),
                ("Millet Porridge", "Warm millet porridge with dates"),
                ("Zongzi", "Sticky rice wrapped in bamboo leaves"),
                ("Tofu Pudding", "Silky warm tofu with ginger syrup"),
                ("Mantou", "Steamed plain flour buns"),
                ("Dim Sum Platter", "Assorted steamed dumplings"),
            ],
        ]
    private static let thaiDishNames: [String: [(name: String, desc: String)]] = [
            "Lunch": [
                ("Pad Thai", "Stir-fried rice noodles with tamarind sauce"),
                ("Green Papaya Salad", "Spicy shredded papaya with lime"),
                ("Tom Kha Gai", "Coconut galangal chicken soup"),
                ("Larb Gai", "Thai minced chicken salad"),
                ("Pad See Ew", "Stir-fried flat noodles with soy sauce"),
                ("Thai Fried Rice", "Jasmine rice wok-fried with vegetables"),
                ("Mango Sticky Rice", "Sweet coconut rice with fresh mango"),
                ("Spring Rolls", "Fresh rice paper rolls with vegetables"),
                ("Thai Corn Fritters", "Crispy sweet corn cakes"),
                ("Thai Basil Fried Rice", "Rice stir-fried with holy basil"),
                ("Satay Tofu", "Grilled tofu with peanut sauce"),
                ("Pineapple Fried Rice", "Fried rice served in pineapple"),
                ("Thai Cucumber Salad", "Cool cucumber with chili and peanuts"),
                ("Glass Noodle Salad", "Yum woon sen with shrimp"),
                ("Khao Pad Sapparot", "Pineapple fried rice with cashews"),
                ("Massaman Vegetables", "Mild coconut curry with root vegetables"),
                ("Thai Omelette", "Fluffy wok-fried omelette"),
                ("Crispy Tofu Stir-Fry", "Tofu with sweet chili glaze"),
                ("Nam Tok Salad", "Grilled meat waterfall salad"),
                ("Khao Soi", "Northern Thai coconut curry noodles"),
            ],
            "Dinner": [
                ("Thai Green Curry", "Coconut curry with vegetables and basil"),
                ("Massaman Curry", "Rich peanut curry with potatoes"),
                ("Panang Curry", "Thick red curry with kaffir lime"),
                ("Tom Yum Goong", "Hot and sour prawn soup with lemongrass"),
                ("Pad Kra Pao", "Stir-fried basil chicken with fried egg"),
                ("Red Curry with Duck", "Aromatic red curry with roast duck"),
                ("Thai Fish Cakes", "Spiced fish patties with dipping sauce"),
                ("Pla Rad Prik", "Whole fried fish with chili sauce"),
                ("Gaeng Daeng", "Red curry with beef and bamboo"),
                ("Crying Tiger Beef", "Grilled marinated beef with dipping sauce"),
                ("Kai Yang", "Thai grilled chicken with sweet chili"),
                ("Pla Neung Manao", "Steamed fish with lime and chili"),
                ("Yellow Curry", "Mild turmeric curry with chicken"),
                ("Pad Prik King", "Stir-fried green beans with curry paste"),
                ("Moo Ping", "Grilled pork skewers with sticky rice"),
                ("Thai Cashew Chicken", "Chicken stir-fried with cashews"),
                ("Gaeng Kiew Wan Gai", "Green curry chicken"),
                ("Thai Peanut Noodles", "Noodles in spicy peanut sauce"),
                ("Steamed Sea Bass", "Sea bass with lime chili dressing"),
                ("Jungle Curry", "Spicy curry without coconut milk"),
            ],
            "Breakfast": [
                ("Jok", "Thai rice porridge with pork and egg"),
                ("Thai Omelette", "Fluffy wok-fried omelette with herbs"),
                ("Khao Tom", "Rice soup with ginger and pork"),
                ("Patongo", "Thai fried dough sticks with condensed milk"),
                ("Khanom Krok", "Coconut pudding pancakes"),
                ("Thai Banana Pancakes", "Roti with banana and condensed milk"),
                ("Sticky Rice with Mango", "Sweet coconut sticky rice"),
                ("Pa Tong Ko with Pandan", "Fried dough with pandan custard"),
                ("Thai Iced Tea Smoothie", "Blended Thai tea with milk"),
                ("Kai Dow", "Thai fried egg over rice"),
                ("Coconut Rice Porridge", "Sweet coconut milk rice porridge"),
                ("Moo Ping", "Grilled pork skewers with sticky rice"),
                ("Khao Niew Sangkaya", "Sticky rice with custard"),
                ("Tod Mun Pla", "Spiced fish cakes"),
                ("Rice with Stir-Fried Pork", "Simple rice with garlic pork"),
                ("Thai Fruit Plate", "Assorted tropical fruits"),
                ("Yam Kai Dao", "Fried egg salad with chili"),
                ("Khao Lam", "Bamboo sticky rice"),
                ("Sweet Roti", "Pan-fried flatbread with sugar"),
                ("Thai Coffee with Toast", "Strong Thai coffee with buttered toast"),
            ],
        ]
    private static let japaneseDishNames: [String: [(name: String, desc: String)]] = [
            "Lunch": [
                ("Vegetable Tempura", "Lightly battered and fried vegetables"),
                ("Sushi Rolls", "Vegetable maki rolls with rice"),
                ("Miso Soup", "Traditional soybean paste soup"),
                ("Onigiri", "Rice balls with savory fillings"),
                ("Edamame Salad", "Steamed soybeans with sesame"),
                ("Udon Noodle Soup", "Thick wheat noodles in dashi broth"),
                ("Japanese Curry Rice", "Mild curry sauce over steamed rice"),
                ("Soba Noodles", "Buckwheat noodles with dipping sauce"),
                ("Gyoza", "Pan-fried dumplings with dipping sauce"),
                ("Tamagoyaki", "Sweet rolled Japanese omelette"),
                ("Yakisoba", "Stir-fried noodles with sauce and vegetables"),
                ("Tofu Steak", "Pan-seared tofu with ginger sauce"),
                ("Chirashi Bowl", "Scattered sushi rice bowl"),
                ("Cold Soba", "Chilled buckwheat noodles with tsuyu"),
                ("Kabocha Korokke", "Pumpkin croquettes"),
                ("Omurice", "Omelette over ketchup fried rice"),
                ("Takoyaki", "Octopus balls with bonito flakes"),
                ("Nikujaga", "Japanese meat and potato stew"),
                ("Zaru Soba", "Cold soba with nori and wasabi"),
                ("Japanese Rice Bowl", "Rice with teriyaki tofu and pickles"),
            ],
            "Dinner": [
                ("Teriyaki Salmon", "Glazed salmon with sweet soy teriyaki"),
                ("Katsu Curry", "Breaded cutlet with Japanese curry sauce"),
                ("Chicken Karaage", "Japanese fried chicken with ginger"),
                ("Ramen", "Rich broth noodle soup with toppings"),
                ("Sukiyaki", "Hot pot with sliced beef and vegetables"),
                ("Tonkatsu", "Deep-fried pork cutlet with cabbage"),
                ("Yakitori", "Grilled chicken skewers with tare sauce"),
                ("Shabu-Shabu", "Hot pot with thinly sliced beef"),
                ("Unagi Don", "Grilled eel over rice with sweet sauce"),
                ("Sashimi Platter", "Fresh sliced raw fish assortment"),
                ("Gyudon", "Beef and onion rice bowl"),
                ("Miso-Glazed Black Cod", "Black cod with sweet miso glaze"),
                ("Tempura Udon", "Udon noodles with crispy tempura"),
                ("Nikujaga", "Hearty meat and potato stew"),
                ("Oyakodon", "Chicken and egg rice bowl"),
                ("Teppanyaki Steak", "Griddle-cooked steak with vegetables"),
                ("Chirashi Sushi", "Assorted sashimi over sushi rice"),
                ("Nabe", "Japanese hot pot with seasonal ingredients"),
                ("Gindara Saikyo-Yaki", "Miso-marinated grilled sablefish"),
                ("Katsudon", "Breaded pork cutlet with egg over rice"),
            ],
            "Breakfast": [
                ("Japanese Breakfast Set", "Rice, miso soup, fish, and pickles"),
                ("Tamagoyaki", "Sweet rolled Japanese omelette"),
                ("Onigiri", "Rice balls with salmon or umeboshi"),
                ("Natto with Rice", "Fermented soybeans over rice"),
                ("Miso Soup with Tofu", "Warm soybean paste soup"),
                ("Japanese Fruit Sandwich", "Whipped cream and fruit in bread"),
                ("Tamago Sando", "Egg salad sandwich"),
                ("Okayu", "Japanese rice porridge"),
                ("Matcha Smoothie Bowl", "Green tea smoothie with toppings"),
                ("Grilled Salmon Onigiri", "Grilled salmon rice ball"),
                ("Tofu with Soy Sauce", "Cold silken tofu with toppings"),
                ("Japanese Pancakes", "Fluffy soufflé pancakes"),
                ("Ochazuke", "Rice with tea poured over"),
                ("Kinpira Gobo", "Braised burdock and carrot"),
                ("Shokupan Toast", "Thick Japanese milk bread toast"),
                ("Dashimaki Tamago", "Dashi-flavored rolled omelette"),
                ("Mentaiko Rice", "Rice topped with spicy cod roe"),
                ("Soba Tea with Rice Crackers", "Buckwheat tea with senbei"),
                ("Furikake Rice", "Rice with seasoning flakes"),
                ("Yakimo", "Roasted Japanese sweet potato"),
            ],
        ]
    private static let koreanDishNames: [String: [(name: String, desc: String)]] = [
            "Lunch": [
                ("Bibimbap", "Mixed rice with vegetables and gochujang"),
                ("Japchae", "Stir-fried glass noodles with vegetables"),
                ("Kimchi Fried Rice", "Fried rice with kimchi and egg"),
                ("Tteokbokki", "Spicy rice cakes in gochujang sauce"),
                ("Korean Pancakes", "Crispy scallion pancakes (pajeon)"),
                ("Kimbap", "Korean rice rolls with fillings"),
                ("Sundubu Jjigae", "Soft tofu stew with vegetables"),
                ("Kongnamul Guk", "Soybean sprout soup"),
                ("Korean Cold Noodles", "Naengmyeon with icy broth"),
                ("Hobak Jeon", "Pan-fried zucchini pancakes"),
                ("Dosirak", "Korean lunchbox with rice and sides"),
                ("Jajangmyeon", "Noodles in black bean sauce"),
                ("Mandu", "Korean dumplings with dipping sauce"),
                ("Miyeok Guk", "Seaweed soup"),
                ("Dakgalbi", "Spicy stir-fried chicken with vegetables"),
                ("Gamja Jorim", "Braised soy-glazed potatoes"),
                ("Ojingeo Bokkeum", "Spicy stir-fried squid"),
                ("Dubu Jorim", "Braised tofu in soy sauce"),
                ("Sigeumchi Namul", "Seasoned spinach side dish"),
                ("Korean Army Stew", "Budae jjigae with noodles"),
            ],
            "Dinner": [
                ("Bulgogi", "Marinated grilled beef with sweet soy"),
                ("Kimchi Jjigae", "Spicy kimchi stew with tofu and pork"),
                ("Korean Fried Chicken", "Twice-fried chicken with sweet glaze"),
                ("Doenjang Jjigae", "Fermented soybean paste stew"),
                ("Galbi", "Grilled marinated short ribs"),
                ("Samgyeopsal", "Grilled pork belly with ssamjang"),
                ("Haemul Pajeon", "Seafood scallion pancake"),
                ("Bossam", "Boiled pork belly wraps"),
                ("Dakdoritang", "Spicy chicken and potato stew"),
                ("Galbitang", "Beef short rib soup"),
                ("Japchae", "Sweet potato noodles with vegetables"),
                ("Andong Jjimdak", "Braised chicken with soy and glass noodles"),
                ("Korean BBQ Pork", "Marinated pork with lettuce wraps"),
                ("Gamjatang", "Spicy pork bone and potato stew"),
                ("Dwaeji Gukbap", "Pork soup with rice"),
                ("Ojingeo Sundae", "Korean stuffed squid"),
                ("Nakji Bokkeum", "Spicy stir-fried octopus"),
                ("Maeuntang", "Spicy fish stew"),
                ("Kongbiji Jjigae", "Ground soybean stew"),
                ("Jokbal", "Braised pig's feet"),
            ],
            "Breakfast": [
                ("Korean Egg Toast", "Street-style egg toast with vegetables"),
                ("Hotteok", "Sweet filled Korean pancakes"),
                ("Kimchi Jjigae", "Spicy kimchi stew with rice"),
                ("Gyeran Bap", "Fried egg over rice with soy sauce"),
                ("Juk", "Korean rice porridge"),
                ("Tteok", "Steamed rice cakes"),
                ("Hobak Juk", "Pumpkin rice porridge"),
                ("Gyeran Mari", "Rolled Korean omelette"),
                ("Gimbap", "Rice and vegetable rolls"),
                ("Kongnamul Gukbap", "Bean sprout soup with rice"),
                ("Korean Pancakes", "Savory vegetable pajeon"),
                ("Sikhye", "Sweet rice drink"),
                ("Jjinppang", "Steamed buns with red bean filling"),
                ("Galbi Tang", "Beef rib soup with rice"),
                ("Seolleongtang", "Ox bone soup"),
                ("Japgokbap", "Multi-grain rice"),
                ("Doenjang Guk", "Soybean paste soup"),
                ("Sweet Potato", "Roasted Korean sweet potato"),
                ("Bori Cha with Rice", "Barley tea with steamed rice"),
                ("Mandu Guk", "Dumpling soup"),
            ],
        ]
    private static let mediterraneanDishNames: [String: [(name: String, desc: String)]] = [
            "Lunch": [
                ("Falafel Bowl", "Crispy chickpea fritters with tahini"),
                ("Greek Salad", "Fresh salad with feta and olives"),
                ("Spanakopita", "Flaky spinach and feta pie"),
                ("Hummus Plate", "Chickpea dip with pita and vegetables"),
                ("Fattoush Salad", "Lebanese bread salad with sumac"),
                ("Shakshuka", "Eggs poached in spiced tomato sauce"),
                ("Baba Ganoush", "Smoky roasted eggplant dip"),
                ("Tabouleh", "Parsley and bulgur wheat salad"),
                ("Stuffed Grape Leaves", "Rice-filled vine leaves"),
                ("Lentil Soup", "Mediterranean red lentil soup"),
                ("Grilled Halloumi Salad", "Grilled cheese with mixed greens"),
                ("Pita with Labneh", "Flatbread with strained yogurt"),
                ("Muhammara", "Red pepper and walnut dip"),
                ("Fasolada", "Greek white bean soup"),
                ("Imam Bayildi", "Stuffed eggplant with tomato"),
                ("Gigantes Plaki", "Baked giant beans in tomato sauce"),
                ("Caprese with Za'atar", "Tomato and mozzarella with za'atar"),
                ("Mediterranean Couscous", "Couscous with roasted vegetables"),
                ("Dolma", "Stuffed vegetables with rice and herbs"),
                ("Greek Lemon Potatoes", "Roasted potatoes with lemon and oregano"),
            ],
            "Dinner": [
                ("Moussaka", "Layered eggplant bake with meat sauce"),
                ("Lamb Souvlaki", "Grilled lamb skewers with tzatziki"),
                ("Chicken Shawarma", "Spiced roasted chicken with garlic sauce"),
                ("Lamb Kofta", "Grilled spiced lamb meatballs"),
                ("Grilled Sea Bass", "Whole fish with lemon and herbs"),
                ("Pastitsio", "Greek baked pasta with meat sauce"),
                ("Kleftiko", "Slow-roasted lamb with potatoes"),
                ("Shrimp Saganaki", "Shrimp baked in tomato and feta"),
                ("Chicken Tagine", "Slow-cooked chicken with olives and lemon"),
                ("Lamb Chops", "Grilled lamb with rosemary and garlic"),
                ("Stuffed Peppers", "Bell peppers with rice and meat filling"),
                ("Grilled Octopus", "Charred octopus with olive oil and lemon"),
                ("Gemista", "Stuffed tomatoes and peppers with rice"),
                ("Stifado", "Greek beef stew with pearl onions"),
                ("Mediterranean Fish Stew", "Mixed fish in saffron tomato broth"),
                ("Arnaki Kleftiko", "Lamb baked in parchment"),
                ("Grilled Swordfish", "Swordfish steak with caper sauce"),
                ("Briam", "Greek roasted vegetable medley"),
                ("Beef Keftedes", "Greek-style meatballs with tomato sauce"),
                ("Lamb Gyro Plate", "Sliced lamb with pita and tzatziki"),
            ],
            "Breakfast": [
                ("Shakshuka", "Eggs poached in spiced tomato sauce"),
                ("Greek Yogurt Bowl", "Thick yogurt with honey and walnuts"),
                ("Labneh Toast", "Strained yogurt on toast with olive oil"),
                ("Feta and Tomato Omelette", "Omelette with feta and tomatoes"),
                ("Za'atar Manoushe", "Flatbread with za'atar and olive oil"),
                ("Ful Medames", "Stewed fava beans with cumin"),
                ("Olive Oil Cake", "Light Mediterranean cake"),
                ("Mediterranean Egg Muffins", "Baked eggs with vegetables"),
                ("Tahini Toast", "Toast with tahini, honey, and banana"),
                ("Turkish Menemen", "Scrambled eggs with tomato and pepper"),
                ("Bourekas", "Flaky pastry with cheese filling"),
                ("Halloumi and Tomato", "Grilled halloumi with tomatoes"),
                ("Msemen", "Moroccan flatbread with honey"),
                ("Date and Nut Energy Balls", "No-bake date and nut bites"),
                ("Balila", "Warm chickpeas with cumin and lemon"),
                ("Spinach and Feta Wrap", "Warm wrap with spinach and cheese"),
                ("Acma", "Soft Turkish bread rolls"),
                ("Simit", "Turkish sesame bread rings"),
                ("Khobz", "Moroccan semolina bread"),
                ("Fig and Ricotta Toast", "Toast with fresh figs and ricotta"),
            ],
        ]
    private static let americanDishNames: [String: [(name: String, desc: String)]] = [
            "Lunch": [
                ("Veggie Burger", "Plant-based patty with all the fixings"),
                ("Caesar Salad", "Romaine with parmesan and croutons"),
                ("Grilled Cheese", "Toasted cheese sandwich with tomato soup"),
                ("Club Sandwich", "Triple-decker with turkey and bacon"),
                ("Cobb Salad", "Chopped salad with avocado and blue cheese"),
                ("BLT Sandwich", "Bacon, lettuce, and tomato on toast"),
                ("Tuna Melt", "Open-face tuna and cheese sandwich"),
                ("Southwest Salad", "Greens with corn, beans, and ranch"),
                ("Chicken Wrap", "Grilled chicken with vegetables in tortilla"),
                ("Potato Soup", "Creamy loaded potato soup"),
                ("Turkey Avocado Sandwich", "Sliced turkey with avocado and sprouts"),
                ("Pulled Pork Sandwich", "Slow-cooked pork with BBQ sauce"),
                ("Fish and Chips", "Beer-battered fish with fries"),
                ("Reuben Sandwich", "Corned beef with sauerkraut on rye"),
                ("Buffalo Chicken Salad", "Spicy chicken with blue cheese"),
                ("Philly Cheesesteak", "Shaved steak with melted cheese"),
                ("Chicken Noodle Soup", "Classic chicken soup with noodles"),
                ("Garden Salad", "Mixed greens with vinaigrette"),
                ("BBQ Chicken Pizza", "Pizza with BBQ sauce and chicken"),
                ("Poke Bowl", "Raw fish bowl with rice and toppings"),
            ],
            "Dinner": [
                ("Classic Burger", "Juicy beef burger with cheese"),
                ("Mac and Cheese", "Creamy baked macaroni and cheese"),
                ("BBQ Ribs", "Slow-smoked ribs with BBQ glaze"),
                ("Grilled Steak", "Seasoned steak with baked potato"),
                ("Meatloaf", "Homestyle ground beef loaf with glaze"),
                ("Fried Chicken", "Southern-style crispy fried chicken"),
                ("Pot Roast", "Slow-braised beef with root vegetables"),
                ("Shrimp and Grits", "Creamy grits with sautéed shrimp"),
                ("Chicken Pot Pie", "Creamy chicken and vegetable pie"),
                ("Jambalaya", "Cajun rice with sausage and shrimp"),
                ("New England Clam Chowder", "Creamy clam and potato soup"),
                ("Sloppy Joes", "Ground beef in tangy tomato sauce"),
                ("Cornbread and Chili", "Hearty beef chili with cornbread"),
                ("Baked Salmon", "Oven-roasted salmon with herbs"),
                ("Turkey Meatballs", "Turkey meatballs in marinara sauce"),
                ("Chicken Alfredo", "Fettuccine with creamy chicken sauce"),
                ("Beef Tacos", "Seasoned ground beef in taco shells"),
                ("Pork Chops", "Pan-seared pork chops with applesauce"),
                ("Nashville Hot Chicken", "Spicy cayenne-coated fried chicken"),
                ("Shepherd's Pie", "Ground meat with mashed potato topping"),
            ],
            "Breakfast": [
                ("Pancakes", "Fluffy buttermilk pancakes with maple syrup"),
                ("Scrambled Eggs", "Creamy scrambled eggs with toast"),
                ("Avocado Toast", "Mashed avocado on sourdough"),
                ("Oatmeal with Fruits", "Warm oats with berries and honey"),
                ("French Toast", "Egg-dipped bread with cinnamon"),
                ("Eggs Benedict", "Poached eggs with hollandaise on muffin"),
                ("Waffles", "Crispy waffles with butter and syrup"),
                ("Breakfast Sandwich", "Egg and cheese on English muffin"),
                ("Smoothie Bowl", "Blended fruit bowl with granola"),
                ("Bacon and Eggs", "Classic bacon with sunny-side eggs"),
                ("Bagel with Cream Cheese", "Toasted bagel with schmear"),
                ("Hash Browns", "Crispy shredded potato patties"),
                ("Biscuits and Gravy", "Flaky biscuits with sausage gravy"),
                ("Granola Parfait", "Layered yogurt with granola and fruit"),
                ("Breakfast Burrito", "Eggs, cheese, and salsa in tortilla"),
                ("Acai Bowl", "Frozen acai blend with toppings"),
                ("Cinnamon Rolls", "Warm rolls with cream cheese icing"),
                ("Shakshuka", "Eggs in spiced tomato sauce"),
                ("Banana Bread", "Warm sliced banana bread with butter"),
                ("Steel-Cut Oats", "Slow-cooked oats with brown sugar"),
            ],
        ]
    private static let frenchDishNames: [String: [(name: String, desc: String)]] = [
            "Lunch": [
                ("Ratatouille", "Provençal vegetable stew"),
                ("Croque Monsieur", "Grilled ham and cheese sandwich"),
                ("Quiche Lorraine", "Savory custard tart with bacon"),
                ("Niçoise Salad", "Tuna salad with olives and egg"),
                ("French Onion Soup", "Caramelized onion soup with Gruyère"),
                ("Crêpes Complètes", "Savory buckwheat crêpes with ham"),
                ("Salade Lyonnaise", "Frisée salad with poached egg and bacon"),
                ("Pissaladière", "French onion tart with anchovies"),
                ("Soupe au Pistou", "Vegetable soup with basil paste"),
                ("Tartine", "Open-face sandwich with toppings"),
                ("Gougères", "Cheese choux pastry puffs"),
                ("Gratin Dauphinois", "Creamy scalloped potatoes"),
                ("Socca", "Chickpea flour flatbread from Nice"),
                ("Pan Bagnat", "Niçoise salad sandwich"),
                ("Flamiche", "Leek and cream tart"),
                ("Galette Bretonne", "Buckwheat crêpe with fillings"),
                ("Endive Salad", "Belgian endive with walnuts and Roquefort"),
                ("Velouté de Champignons", "Creamy mushroom soup"),
                ("Croûte Forestière", "Mushroom and herb toast"),
                ("Tian Provençal", "Layered vegetable bake"),
            ],
            "Dinner": [
                ("Coq au Vin", "Chicken braised in red wine"),
                ("Bouillabaisse", "Provençal fish stew with rouille"),
                ("Beef Bourguignon", "Beef slow-cooked in red wine"),
                ("Duck Confit", "Slow-cooked duck leg with crispy skin"),
                ("Steak Frites", "Pan-seared steak with French fries"),
                ("Blanquette de Veau", "Veal in creamy white sauce"),
                ("Cassoulet", "Slow-cooked bean stew with sausage"),
                ("Sole Meunière", "Pan-fried sole in brown butter"),
                ("Poulet Rôti", "Roast chicken with herbs de Provence"),
                ("Magret de Canard", "Pan-seared duck breast"),
                ("Pot-au-Feu", "French boiled beef dinner"),
                ("Navarin d'Agneau", "Spring lamb stew with vegetables"),
                ("Coquilles Saint-Jacques", "Scallops in cream sauce"),
                ("Choucroute Garnie", "Alsatian sauerkraut with sausages"),
                ("Lapin à la Moutarde", "Rabbit in mustard sauce"),
                ("Daube Provençale", "Provençal beef stew"),
                ("Truite aux Amandes", "Trout with almonds and brown butter"),
                ("Filet Mignon au Poivre", "Pepper-crusted filet mignon"),
                ("Hachis Parmentier", "French shepherd's pie"),
                ("Gratin de Fruits de Mer", "Seafood gratin with béchamel"),
            ],
            "Breakfast": [
                ("Croissant", "Flaky buttery French pastry"),
                ("Pain au Chocolat", "Chocolate-filled pastry"),
                ("Crêpes Sucrées", "Sweet crêpes with sugar and lemon"),
                ("French Toast", "Pain perdu with cinnamon"),
                ("Tartine Beurre", "Baguette with butter and jam"),
                ("Brioche", "Rich buttery bread"),
                ("Oeufs en Cocotte", "Baked eggs in ramekins"),
                ("Omelette aux Fines Herbes", "Herb omelette"),
                ("Pain aux Raisins", "Raisin swirl pastry"),
                ("Madeleines", "Shell-shaped sponge cakes"),
                ("Galette Bretonne", "Buckwheat crêpe with egg and cheese"),
                ("Croissant aux Amandes", "Almond croissant"),
                ("Café au Lait with Baguette", "Coffee with buttered baguette"),
                ("Clafoutis", "Cherry batter cake"),
                ("Financiers", "Almond and brown butter cakes"),
                ("Quiche Florentine", "Spinach and cheese quiche"),
                ("Croque Madame", "Ham and cheese with fried egg on top"),
                ("Tarte aux Fruits", "French fruit tart"),
                ("Cannelés", "Caramelized custard cakes from Bordeaux"),
                ("Gâteau Basque", "Basque custard-filled cake"),
            ],
        ]
    private static let middleEasternDishNames: [String: [(name: String, desc: String)]] = [
            "Lunch": [
                ("Falafel Wrap", "Chickpea fritters in pita with tahini"),
                ("Shakshuka", "Eggs poached in spiced tomato sauce"),
                ("Hummus Bowl", "Creamy chickpea dip with olive oil"),
                ("Fattoush", "Lebanese bread salad with sumac"),
                ("Mujadara", "Lentils and rice with caramelized onions"),
                ("Kibbeh", "Bulgur and meat croquettes"),
                ("Labneh with Pita", "Strained yogurt with za'atar"),
                ("Baba Ganoush Plate", "Smoky eggplant dip with bread"),
                ("Tabbouleh", "Fresh parsley and bulgur salad"),
                ("Stuffed Grape Leaves", "Vine leaves with rice filling"),
                ("Manakish", "Flatbread with za'atar topping"),
                ("Msabaha", "Warm whole chickpeas with tahini"),
                ("Ful Medames", "Stewed fava beans with cumin and lemon"),
                ("Sambousek", "Crispy meat or cheese pastries"),
                ("Muhammara", "Red pepper and walnut spread"),
                ("Kousa Mahshi", "Stuffed zucchini with rice and meat"),
                ("Arayes", "Grilled pita stuffed with spiced meat"),
                ("Balila", "Warm chickpea salad with cumin"),
                ("Shish Tawook Wrap", "Grilled chicken wrap with garlic sauce"),
                ("Fatteh", "Layered bread, chickpeas, and yogurt"),
            ],
            "Dinner": [
                ("Lamb Tagine", "Slow-cooked Moroccan lamb with apricots"),
                ("Chicken Shawarma Plate", "Spiced roasted chicken with rice"),
                ("Kebab Koobideh", "Persian ground meat skewers"),
                ("Mansaf", "Lamb cooked in fermented yogurt with rice"),
                ("Kofta Bil Tahina", "Meatballs baked in tahini sauce"),
                ("Lamb Kofta", "Grilled spiced lamb meatballs"),
                ("Maqluba", "Upside-down rice with chicken and vegetables"),
                ("Harira", "Moroccan lentil and tomato soup"),
                ("Gheimeh", "Persian split pea and meat stew"),
                ("Khoresh Bademjan", "Persian eggplant and meat stew"),
                ("Shish Kebab", "Grilled marinated meat skewers"),
                ("Kabsa", "Saudi spiced rice with chicken"),
                ("Musakhan", "Roasted chicken on sumac flatbread"),
                ("Fasulye", "Turkish white bean stew"),
                ("Lamb Ouzi", "Spiced lamb with rice in pastry"),
                ("Samak Harra", "Spicy baked fish with tahini"),
                ("Makloubeh", "Upside-down rice with eggplant"),
                ("Lamb Shawarma", "Slow-roasted spiced lamb"),
                ("Grilled Kofta Plate", "Spiced meat patties with rice"),
                ("Stuffed Lamb Peppers", "Bell peppers with lamb and rice"),
            ],
            "Breakfast": [
                ("Shakshuka", "Eggs poached in spiced tomato sauce"),
                ("Ful Medames", "Stewed fava beans with olive oil"),
                ("Labneh with Za'atar", "Strained yogurt with herbs"),
                ("Manoushe", "Flatbread with za'atar and olive oil"),
                ("Foul and Falafel", "Beans and falafel with pickles"),
                ("Halloumi with Tomatoes", "Grilled halloumi with vegetables"),
                ("Simit with Cheese", "Turkish sesame ring with white cheese"),
                ("Balila", "Warm chickpeas with lemon and cumin"),
                ("Msemen with Honey", "Moroccan layered flatbread"),
                ("Fatayer", "Spinach or cheese-filled pastry"),
                ("Knafeh", "Sweet cheese pastry with syrup"),
                ("Ejjeh", "Herb and egg fritters"),
                ("Tahini Toast", "Toast with tahini and date syrup"),
                ("Akkawi Cheese Plate", "White cheese with olives and bread"),
                ("Ka'ak", "Sesame bread rings"),
                ("Beid Bel Awarma", "Eggs with preserved lamb"),
                ("Date and Nut Plate", "Fresh dates with mixed nuts"),
                ("Turkish Menemen", "Scrambled eggs with peppers"),
                ("Bourekas", "Flaky cheese-filled pastry"),
                ("Arabian Coffee with Dates", "Cardamom coffee with dates"),
            ],
        ]

    static func generatePlaceholderTemplates(count: Int, cuisine: CuisineType, mealType: MealType, dietary: [DietaryType], startIndex: Int = 1) -> [RecipeTemplate] {
        let safeIngredients = baseIngredients(for: dietary)
        let mealKey = mealType.rawValue
        let pool = dishNamesForCuisine(cuisine)[mealKey] ?? []

        return (0..<count).map { offset in
            let index = (startIndex - 1 + offset) % max(pool.count, 1)
            let (name, desc) = pool.isEmpty
                ? ("\(cuisine.rawValue) \(mealType.rawValue) Dish", "A classic \(cuisine.rawValue.lowercased()) dish")
                : pool[index]
            return RecipeTemplate(
                title: name,
                description: desc,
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
                ingredients: ingredients, instructions: chosen.instructions,
                imageURL: RecipeImageURLs.getImageURL(for: chosen.title, cuisine: cuisine)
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
            // Favor everyday/home-cooking recipes (~2/3 of plan)
            // Everyday = quick prep, moderate calories, simple ingredients
            if recipe.prepTimeMinutes + recipe.cookTimeMinutes <= 45 { s += 10 }
            if let cal = recipe.caloriesPerServing, cal <= 400 { s += 8 }
            if recipe.id.hasPrefix("seed_ev_") { s += 15 }  // explicit everyday tag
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

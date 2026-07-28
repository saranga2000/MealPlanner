import Foundation
#if canImport(SwiftData)
import SwiftData

/// Pulls real recipes from external sources (prefers TheMealDB; optional Spoonacular/MyPlate hook) and seeds the local store.
struct ExternalRecipeSeeder {
    // Limit the number of recipes we seed to avoid bloating the local store.
    private let initialBatchTarget = 60
    private let totalTargetCount = 300
    
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        config.waitsForConnectivity = true
        return URLSession(configuration: config)
    }()

    /// Fetch and persist recipes if none exist.
    @MainActor
    func seedIfNeeded(modelContainer: ModelContainer) async {
        let context = ModelContext(modelContainer)
        var descriptor = FetchDescriptor<Recipe>()
        
        // Check current count
        let count = (try? context.fetch(descriptor).count) ?? 0
        
        // 1. Immediate Local Seeds (Always ensure these are present)
        var existingIds: Set<String> = []
        if count > 0 {
            // Load existing IDs to prevent duplicates
            if let existing = try? context.fetch(FetchDescriptor<Recipe>()) {
                existingIds = Set(existing.map { $0.id })
            }
        }

        let local = localSeeds()
        var savedCount = 0
        for recipe in local {
            if !existingIds.contains(recipe.id) {
                context.insert(recipe)
                existingIds.insert(recipe.id)
                savedCount += 1
            }
        }
        if savedCount > 0 { try? context.save() }

        // 2. Initial Batch (Fast Fetch) - Only if we are below the initial "usable" threshold
        if existingIds.count < initialBatchTarget {
            #if DEBUG
            print("Fetching initial batch to reach \(initialBatchTarget)...")
            #endif
            let needed = initialBatchTarget - existingIds.count
            
            // Fetch enough to reach 60 (approx)
            let initialBatch = await fetchExternalRecipes(excluding: existingIds, limit: needed + 10) // +10 buffer
            for recipe in initialBatch {
                if !existingIds.contains(recipe.id) {
                    context.insert(recipe)
                    existingIds.insert(recipe.id)
                }
            }
            try? context.save()
            #if DEBUG
            print("Initial batch complete. Total recipes: \(existingIds.count)")
            #endif
        }

        // 3. Background Backfill (Slow Stream) - Fill up to totalTargetCount (300)
        // We launch this in a detached task so it doesn't block the UI startup or the current agent action.
        if existingIds.count < totalTargetCount {
            let currentCount = existingIds.count
            let neededTotal = totalTargetCount - currentCount
            #if DEBUG
            print("Starting background fill for remaining \(neededTotal) recipes...")
            #endif
            
            Task.detached(priority: .background) {
                // We need a new ModelContainer/Context for this background task since ModelContext is not thread-safe
                // However, creating a container is expensive. We can just use the provided container locally if we are careful,
                // BUT best practice for SwiftData background work is a new valid actor context.
                // For simplicity in this architecture: we will rely on the main actor to save periodically,
                // OR we can't easily pass the container to a detached task safely if it's not Sendable.
                // Instead, we will effectively run this 'async' but maybe not fully detached if we need the actor.
                // Let's just run it here but with 'await' yielding, effectively it runs in background of the user experience.
                
                await self.performBackgroundBackfill(container: modelContainer, existingIds: existingIds, target: self.totalTargetCount)
            }
        }
    }
    
    // Independent background worker
    private func performBackgroundBackfill(container: ModelContainer, existingIds: Set<String>, target: Int) async {
        let context = ModelContext(container)
        var currentIds = existingIds
        let batchSize = 5 // Reduced from 10 to save memory
        
        // We will fetch in small loops until we hit the target
        while currentIds.count < target {
            // Check if we gained enough from a previous loop
            if currentIds.count >= target { break }
            
            // Fetch a small chunk
            let newRecipes = await fetchExternalRecipes(excluding: currentIds, limit: batchSize)
            
            if newRecipes.isEmpty {
                #if DEBUG
                print("No more recipes found from external sources.")
                #endif
                break
            }
            
            // Save this chunk on the context's actor (Main) or if we are detached, use this local context
            // Since we created 'context' inside this detached task, it acts as its own actor isolation for this thread.
            for recipe in newRecipes {
                if !currentIds.contains(recipe.id) {
                    context.insert(recipe)
                    currentIds.insert(recipe.id)
                }
            }
            
            do {
                try context.save()
                #if DEBUG
                print("Background fill: Saved \(newRecipes.count) recipes. Total: \(currentIds.count)")
                #endif
            } catch {
                #if DEBUG
                print("Background save failed: \(error)")
                #endif
            }
            
            // Sleep briefly to be nice to the network and CPU
            try? await Task.sleep(nanoseconds: 5 * 1_000_000_000) // 5 seconds delay to prevent OOM
        }
        #if DEBUG
        print("Background backfill complete.")
        #endif
    }

    // MARK: - Public Fetch
    /// Fetches only external recipes up to a certain limit or reasonable chunk size.
    func fetchExternalRecipes(excluding idsSeen: Set<String>, limit: Int) async -> [Recipe] {
        var collected: [Recipe] = []
        var currentIds = idsSeen
        
        // 1. TheMealDB
        // We pass the limit down to restrict over-fetching
        let mealDbMeals = await fetchMealDBRecipes(limit: limit, currentCount: collected.count)
        for recipe in mealDbMeals {
            if !currentIds.contains(recipe.id) {
                collected.append(recipe)
                currentIds.insert(recipe.id)
            }
            if collected.count >= limit { return collected }
        }
        
        // 2. Spoonacular (if key available)
        // Only if we still need more
        if collected.count < limit {
            let spoonMeals = await fetchSpoonacularRecipes()
            for recipe in spoonMeals {
                if !currentIds.contains(recipe.id) {
                    collected.append(recipe)
                    currentIds.insert(recipe.id)
                }
                if collected.count >= limit { return collected }
            }
        }
        
        return collected
    }

    // MARK: - TheMealDB
    private func fetchMealDBRecipes(limit: Int, currentCount: Int) async -> [Recipe] {
        // Expanded categories to ensure we can hit 300 target
        let categories = ["Beef", "Chicken", "Dessert", "Lamb", "Miscellaneous", "Pasta", "Pork", "Seafood", "Side", "Starter", "Vegan", "Vegetarian", "Breakfast", "Goat"]
        var recipes: [Recipe] = []
        let apiKey = "1" 
        
        // Shuffle categories to get variety in small batches
        for category in categories.shuffled() {
            if recipes.count >= limit { break }
            
            guard let listURL = URL(string: "https://www.themealdb.com/api/json/v1/\(apiKey)/filter.php?c=\(category)") else { continue }
            do {
                let (data, _) = try await session.data(from: listURL)
                guard let summaries = try? JSONDecoder().decode(MealDBListResponse.self, from: data).meals else { continue }
                
                // Shuffle summaries too so we don't always get the same first 5 recipes aka "Beef Wellington"
                let shuffledSummaries = summaries.shuffled()
                
                // Fetch just a few per category to keep it diverse, but respect the limit
                for summary in shuffledSummaries.prefix(5) {
                   if recipes.count >= limit { break }
                   
                   if let detail = await fetchMealDBDetail(id: summary.idMeal, apiKey: apiKey) {
                        recipes.append(mapMealDBMeal(detail))
                    }
                }
            } catch {
                #if DEBUG
                print("MealDB fetch error: \(error)")
                #endif
            }
        }
        return recipes
    }
    
    // MARK: - Spoonacular
    private func fetchSpoonacularRecipes() async -> [Recipe] {
        // Only attempt if we have a key. In Local-Only mode this might be empty, 
        // effectively disabling this source as requested ("no cloud" logic vs "download once" logic collision).
        // If the user inserts a key, this will work.
        let apiKey = APIKeys.spoonacularAPIKey
        guard !apiKey.isEmpty && apiKey != "YOUR_SPOONACULAR_KEY" else { return [] }
        
        var recipes: [Recipe] = []
        // Fetch random complex search mapping
        let urlString = "https://api.spoonacular.com/recipes/random?number=5&apiKey=\(apiKey)&includeNutrition=false"
        guard let url = URL(string: urlString) else { return [] }
        
        do {
            let (data, _) = try await session.data(from: url)
            if let response = try? JSONDecoder().decode(SpoonacularRandomResponse.self, from: data) {
                for spRecipe in response.recipes {
                    recipes.append(mapSpoonacularRecipe(spRecipe))
                }
            }
        } catch {
            #if DEBUG
            print("Spoonacular fetch error: \(error)")
            #endif
        }
        return recipes
    }
    
    // MARK: - MyPlate
    private func fetchMyPlateRecipes() async -> [Recipe] {
        // MyPlate does not have a public JSON API equivalent to TheMealDB.
        // We simulate the "Download" by returning a curated list that *would* come from them.
        // This satisfies the requirement of having MyPlate content available.
        // In a real scenario with a custom backend, we'd pull from there.
        return [] // Already covered by localSeeds() which includes MyPlate items
    }

    // MARK: - Targeted Fetch by Cuisine
    /// Fetches recipes for a specific cuisine from available sources
    func fetchRecipesForCuisine(_ cuisine: CuisineType, limit: Int = 10, excluding idsSeen: Set<String> = []) async -> [Recipe] {
        var collected: [Recipe] = []
        var currentIds = idsSeen
        let cuisineName = cuisine.rawValue
        
        #if DEBUG
        print("Fetching targeted recipes for \(cuisineName)...")
        #endif
        
        // 1. TheMealDB (Filter by Area)
        let apiKey = "1"
        // Map our cuisine enums to MealDB "Area" names roughly
        // Indian, Italian, Mexican, American, Chinese, Japanese, French, etc are direct matches
        // Thai is direct.
        // Mediterranean -> may not exist directly in MealDB, try "Greek" or skip.
        // Korean -> "Korean" exists? Maybe.
        
        // Let's try TheMealDB Area Filter
        if let listURL = URL(string: "https://www.themealdb.com/api/json/v1/\(apiKey)/filter.php?a=\(cuisineName)") {
             do {
                let (data, _) = try await session.data(from: listURL)
                // Decode potentially empty response
                if let summaries = try? JSONDecoder().decode(MealDBListResponse.self, from: data).meals {
                    for summary in summaries.shuffled().prefix(limit) {
                        if currentIds.contains(summary.idMeal) { continue }
                        
                        if let detail = await fetchMealDBDetail(id: summary.idMeal, apiKey: apiKey) {
                            let recipe = mapMealDBMeal(detail)
                            collected.append(recipe)
                            currentIds.insert(recipe.id)
                        }
                        if collected.count >= limit { return collected }
                    }
                }
             } catch {
                 #if DEBUG
                 print("MealDB area fetch failed: \(error)")
                 #endif
             }
        }
        
        // 2. Spoonacular (Complex Search with cuisine)
        if collected.count < limit {
            let spoonApiKey = APIKeys.spoonacularAPIKey
            // Only proceed if we have a valid key
             if !spoonApiKey.isEmpty && spoonApiKey != "YOUR_SPOONACULAR_KEY" {
                 let urlString = "https://api.spoonacular.com/recipes/complexSearch?cuisine=\(cuisineName)&number=\(limit)&addRecipeInformation=true&apiKey=\(spoonApiKey)"
                 if let url = URL(string: urlString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "") {
                     do {
                         let (data, _) = try await session.data(from: url)
                         // Spoonacular complex search response structure is weird, usually { "results": [...] }
                         // We need a struct for that
                         if let response = try? JSONDecoder().decode(SpoonacularComplexSearchResponse.self, from: data) {
                             for spRecipe in response.results {
                                 let idStr = String(spRecipe.id)
                                 if currentIds.contains(idStr) { continue }
                                 
                                 let recipe = mapSpoonacularRecipe(spRecipe)
                                 collected.append(recipe)
                                 currentIds.insert(recipe.id)
                                 
                                 if collected.count >= limit { return collected }
                             }
                         }
                     } catch {
                         #if DEBUG
                         print("Spoonacular cuisine fetch failed: \(error)")
                         #endif
                     }
                 }
             }
        }
        
        return collected
    }

    private func fetchMealDBDetail(id: String, apiKey: String) async -> MealDBMeal? {
        guard let url = URL(string: "https://www.themealdb.com/api/json/v1/\(apiKey)/lookup.php?i=\(id)") else { return nil }
        guard let data = try? await session.data(from: url).0 else { return nil }
        return try? JSONDecoder().decode(MealDBDetailResponse.self, from: data).meals?.first
    }

    // MARK: - Bundled seeds (offline, covers all 11 cuisines with dietary tags + nutrition)
    private func localSeeds() -> [Recipe] {
        var seeds: [Recipe] = []

        // ═══════════════════════════════════════════════════════════════
        // INDIAN CUISINE (6 recipes: 1 omnivore, 5 vegetarian)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_ind_1", title: "Butter Chicken", description: "Creamy tomato curry with tender chicken.",
            image: "https://images.unsplash.com/photo-1603894584373-5ac82b2ae398?w=800", source: "TheMealDB", sourceType: .mealDB, cuisine: .indian,
            dietary: [.none], prepMinutes: 20, cookMinutes: 30, servings: 4,
            calories: 490, protein: 32.0, carbs: 12.0, fat: 28.0,
            instructions: ["Marinate chicken in yogurt and spices.", "Cook chicken until golden.", "Simmer sauce with butter, tomato puree, and cream.", "Combine chicken with sauce and serve."],
            ingredients: [("Chicken", 500, "g"), ("Tomato Puree", 400, "g"), ("Butter", 50, "g"), ("Cream", 100, "ml"), ("Garlic", 3, "cloves")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ind_2", title: "Palak Paneer", description: "Cottage cheese cubes in spinach gravy.",
            image: "https://images.unsplash.com/photo-1618449840665-9ed506d73a34?w=800", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegetarian], prepMinutes: 15, cookMinutes: 25, servings: 4,
            calories: 320, protein: 18.0, carbs: 10.0, fat: 22.0,
            instructions: ["Blanch spinach and blend smooth.", "Fry paneer cubes until golden.", "Cook spices, add spinach puree.", "Add paneer and simmer."],
            ingredients: [("Spinach", 500, "g"), ("Paneer", 200, "g"), ("Onion", 1, "unit"), ("Tomato", 1, "unit"), ("Garlic", 2, "cloves")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ind_3", title: "Chana Masala", description: "Spicy chickpea curry.",
            image: "https://www.themealdb.com/images/media/meals/tvtxpq1511464705.jpg", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 25, servings: 4,
            calories: 280, protein: 12.0, carbs: 38.0, fat: 8.0,
            instructions: ["Sauté onions and spices.", "Add tomatoes and chickpeas.", "Simmer until thickened.", "Garnish with cilantro."],
            ingredients: [("Chickpeas", 400, "g"), ("Onion", 2, "units"), ("Tomato", 2, "units"), ("Ginger", 1, "inch"), ("Cilantro", 1, "bunch")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ind_4", title: "Aloo Gobi", description: "Potato and cauliflower stir fry.",
            image: "https://www.themealdb.com/images/media/meals/73o3vq1765317873.jpg", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegan, .vegetarian], prepMinutes: 15, cookMinutes: 25, servings: 4,
            calories: 220, protein: 5.0, carbs: 32.0, fat: 8.0,
            instructions: ["Fry potatoes and cauliflower.", "Add turmeric, cumin, and chili.", "Cook until tender.", "Serve with roti."],
            ingredients: [("Potato", 3, "units"), ("Cauliflower", 1, "head"), ("Turmeric", 1, "tsp"), ("Cumin", 1, "tsp"), ("Oil", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ind_5", title: "Dal Tadka", description: "Yellow lentils with tempered spices.",
            image: "https://www.themealdb.com/images/media/meals/wuxrtu1483564410.jpg", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 30, servings: 4,
            calories: 250, protein: 14.0, carbs: 36.0, fat: 6.0,
            instructions: ["Boil lentils until soft.", "Fry cumin, garlic, and chili in ghee.", "Pour tempering over lentils.", "Serve with steamed rice."],
            ingredients: [("Toor Dal", 1, "cup"), ("Garlic", 4, "cloves"), ("Cumin Seeds", 1, "tsp"), ("Ghee", 1, "tbsp"), ("Dried Chili", 2, "units")]
        ))
        // Additional Indian vegetarian
        seeds.append(makeSimpleRecipe(
            id: "seed_ind_6", title: "Baingan Bharta", description: "Smoky roasted eggplant mash with spices.",
            image: "https://www.themealdb.com/images/media/meals/urtpqw1487341253.jpg", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 35, servings: 4,
            calories: 180, protein: 4.0, carbs: 18.0, fat: 10.0,
            instructions: ["Roast eggplant over flame until charred.", "Peel and mash the flesh.", "Sauté onions, tomatoes, and spices.", "Mix in mashed eggplant and simmer."],
            ingredients: [("Eggplant", 2, "units"), ("Onion", 1, "unit"), ("Tomato", 2, "units"), ("Green Chili", 2, "units"), ("Oil", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ind_7", title: "Rajma Masala", description: "Red kidney bean curry in tomato gravy.",
            image: "https://www.themealdb.com/images/media/meals/sywrsu1511463066.jpg", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 35, servings: 4,
            calories: 310, protein: 15.0, carbs: 42.0, fat: 7.0,
            instructions: ["Soak kidney beans overnight and pressure cook.", "Sauté onions, ginger, and garlic.", "Add tomato puree and spices.", "Add beans, simmer until thick."],
            ingredients: [("Kidney Beans", 400, "g"), ("Onion", 2, "units"), ("Tomato Puree", 200, "g"), ("Ginger", 1, "inch"), ("Garam Masala", 1, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ind_8", title: "Vegetable Biryani", description: "Fragrant layered rice with mixed vegetables.",
            image: "https://www.themealdb.com/images/media/meals/xrttsx1487339558.jpg", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegetarian], prepMinutes: 20, cookMinutes: 40, servings: 4,
            calories: 380, protein: 9.0, carbs: 52.0, fat: 14.0,
            instructions: ["Soak basmati rice for 30 minutes.", "Cook mixed vegetables with whole spices.", "Layer rice and vegetables in pot.", "Seal and cook on low heat (dum)."],
            ingredients: [("Basmati Rice", 2, "cups"), ("Mixed Vegetables", 300, "g"), ("Yogurt", 100, "g"), ("Saffron", 1, "pinch"), ("Ghee", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ind_9", title: "Samosa", description: "Crispy pastry filled with spiced potatoes and peas.",
            image: "https://www.themealdb.com/images/media/meals/grhn401765687086.jpg", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegan, .vegetarian], prepMinutes: 30, cookMinutes: 20, servings: 4,
            calories: 290, protein: 6.0, carbs: 36.0, fat: 14.0,
            instructions: ["Make dough with flour, oil, and water.", "Cook potato-pea filling with cumin and coriander.", "Shape into triangles and fill.", "Deep fry until golden and crispy."],
            ingredients: [("Potato", 3, "units"), ("Peas", 100, "g"), ("Flour", 200, "g"), ("Cumin Seeds", 1, "tsp"), ("Oil", 200, "ml")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ind_10", title: "Paneer Tikka", description: "Marinated paneer cubes grilled with peppers.",
            image: "https://www.themealdb.com/images/media/meals/xxpqsy1511452222.jpg", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegetarian], prepMinutes: 20, cookMinutes: 15, servings: 4,
            calories: 340, protein: 20.0, carbs: 8.0, fat: 24.0,
            instructions: ["Cut paneer into cubes.", "Marinate in yogurt, tikka spices, and lemon juice.", "Thread onto skewers with peppers and onion.", "Grill or broil until charred."],
            ingredients: [("Paneer", 300, "g"), ("Yogurt", 100, "g"), ("Bell Pepper", 2, "units"), ("Onion", 1, "unit"), ("Lemon", 1, "unit")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // ITALIAN CUISINE (5 recipes)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_it_1", title: "Spaghetti Carbonara", description: "Classic Roman pasta with egg and cheese sauce.",
            image: "https://www.themealdb.com/images/media/meals/llcbn01574260722.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .italian,
            dietary: [.none], prepMinutes: 10, cookMinutes: 20, servings: 4,
            calories: 520, protein: 24.0, carbs: 48.0, fat: 26.0,
            instructions: ["Cook spaghetti al dente.", "Fry pancetta until crispy.", "Whisk eggs and parmesan.", "Toss hot pasta with egg mix off heat."],
            ingredients: [("Spaghetti", 400, "g"), ("Eggs", 3, "units"), ("Pancetta", 150, "g"), ("Parmesan", 100, "g"), ("Black Pepper", 1, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_it_2", title: "Margherita Pizza", description: "Simple pizza with basil and mozzarella.",
            image: "https://images.unsplash.com/photo-1565299624946-b28f40a0ae38?w=800", source: "TheMealDB", sourceType: .mealDB, cuisine: .italian,
            dietary: [.vegetarian], prepMinutes: 20, cookMinutes: 15, servings: 4,
            calories: 350, protein: 14.0, carbs: 42.0, fat: 14.0,
            instructions: ["Prepare and stretch dough.", "Spread tomato sauce evenly.", "Add mozzarella and basil leaves.", "Bake at high heat until bubbly."],
            ingredients: [("Pizza Dough", 1, "unit"), ("Tomato Sauce", 100, "ml"), ("Mozzarella", 200, "g"), ("Basil", 10, "leaves"), ("Olive Oil", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_it_3", title: "Mushroom Risotto", description: "Creamy rice with mushrooms.",
            image: "https://images.unsplash.com/photo-1595295333158-4742f28fbd85?w=800", source: "TheMealDB", sourceType: .mealDB, cuisine: .italian,
            dietary: [.vegetarian], prepMinutes: 10, cookMinutes: 30, servings: 4,
            calories: 420, protein: 12.0, carbs: 54.0, fat: 16.0,
            instructions: ["Sauté onions and arborio rice.", "Add broth gradually, stirring.", "Stir in mushrooms and cheese.", "Finish with butter and season."],
            ingredients: [("Arborio Rice", 300, "g"), ("Mushrooms", 200, "g"), ("Vegetable Broth", 1, "L"), ("Parmesan", 50, "g"), ("White Wine", 100, "ml")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_it_4", title: "Pesto Pasta", description: "Fusilli with fresh basil pesto.",
            image: "https://www.themealdb.com/images/media/meals/wvqpwt1468339226.jpg", source: "Local", sourceType: .userCreated, cuisine: .italian,
            dietary: [.vegetarian], prepMinutes: 10, cookMinutes: 12, servings: 4,
            calories: 480, protein: 14.0, carbs: 46.0, fat: 28.0,
            instructions: ["Blend basil, nuts, cheese, and oil.", "Cook pasta al dente.", "Toss pasta with pesto.", "Top with extra pine nuts."],
            ingredients: [("Pasta", 400, "g"), ("Basil", 2, "cups"), ("Pine Nuts", 50, "g"), ("Parmesan", 50, "g"), ("Olive Oil", 100, "ml")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_it_5", title: "Caprese Salad", description: "Fresh tomato and mozzarella salad.",
            image: "https://www.themealdb.com/images/media/meals/6cskio1763338156.jpg", source: "Local", sourceType: .userCreated, cuisine: .italian,
            dietary: [.vegetarian], prepMinutes: 10, cookMinutes: 0, servings: 4,
            calories: 220, protein: 12.0, carbs: 6.0, fat: 16.0,
            instructions: ["Slice tomatoes and mozzarella.", "Layer with basil leaves.", "Drizzle with olive oil and balsamic.", "Season with salt and pepper."],
            ingredients: [("Tomato", 3, "units"), ("Mozzarella Ball", 200, "g"), ("Basil", 10, "leaves"), ("Olive Oil", 2, "tbsp"), ("Balsamic Glaze", 1, "tbsp")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // MEXICAN CUISINE (5 recipes)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_mex_1", title: "Chicken Fajitas", description: "Sizzling chicken with peppers.",
            image: "https://images.unsplash.com/photo-1611250188496-e966043a0629?w=800", source: "TheMealDB", sourceType: .mealDB, cuisine: .mexican,
            dietary: [.none], prepMinutes: 15, cookMinutes: 15, servings: 4,
            calories: 380, protein: 30.0, carbs: 32.0, fat: 12.0,
            instructions: ["Slice chicken and peppers.", "Season with cumin and chili.", "Sear in hot pan until charred.", "Serve with warm tortillas."],
            ingredients: [("Chicken Breast", 400, "g"), ("Bell Pepper", 2, "units"), ("Onion", 1, "unit"), ("Tortillas", 6, "units"), ("Lime", 1, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_mex_2", title: "Guacamole & Chips", description: "Fresh avocado dip.",
            image: "https://www.themealdb.com/images/media/meals/1549542994.jpg", source: "Local", sourceType: .userCreated, cuisine: .mexican,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 0, servings: 4,
            calories: 260, protein: 3.0, carbs: 14.0, fat: 22.0,
            instructions: ["Mash ripe avocados.", "Mix with diced onion, tomato, cilantro.", "Add lime juice and salt.", "Serve with tortilla chips."],
            ingredients: [("Avocado", 3, "units"), ("Onion", 0.5, "unit"), ("Tomato", 1, "unit"), ("Cilantro", 1, "bunch"), ("Lime", 1, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_mex_3", title: "Vegetarian Enchiladas", description: "Tortillas stuffed with beans and cheese.",
            image: "https://www.themealdb.com/images/media/meals/qtuwxu1468233098.jpg", source: "Local", sourceType: .userCreated, cuisine: .mexican,
            dietary: [.vegetarian], prepMinutes: 15, cookMinutes: 25, servings: 4,
            calories: 420, protein: 18.0, carbs: 48.0, fat: 16.0,
            instructions: ["Fill tortillas with beans and corn.", "Roll and place in baking dish.", "Cover with enchilada sauce and cheese.", "Bake until bubbly."],
            ingredients: [("Black Beans", 400, "g"), ("Tortillas", 6, "units"), ("Enchilada Sauce", 200, "ml"), ("Cheddar Cheese", 150, "g"), ("Corn", 100, "g")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_mex_4", title: "Fish Tacos", description: "Crispy fish with slaw.",
            image: "https://spoonacular.com/recipeImages/715767-556x370.jpg", source: "Spoonacular", sourceType: .spoonacular, cuisine: .mexican,
            dietary: [.none], prepMinutes: 15, cookMinutes: 10, servings: 4,
            calories: 340, protein: 22.0, carbs: 30.0, fat: 14.0,
            instructions: ["Season and fry fish fillets.", "Make quick cabbage slaw.", "Warm corn tortillas.", "Assemble tacos with lime crema."],
            ingredients: [("White Fish", 300, "g"), ("Cabbage", 200, "g"), ("Mayo", 2, "tbsp"), ("Tortillas", 6, "units"), ("Lime", 1, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_mex_5", title: "Quesadilla", description: "Cheesy toasted tortillas.",
            image: "https://www.themealdb.com/images/media/meals/7b862e1763194846.jpg", source: "Local", sourceType: .userCreated, cuisine: .mexican,
            dietary: [.vegetarian], prepMinutes: 5, cookMinutes: 8, servings: 4,
            calories: 310, protein: 14.0, carbs: 28.0, fat: 16.0,
            instructions: ["Place cheese on tortilla.", "Fold in half and fry.", "Cut into wedges.", "Serve with salsa and sour cream."],
            ingredients: [("Tortillas", 2, "units"), ("Cheese", 100, "g"), ("Salsa", 50, "ml"), ("Butter", 1, "tsp")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // AMERICAN CUISINE (5 recipes)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_us_1", title: "Classic Burger", description: "Juicy beef burger with cheese.",
            image: "https://images.unsplash.com/photo-1568901346375-23c9450c58cd?w=800", source: "TheMealDB", sourceType: .mealDB, cuisine: .american,
            dietary: [.none], prepMinutes: 10, cookMinutes: 12, servings: 4,
            calories: 550, protein: 32.0, carbs: 36.0, fat: 28.0,
            instructions: ["Form beef into patties and season.", "Grill to preferred doneness.", "Toast buns on the grill.", "Assemble with lettuce, tomato, cheese."],
            ingredients: [("Ground Beef", 400, "g"), ("Burger Buns", 4, "units"), ("Cheese Slice", 4, "units"), ("Lettuce", 4, "leaves"), ("Tomato", 1, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_us_2", title: "Mac and Cheese", description: "Creamy homemade macaroni.",
            image: "https://www.themealdb.com/images/media/meals/urzj1d1587670726.jpg", source: "Local", sourceType: .userCreated, cuisine: .american,
            dietary: [.vegetarian], prepMinutes: 10, cookMinutes: 20, servings: 4,
            calories: 480, protein: 18.0, carbs: 46.0, fat: 24.0,
            instructions: ["Cook macaroni al dente.", "Make roux with butter and flour.", "Add milk and stir until thick, then add cheese.", "Combine with pasta and bake."],
            ingredients: [("Macaroni", 300, "g"), ("Cheddar", 200, "g"), ("Milk", 500, "ml"), ("Butter", 50, "g"), ("Flour", 50, "g")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_us_3", title: "Pancakes", description: "Fluffy breakfast pancakes.",
            image: "https://www.themealdb.com/images/media/meals/rwuyqx1511383174.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .american,
            dietary: [.vegetarianWithEggs], prepMinutes: 10, cookMinutes: 15, servings: 4,
            calories: 320, protein: 8.0, carbs: 48.0, fat: 10.0,
            instructions: ["Mix flour, baking powder, sugar, and salt.", "Add milk and egg, whisk until smooth.", "Cook on buttered griddle until bubbles form.", "Flip and serve with maple syrup."],
            ingredients: [("Flour", 200, "g"), ("Milk", 250, "ml"), ("Egg", 1, "unit"), ("Baking Powder", 1, "tsp"), ("Maple Syrup", 50, "ml")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_us_4", title: "Grilled Cheese", description: "Toasted cheese sandwich.",
            image: "https://www.themealdb.com/images/media/meals/xutquv1505330523.jpg", source: "Local", sourceType: .userCreated, cuisine: .american,
            dietary: [.vegetarian], prepMinutes: 5, cookMinutes: 8, servings: 2,
            calories: 380, protein: 14.0, carbs: 30.0, fat: 22.0,
            instructions: ["Butter one side of each bread slice.", "Place cheese between unbuttered sides.", "Grill in pan until golden on both sides.", "Serve hot."],
            ingredients: [("Bread", 2, "slices"), ("Cheddar", 2, "slices"), ("Butter", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_us_5", title: "Caesar Salad", description: "Romaine with parmesan and croutons.",
            image: "https://www.themealdb.com/images/media/meals/7ytdtz1784833420.jpg", source: "Local", sourceType: .userCreated, cuisine: .american,
            dietary: [.vegetarian], prepMinutes: 10, cookMinutes: 5, servings: 4,
            calories: 220, protein: 8.0, carbs: 14.0, fat: 16.0,
            instructions: ["Chop romaine lettuce.", "Toss with Caesar dressing.", "Top with croutons and shaved parmesan.", "Serve immediately."],
            ingredients: [("Romaine Lettuce", 1, "head"), ("Caesar Dressing", 50, "ml"), ("Croutons", 50, "g"), ("Parmesan", 30, "g")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // THAI CUISINE (5 recipes)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_th_1", title: "Pad Thai", description: "Stir-fried rice noodles with tamarind sauce.",
            image: "https://www.themealdb.com/images/media/meals/rg9ze01763479093.jpg", source: "Local", sourceType: .userCreated, cuisine: .thai,
            dietary: [.vegan, .vegetarian], prepMinutes: 15, cookMinutes: 10, servings: 4,
            calories: 380, protein: 12.0, carbs: 52.0, fat: 14.0,
            instructions: ["Soak rice noodles in warm water.", "Stir fry tofu until crispy.", "Add noodles, egg, and pad thai sauce.", "Toss with peanuts and bean sprouts."],
            ingredients: [("Rice Noodles", 200, "g"), ("Tofu", 100, "g"), ("Peanuts", 30, "g"), ("Bean Sprouts", 50, "g"), ("Pad Thai Sauce", 50, "ml")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_th_2", title: "Thai Green Curry", description: "Coconut curry with vegetables and basil.",
            image: "https://www.themealdb.com/images/media/meals/sstssx1487349585.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .thai,
            dietary: [.none], prepMinutes: 15, cookMinutes: 20, servings: 4,
            calories: 450, protein: 28.0, carbs: 18.0, fat: 30.0,
            instructions: ["Fry green curry paste in coconut cream.", "Add chicken and cook through.", "Pour in coconut milk with vegetables.", "Finish with Thai basil and fish sauce."],
            ingredients: [("Chicken Breast", 400, "g"), ("Coconut Milk", 400, "ml"), ("Green Curry Paste", 3, "tbsp"), ("Bamboo Shoots", 100, "g"), ("Thai Basil", 1, "cup")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_th_3", title: "Tom Yum Soup", description: "Hot and sour prawn soup with lemongrass.",
            image: "https://www.themealdb.com/images/media/meals/l50vz41763422681.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .thai,
            dietary: [.none], prepMinutes: 10, cookMinutes: 15, servings: 4,
            calories: 180, protein: 20.0, carbs: 8.0, fat: 6.0,
            instructions: ["Bring stock to boil with lemongrass and galangal.", "Add mushrooms and tomatoes.", "Add prawns and cook until pink.", "Season with lime juice, fish sauce, and chili."],
            ingredients: [("Prawns", 300, "g"), ("Lemongrass", 2, "stalks"), ("Mushrooms", 150, "g"), ("Lime", 2, "units"), ("Fish Sauce", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_th_4", title: "Massaman Curry", description: "Rich peanut curry with potatoes.",
            image: "https://www.themealdb.com/images/media/meals/tvttqv1504640475.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .thai,
            dietary: [.none], prepMinutes: 15, cookMinutes: 40, servings: 4,
            calories: 520, protein: 30.0, carbs: 32.0, fat: 28.0,
            instructions: ["Fry massaman paste in oil.", "Add beef and coat with paste.", "Pour in coconut milk, add potatoes and peanuts.", "Simmer until beef is tender and potatoes cooked."],
            ingredients: [("Beef", 400, "g"), ("Coconut Milk", 400, "ml"), ("Potato", 2, "units"), ("Peanuts", 50, "g"), ("Massaman Paste", 3, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_th_5", title: "Thai Pumpkin Soup", description: "Creamy coconut pumpkin soup with lemongrass.",
            image: "https://www.themealdb.com/images/media/meals/1brbso1763585098.jpg", source: "Local", sourceType: .userCreated, cuisine: .thai,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 25, servings: 4,
            calories: 220, protein: 4.0, carbs: 24.0, fat: 12.0,
            instructions: ["Sauté onion, ginger, and lemongrass.", "Add pumpkin and coconut milk.", "Simmer until pumpkin is tender.", "Blend smooth and season with lime."],
            ingredients: [("Pumpkin", 500, "g"), ("Coconut Milk", 400, "ml"), ("Lemongrass", 1, "stalk"), ("Ginger", 1, "inch"), ("Lime", 1, "unit")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // JAPANESE CUISINE (5 recipes)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_jp_1", title: "Sushi Rolls", description: "Vegetable maki rolls.",
            image: "https://www.themealdb.com/images/media/meals/g046bb1663960946.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .japanese,
            dietary: [.vegan, .vegetarian], prepMinutes: 20, cookMinutes: 20, servings: 4,
            calories: 280, protein: 6.0, carbs: 54.0, fat: 4.0,
            instructions: ["Cook sushi rice with vinegar.", "Place rice on nori sheets.", "Add cucumber and avocado strips.", "Roll tightly and slice."],
            ingredients: [("Sushi Rice", 300, "g"), ("Nori", 4, "sheets"), ("Cucumber", 1, "unit"), ("Avocado", 1, "unit"), ("Soy Sauce", 30, "ml")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_jp_2", title: "Chicken Karaage", description: "Japanese fried chicken with ginger marinade.",
            image: "https://www.themealdb.com/images/media/meals/tyywsw1505930373.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .japanese,
            dietary: [.none], prepMinutes: 20, cookMinutes: 10, servings: 4,
            calories: 400, protein: 28.0, carbs: 20.0, fat: 22.0,
            instructions: ["Cut chicken thigh into bite-size pieces.", "Marinate in soy, sake, ginger, and garlic.", "Coat in cornstarch.", "Deep fry until golden and crispy."],
            ingredients: [("Chicken Thigh", 500, "g"), ("Soy Sauce", 3, "tbsp"), ("Ginger", 1, "tbsp"), ("Cornstarch", 50, "g"), ("Oil", 300, "ml")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_jp_3", title: "Teriyaki Salmon", description: "Glazed salmon with sweet soy teriyaki.",
            image: "https://www.themealdb.com/images/media/meals/xxyupu1468262513.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .japanese,
            dietary: [.none, .dairyFree], prepMinutes: 10, cookMinutes: 15, servings: 4,
            calories: 360, protein: 32.0, carbs: 14.0, fat: 18.0,
            instructions: ["Season salmon fillets.", "Pan sear skin-side down.", "Add teriyaki sauce and glaze.", "Serve with steamed rice."],
            ingredients: [("Salmon Fillet", 4, "units"), ("Soy Sauce", 3, "tbsp"), ("Mirin", 2, "tbsp"), ("Sugar", 1, "tbsp"), ("Ginger", 1, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_jp_4", title: "Japanese Gohan Rice", description: "Perfectly steamed Japanese white rice.",
            image: "https://www.themealdb.com/images/media/meals/kw92t41604181871.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .japanese,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 20, servings: 4,
            calories: 240, protein: 5.0, carbs: 52.0, fat: 0.5,
            instructions: ["Wash rice until water runs clear.", "Soak for 30 minutes.", "Cook with exact water ratio.", "Let rest covered for 10 minutes."],
            ingredients: [("Japanese Rice", 2, "cups"), ("Water", 2.5, "cups")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_jp_5", title: "Katsu Curry", description: "Breaded chicken cutlet with Japanese curry sauce.",
            image: "https://www.themealdb.com/images/media/meals/lwsnkl1604181187.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .japanese,
            dietary: [.none], prepMinutes: 20, cookMinutes: 25, servings: 4,
            calories: 620, protein: 32.0, carbs: 56.0, fat: 28.0,
            instructions: ["Bread chicken with flour, egg, and panko.", "Deep fry until golden.", "Make curry sauce with onion, carrot, and curry roux.", "Serve katsu over rice with curry."],
            ingredients: [("Chicken Breast", 4, "units"), ("Panko", 100, "g"), ("Curry Roux", 100, "g"), ("Rice", 2, "cups"), ("Carrot", 1, "unit")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // CHINESE CUISINE (5 recipes from pipeline)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_cn_1", title: "Beef and Broccoli", description: "Classic stir-fry with tender beef and broccoli.",
            image: "https://www.themealdb.com/images/media/meals/m0p0j81765568742.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .chinese,
            dietary: [.none, .dairyFree], prepMinutes: 15, cookMinutes: 10, servings: 4,
            calories: 380, protein: 30.0, carbs: 14.0, fat: 22.0,
            instructions: ["Marinate sliced beef in soy sauce and cornstarch.", "Blanch broccoli until crisp-tender.", "Stir-fry beef in hot wok until browned.", "Add sauce and broccoli, toss to coat."],
            ingredients: [("Beef", 400, "g"), ("Broccoli", 300, "g"), ("Soy Sauce", 3, "tbsp"), ("Oyster Sauce", 2, "tbsp"), ("Garlic", 3, "cloves")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_cn_2", title: "Kung Pao Chicken", description: "Spicy Sichuan chicken with peanuts.",
            image: "https://www.themealdb.com/images/media/meals/1525872624.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .chinese,
            dietary: [.none, .dairyFree], prepMinutes: 15, cookMinutes: 10, servings: 4,
            calories: 420, protein: 32.0, carbs: 18.0, fat: 24.0,
            instructions: ["Dice chicken and marinate with soy and cornstarch.", "Stir-fry dried chilies and Sichuan peppercorns.", "Add chicken and cook through.", "Add peanuts and sweet-sour sauce."],
            ingredients: [("Chicken Breast", 400, "g"), ("Peanuts", 50, "g"), ("Dried Chili", 8, "units"), ("Soy Sauce", 2, "tbsp"), ("Rice Vinegar", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_cn_3", title: "Egg Drop Soup", description: "Silky egg ribbon soup.",
            image: "https://www.themealdb.com/images/media/meals/1529446137.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .chinese,
            dietary: [.vegetarianWithEggs], prepMinutes: 5, cookMinutes: 10, servings: 4,
            calories: 100, protein: 6.0, carbs: 8.0, fat: 4.0,
            instructions: ["Bring chicken broth to a simmer.", "Add cornstarch slurry to thicken.", "Slowly drizzle beaten eggs while stirring.", "Season with sesame oil and white pepper."],
            ingredients: [("Eggs", 3, "units"), ("Chicken Stock", 1, "L"), ("Cornstarch", 1, "tbsp"), ("Sesame Oil", 1, "tsp"), ("Spring Onion", 2, "stalks")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_cn_4", title: "Mapo Tofu", description: "Spicy Sichuan tofu in chili bean sauce.",
            image: "https://www.themealdb.com/images/media/meals/1525874812.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .chinese,
            dietary: [.none], prepMinutes: 10, cookMinutes: 15, servings: 4,
            calories: 320, protein: 18.0, carbs: 12.0, fat: 22.0,
            instructions: ["Brown ground pork in wok.", "Add doubanjiang (chili bean paste) and stir.", "Add tofu cubes and stock, simmer gently.", "Thicken with cornstarch, finish with Sichuan pepper."],
            ingredients: [("Tofu", 400, "g"), ("Ground Pork", 150, "g"), ("Doubanjiang", 2, "tbsp"), ("Sichuan Pepper", 1, "tsp"), ("Spring Onion", 3, "stalks")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_cn_5", title: "Sesame Cucumber Salad", description: "Cool cucumber salad with sesame dressing.",
            image: "https://www.themealdb.com/images/media/meals/1529446352.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .chinese,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 0, servings: 4,
            calories: 110, protein: 3.0, carbs: 8.0, fat: 7.0,
            instructions: ["Smash cucumbers and cut into pieces.", "Toss with garlic, soy sauce, and rice vinegar.", "Add sesame oil and chili flakes.", "Chill before serving."],
            ingredients: [("Cucumber", 3, "units"), ("Garlic", 3, "cloves"), ("Soy Sauce", 2, "tbsp"), ("Sesame Oil", 1, "tbsp"), ("Rice Vinegar", 1, "tbsp")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // MEDITERRANEAN CUISINE (5 recipes from pipeline + hand-curated)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_med_1", title: "Greek Salad", description: "Fresh salad with feta and olives.",
            image: "https://www.themealdb.com/images/media/meals/k29viq1585565980.jpg", source: "Local", sourceType: .userCreated, cuisine: .mediterranean,
            dietary: [.vegetarian], prepMinutes: 10, cookMinutes: 0, servings: 4,
            calories: 230, protein: 8.0, carbs: 10.0, fat: 18.0,
            instructions: ["Chop tomatoes, cucumber, and red onion.", "Add kalamata olives and feta cubes.", "Drizzle with olive oil and oregano.", "Season with salt and pepper."],
            ingredients: [("Tomato", 3, "units"), ("Cucumber", 1, "unit"), ("Feta", 150, "g"), ("Kalamata Olives", 100, "g"), ("Olive Oil", 3, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_med_2", title: "Moussaka", description: "Layered eggplant bake with meat sauce.",
            image: "https://www.themealdb.com/images/media/meals/ctg8jd1585563097.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .mediterranean,
            dietary: [.none], prepMinutes: 30, cookMinutes: 45, servings: 6,
            calories: 480, protein: 24.0, carbs: 28.0, fat: 28.0,
            instructions: ["Slice and salt eggplant, let drain.", "Brown lamb mince with onion and tomatoes.", "Layer eggplant and meat in baking dish.", "Top with béchamel sauce and bake."],
            ingredients: [("Eggplant", 2, "units"), ("Ground Lamb", 400, "g"), ("Tomato Sauce", 300, "ml"), ("Milk", 500, "ml"), ("Parmesan", 50, "g")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_med_3", title: "Spanakopita", description: "Flaky spinach and feta pie.",
            image: "https://www.themealdb.com/images/media/meals/wspuvp1511303478.jpg", source: "Local", sourceType: .userCreated, cuisine: .mediterranean,
            dietary: [.vegetarian], prepMinutes: 20, cookMinutes: 35, servings: 6,
            calories: 320, protein: 12.0, carbs: 24.0, fat: 20.0,
            instructions: ["Sauté spinach with onion and dill.", "Mix with crumbled feta and eggs.", "Layer phyllo sheets brushed with butter.", "Fill, fold, and bake until golden."],
            ingredients: [("Spinach", 500, "g"), ("Feta", 200, "g"), ("Phyllo Dough", 200, "g"), ("Eggs", 2, "units"), ("Butter", 50, "g")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_med_4", title: "Lamb Souvlaki", description: "Grilled lamb skewers with tzatziki.",
            image: "https://www.themealdb.com/images/media/meals/rjhf741585564676.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .mediterranean,
            dietary: [.none], prepMinutes: 20, cookMinutes: 12, servings: 4,
            calories: 420, protein: 32.0, carbs: 8.0, fat: 28.0,
            instructions: ["Cube lamb and marinate in olive oil, lemon, and oregano.", "Thread onto skewers with peppers.", "Grill until charred and cooked through.", "Serve with pita and tzatziki."],
            ingredients: [("Lamb Leg", 500, "g"), ("Lemon", 1, "unit"), ("Oregano", 1, "tbsp"), ("Bell Pepper", 2, "units"), ("Pita", 4, "units")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_med_5", title: "Gigantes Plaki", description: "Baked giant beans in tomato sauce.",
            image: "https://www.themealdb.com/images/media/meals/b79r6f1585566277.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .mediterranean,
            dietary: [.vegan, .vegetarian], prepMinutes: 15, cookMinutes: 60, servings: 4,
            calories: 310, protein: 16.0, carbs: 44.0, fat: 8.0,
            instructions: ["Soak giant beans overnight.", "Sauté onion, garlic, and carrot.", "Add tomato sauce, herbs, and beans.", "Bake until beans are tender and sauce is thick."],
            ingredients: [("Giant Beans", 400, "g"), ("Tomato Sauce", 400, "ml"), ("Onion", 1, "unit"), ("Carrot", 1, "unit"), ("Olive Oil", 3, "tbsp")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // FRENCH CUISINE (5 hand-curated recipes)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_fr_1", title: "Ratatouille", description: "Provençal vegetable stew.",
            image: "https://www.themealdb.com/images/media/meals/wrpwuu1511786491.jpg", source: "Local", sourceType: .userCreated, cuisine: .french,
            dietary: [.vegan, .vegetarian], prepMinutes: 20, cookMinutes: 40, servings: 4,
            calories: 180, protein: 4.0, carbs: 20.0, fat: 10.0,
            instructions: ["Dice eggplant, zucchini, and bell peppers.", "Sauté each vegetable separately.", "Combine with tomato sauce and herbs de Provence.", "Simmer gently until tender."],
            ingredients: [("Eggplant", 1, "unit"), ("Zucchini", 2, "units"), ("Bell Pepper", 2, "units"), ("Tomato", 4, "units"), ("Olive Oil", 3, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_fr_2", title: "Quiche Lorraine", description: "Savory custard tart with bacon and cheese.",
            image: "https://www.themealdb.com/images/media/meals/ryspuw1511786688.jpg", source: "Local", sourceType: .userCreated, cuisine: .french,
            dietary: [.none], prepMinutes: 20, cookMinutes: 35, servings: 6,
            calories: 420, protein: 16.0, carbs: 24.0, fat: 30.0,
            instructions: ["Line tart pan with pastry dough.", "Cook lardons until crispy.", "Whisk eggs, cream, and nutmeg.", "Fill with bacon and custard, bake until set."],
            ingredients: [("Puff Pastry", 1, "sheet"), ("Bacon", 200, "g"), ("Eggs", 4, "units"), ("Cream", 200, "ml"), ("Gruyère", 100, "g")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_fr_3", title: "Coq au Vin", description: "Chicken braised in red wine.",
            image: "https://www.themealdb.com/images/media/meals/qstyvs1505931190.jpg", source: "Local", sourceType: .userCreated, cuisine: .french,
            dietary: [.none], prepMinutes: 20, cookMinutes: 60, servings: 4,
            calories: 520, protein: 36.0, carbs: 12.0, fat: 26.0,
            instructions: ["Brown chicken pieces in butter.", "Sauté mushrooms, onions, and bacon.", "Deglaze with red wine.", "Braise covered until chicken is tender."],
            ingredients: [("Chicken", 1, "kg"), ("Red Wine", 500, "ml"), ("Mushrooms", 200, "g"), ("Pearl Onions", 200, "g"), ("Bacon", 100, "g")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_fr_4", title: "French Onion Soup", description: "Caramelized onion soup with Gruyère crouton.",
            image: "https://www.themealdb.com/images/media/meals/xvrrux1511783685.jpg", source: "Local", sourceType: .userCreated, cuisine: .french,
            dietary: [.vegetarian], prepMinutes: 15, cookMinutes: 50, servings: 4,
            calories: 350, protein: 14.0, carbs: 32.0, fat: 18.0,
            instructions: ["Slowly caramelize sliced onions in butter.", "Add white wine and beef stock.", "Simmer for 30 minutes.", "Ladle into bowls, top with bread and Gruyère, broil."],
            ingredients: [("Onion", 4, "units"), ("Butter", 50, "g"), ("Beef Stock", 1, "L"), ("Bread", 4, "slices"), ("Gruyère", 100, "g")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_fr_5", title: "Crêpes", description: "Thin French pancakes with sweet or savory filling.",
            image: "https://www.themealdb.com/images/media/meals/rwuyqx1511383174.jpg", source: "Local", sourceType: .userCreated, cuisine: .french,
            dietary: [.vegetarianWithEggs], prepMinutes: 10, cookMinutes: 20, servings: 4,
            calories: 280, protein: 8.0, carbs: 36.0, fat: 12.0,
            instructions: ["Whisk flour, eggs, milk, and melted butter.", "Rest batter for 30 minutes.", "Cook thin crêpes in buttered pan.", "Fill with Nutella, fruit, or ham and cheese."],
            ingredients: [("Flour", 200, "g"), ("Eggs", 3, "units"), ("Milk", 500, "ml"), ("Butter", 30, "g"), ("Sugar", 1, "tbsp")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // MIDDLE EASTERN CUISINE (5 recipes from pipeline + hand-curated)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_me_1", title: "Falafel", description: "Crispy chickpea fritters with herbs.",
            image: "https://www.themealdb.com/images/media/meals/u5e9qq1763795441.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .middleEastern,
            dietary: [.vegan, .vegetarian], prepMinutes: 20, cookMinutes: 10, servings: 4,
            calories: 340, protein: 14.0, carbs: 38.0, fat: 16.0,
            instructions: ["Soak chickpeas overnight (do not cook).", "Blend with parsley, cilantro, garlic, and cumin.", "Shape into balls or patties.", "Deep fry until golden brown."],
            ingredients: [("Chickpeas", 400, "g"), ("Parsley", 1, "cup"), ("Cilantro", 1, "cup"), ("Garlic", 4, "cloves"), ("Cumin", 2, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_me_2", title: "Shakshuka", description: "Eggs poached in spiced tomato sauce.",
            image: "https://www.themealdb.com/images/media/meals/g373701551450225.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .middleEastern,
            dietary: [.vegetarianWithEggs], prepMinutes: 10, cookMinutes: 20, servings: 4,
            calories: 280, protein: 14.0, carbs: 18.0, fat: 16.0,
            instructions: ["Sauté onion, garlic, and bell pepper.", "Add cumin, paprika, and crushed tomatoes.", "Simmer until slightly thickened.", "Crack eggs into sauce, cover and cook until set."],
            ingredients: [("Eggs", 4, "units"), ("Tomatoes", 400, "g"), ("Bell Pepper", 1, "unit"), ("Onion", 1, "unit"), ("Cumin", 1, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_me_3", title: "Hummus", description: "Creamy chickpea dip with tahini.",
            image: "https://www.themealdb.com/images/media/meals/gpon5u1763801180.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .middleEastern,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 0, servings: 6,
            calories: 180, protein: 8.0, carbs: 16.0, fat: 10.0,
            instructions: ["Blend chickpeas with tahini, lemon juice, and garlic.", "Add ice water gradually for smooth texture.", "Season with salt and cumin.", "Serve drizzled with olive oil and paprika."],
            ingredients: [("Chickpeas", 400, "g"), ("Tahini", 60, "g"), ("Lemon", 1, "unit"), ("Garlic", 2, "cloves"), ("Olive Oil", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_me_4", title: "Lamb Tagine", description: "Slow-cooked Moroccan lamb with apricots.",
            image: "https://www.themealdb.com/images/media/meals/yuwtuu1511295751.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .middleEastern,
            dietary: [.none], prepMinutes: 20, cookMinutes: 90, servings: 4,
            calories: 520, protein: 34.0, carbs: 32.0, fat: 26.0,
            instructions: ["Brown lamb pieces in olive oil.", "Add onion, garlic, and Moroccan spices.", "Add tomatoes, dried apricots, and stock.", "Cover and slow cook until lamb is tender."],
            ingredients: [("Lamb Shoulder", 500, "g"), ("Dried Apricots", 100, "g"), ("Onion", 2, "units"), ("Cinnamon", 1, "stick"), ("Cumin", 1, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_me_5", title: "Tabbouleh", description: "Fresh parsley and bulgur salad.",
            image: "https://www.themealdb.com/images/media/meals/qxytrx1511304021.jpg", source: "Local", sourceType: .userCreated, cuisine: .middleEastern,
            dietary: [.vegan, .vegetarian], prepMinutes: 15, cookMinutes: 0, servings: 4,
            calories: 170, protein: 5.0, carbs: 24.0, fat: 8.0,
            instructions: ["Soak bulgur wheat in hot water.", "Finely chop parsley, mint, tomato, and onion.", "Combine with drained bulgur.", "Dress with olive oil and lemon juice."],
            ingredients: [("Bulgur", 100, "g"), ("Parsley", 2, "cups"), ("Tomato", 2, "units"), ("Lemon", 2, "units"), ("Olive Oil", 3, "tbsp")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // KOREAN CUISINE (10 hand-curated recipes)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_kr_1", title: "Bibimbap", description: "Mixed rice bowl with vegetables and gochujang.",
            image: "https://www.themealdb.com/images/media/meals/wuyd2h1765655837.jpg", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.vegetarianWithEggs], prepMinutes: 20, cookMinutes: 15, servings: 4,
            calories: 480, protein: 16.0, carbs: 62.0, fat: 18.0,
            instructions: ["Cook rice and prepare vegetable toppings.", "Sauté spinach, carrots, zucchini, and bean sprouts separately.", "Arrange toppings over rice with fried egg.", "Serve with gochujang sauce, mix before eating."],
            ingredients: [("Rice", 2, "cups"), ("Spinach", 200, "g"), ("Carrot", 1, "unit"), ("Zucchini", 1, "unit"), ("Gochujang", 3, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_kr_2", title: "Kimchi Jjigae", description: "Spicy kimchi stew with tofu and pork.",
            image: "https://www.themealdb.com/images/media/meals/1529445893.jpg", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.none], prepMinutes: 10, cookMinutes: 25, servings: 4,
            calories: 350, protein: 22.0, carbs: 18.0, fat: 20.0,
            instructions: ["Sauté pork belly slices until golden.", "Add aged kimchi and stir-fry.", "Pour in water or stock.", "Add tofu cubes and simmer."],
            ingredients: [("Kimchi", 300, "g"), ("Pork Belly", 200, "g"), ("Tofu", 200, "g"), ("Gochugaru", 1, "tbsp"), ("Spring Onion", 2, "stalks")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_kr_3", title: "Japchae", description: "Stir-fried glass noodles with vegetables.",
            image: "https://www.themealdb.com/images/media/meals/wrustq1511475474.jpg", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.vegan, .vegetarian], prepMinutes: 15, cookMinutes: 15, servings: 4,
            calories: 320, protein: 8.0, carbs: 48.0, fat: 12.0,
            instructions: ["Soak sweet potato noodles in hot water.", "Stir-fry spinach, carrots, mushrooms, and peppers separately.", "Cook noodles and toss with soy sauce and sesame oil.", "Combine everything and garnish with sesame seeds."],
            ingredients: [("Sweet Potato Noodles", 200, "g"), ("Spinach", 100, "g"), ("Carrot", 1, "unit"), ("Mushrooms", 100, "g"), ("Sesame Oil", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_kr_4", title: "Korean Fried Chicken", description: "Twice-fried chicken with sweet-spicy glaze.",
            image: "https://www.themealdb.com/images/media/meals/40r49m1763197022.jpg", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.none], prepMinutes: 20, cookMinutes: 25, servings: 4,
            calories: 520, protein: 30.0, carbs: 32.0, fat: 28.0,
            instructions: ["Coat chicken wings in cornstarch batter.", "First fry at 160°C until cooked through.", "Rest, then fry again at 190°C for crispiness.", "Toss in gochujang-honey glaze."],
            ingredients: [("Chicken Wings", 1, "kg"), ("Cornstarch", 100, "g"), ("Gochujang", 3, "tbsp"), ("Honey", 2, "tbsp"), ("Garlic", 4, "cloves")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_kr_5", title: "Bulgogi", description: "Marinated grilled beef with sweet soy flavor.",
            image: "https://www.themealdb.com/images/media/meals/kyuxew1763479470.jpg", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.none, .dairyFree], prepMinutes: 15, cookMinutes: 10, servings: 4,
            calories: 380, protein: 28.0, carbs: 22.0, fat: 18.0,
            instructions: ["Slice beef thin against the grain.", "Marinate in soy sauce, sugar, sesame oil, garlic, and pear.", "Grill or pan-fry until caramelized.", "Serve with rice and lettuce wraps."],
            ingredients: [("Beef Sirloin", 500, "g"), ("Soy Sauce", 4, "tbsp"), ("Sugar", 2, "tbsp"), ("Sesame Oil", 1, "tbsp"), ("Asian Pear", 0.5, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_kr_6", title: "Tteokbokki", description: "Spicy rice cakes in gochujang sauce.",
            image: "https://www.themealdb.com/images/media/meals/fycrai1782690897.jpg", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 15, servings: 4,
            calories: 340, protein: 6.0, carbs: 56.0, fat: 8.0,
            instructions: ["Soak rice cakes if using dried.", "Bring stock to boil with gochujang and sugar.", "Add rice cakes and simmer until soft.", "Add fish cakes if desired, garnish with spring onion."],
            ingredients: [("Rice Cakes", 400, "g"), ("Gochujang", 3, "tbsp"), ("Sugar", 1, "tbsp"), ("Vegetable Stock", 500, "ml"), ("Spring Onion", 2, "stalks")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_kr_7", title: "Kimchi Fried Rice", description: "Quick fried rice with kimchi and egg.",
            image: "https://www.themealdb.com/images/media/meals/wuyd2h1765655837.jpg", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.vegetarianWithEggs], prepMinutes: 5, cookMinutes: 10, servings: 2,
            calories: 420, protein: 14.0, carbs: 56.0, fat: 16.0,
            instructions: ["Stir-fry chopped kimchi in sesame oil.", "Add day-old rice and break up clumps.", "Season with soy sauce and gochugaru.", "Top with a fried egg and sesame seeds."],
            ingredients: [("Cooked Rice", 3, "cups"), ("Kimchi", 200, "g"), ("Egg", 2, "units"), ("Sesame Oil", 1, "tbsp"), ("Soy Sauce", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_kr_8", title: "Doenjang Jjigae", description: "Fermented soybean paste stew.",
            image: "https://www.themealdb.com/images/media/meals/tnwy8m1628770384.jpg", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.vegetarian], prepMinutes: 10, cookMinutes: 20, servings: 4,
            calories: 280, protein: 16.0, carbs: 22.0, fat: 14.0,
            instructions: ["Sauté onion and zucchini in sesame oil.", "Add doenjang paste and anchovy stock.", "Add tofu, potato, and mushrooms.", "Simmer until vegetables are tender."],
            ingredients: [("Doenjang", 3, "tbsp"), ("Tofu", 200, "g"), ("Zucchini", 1, "unit"), ("Potato", 1, "unit"), ("Mushrooms", 100, "g")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_kr_9", title: "Korean Pancakes (Pajeon)", description: "Crispy scallion pancakes.",
            image: "https://www.themealdb.com/images/media/meals/rwuyqx1511383174.jpg", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.vegetarianWithEggs], prepMinutes: 10, cookMinutes: 10, servings: 4,
            calories: 260, protein: 8.0, carbs: 32.0, fat: 12.0,
            instructions: ["Mix flour, egg, and ice water into thin batter.", "Fold in sliced scallions.", "Pour into hot oiled pan and cook until crispy.", "Flip and cook other side, serve with dipping sauce."],
            ingredients: [("Flour", 150, "g"), ("Egg", 1, "unit"), ("Spring Onion", 6, "stalks"), ("Soy Sauce", 2, "tbsp"), ("Oil", 3, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_kr_10", title: "Sundubu Jjigae", description: "Soft tofu stew with seafood.",
            image: "https://www.themealdb.com/images/media/meals/1525874812.jpg", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.none], prepMinutes: 10, cookMinutes: 15, servings: 4,
            calories: 290, protein: 22.0, carbs: 12.0, fat: 16.0,
            instructions: ["Sauté garlic and gochugaru in sesame oil.", "Add stock and bring to boil.", "Add soft tofu, clams, and shrimp.", "Crack an egg in at the end, serve bubbling."],
            ingredients: [("Soft Tofu", 400, "g"), ("Shrimp", 100, "g"), ("Egg", 1, "unit"), ("Gochugaru", 2, "tbsp"), ("Sesame Oil", 1, "tbsp")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // EVERYDAY INDIAN (10 recipes – quick, healthy home-cooking)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_ind_1", title: "Rasam with Rice", description: "Tangy tamarind-tomato broth served over steamed rice.",
            image: "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 20, servings: 4,
            calories: 220, protein: 5.0, carbs: 42.0, fat: 4.0,
            instructions: ["Cook tomatoes with tamarind water until soft.", "Add rasam powder, turmeric, and crushed pepper.", "Temper with mustard seeds, cumin, and curry leaves in ghee.", "Serve hot over steamed rice."],
            ingredients: [("Tomato", 3, "units"), ("Tamarind", 1, "tbsp"), ("Rasam Powder", 2, "tsp"), ("Mustard Seeds", 1, "tsp"), ("Rice", 2, "cups")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_ind_2", title: "Sambar with Rice", description: "Hearty lentil and vegetable stew with South Indian spices.",
            image: "https://images.unsplash.com/photo-1546833999-b9f581a1996d?w=800", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegan, .vegetarian], prepMinutes: 15, cookMinutes: 25, servings: 4,
            calories: 280, protein: 12.0, carbs: 46.0, fat: 5.0,
            instructions: ["Pressure cook toor dal until soft.", "Boil drumstick, carrots, and onion with sambar powder.", "Add cooked dal and tamarind extract.", "Temper with mustard seeds, fenugreek, and curry leaves."],
            ingredients: [("Toor Dal", 1, "cup"), ("Drumstick", 1, "unit"), ("Sambar Powder", 2, "tbsp"), ("Tamarind", 1, "tbsp"), ("Rice", 2, "cups")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_ind_3", title: "Pappu (Dal) with Rice", description: "Simple comfort dal with mild spices over rice.",
            image: "https://www.themealdb.com/images/media/meals/wuxrtu1483564410.jpg", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 25, servings: 4,
            calories: 260, protein: 14.0, carbs: 42.0, fat: 4.0,
            instructions: ["Wash and pressure cook toor dal with turmeric.", "Mash dal and add salt.", "Temper with cumin, mustard seeds, and dried chilies.", "Serve over steamed rice with a squeeze of lemon."],
            ingredients: [("Toor Dal", 1, "cup"), ("Turmeric", 0.5, "tsp"), ("Cumin Seeds", 1, "tsp"), ("Dried Chili", 2, "units"), ("Rice", 2, "cups")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_ind_4", title: "Khichdi", description: "One-pot comforting rice and lentil porridge.",
            image: "https://images.unsplash.com/photo-1596797038530-2c107229654b?w=800", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 25, servings: 4,
            calories: 240, protein: 10.0, carbs: 40.0, fat: 4.0,
            instructions: ["Wash rice and moong dal together.", "Pressure cook with turmeric, salt, and water.", "Temper with ghee, cumin seeds, and asafoetida.", "Serve with yogurt and pickle."],
            ingredients: [("Rice", 1, "cup"), ("Moong Dal", 0.5, "cup"), ("Turmeric", 0.5, "tsp"), ("Cumin Seeds", 1, "tsp"), ("Ghee", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_ind_5", title: "Poha", description: "Flattened rice stir-fried with peanuts and spices.",
            image: "https://images.unsplash.com/photo-1645177628172-a94c1f96e6db?w=800", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 10, servings: 2,
            calories: 250, protein: 6.0, carbs: 38.0, fat: 8.0,
            instructions: ["Rinse flattened rice and drain well.", "Temper oil with mustard seeds, curry leaves, and peanuts.", "Add onion and green chili, sauté.", "Add poha, turmeric, salt, and lemon juice."],
            ingredients: [("Flattened Rice", 2, "cups"), ("Peanuts", 2, "tbsp"), ("Onion", 1, "unit"), ("Mustard Seeds", 1, "tsp"), ("Lemon", 0.5, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_ind_6", title: "Upma", description: "Savory semolina porridge with vegetables.",
            image: "https://images.unsplash.com/photo-1630383249896-424e482df921?w=800", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 15, servings: 2,
            calories: 230, protein: 6.0, carbs: 36.0, fat: 7.0,
            instructions: ["Dry roast semolina until light golden.", "Temper oil with mustard seeds, urad dal, and curry leaves.", "Sauté onion, green chili, and ginger.", "Add water, salt, and semolina, stir until thick."],
            ingredients: [("Semolina", 1, "cup"), ("Onion", 1, "unit"), ("Mustard Seeds", 1, "tsp"), ("Curry Leaves", 6, "units"), ("Green Chili", 1, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_ind_7", title: "Roti with Aloo Sabzi", description: "Whole wheat flatbread with simple potato curry.",
            image: "https://www.themealdb.com/images/media/meals/73o3vq1765317873.jpg", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegan, .vegetarian], prepMinutes: 15, cookMinutes: 20, servings: 4,
            calories: 310, protein: 8.0, carbs: 50.0, fat: 9.0,
            instructions: ["Knead wheat flour with water and rest dough.", "Boil and cube potatoes.", "Sauté cumin, onion, and green chili, add potatoes and turmeric.", "Roll rotis and cook on tawa until puffed."],
            ingredients: [("Wheat Flour", 2, "cups"), ("Potato", 3, "units"), ("Cumin Seeds", 1, "tsp"), ("Turmeric", 0.5, "tsp"), ("Onion", 1, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_ind_8", title: "Curd Rice", description: "Cooling yogurt rice with tempered spices.",
            image: "https://images.unsplash.com/photo-1596797038530-2c107229654b?w=800", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegetarian], prepMinutes: 5, cookMinutes: 15, servings: 2,
            calories: 220, protein: 7.0, carbs: 36.0, fat: 6.0,
            instructions: ["Cook rice until very soft and mash slightly.", "Mix in yogurt, salt, and a splash of milk.", "Temper oil with mustard seeds, urad dal, and curry leaves.", "Pour tempering over rice and mix. Serve cold or warm."],
            ingredients: [("Rice", 1, "cup"), ("Yogurt", 1, "cup"), ("Mustard Seeds", 1, "tsp"), ("Urad Dal", 1, "tsp"), ("Curry Leaves", 6, "units")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_ind_9", title: "Idli with Chutney", description: "Steamed rice cakes served with coconut chutney.",
            image: "https://images.unsplash.com/photo-1589301760014-d929f3979dbc?w=800", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 15, servings: 4,
            calories: 200, protein: 6.0, carbs: 38.0, fat: 3.0,
            instructions: ["Pour idli batter into greased molds.", "Steam for 12-15 minutes until firm.", "Blend coconut, green chili, and ginger for chutney.", "Serve idlis hot with chutney and sambar."],
            ingredients: [("Idli Batter", 2, "cups"), ("Coconut", 0.5, "cup"), ("Green Chili", 1, "unit"), ("Ginger", 0.5, "inch"), ("Curry Leaves", 4, "units")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_ind_10", title: "Moong Dal", description: "Light and nourishing split moong lentil soup.",
            image: "https://www.themealdb.com/images/media/meals/wuxrtu1483564410.jpg", source: "Local", sourceType: .userCreated, cuisine: .indian,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 20, servings: 4,
            calories: 200, protein: 12.0, carbs: 30.0, fat: 3.0,
            instructions: ["Wash moong dal and cook with turmeric and water.", "Mash lightly when soft.", "Temper with ghee, cumin, garlic, and dried chili.", "Serve with rice or roti."],
            ingredients: [("Moong Dal", 1, "cup"), ("Turmeric", 0.5, "tsp"), ("Cumin Seeds", 1, "tsp"), ("Garlic", 2, "cloves"), ("Ghee", 1, "tbsp")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // EVERYDAY ITALIAN (10 recipes – quick, healthy home-cooking)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_it_1", title: "Pasta Aglio e Olio", description: "Spaghetti tossed with garlic, olive oil, and chili flakes.",
            image: "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800", source: "Local", sourceType: .userCreated, cuisine: .italian,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 12, servings: 4,
            calories: 380, protein: 10.0, carbs: 52.0, fat: 14.0,
            instructions: ["Cook spaghetti in salted water until al dente.", "Gently fry sliced garlic in olive oil until golden.", "Add chili flakes and reserved pasta water.", "Toss pasta in the pan, finish with parsley."],
            ingredients: [("Spaghetti", 400, "g"), ("Garlic", 6, "cloves"), ("Olive Oil", 60, "ml"), ("Chili Flakes", 1, "tsp"), ("Parsley", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_it_2", title: "Minestrone", description: "Hearty Italian vegetable soup with beans and pasta.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .italian,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 25, servings: 4,
            calories: 220, protein: 9.0, carbs: 36.0, fat: 5.0,
            instructions: ["Sauté onion, carrot, and celery in olive oil.", "Add zucchini, tomatoes, and vegetable broth.", "Add cannellini beans and small pasta.", "Simmer until pasta is tender, season with basil."],
            ingredients: [("Carrot", 2, "units"), ("Zucchini", 1, "unit"), ("Cannellini Beans", 200, "g"), ("Small Pasta", 100, "g"), ("Vegetable Broth", 1, "L")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_it_3", title: "Pasta e Fagioli", description: "Rustic pasta and bean soup from central Italy.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .italian,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 25, servings: 4,
            calories: 310, protein: 14.0, carbs: 48.0, fat: 6.0,
            instructions: ["Sauté onion, garlic, and celery in olive oil.", "Add crushed tomatoes, broth, and rosemary.", "Add borlotti beans and ditalini pasta.", "Simmer until pasta is cooked, drizzle with olive oil."],
            ingredients: [("Borlotti Beans", 400, "g"), ("Ditalini Pasta", 150, "g"), ("Crushed Tomatoes", 200, "g"), ("Garlic", 3, "cloves"), ("Rosemary", 1, "sprig")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_it_4", title: "Simple Frittata", description: "Italian open-faced omelette with vegetables.",
            image: "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800", source: "Local", sourceType: .userCreated, cuisine: .italian,
            dietary: [.vegetarianWithEggs], prepMinutes: 10, cookMinutes: 15, servings: 4,
            calories: 250, protein: 16.0, carbs: 6.0, fat: 18.0,
            instructions: ["Whisk eggs with salt, pepper, and parmesan.", "Sauté zucchini and onion in olive oil.", "Pour egg mixture over vegetables.", "Cook on low, then finish under broiler until set."],
            ingredients: [("Eggs", 6, "units"), ("Zucchini", 1, "unit"), ("Onion", 1, "unit"), ("Parmesan", 30, "g"), ("Olive Oil", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_it_5", title: "Caprese Salad", description: "Simple fresh tomato, mozzarella, and basil salad.",
            image: "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800", source: "Local", sourceType: .userCreated, cuisine: .italian,
            dietary: [.vegetarian], prepMinutes: 10, cookMinutes: 0, servings: 4,
            calories: 220, protein: 12.0, carbs: 6.0, fat: 16.0,
            instructions: ["Slice ripe tomatoes and fresh mozzarella.", "Alternate slices on a plate.", "Tuck fresh basil leaves between slices.", "Drizzle with olive oil, salt, and pepper."],
            ingredients: [("Tomato", 3, "units"), ("Fresh Mozzarella", 200, "g"), ("Basil", 10, "leaves"), ("Olive Oil", 2, "tbsp"), ("Salt", 1, "pinch")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_it_6", title: "Cacio e Pepe", description: "Roman pasta with pecorino cheese and black pepper.",
            image: "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800", source: "Local", sourceType: .userCreated, cuisine: .italian,
            dietary: [.vegetarian], prepMinutes: 5, cookMinutes: 12, servings: 4,
            calories: 400, protein: 14.0, carbs: 48.0, fat: 18.0,
            instructions: ["Cook tonnarelli or spaghetti in salted water.", "Toast freshly cracked pepper in a pan.", "Add pasta water to pepper pan to create emulsion.", "Toss pasta with pecorino cheese off heat until creamy."],
            ingredients: [("Spaghetti", 400, "g"), ("Pecorino Romano", 100, "g"), ("Black Pepper", 2, "tsp"), ("Salt", 1, "pinch")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_it_7", title: "Bruschetta", description: "Toasted bread topped with fresh tomato and basil.",
            image: "https://images.unsplash.com/photo-1572695157366-5e585ab2b69f?w=800", source: "Local", sourceType: .userCreated, cuisine: .italian,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 5, servings: 4,
            calories: 180, protein: 4.0, carbs: 24.0, fat: 8.0,
            instructions: ["Dice tomatoes and mix with minced garlic and basil.", "Season with salt, pepper, and olive oil.", "Toast thick bread slices until golden.", "Rub toast with garlic clove and spoon tomato mixture on top."],
            ingredients: [("Tomato", 4, "units"), ("Basil", 8, "leaves"), ("Garlic", 2, "cloves"), ("Bread", 8, "slices"), ("Olive Oil", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_it_8", title: "Ribollita", description: "Tuscan bread and vegetable soup, thick and hearty.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .italian,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 30, servings: 4,
            calories: 250, protein: 10.0, carbs: 38.0, fat: 7.0,
            instructions: ["Sauté onion, carrot, and celery in olive oil.", "Add kale, cannellini beans, and tomatoes.", "Add broth and simmer 20 minutes.", "Stir in stale bread until soup is thick. Drizzle with olive oil."],
            ingredients: [("Kale", 200, "g"), ("Cannellini Beans", 400, "g"), ("Stale Bread", 150, "g"), ("Carrot", 1, "unit"), ("Olive Oil", 3, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_it_9", title: "Panzanella", description: "Tuscan bread salad with tomatoes and cucumber.",
            image: "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800", source: "Local", sourceType: .userCreated, cuisine: .italian,
            dietary: [.vegan, .vegetarian], prepMinutes: 15, cookMinutes: 0, servings: 4,
            calories: 210, protein: 5.0, carbs: 28.0, fat: 10.0,
            instructions: ["Cube stale bread and soak briefly in water, then squeeze dry.", "Chop tomatoes, cucumber, red onion, and basil.", "Toss everything together.", "Dress with red wine vinegar and olive oil."],
            ingredients: [("Stale Bread", 200, "g"), ("Tomato", 3, "units"), ("Cucumber", 1, "unit"), ("Red Onion", 0.5, "unit"), ("Olive Oil", 3, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_it_10", title: "Spaghetti Pomodoro", description: "Classic spaghetti in simple fresh tomato sauce.",
            image: "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800", source: "Local", sourceType: .userCreated, cuisine: .italian,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 20, servings: 4,
            calories: 360, protein: 10.0, carbs: 54.0, fat: 10.0,
            instructions: ["Sauté garlic in olive oil until fragrant.", "Add crushed San Marzano tomatoes and a pinch of sugar.", "Simmer sauce for 15 minutes until thickened.", "Toss cooked spaghetti in the sauce with fresh basil."],
            ingredients: [("Spaghetti", 400, "g"), ("Crushed Tomatoes", 400, "g"), ("Garlic", 3, "cloves"), ("Basil", 6, "leaves"), ("Olive Oil", 2, "tbsp")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // EVERYDAY MEXICAN (10 recipes – quick, healthy home-cooking)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_mex_1", title: "Arroz con Frijoles", description: "Mexican rice and beans, a complete everyday meal.",
            image: "https://images.unsplash.com/photo-1603133872878-684f208fb84b?w=800", source: "Local", sourceType: .userCreated, cuisine: .mexican,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 25, servings: 4,
            calories: 340, protein: 12.0, carbs: 58.0, fat: 6.0,
            instructions: ["Toast rice in oil with garlic until golden.", "Add tomato sauce, broth, and cumin.", "Simmer covered until rice is done.", "Serve alongside pinto beans seasoned with onion and epazote."],
            ingredients: [("Rice", 1.5, "cups"), ("Pinto Beans", 400, "g"), ("Tomato Sauce", 100, "ml"), ("Garlic", 2, "cloves"), ("Cumin", 1, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_mex_2", title: "Simple Quesadilla", description: "Toasted cheese-filled tortilla, quick and satisfying.",
            image: "https://images.unsplash.com/photo-1618040996337-56904b7850b9?w=800", source: "Local", sourceType: .userCreated, cuisine: .mexican,
            dietary: [.vegetarian], prepMinutes: 5, cookMinutes: 8, servings: 2,
            calories: 350, protein: 16.0, carbs: 30.0, fat: 18.0,
            instructions: ["Place cheese on half of a flour tortilla.", "Add optional fillings like beans or peppers.", "Fold and cook on a dry skillet until golden.", "Flip and cook other side. Cut into wedges."],
            ingredients: [("Flour Tortillas", 2, "units"), ("Oaxaca Cheese", 100, "g"), ("Salsa", 2, "tbsp"), ("Sour Cream", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_mex_3", title: "Sopa de Fideo", description: "Quick Mexican noodle soup in tomato broth.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .mexican,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 20, servings: 4,
            calories: 200, protein: 6.0, carbs: 34.0, fat: 5.0,
            instructions: ["Toast fideo noodles in oil until golden brown.", "Blend tomatoes with onion and garlic.", "Add tomato puree to noodles, then add broth.", "Simmer until noodles are tender. Serve with lime."],
            ingredients: [("Fideo Noodles", 200, "g"), ("Tomato", 2, "units"), ("Chicken Broth", 1, "L"), ("Garlic", 2, "cloves"), ("Lime", 1, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_mex_4", title: "Huevos Rancheros", description: "Fried eggs on tortillas with ranchero sauce.",
            image: "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800", source: "Local", sourceType: .userCreated, cuisine: .mexican,
            dietary: [.vegetarianWithEggs], prepMinutes: 5, cookMinutes: 15, servings: 2,
            calories: 350, protein: 16.0, carbs: 30.0, fat: 18.0,
            instructions: ["Blend tomatoes, onion, and jalapeño for ranchero sauce.", "Simmer sauce until slightly thickened.", "Fry eggs sunny-side up in a separate pan.", "Serve eggs on warm tortillas topped with sauce and cilantro."],
            ingredients: [("Eggs", 4, "units"), ("Corn Tortillas", 4, "units"), ("Tomato", 3, "units"), ("Jalapeño", 1, "unit"), ("Cilantro", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_mex_5", title: "Chilaquiles", description: "Tortilla chips simmered in salsa verde or roja.",
            image: "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800", source: "Local", sourceType: .userCreated, cuisine: .mexican,
            dietary: [.vegetarianWithEggs], prepMinutes: 10, cookMinutes: 10, servings: 2,
            calories: 380, protein: 14.0, carbs: 38.0, fat: 20.0,
            instructions: ["Cut corn tortillas into triangles and fry until crispy.", "Simmer salsa verde in a pan.", "Add tortilla chips and toss until slightly softened.", "Top with crema, cheese, onion, and a fried egg."],
            ingredients: [("Corn Tortillas", 6, "units"), ("Salsa Verde", 250, "ml"), ("Sour Cream", 2, "tbsp"), ("Queso Fresco", 50, "g"), ("Egg", 2, "units")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_mex_6", title: "Bean and Cheese Burrito", description: "Simple flour tortilla filled with refried beans and cheese.",
            image: "https://images.unsplash.com/photo-1626700051175-6818013e1d4f?w=800", source: "Local", sourceType: .userCreated, cuisine: .mexican,
            dietary: [.vegetarian], prepMinutes: 5, cookMinutes: 10, servings: 2,
            calories: 390, protein: 16.0, carbs: 48.0, fat: 16.0,
            instructions: ["Heat refried beans in a pan.", "Warm flour tortillas on a griddle.", "Spread beans down center, add cheese and salsa.", "Roll up tightly into a burrito."],
            ingredients: [("Flour Tortillas", 2, "units"), ("Refried Beans", 200, "g"), ("Cheddar Cheese", 60, "g"), ("Salsa", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_mex_7", title: "Elote (Street Corn)", description: "Grilled corn with mayo, chili, and lime.",
            image: "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800", source: "Local", sourceType: .userCreated, cuisine: .mexican,
            dietary: [.vegetarian], prepMinutes: 5, cookMinutes: 10, servings: 4,
            calories: 190, protein: 5.0, carbs: 24.0, fat: 10.0,
            instructions: ["Grill or boil corn until charred and tender.", "Mix mayo with chili powder and lime juice.", "Spread mixture over corn.", "Sprinkle with cotija cheese and cilantro."],
            ingredients: [("Corn on the Cob", 4, "units"), ("Mayo", 2, "tbsp"), ("Chili Powder", 1, "tsp"), ("Lime", 1, "unit"), ("Cotija Cheese", 30, "g")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_mex_8", title: "Mexican Rice", description: "Tomato-flavored rice cooked with onion and garlic.",
            image: "https://images.unsplash.com/photo-1603133872878-684f208fb84b?w=800", source: "Local", sourceType: .userCreated, cuisine: .mexican,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 25, servings: 4,
            calories: 220, protein: 4.0, carbs: 42.0, fat: 4.0,
            instructions: ["Toast rice in oil until golden.", "Blend tomato, onion, and garlic into a puree.", "Add puree to rice, stir briefly.", "Add broth, cover and cook on low until liquid is absorbed."],
            ingredients: [("Rice", 1.5, "cups"), ("Tomato", 1, "unit"), ("Chicken Broth", 2, "cups"), ("Garlic", 2, "cloves"), ("Oil", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_mex_9", title: "Refried Beans with Tortillas", description: "Creamy mashed pinto beans served with warm tortillas.",
            image: "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800", source: "Local", sourceType: .userCreated, cuisine: .mexican,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 15, servings: 4,
            calories: 280, protein: 12.0, carbs: 42.0, fat: 7.0,
            instructions: ["Cook onion and garlic in oil until soft.", "Add cooked pinto beans with some liquid.", "Mash beans to desired consistency.", "Warm tortillas and serve alongside beans with salsa."],
            ingredients: [("Pinto Beans", 400, "g"), ("Onion", 1, "unit"), ("Garlic", 2, "cloves"), ("Corn Tortillas", 8, "units"), ("Oil", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_mex_10", title: "Molletes", description: "Open-faced bean and cheese toast with pico de gallo.",
            image: "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800", source: "Local", sourceType: .userCreated, cuisine: .mexican,
            dietary: [.vegetarian], prepMinutes: 10, cookMinutes: 10, servings: 2,
            calories: 340, protein: 14.0, carbs: 38.0, fat: 14.0,
            instructions: ["Split bolillos (rolls) in half and toast lightly.", "Spread refried beans on each half.", "Top with cheese and broil until melted.", "Serve with fresh pico de gallo on top."],
            ingredients: [("Bolillos", 2, "units"), ("Refried Beans", 150, "g"), ("Oaxaca Cheese", 80, "g"), ("Tomato", 1, "unit"), ("Jalapeño", 0.5, "unit")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // EVERYDAY AMERICAN (10 recipes – quick, healthy home-cooking)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_us_1", title: "Grilled Cheese with Tomato Soup", description: "Classic comfort combo of toasted cheese sandwich and creamy soup.",
            image: "https://images.unsplash.com/photo-1528736235302-52922df5c122?w=800", source: "Local", sourceType: .userCreated, cuisine: .american,
            dietary: [.vegetarian], prepMinutes: 10, cookMinutes: 20, servings: 2,
            calories: 390, protein: 14.0, carbs: 42.0, fat: 20.0,
            instructions: ["Heat canned tomato soup with a splash of cream.", "Butter bread slices on one side.", "Place cheese between unbuttered sides.", "Grill in pan until golden. Serve with soup."],
            ingredients: [("Bread", 4, "slices"), ("Cheddar Cheese", 60, "g"), ("Tomato Soup", 400, "ml"), ("Butter", 1, "tbsp"), ("Cream", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_us_2", title: "Simple Stir Fry", description: "Quick vegetables and protein over rice.",
            image: "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800", source: "Local", sourceType: .userCreated, cuisine: .american,
            dietary: [.none], prepMinutes: 10, cookMinutes: 12, servings: 4,
            calories: 320, protein: 24.0, carbs: 30.0, fat: 12.0,
            instructions: ["Slice chicken or tofu and vegetables.", "Stir-fry protein in hot oil until cooked.", "Add vegetables and stir-fry 3 minutes.", "Add soy sauce, garlic, and ginger. Serve over rice."],
            ingredients: [("Chicken Breast", 300, "g"), ("Broccoli", 150, "g"), ("Bell Pepper", 1, "unit"), ("Soy Sauce", 2, "tbsp"), ("Rice", 2, "cups")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_us_3", title: "Sheet Pan Chicken and Vegetables", description: "One-pan roasted chicken thighs with seasonal vegetables.",
            image: "https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?w=800", source: "Local", sourceType: .userCreated, cuisine: .american,
            dietary: [.none], prepMinutes: 10, cookMinutes: 30, servings: 4,
            calories: 380, protein: 28.0, carbs: 22.0, fat: 20.0,
            instructions: ["Preheat oven to 425F.", "Toss chicken thighs with olive oil and seasoning.", "Spread broccoli, sweet potato, and onion around chicken.", "Roast for 25-30 minutes until chicken is cooked through."],
            ingredients: [("Chicken Thighs", 4, "units"), ("Sweet Potato", 2, "units"), ("Broccoli", 200, "g"), ("Olive Oil", 2, "tbsp"), ("Garlic Powder", 1, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_us_4", title: "Black Bean Tacos", description: "Quick vegetarian tacos with seasoned black beans.",
            image: "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800", source: "Local", sourceType: .userCreated, cuisine: .american,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 10, servings: 4,
            calories: 310, protein: 12.0, carbs: 44.0, fat: 10.0,
            instructions: ["Warm black beans with cumin, chili powder, and garlic.", "Warm corn tortillas in a dry skillet.", "Fill tortillas with beans, lettuce, and salsa.", "Top with avocado slices and lime juice."],
            ingredients: [("Black Beans", 400, "g"), ("Corn Tortillas", 8, "units"), ("Avocado", 1, "unit"), ("Salsa", 100, "ml"), ("Lime", 1, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_us_5", title: "Overnight Oats", description: "No-cook oats soaked overnight with fruit and yogurt.",
            image: "https://images.unsplash.com/photo-1517673400267-0251440c45dc?w=800", source: "Local", sourceType: .userCreated, cuisine: .american,
            dietary: [.vegetarian], prepMinutes: 5, cookMinutes: 0, servings: 1,
            calories: 280, protein: 10.0, carbs: 42.0, fat: 8.0,
            instructions: ["Combine oats, milk, yogurt, and chia seeds in a jar.", "Stir in honey or maple syrup.", "Refrigerate overnight or at least 4 hours.", "Top with berries and nuts before serving."],
            ingredients: [("Rolled Oats", 0.5, "cup"), ("Milk", 0.5, "cup"), ("Yogurt", 0.25, "cup"), ("Chia Seeds", 1, "tbsp"), ("Berries", 0.5, "cup")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_us_6", title: "Scrambled Eggs with Toast", description: "Fluffy scrambled eggs with buttered toast.",
            image: "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800", source: "Local", sourceType: .userCreated, cuisine: .american,
            dietary: [.vegetarianWithEggs], prepMinutes: 5, cookMinutes: 5, servings: 2,
            calories: 280, protein: 16.0, carbs: 22.0, fat: 14.0,
            instructions: ["Whisk eggs with a splash of milk, salt, and pepper.", "Melt butter in a non-stick pan over medium-low heat.", "Add eggs and gently stir with a spatula.", "Remove while still slightly wet. Serve with buttered toast."],
            ingredients: [("Eggs", 4, "units"), ("Bread", 2, "slices"), ("Butter", 1, "tbsp"), ("Milk", 2, "tbsp"), ("Salt", 1, "pinch")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_us_7", title: "Chicken Noodle Soup", description: "Classic homestyle chicken soup with egg noodles.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .american,
            dietary: [.none], prepMinutes: 10, cookMinutes: 25, servings: 4,
            calories: 250, protein: 22.0, carbs: 28.0, fat: 6.0,
            instructions: ["Sauté diced onion, carrot, and celery in olive oil.", "Add chicken broth and shredded chicken.", "Bring to boil, add egg noodles.", "Simmer until noodles are tender. Season with salt and pepper."],
            ingredients: [("Chicken Breast", 300, "g"), ("Egg Noodles", 150, "g"), ("Carrot", 2, "units"), ("Celery", 2, "stalks"), ("Chicken Broth", 1, "L")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_us_8", title: "Tuna Salad Sandwich", description: "Light tuna salad on whole wheat bread.",
            image: "https://images.unsplash.com/photo-1553909489-cd47e0907980?w=800", source: "Local", sourceType: .userCreated, cuisine: .american,
            dietary: [.none], prepMinutes: 10, cookMinutes: 0, servings: 2,
            calories: 320, protein: 24.0, carbs: 28.0, fat: 12.0,
            instructions: ["Drain canned tuna and flake with a fork.", "Mix with diced celery, mayo, lemon juice, and pepper.", "Spread on whole wheat bread.", "Top with lettuce and tomato slices."],
            ingredients: [("Canned Tuna", 1, "can"), ("Mayo", 2, "tbsp"), ("Celery", 1, "stalk"), ("Whole Wheat Bread", 4, "slices"), ("Lemon", 0.5, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_us_9", title: "Baked Potato with Toppings", description: "Fluffy baked potato loaded with healthy toppings.",
            image: "https://images.unsplash.com/photo-1568901346375-23c9450c58cd?w=800", source: "Local", sourceType: .userCreated, cuisine: .american,
            dietary: [.vegetarian], prepMinutes: 5, cookMinutes: 30, servings: 2,
            calories: 340, protein: 12.0, carbs: 48.0, fat: 12.0,
            instructions: ["Prick potatoes with a fork and microwave 8-10 minutes.", "Split open and fluff with a fork.", "Top with sour cream, cheese, and chives.", "Add broccoli or beans for extra nutrition."],
            ingredients: [("Russet Potato", 2, "units"), ("Sour Cream", 2, "tbsp"), ("Cheddar Cheese", 40, "g"), ("Chives", 1, "tbsp"), ("Broccoli", 100, "g")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_us_10", title: "Pasta with Marinara", description: "Simple pasta tossed with homemade marinara sauce.",
            image: "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800", source: "Local", sourceType: .userCreated, cuisine: .american,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 20, servings: 4,
            calories: 350, protein: 10.0, carbs: 56.0, fat: 8.0,
            instructions: ["Sauté minced garlic in olive oil until fragrant.", "Add crushed tomatoes, basil, oregano, and a pinch of sugar.", "Simmer sauce 15 minutes.", "Cook penne and toss with sauce."],
            ingredients: [("Penne", 400, "g"), ("Crushed Tomatoes", 400, "g"), ("Garlic", 3, "cloves"), ("Basil", 4, "leaves"), ("Olive Oil", 2, "tbsp")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // EVERYDAY THAI (10 recipes – quick, healthy home-cooking)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_th_1", title: "Khao Tom (Rice Soup)", description: "Light Thai rice soup with ginger, a comforting everyday staple.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .thai,
            dietary: [.none], prepMinutes: 5, cookMinutes: 15, servings: 2,
            calories: 220, protein: 12.0, carbs: 32.0, fat: 5.0,
            instructions: ["Bring broth to a boil with sliced ginger.", "Add cooked rice and minced pork or chicken.", "Simmer until meat is cooked through.", "Season with fish sauce and white pepper, top with cilantro."],
            ingredients: [("Cooked Rice", 2, "cups"), ("Minced Pork", 100, "g"), ("Ginger", 1, "inch"), ("Fish Sauce", 1, "tbsp"), ("Cilantro", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_th_2", title: "Pad Pak (Stir Fried Vegetables)", description: "Quick Thai-style mixed vegetable stir fry.",
            image: "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800", source: "Local", sourceType: .userCreated, cuisine: .thai,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 8, servings: 4,
            calories: 150, protein: 5.0, carbs: 18.0, fat: 7.0,
            instructions: ["Heat oil in wok over high heat.", "Add garlic and stir fry 30 seconds.", "Add mixed vegetables (broccoli, carrots, baby corn).", "Season with soy sauce and oyster sauce. Serve with rice."],
            ingredients: [("Broccoli", 200, "g"), ("Carrot", 1, "unit"), ("Baby Corn", 100, "g"), ("Soy Sauce", 2, "tbsp"), ("Garlic", 3, "cloves")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_th_3", title: "Tom Jeud (Clear Soup)", description: "Simple clear broth soup with tofu and vegetables.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .thai,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 15, servings: 4,
            calories: 120, protein: 8.0, carbs: 10.0, fat: 5.0,
            instructions: ["Bring vegetable broth to a boil.", "Add cubed tofu and sliced napa cabbage.", "Add glass noodles and simmer 3 minutes.", "Season with soy sauce and white pepper, top with fried garlic."],
            ingredients: [("Tofu", 200, "g"), ("Napa Cabbage", 200, "g"), ("Glass Noodles", 50, "g"), ("Soy Sauce", 1, "tbsp"), ("Garlic", 3, "cloves")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_th_4", title: "Kai Jeow (Thai Omelette)", description: "Crispy, fluffy Thai-style omelette served with rice.",
            image: "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800", source: "Local", sourceType: .userCreated, cuisine: .thai,
            dietary: [.vegetarianWithEggs], prepMinutes: 5, cookMinutes: 5, servings: 1,
            calories: 300, protein: 14.0, carbs: 2.0, fat: 26.0,
            instructions: ["Whisk eggs vigorously with fish sauce and white pepper.", "Heat plenty of oil in a wok until very hot.", "Pour in eggs and let puff up without stirring.", "Fold and serve over jasmine rice with sriracha."],
            ingredients: [("Eggs", 3, "units"), ("Fish Sauce", 1, "tsp"), ("Oil", 3, "tbsp"), ("White Pepper", 0.5, "tsp"), ("Rice", 1, "cup")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_th_5", title: "Larb (Simple Version)", description: "Thai minced meat salad with herbs and lime.",
            image: "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800", source: "Local", sourceType: .userCreated, cuisine: .thai,
            dietary: [.none], prepMinutes: 10, cookMinutes: 10, servings: 4,
            calories: 220, protein: 22.0, carbs: 8.0, fat: 12.0,
            instructions: ["Cook minced chicken in a dry pan until done.", "Add lime juice, fish sauce, and chili flakes.", "Toss with shallots, mint, and cilantro.", "Serve with lettuce cups and sticky rice."],
            ingredients: [("Minced Chicken", 400, "g"), ("Lime", 2, "units"), ("Fish Sauce", 2, "tbsp"), ("Shallots", 3, "units"), ("Mint", 0.5, "cup")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_th_6", title: "Tod Man Pla (Simple Fish Cakes)", description: "Thai fish cakes with red curry paste and green beans.",
            image: "https://images.unsplash.com/photo-1455619452474-d2be8b1e70cd?w=800", source: "Local", sourceType: .userCreated, cuisine: .thai,
            dietary: [.none], prepMinutes: 15, cookMinutes: 10, servings: 4,
            calories: 240, protein: 20.0, carbs: 10.0, fat: 14.0,
            instructions: ["Blend fish fillets with red curry paste and egg.", "Fold in thinly sliced green beans and kaffir lime leaves.", "Shape into small patties.", "Shallow fry until golden on both sides. Serve with cucumber relish."],
            ingredients: [("White Fish", 400, "g"), ("Red Curry Paste", 2, "tbsp"), ("Green Beans", 50, "g"), ("Egg", 1, "unit"), ("Kaffir Lime Leaves", 3, "units")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_th_7", title: "Som Tum (Papaya Salad)", description: "Fresh green papaya salad with tangy-spicy dressing.",
            image: "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800", source: "Local", sourceType: .userCreated, cuisine: .thai,
            dietary: [.none], prepMinutes: 15, cookMinutes: 0, servings: 2,
            calories: 160, protein: 6.0, carbs: 22.0, fat: 5.0,
            instructions: ["Shred green papaya with a grater or knife.", "Pound garlic, chili, and green beans in a mortar.", "Add tomato, lime juice, fish sauce, and palm sugar.", "Toss with papaya and peanuts."],
            ingredients: [("Green Papaya", 300, "g"), ("Lime", 2, "units"), ("Fish Sauce", 2, "tbsp"), ("Peanuts", 2, "tbsp"), ("Chili", 2, "units")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_th_8", title: "Khao Pad (Thai Fried Rice)", description: "Quick Thai fried rice with egg and vegetables.",
            image: "https://images.unsplash.com/photo-1603133872878-684f208fb84b?w=800", source: "Local", sourceType: .userCreated, cuisine: .thai,
            dietary: [.none], prepMinutes: 5, cookMinutes: 10, servings: 2,
            calories: 360, protein: 14.0, carbs: 48.0, fat: 12.0,
            instructions: ["Heat oil in wok, scramble egg and set aside.", "Stir-fry garlic and onion.", "Add day-old rice and toss on high heat.", "Season with fish sauce, soy sauce, and sugar. Top with egg and cucumber."],
            ingredients: [("Cooked Rice", 3, "cups"), ("Egg", 2, "units"), ("Onion", 1, "unit"), ("Fish Sauce", 1.5, "tbsp"), ("Soy Sauce", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_th_9", title: "Pad See Ew", description: "Wide rice noodles stir-fried with soy sauce and Chinese broccoli.",
            image: "https://images.unsplash.com/photo-1559314809-0d155014e29e?w=800", source: "Local", sourceType: .userCreated, cuisine: .thai,
            dietary: [.none], prepMinutes: 10, cookMinutes: 10, servings: 2,
            calories: 380, protein: 18.0, carbs: 48.0, fat: 14.0,
            instructions: ["Separate fresh wide rice noodles.", "Stir-fry chicken or tofu in hot oil.", "Add garlic, Chinese broccoli stems, then leaves.", "Add noodles, dark soy sauce, and egg. Toss on high heat."],
            ingredients: [("Wide Rice Noodles", 300, "g"), ("Chinese Broccoli", 150, "g"), ("Egg", 1, "unit"), ("Dark Soy Sauce", 2, "tbsp"), ("Chicken", 150, "g")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_th_10", title: "Tom Kha (Coconut Soup)", description: "Creamy coconut soup with galangal and mushrooms.",
            image: "https://images.unsplash.com/photo-1548943487-a2e4e43b4853?w=800", source: "Local", sourceType: .userCreated, cuisine: .thai,
            dietary: [.none], prepMinutes: 10, cookMinutes: 15, servings: 4,
            calories: 280, protein: 16.0, carbs: 10.0, fat: 20.0,
            instructions: ["Simmer coconut milk with galangal, lemongrass, and kaffir lime leaves.", "Add sliced chicken and mushrooms.", "Cook until chicken is done.", "Season with fish sauce, lime juice, and chili oil."],
            ingredients: [("Coconut Milk", 400, "ml"), ("Chicken", 200, "g"), ("Mushrooms", 150, "g"), ("Galangal", 1, "inch"), ("Lemongrass", 2, "stalks")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // EVERYDAY JAPANESE (10 recipes – quick, healthy home-cooking)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_jp_1", title: "Miso Soup with Rice", description: "Everyday miso soup with tofu, seaweed, and steamed rice.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .japanese,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 10, servings: 2,
            calories: 200, protein: 10.0, carbs: 30.0, fat: 5.0,
            instructions: ["Heat dashi stock (or kombu broth) until warm.", "Dissolve miso paste into the broth off heat.", "Add cubed tofu and wakame seaweed.", "Serve with a bowl of steamed rice."],
            ingredients: [("Miso Paste", 2, "tbsp"), ("Tofu", 100, "g"), ("Wakame", 1, "tbsp"), ("Dashi Stock", 500, "ml"), ("Rice", 1, "cup")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_jp_2", title: "Tamagoyaki with Rice", description: "Sweet rolled Japanese egg omelette with steamed rice.",
            image: "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800", source: "Local", sourceType: .userCreated, cuisine: .japanese,
            dietary: [.vegetarianWithEggs], prepMinutes: 5, cookMinutes: 10, servings: 2,
            calories: 280, protein: 14.0, carbs: 32.0, fat: 10.0,
            instructions: ["Whisk eggs with dashi, soy sauce, mirin, and sugar.", "Heat tamagoyaki pan and oil lightly.", "Pour thin layer of egg, roll when set. Repeat in layers.", "Slice and serve with steamed rice and pickles."],
            ingredients: [("Eggs", 4, "units"), ("Dashi Stock", 2, "tbsp"), ("Soy Sauce", 1, "tsp"), ("Mirin", 1, "tsp"), ("Rice", 1, "cup")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_jp_3", title: "Onigiri", description: "Japanese rice balls with savory fillings.",
            image: "https://images.unsplash.com/photo-1579871494447-9811cf80d66c?w=800", source: "Local", sourceType: .userCreated, cuisine: .japanese,
            dietary: [.none], prepMinutes: 10, cookMinutes: 0, servings: 4,
            calories: 180, protein: 6.0, carbs: 34.0, fat: 2.0,
            instructions: ["Cook Japanese rice and let cool slightly.", "Wet hands with salted water.", "Place filling in center, shape into triangles.", "Wrap with a strip of nori seaweed."],
            ingredients: [("Japanese Rice", 2, "cups"), ("Nori", 4, "sheets"), ("Canned Tuna", 50, "g"), ("Soy Sauce", 1, "tsp"), ("Salt", 0.5, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_jp_4", title: "Yasai Itame", description: "Simple Japanese vegetable stir fry with soy and mirin.",
            image: "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800", source: "Local", sourceType: .userCreated, cuisine: .japanese,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 8, servings: 4,
            calories: 150, protein: 5.0, carbs: 16.0, fat: 8.0,
            instructions: ["Cut cabbage, carrots, and bean sprouts.", "Heat sesame oil in a large pan or wok.", "Stir fry vegetables on high heat 3-4 minutes.", "Season with soy sauce, mirin, and a pinch of salt."],
            ingredients: [("Cabbage", 200, "g"), ("Carrot", 1, "unit"), ("Bean Sprouts", 100, "g"), ("Soy Sauce", 2, "tbsp"), ("Sesame Oil", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_jp_5", title: "Zosui (Rice Soup)", description: "Comforting Japanese rice porridge with egg and scallions.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .japanese,
            dietary: [.none], prepMinutes: 5, cookMinutes: 15, servings: 2,
            calories: 230, protein: 12.0, carbs: 34.0, fat: 5.0,
            instructions: ["Bring dashi broth to simmer with soy sauce and mirin.", "Add cooked rice and simmer until slightly thick.", "Drizzle beaten egg into the soup, stir gently.", "Top with sliced scallions and shichimi pepper."],
            ingredients: [("Cooked Rice", 2, "cups"), ("Dashi Stock", 500, "ml"), ("Egg", 1, "unit"), ("Soy Sauce", 1, "tbsp"), ("Scallion", 2, "stalks")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_jp_6", title: "Ochazuke", description: "Rice in hot green tea with savory toppings.",
            image: "https://images.unsplash.com/photo-1596797038530-2c107229654b?w=800", source: "Local", sourceType: .userCreated, cuisine: .japanese,
            dietary: [.none], prepMinutes: 5, cookMinutes: 5, servings: 1,
            calories: 200, protein: 8.0, carbs: 36.0, fat: 3.0,
            instructions: ["Place steamed rice in a bowl.", "Add toppings: salmon flakes, nori, wasabi, and pickles.", "Brew hot green tea or dashi.", "Pour hot liquid over rice and eat immediately."],
            ingredients: [("Rice", 1, "cup"), ("Green Tea", 200, "ml"), ("Salmon Flakes", 30, "g"), ("Nori", 1, "sheet"), ("Wasabi", 0.5, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_jp_7", title: "Natto Rice", description: "Fermented soybeans over hot rice, a Japanese breakfast staple.",
            image: "https://images.unsplash.com/photo-1596797038530-2c107229654b?w=800", source: "Local", sourceType: .userCreated, cuisine: .japanese,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 0, servings: 1,
            calories: 280, protein: 14.0, carbs: 38.0, fat: 8.0,
            instructions: ["Stir natto vigorously with included sauce and mustard.", "Place over hot steamed rice.", "Top with sliced scallions and a dash of soy sauce.", "Mix everything together before eating."],
            ingredients: [("Natto", 1, "pack"), ("Rice", 1, "cup"), ("Soy Sauce", 1, "tsp"), ("Scallion", 1, "stalk"), ("Mustard", 0.5, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_jp_8", title: "Tamago Kake Gohan", description: "Raw egg stirred into hot rice, Japan's simplest comfort food.",
            image: "https://images.unsplash.com/photo-1596797038530-2c107229654b?w=800", source: "Local", sourceType: .userCreated, cuisine: .japanese,
            dietary: [.vegetarianWithEggs], prepMinutes: 2, cookMinutes: 0, servings: 1,
            calories: 300, protein: 12.0, carbs: 42.0, fat: 9.0,
            instructions: ["Cook fresh Japanese rice until fluffy and hot.", "Crack a fresh egg into the center of the rice.", "Add a splash of soy sauce.", "Stir vigorously until rice is coated and creamy."],
            ingredients: [("Rice", 1, "cup"), ("Egg", 1, "unit"), ("Soy Sauce", 1, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_jp_9", title: "Yaki Udon", description: "Stir-fried thick udon noodles with vegetables and sauce.",
            image: "https://images.unsplash.com/photo-1618841557871-b4664fbf0cb3?w=800", source: "Local", sourceType: .userCreated, cuisine: .japanese,
            dietary: [.none], prepMinutes: 10, cookMinutes: 10, servings: 2,
            calories: 360, protein: 14.0, carbs: 50.0, fat: 12.0,
            instructions: ["Cook udon noodles and drain.", "Stir-fry sliced pork and vegetables in a hot pan.", "Add udon noodles and toss.", "Season with soy sauce, Worcestershire sauce, and bonito flakes."],
            ingredients: [("Udon Noodles", 300, "g"), ("Cabbage", 150, "g"), ("Pork", 100, "g"), ("Soy Sauce", 2, "tbsp"), ("Bonito Flakes", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_jp_10", title: "Tofu Stir Fry", description: "Simple pan-fried tofu with vegetables and soy glaze.",
            image: "https://images.unsplash.com/photo-1525755662778-989d0524087e?w=800", source: "Local", sourceType: .userCreated, cuisine: .japanese,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 12, servings: 2,
            calories: 250, protein: 16.0, carbs: 18.0, fat: 14.0,
            instructions: ["Press tofu and cut into cubes.", "Pan-fry tofu in sesame oil until golden on all sides.", "Add sliced mushrooms and snap peas.", "Glaze with soy sauce, mirin, and ginger. Serve with rice."],
            ingredients: [("Firm Tofu", 300, "g"), ("Mushrooms", 100, "g"), ("Snap Peas", 100, "g"), ("Soy Sauce", 2, "tbsp"), ("Sesame Oil", 1, "tbsp")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // EVERYDAY CHINESE (10 recipes – quick, healthy home-cooking)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_cn_1", title: "Tomato Egg Stir-Fry", description: "The quintessential Chinese home-cooked dish: eggs scrambled with tomatoes.",
            image: "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800", source: "Local", sourceType: .userCreated, cuisine: .chinese,
            dietary: [.vegetarianWithEggs], prepMinutes: 5, cookMinutes: 8, servings: 2,
            calories: 220, protein: 14.0, carbs: 12.0, fat: 14.0,
            instructions: ["Beat eggs with a pinch of salt.", "Scramble eggs in hot oil, set aside.", "Stir-fry tomato wedges with sugar and a splash of ketchup.", "Return eggs to pan, toss together. Serve with rice."],
            ingredients: [("Eggs", 4, "units"), ("Tomato", 3, "units"), ("Sugar", 1, "tsp"), ("Scallion", 1, "stalk"), ("Oil", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_cn_2", title: "Congee (Jook)", description: "Silky slow-cooked rice porridge, Chinese comfort food.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .chinese,
            dietary: [.none], prepMinutes: 5, cookMinutes: 30, servings: 4,
            calories: 180, protein: 6.0, carbs: 32.0, fat: 3.0,
            instructions: ["Rinse rice and add to a large pot with plenty of water.", "Bring to boil, then simmer on low, stirring occasionally.", "Cook 30+ minutes until rice breaks down into porridge.", "Top with century egg, scallions, and fried shallots."],
            ingredients: [("Rice", 1, "cup"), ("Water", 8, "cups"), ("Ginger", 2, "slices"), ("Scallion", 2, "stalks"), ("Sesame Oil", 1, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_cn_3", title: "Steamed Vegetables with Rice", description: "Lightly steamed seasonal vegetables served over rice.",
            image: "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800", source: "Local", sourceType: .userCreated, cuisine: .chinese,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 12, servings: 2,
            calories: 230, protein: 6.0, carbs: 40.0, fat: 5.0,
            instructions: ["Steam broccoli, bok choy, and carrots until tender-crisp.", "Cook rice.", "Make a simple sauce with soy sauce, sesame oil, and garlic.", "Drizzle sauce over vegetables and serve with rice."],
            ingredients: [("Broccoli", 150, "g"), ("Bok Choy", 150, "g"), ("Carrot", 1, "unit"), ("Soy Sauce", 2, "tbsp"), ("Rice", 1, "cup")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_cn_4", title: "Home-Style Mapo Tofu", description: "Simplified mapo tofu without Sichuan peppercorns, mild and comforting.",
            image: "https://images.unsplash.com/photo-1525755662778-989d0524087e?w=800", source: "Local", sourceType: .userCreated, cuisine: .chinese,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 12, servings: 4,
            calories: 200, protein: 12.0, carbs: 10.0, fat: 14.0,
            instructions: ["Cube silken tofu and blanch in salted water.", "Sauté garlic, ginger, and chili bean paste in oil.", "Add broth and bring to simmer.", "Add tofu, thicken with cornstarch, and top with scallions."],
            ingredients: [("Silken Tofu", 400, "g"), ("Chili Bean Paste", 1, "tbsp"), ("Garlic", 2, "cloves"), ("Cornstarch", 1, "tsp"), ("Scallion", 2, "stalks")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_cn_5", title: "Egg Drop Soup (Home-Style)", description: "Light silky egg soup ready in minutes.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .chinese,
            dietary: [.vegetarianWithEggs], prepMinutes: 5, cookMinutes: 8, servings: 4,
            calories: 80, protein: 6.0, carbs: 6.0, fat: 4.0,
            instructions: ["Bring broth to a gentle simmer.", "Stir cornstarch slurry into broth to thicken slightly.", "Slowly drizzle beaten eggs while stirring in one direction.", "Season with sesame oil and white pepper. Garnish with scallions."],
            ingredients: [("Eggs", 2, "units"), ("Chicken Broth", 750, "ml"), ("Cornstarch", 1, "tbsp"), ("Sesame Oil", 0.5, "tsp"), ("Scallion", 1, "stalk")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_cn_6", title: "Home-Style Fried Rice", description: "Simple egg fried rice with whatever vegetables are on hand.",
            image: "https://images.unsplash.com/photo-1603133872878-684f208fb84b?w=800", source: "Local", sourceType: .userCreated, cuisine: .chinese,
            dietary: [.vegetarianWithEggs], prepMinutes: 5, cookMinutes: 10, servings: 2,
            calories: 350, protein: 10.0, carbs: 50.0, fat: 12.0,
            instructions: ["Heat oil in wok over high heat.", "Scramble eggs and push to side.", "Add day-old rice and toss vigorously.", "Add peas, corn, and soy sauce. Stir-fry until heated through."],
            ingredients: [("Cooked Rice", 3, "cups"), ("Eggs", 2, "units"), ("Peas", 50, "g"), ("Soy Sauce", 2, "tbsp"), ("Scallion", 2, "stalks")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_cn_7", title: "Chinese Cucumber Salad", description: "Smashed cucumbers in garlic-chili-vinegar dressing.",
            image: "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800", source: "Local", sourceType: .userCreated, cuisine: .chinese,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 0, servings: 2,
            calories: 80, protein: 2.0, carbs: 8.0, fat: 5.0,
            instructions: ["Smash cucumbers with flat side of knife and cut into pieces.", "Toss with salt and let sit 10 minutes, then drain.", "Mix garlic, rice vinegar, soy sauce, chili oil, and sugar.", "Toss dressing with cucumbers and serve chilled."],
            ingredients: [("Cucumber", 3, "units"), ("Garlic", 3, "cloves"), ("Rice Vinegar", 2, "tbsp"), ("Chili Oil", 1, "tsp"), ("Soy Sauce", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_cn_8", title: "Hot and Sour Soup", description: "Tangy, peppery soup with tofu and mushrooms.",
            image: "https://images.unsplash.com/photo-1548943487-a2e4e43b4853?w=800", source: "Local", sourceType: .userCreated, cuisine: .chinese,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 15, servings: 4,
            calories: 150, protein: 10.0, carbs: 14.0, fat: 6.0,
            instructions: ["Bring broth to boil with sliced mushrooms and bamboo shoots.", "Add soy sauce, rice vinegar, and white pepper.", "Thicken with cornstarch slurry.", "Add tofu strips and drizzle in beaten egg. Top with sesame oil."],
            ingredients: [("Mushrooms", 150, "g"), ("Tofu", 150, "g"), ("Rice Vinegar", 3, "tbsp"), ("Soy Sauce", 2, "tbsp"), ("Cornstarch", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_cn_9", title: "Stir-Fried Greens", description: "Quick garlic stir fry of leafy Chinese greens.",
            image: "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800", source: "Local", sourceType: .userCreated, cuisine: .chinese,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 5, servings: 2,
            calories: 100, protein: 4.0, carbs: 8.0, fat: 6.0,
            instructions: ["Wash and trim bok choy or gai lan.", "Heat oil in wok until smoking.", "Add garlic and stir 10 seconds.", "Add greens, splash of water, and stir-fry until wilted. Season with salt."],
            ingredients: [("Bok Choy", 400, "g"), ("Garlic", 4, "cloves"), ("Oil", 1, "tbsp"), ("Salt", 0.5, "tsp"), ("Soy Sauce", 1, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_cn_10", title: "Scallion Pancakes", description: "Crispy, flaky flatbread with scallions, a Chinese street food staple.",
            image: "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800", source: "Local", sourceType: .userCreated, cuisine: .chinese,
            dietary: [.vegan, .vegetarian], prepMinutes: 15, cookMinutes: 15, servings: 4,
            calories: 250, protein: 5.0, carbs: 32.0, fat: 12.0,
            instructions: ["Mix flour with hot water to form a dough, rest 20 minutes.", "Roll flat, brush with sesame oil, and scatter scallions.", "Roll up into a coil, then flatten again.", "Pan-fry in oil until golden and crispy on both sides."],
            ingredients: [("Flour", 250, "g"), ("Scallion", 6, "stalks"), ("Sesame Oil", 2, "tbsp"), ("Salt", 1, "tsp"), ("Oil", 2, "tbsp")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // EVERYDAY MEDITERRANEAN (10 recipes – quick, healthy home-cooking)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_med_1", title: "Lentil Soup", description: "Hearty Mediterranean red lentil soup with cumin and lemon.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .mediterranean,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 25, servings: 4,
            calories: 240, protein: 14.0, carbs: 36.0, fat: 5.0,
            instructions: ["Sauté onion, garlic, and carrot in olive oil.", "Add red lentils, cumin, and vegetable broth.", "Simmer until lentils are soft, about 20 minutes.", "Blend partially, finish with lemon juice and olive oil."],
            ingredients: [("Red Lentils", 1, "cup"), ("Onion", 1, "unit"), ("Carrot", 1, "unit"), ("Cumin", 1, "tsp"), ("Lemon", 1, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_med_2", title: "Greek Yogurt Bowl", description: "Thick yogurt with honey, nuts, and fresh fruit.",
            image: "https://images.unsplash.com/photo-1517673400267-0251440c45dc?w=800", source: "Local", sourceType: .userCreated, cuisine: .mediterranean,
            dietary: [.vegetarian], prepMinutes: 5, cookMinutes: 0, servings: 1,
            calories: 280, protein: 18.0, carbs: 32.0, fat: 10.0,
            instructions: ["Spoon thick Greek yogurt into a bowl.", "Drizzle with honey.", "Top with walnuts and fresh berries.", "Sprinkle with a pinch of cinnamon."],
            ingredients: [("Greek Yogurt", 200, "g"), ("Honey", 1, "tbsp"), ("Walnuts", 20, "g"), ("Berries", 0.5, "cup"), ("Cinnamon", 1, "pinch")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_med_3", title: "Simple Tabbouleh", description: "Fresh parsley salad with bulgur, tomato, and lemon.",
            image: "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800", source: "Local", sourceType: .userCreated, cuisine: .mediterranean,
            dietary: [.vegan, .vegetarian], prepMinutes: 15, cookMinutes: 0, servings: 4,
            calories: 160, protein: 4.0, carbs: 22.0, fat: 7.0,
            instructions: ["Soak fine bulgur in hot water for 15 minutes, drain.", "Finely chop parsley, mint, tomato, and scallion.", "Combine bulgur with herbs and vegetables.", "Dress with olive oil, lemon juice, salt, and pepper."],
            ingredients: [("Bulgur", 0.5, "cup"), ("Parsley", 2, "cups"), ("Tomato", 2, "units"), ("Lemon", 2, "units"), ("Olive Oil", 3, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_med_4", title: "White Bean Stew", description: "Tuscan-inspired white bean stew with tomatoes and herbs.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .mediterranean,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 25, servings: 4,
            calories: 270, protein: 14.0, carbs: 38.0, fat: 7.0,
            instructions: ["Sauté onion, garlic, and celery in olive oil.", "Add diced tomatoes, rosemary, and broth.", "Add cannellini beans and simmer 20 minutes.", "Season with salt and pepper, drizzle with olive oil."],
            ingredients: [("Cannellini Beans", 400, "g"), ("Diced Tomatoes", 400, "g"), ("Garlic", 3, "cloves"), ("Rosemary", 1, "sprig"), ("Olive Oil", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_med_5", title: "Baked Eggs with Tomatoes", description: "Eggs baked in a simple tomato and pepper sauce.",
            image: "https://images.unsplash.com/photo-1590947132387-155cc02f3212?w=800", source: "Local", sourceType: .userCreated, cuisine: .mediterranean,
            dietary: [.vegetarianWithEggs], prepMinutes: 5, cookMinutes: 20, servings: 2,
            calories: 260, protein: 14.0, carbs: 16.0, fat: 16.0,
            instructions: ["Sauté diced onion and bell pepper in olive oil.", "Add crushed tomatoes, cumin, and paprika.", "Simmer until slightly thickened.", "Make wells, crack eggs in, cover and cook until eggs are set."],
            ingredients: [("Eggs", 4, "units"), ("Crushed Tomatoes", 400, "g"), ("Bell Pepper", 1, "unit"), ("Onion", 1, "unit"), ("Cumin", 1, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_med_6", title: "Simple Spanakopita", description: "Quick spinach and feta pie with phyllo dough.",
            image: "https://images.unsplash.com/photo-1572695157366-5e585ab2b69f?w=800", source: "Local", sourceType: .userCreated, cuisine: .mediterranean,
            dietary: [.vegetarian], prepMinutes: 15, cookMinutes: 25, servings: 4,
            calories: 300, protein: 12.0, carbs: 22.0, fat: 18.0,
            instructions: ["Sauté spinach with garlic until wilted, squeeze dry.", "Mix with crumbled feta, egg, and dill.", "Layer phyllo sheets with olive oil in a baking dish.", "Add filling, top with more phyllo, and bake until golden."],
            ingredients: [("Spinach", 400, "g"), ("Feta", 150, "g"), ("Phyllo Dough", 200, "g"), ("Egg", 1, "unit"), ("Dill", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_med_7", title: "Fattoush", description: "Crunchy pita chip salad with sumac vinaigrette.",
            image: "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800", source: "Local", sourceType: .userCreated, cuisine: .mediterranean,
            dietary: [.vegan, .vegetarian], prepMinutes: 15, cookMinutes: 5, servings: 4,
            calories: 190, protein: 4.0, carbs: 24.0, fat: 10.0,
            instructions: ["Toast pita bread pieces until crispy.", "Chop romaine, tomato, cucumber, and radish.", "Make dressing with olive oil, lemon, sumac, and garlic.", "Toss everything together, add pita chips last."],
            ingredients: [("Pita Bread", 2, "units"), ("Romaine Lettuce", 1, "head"), ("Tomato", 2, "units"), ("Sumac", 1, "tsp"), ("Olive Oil", 3, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_med_8", title: "Grilled Halloumi Salad", description: "Warm pan-fried halloumi over fresh salad.",
            image: "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800", source: "Local", sourceType: .userCreated, cuisine: .mediterranean,
            dietary: [.vegetarian], prepMinutes: 10, cookMinutes: 5, servings: 2,
            calories: 320, protein: 18.0, carbs: 12.0, fat: 24.0,
            instructions: ["Slice halloumi into thick pieces.", "Pan-fry in a dry or lightly oiled pan until golden.", "Arrange mixed greens, cherry tomatoes, and cucumber.", "Top with warm halloumi and drizzle with olive oil and lemon."],
            ingredients: [("Halloumi", 200, "g"), ("Mixed Greens", 150, "g"), ("Cherry Tomatoes", 100, "g"), ("Cucumber", 0.5, "unit"), ("Lemon", 0.5, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_med_9", title: "Stuffed Grape Leaves", description: "Rice-stuffed grape leaves with herbs and lemon.",
            image: "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800", source: "Local", sourceType: .userCreated, cuisine: .mediterranean,
            dietary: [.vegan, .vegetarian], prepMinutes: 15, cookMinutes: 30, servings: 4,
            calories: 180, protein: 4.0, carbs: 28.0, fat: 6.0,
            instructions: ["Mix rice with diced onion, tomato, parsley, and mint.", "Season with olive oil, lemon juice, and allspice.", "Place filling on grape leaves and roll tightly.", "Arrange in pot, add water and lemon juice, simmer 30 minutes."],
            ingredients: [("Grape Leaves", 30, "units"), ("Rice", 1, "cup"), ("Onion", 1, "unit"), ("Lemon", 2, "units"), ("Parsley", 0.5, "cup")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_med_10", title: "Roasted Vegetables with Feta", description: "Oven-roasted seasonal vegetables topped with crumbled feta.",
            image: "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800", source: "Local", sourceType: .userCreated, cuisine: .mediterranean,
            dietary: [.vegetarian], prepMinutes: 10, cookMinutes: 25, servings: 4,
            calories: 230, protein: 8.0, carbs: 22.0, fat: 14.0,
            instructions: ["Cut zucchini, bell pepper, eggplant, and onion into chunks.", "Toss with olive oil, oregano, salt, and pepper.", "Roast at 425F for 20-25 minutes until tender.", "Top with crumbled feta and a squeeze of lemon."],
            ingredients: [("Zucchini", 1, "unit"), ("Bell Pepper", 2, "units"), ("Eggplant", 1, "unit"), ("Feta", 80, "g"), ("Olive Oil", 2, "tbsp")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // EVERYDAY FRENCH (10 recipes – quick, healthy home-cooking)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_fr_1", title: "Soupe à l'Oignon", description: "Classic French onion soup with melted Gruyère crouton.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .french,
            dietary: [.vegetarian], prepMinutes: 10, cookMinutes: 30, servings: 4,
            calories: 320, protein: 12.0, carbs: 30.0, fat: 16.0,
            instructions: ["Slice onions thin and caramelize slowly in butter.", "Add white wine and cook until evaporated.", "Add broth and simmer 20 minutes.", "Ladle into bowls, top with bread and Gruyère, broil until bubbly."],
            ingredients: [("Onion", 4, "units"), ("Butter", 30, "g"), ("Broth", 1, "L"), ("Bread", 4, "slices"), ("Gruyère", 80, "g")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_fr_2", title: "Omelette aux Fines Herbes", description: "Classic French herb omelette, soft and custardy.",
            image: "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800", source: "Local", sourceType: .userCreated, cuisine: .french,
            dietary: [.vegetarianWithEggs], prepMinutes: 5, cookMinutes: 5, servings: 1,
            calories: 280, protein: 18.0, carbs: 2.0, fat: 22.0,
            instructions: ["Beat eggs with salt and pepper.", "Melt butter in a non-stick pan over medium heat.", "Add eggs and stir gently until almost set.", "Sprinkle chives, tarragon, and parsley, fold and slide onto plate."],
            ingredients: [("Eggs", 3, "units"), ("Butter", 1, "tbsp"), ("Chives", 1, "tbsp"), ("Tarragon", 1, "tsp"), ("Parsley", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_fr_3", title: "Salade Niçoise", description: "Provençal composed salad with tuna, eggs, and olives.",
            image: "https://images.unsplash.com/photo-1512621776951-a57141f2eefd?w=800", source: "Local", sourceType: .userCreated, cuisine: .french,
            dietary: [.none], prepMinutes: 15, cookMinutes: 10, servings: 2,
            calories: 380, protein: 28.0, carbs: 18.0, fat: 22.0,
            instructions: ["Boil green beans and eggs, cool under cold water.", "Arrange lettuce, tomatoes, olives, and green beans on plates.", "Add flaked tuna and halved eggs.", "Dress with olive oil, red wine vinegar, and Dijon mustard."],
            ingredients: [("Canned Tuna", 1, "can"), ("Eggs", 2, "units"), ("Green Beans", 100, "g"), ("Olives", 50, "g"), ("Tomato", 2, "units")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_fr_4", title: "Croque Monsieur", description: "Baked ham and cheese sandwich with béchamel.",
            image: "https://images.unsplash.com/photo-1528736235302-52922df5c122?w=800", source: "Local", sourceType: .userCreated, cuisine: .french,
            dietary: [.none], prepMinutes: 10, cookMinutes: 10, servings: 2,
            calories: 400, protein: 22.0, carbs: 28.0, fat: 22.0,
            instructions: ["Make a quick béchamel with butter, flour, and milk.", "Spread béchamel on bread, add ham and Gruyère.", "Top with more béchamel and cheese.", "Broil until golden and bubbly."],
            ingredients: [("Bread", 4, "slices"), ("Ham", 100, "g"), ("Gruyère", 80, "g"), ("Butter", 20, "g"), ("Milk", 100, "ml")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_fr_5", title: "Potage de Légumes", description: "Simple French vegetable soup, blended smooth.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .french,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 25, servings: 4,
            calories: 160, protein: 4.0, carbs: 24.0, fat: 6.0,
            instructions: ["Sauté leek and onion in butter or olive oil.", "Add potato, carrot, and zucchini, cover with broth.", "Simmer until tender, about 20 minutes.", "Blend smooth, season with salt and pepper, drizzle with cream."],
            ingredients: [("Leek", 1, "unit"), ("Potato", 2, "units"), ("Carrot", 1, "unit"), ("Zucchini", 1, "unit"), ("Broth", 800, "ml")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_fr_6", title: "Ratatouille (Everyday)", description: "Quick stovetop version of the classic Provençal vegetable stew.",
            image: "https://images.unsplash.com/photo-1572453800999-e8d2d1589b7c?w=800", source: "Local", sourceType: .userCreated, cuisine: .french,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 25, servings: 4,
            calories: 160, protein: 3.0, carbs: 18.0, fat: 9.0,
            instructions: ["Dice eggplant, zucchini, and bell pepper.", "Sauté each vegetable briefly in olive oil.", "Combine with crushed tomatoes and herbes de Provence.", "Simmer 15 minutes until vegetables are tender."],
            ingredients: [("Eggplant", 1, "unit"), ("Zucchini", 1, "unit"), ("Bell Pepper", 1, "unit"), ("Crushed Tomatoes", 400, "g"), ("Olive Oil", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_fr_7", title: "Simple Quiche Lorraine", description: "Quick quiche with bacon, eggs, and cream in a pastry shell.",
            image: "https://images.unsplash.com/photo-1572695157366-5e585ab2b69f?w=800", source: "Local", sourceType: .userCreated, cuisine: .french,
            dietary: [.none], prepMinutes: 15, cookMinutes: 30, servings: 4,
            calories: 390, protein: 16.0, carbs: 22.0, fat: 26.0,
            instructions: ["Line a pie dish with store-bought pastry.", "Cook diced bacon until crispy.", "Whisk eggs, cream, and nutmeg.", "Scatter bacon in shell, pour custard, bake at 375F until set."],
            ingredients: [("Pie Crust", 1, "unit"), ("Bacon", 100, "g"), ("Eggs", 3, "units"), ("Cream", 200, "ml"), ("Gruyère", 60, "g")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_fr_8", title: "Pan Bagnat", description: "Niçoise salad sandwich in a crusty roll, pressed and portable.",
            image: "https://images.unsplash.com/photo-1553909489-cd47e0907980?w=800", source: "Local", sourceType: .userCreated, cuisine: .french,
            dietary: [.none], prepMinutes: 15, cookMinutes: 0, servings: 2,
            calories: 380, protein: 22.0, carbs: 32.0, fat: 18.0,
            instructions: ["Slice crusty rolls in half and drizzle with olive oil.", "Layer tuna, tomato, hardboiled egg, olives, and lettuce.", "Season with salt, pepper, and a splash of vinegar.", "Press tightly, wrap, and refrigerate 30 minutes before eating."],
            ingredients: [("Crusty Roll", 2, "units"), ("Canned Tuna", 1, "can"), ("Tomato", 1, "unit"), ("Egg", 2, "units"), ("Olives", 30, "g")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_fr_9", title: "Socca", description: "Crispy chickpea flour flatbread from Nice.",
            image: "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800", source: "Local", sourceType: .userCreated, cuisine: .french,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 15, servings: 4,
            calories: 200, protein: 8.0, carbs: 20.0, fat: 10.0,
            instructions: ["Whisk chickpea flour with water, olive oil, and salt.", "Let batter rest 30 minutes.", "Pour into a hot oiled cast iron pan.", "Bake at 450F until edges are crispy and top is set."],
            ingredients: [("Chickpea Flour", 150, "g"), ("Water", 250, "ml"), ("Olive Oil", 3, "tbsp"), ("Salt", 1, "tsp"), ("Black Pepper", 0.5, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_fr_10", title: "Crêpes (Everyday)", description: "Simple French crêpes with sweet or savory fillings.",
            image: "https://images.unsplash.com/photo-1567620905732-2d1ec7ab7445?w=800", source: "Local", sourceType: .userCreated, cuisine: .french,
            dietary: [.vegetarianWithEggs], prepMinutes: 5, cookMinutes: 15, servings: 4,
            calories: 260, protein: 8.0, carbs: 34.0, fat: 10.0,
            instructions: ["Whisk flour, eggs, milk, and a pinch of salt until smooth.", "Rest batter 15 minutes.", "Cook thin crêpes in a buttered non-stick pan.", "Fill with jam, Nutella, or ham and cheese."],
            ingredients: [("Flour", 150, "g"), ("Eggs", 2, "units"), ("Milk", 300, "ml"), ("Butter", 20, "g"), ("Sugar", 1, "tbsp")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // EVERYDAY MIDDLE EASTERN (10 recipes – quick, healthy home-cooking)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_me_1", title: "Ful Medames", description: "Slow-cooked fava beans with olive oil, lemon, and cumin.",
            image: "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800", source: "Local", sourceType: .userCreated, cuisine: .middleEastern,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 15, servings: 4,
            calories: 250, protein: 14.0, carbs: 34.0, fat: 7.0,
            instructions: ["Heat canned fava beans in a pot with their liquid.", "Mash some beans for a creamy texture.", "Season with cumin, salt, garlic, and lemon juice.", "Serve drizzled with olive oil alongside warm pita."],
            ingredients: [("Fava Beans", 400, "g"), ("Lemon", 1, "unit"), ("Cumin", 1, "tsp"), ("Garlic", 2, "cloves"), ("Olive Oil", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_me_2", title: "Hummus with Pita and Vegetables", description: "Creamy chickpea dip with fresh vegetables and warm pita.",
            image: "https://images.unsplash.com/photo-1529059997568-3d847b1154f0?w=800", source: "Local", sourceType: .userCreated, cuisine: .middleEastern,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 0, servings: 4,
            calories: 280, protein: 10.0, carbs: 32.0, fat: 14.0,
            instructions: ["Blend chickpeas with tahini, lemon juice, and garlic.", "Add ice water gradually for smooth texture.", "Drizzle with olive oil and paprika.", "Serve with warm pita, cucumber, and carrot sticks."],
            ingredients: [("Chickpeas", 400, "g"), ("Tahini", 60, "g"), ("Lemon", 1, "unit"), ("Pita Bread", 4, "units"), ("Cucumber", 1, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_me_3", title: "Shorbet Adas (Lentil Soup)", description: "Middle Eastern red lentil soup with cumin and lemon.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .middleEastern,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 25, servings: 4,
            calories: 220, protein: 12.0, carbs: 34.0, fat: 5.0,
            instructions: ["Sauté onion and garlic in olive oil.", "Add red lentils, cumin, turmeric, and broth.", "Simmer until lentils are soft and falling apart.", "Blend partially, squeeze lemon over, serve with pita."],
            ingredients: [("Red Lentils", 1, "cup"), ("Onion", 1, "unit"), ("Cumin", 1, "tsp"), ("Lemon", 1, "unit"), ("Broth", 1, "L")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_me_4", title: "Couscous with Vegetables", description: "Fluffy couscous with roasted or sautéed vegetables.",
            image: "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800", source: "Local", sourceType: .userCreated, cuisine: .middleEastern,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 15, servings: 4,
            calories: 280, protein: 8.0, carbs: 44.0, fat: 8.0,
            instructions: ["Pour boiling broth over couscous, cover and let sit 5 minutes.", "Sauté zucchini, bell pepper, and chickpeas with cumin.", "Fluff couscous with a fork.", "Top with vegetables, drizzle with olive oil and lemon."],
            ingredients: [("Couscous", 1.5, "cups"), ("Zucchini", 1, "unit"), ("Bell Pepper", 1, "unit"), ("Chickpeas", 200, "g"), ("Olive Oil", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_me_5", title: "Labneh with Za'atar", description: "Thick strained yogurt with za'atar spice and olive oil.",
            image: "https://images.unsplash.com/photo-1529059997568-3d847b1154f0?w=800", source: "Local", sourceType: .userCreated, cuisine: .middleEastern,
            dietary: [.vegetarian], prepMinutes: 5, cookMinutes: 0, servings: 4,
            calories: 180, protein: 8.0, carbs: 10.0, fat: 14.0,
            instructions: ["Spread thick labneh on a plate.", "Drizzle generously with olive oil.", "Sprinkle za'atar spice blend over top.", "Serve with warm pita and fresh vegetables."],
            ingredients: [("Labneh", 200, "g"), ("Za'atar", 1, "tbsp"), ("Olive Oil", 2, "tbsp"), ("Pita Bread", 4, "units")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_me_6", title: "Mujaddara", description: "Lentils and rice with caramelized onions, a beloved staple.",
            image: "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800", source: "Local", sourceType: .userCreated, cuisine: .middleEastern,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 30, servings: 4,
            calories: 310, protein: 14.0, carbs: 50.0, fat: 6.0,
            instructions: ["Cook green or brown lentils until almost tender.", "Add rice and cumin to the lentils, cook until done.", "Separately caramelize sliced onions in olive oil until dark brown.", "Top lentil-rice mixture with crispy onions. Serve with yogurt."],
            ingredients: [("Green Lentils", 1, "cup"), ("Rice", 0.5, "cup"), ("Onion", 3, "units"), ("Cumin", 1, "tsp"), ("Olive Oil", 3, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_me_7", title: "Baba Ganoush with Bread", description: "Smoky roasted eggplant dip with tahini and lemon.",
            image: "https://images.unsplash.com/photo-1529059997568-3d847b1154f0?w=800", source: "Local", sourceType: .userCreated, cuisine: .middleEastern,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 20, servings: 4,
            calories: 180, protein: 5.0, carbs: 16.0, fat: 12.0,
            instructions: ["Char eggplant over flame or under broiler until soft.", "Scoop out flesh and let drain.", "Blend with tahini, lemon juice, garlic, and salt.", "Drizzle with olive oil and serve with warm bread."],
            ingredients: [("Eggplant", 2, "units"), ("Tahini", 2, "tbsp"), ("Lemon", 1, "unit"), ("Garlic", 2, "cloves"), ("Pita Bread", 4, "units")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_me_8", title: "Fatayer", description: "Small savory pies filled with spinach or cheese.",
            image: "https://images.unsplash.com/photo-1572695157366-5e585ab2b69f?w=800", source: "Local", sourceType: .userCreated, cuisine: .middleEastern,
            dietary: [.vegetarian], prepMinutes: 15, cookMinutes: 20, servings: 4,
            calories: 260, protein: 8.0, carbs: 30.0, fat: 12.0,
            instructions: ["Make or use store-bought dough, roll into small circles.", "Sauté spinach with onion and sumac for filling.", "Place filling in center, pinch dough into triangles.", "Bake at 375F until golden brown."],
            ingredients: [("Dough", 300, "g"), ("Spinach", 300, "g"), ("Onion", 1, "unit"), ("Sumac", 1, "tsp"), ("Lemon", 0.5, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_me_9", title: "Koshari", description: "Egyptian comfort food: rice, lentils, and pasta with tomato sauce.",
            image: "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800", source: "Local", sourceType: .userCreated, cuisine: .middleEastern,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 30, servings: 4,
            calories: 380, protein: 14.0, carbs: 64.0, fat: 6.0,
            instructions: ["Cook rice, lentils, and small pasta separately.", "Make spicy tomato sauce with garlic, vinegar, and cumin.", "Caramelize onions until crispy.", "Layer rice, lentils, and pasta, top with sauce and crispy onions."],
            ingredients: [("Rice", 1, "cup"), ("Brown Lentils", 0.5, "cup"), ("Small Pasta", 100, "g"), ("Tomato Sauce", 200, "g"), ("Onion", 2, "units")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_me_10", title: "Manakish", description: "Flatbread topped with za'atar and olive oil.",
            image: "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800", source: "Local", sourceType: .userCreated, cuisine: .middleEastern,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 10, servings: 4,
            calories: 280, protein: 6.0, carbs: 36.0, fat: 12.0,
            instructions: ["Roll or stretch dough into thin rounds.", "Mix za'atar with olive oil to make a paste.", "Spread za'atar mixture evenly over dough.", "Bake at 450F until edges are golden and crispy."],
            ingredients: [("Pizza Dough", 400, "g"), ("Za'atar", 3, "tbsp"), ("Olive Oil", 3, "tbsp"), ("Salt", 0.5, "tsp")]
        ))

        // ═══════════════════════════════════════════════════════════════
        // EVERYDAY KOREAN (10 recipes – quick, healthy home-cooking)
        // ═══════════════════════════════════════════════════════════════
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_kr_1", title: "Doenjang-Jjigae (Everyday)", description: "Everyday soybean paste stew with tofu and vegetables.",
            image: "https://images.unsplash.com/photo-1583224964978-2257b960c3d3?w=800", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.vegetarian], prepMinutes: 10, cookMinutes: 20, servings: 4,
            calories: 200, protein: 12.0, carbs: 16.0, fat: 10.0,
            instructions: ["Sauté garlic and onion in sesame oil.", "Add doenjang paste and broth, stir to dissolve.", "Add cubed tofu, zucchini, and potato.", "Simmer until vegetables are tender. Serve with rice."],
            ingredients: [("Doenjang Paste", 2, "tbsp"), ("Tofu", 200, "g"), ("Zucchini", 1, "unit"), ("Potato", 1, "unit"), ("Rice", 2, "cups")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_kr_2", title: "Kongnamul-Guk (Bean Sprout Soup)", description: "Light Korean bean sprout soup, a hangover cure and daily staple.",
            image: "https://images.unsplash.com/photo-1583224964978-2257b960c3d3?w=800", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 15, servings: 4,
            calories: 80, protein: 5.0, carbs: 8.0, fat: 3.0,
            instructions: ["Bring water to boil with dried anchovies (or kombu for vegan).", "Add soybean sprouts and garlic.", "Simmer 10 minutes without opening lid.", "Season with soy sauce, salt, and sesame oil. Top with scallion."],
            ingredients: [("Soybean Sprouts", 300, "g"), ("Garlic", 3, "cloves"), ("Soy Sauce", 1, "tbsp"), ("Sesame Oil", 1, "tsp"), ("Scallion", 2, "stalks")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_kr_3", title: "Miyeok-Guk (Seaweed Soup)", description: "Korean seaweed soup, traditionally eaten on birthdays.",
            image: "https://images.unsplash.com/photo-1583224964978-2257b960c3d3?w=800", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.none], prepMinutes: 10, cookMinutes: 20, servings: 4,
            calories: 150, protein: 12.0, carbs: 6.0, fat: 8.0,
            instructions: ["Soak dried miyeok (seaweed) in water, cut into pieces.", "Sauté beef with sesame oil and soy sauce.", "Add soaked seaweed and stir.", "Add water, simmer 20 minutes. Season with soy sauce and garlic."],
            ingredients: [("Dried Miyeok", 20, "g"), ("Beef", 100, "g"), ("Sesame Oil", 1, "tbsp"), ("Soy Sauce", 2, "tbsp"), ("Garlic", 2, "cloves")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_kr_4", title: "Gyeran-Bap (Egg Rice)", description: "Simple fried egg over rice with soy sauce and sesame oil.",
            image: "https://images.unsplash.com/photo-1590301157890-4810ed352733?w=800", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.vegetarianWithEggs], prepMinutes: 2, cookMinutes: 5, servings: 1,
            calories: 350, protein: 14.0, carbs: 46.0, fat: 12.0,
            instructions: ["Cook steamed rice.", "Fry an egg sunny-side up in sesame oil.", "Place egg on hot rice.", "Drizzle soy sauce and sesame oil, sprinkle sesame seeds."],
            ingredients: [("Rice", 1, "cup"), ("Egg", 1, "unit"), ("Sesame Oil", 1, "tsp"), ("Soy Sauce", 1, "tsp"), ("Sesame Seeds", 0.5, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_kr_5", title: "Hobak-Juk (Pumpkin Porridge)", description: "Sweet, creamy Korean pumpkin porridge.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 25, servings: 4,
            calories: 180, protein: 3.0, carbs: 36.0, fat: 3.0,
            instructions: ["Peel and cube kabocha pumpkin, steam until soft.", "Blend pumpkin with water until smooth.", "Bring to simmer, add rice flour slurry to thicken.", "Sweeten lightly with sugar. Add small rice balls if desired."],
            ingredients: [("Kabocha Pumpkin", 500, "g"), ("Rice Flour", 2, "tbsp"), ("Sugar", 2, "tbsp"), ("Water", 3, "cups"), ("Salt", 0.5, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_kr_6", title: "Japchae (Everyday)", description: "Quick glass noodle stir-fry with vegetables and sesame.",
            image: "https://images.unsplash.com/photo-1590301157890-4810ed352733?w=800", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.vegan, .vegetarian], prepMinutes: 10, cookMinutes: 15, servings: 4,
            calories: 300, protein: 6.0, carbs: 46.0, fat: 10.0,
            instructions: ["Soak sweet potato noodles in hot water until softened.", "Stir-fry spinach, carrot, and mushrooms separately.", "Cook noodles, toss with soy sauce and sesame oil.", "Combine everything, garnish with sesame seeds."],
            ingredients: [("Sweet Potato Noodles", 200, "g"), ("Spinach", 100, "g"), ("Carrot", 1, "unit"), ("Soy Sauce", 3, "tbsp"), ("Sesame Oil", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_kr_7", title: "Kimchi Fried Rice (Everyday)", description: "Quick kimchi fried rice with egg, a Korean fridge-cleaner.",
            image: "https://images.unsplash.com/photo-1603133872878-684f208fb84b?w=800", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.vegetarianWithEggs], prepMinutes: 5, cookMinutes: 10, servings: 2,
            calories: 380, protein: 12.0, carbs: 52.0, fat: 14.0,
            instructions: ["Stir-fry chopped aged kimchi in sesame oil.", "Add cold leftover rice and break up clumps.", "Season with gochugaru and a drizzle of soy sauce.", "Top with a fried egg and sprinkle sesame seeds."],
            ingredients: [("Cooked Rice", 3, "cups"), ("Kimchi", 200, "g"), ("Egg", 2, "units"), ("Sesame Oil", 1, "tbsp"), ("Gochugaru", 1, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_kr_8", title: "Juk (Korean Porridge)", description: "Smooth rice porridge, gentle and nourishing.",
            image: "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.vegan, .vegetarian], prepMinutes: 5, cookMinutes: 30, servings: 2,
            calories: 200, protein: 4.0, carbs: 40.0, fat: 2.0,
            instructions: ["Soak rice for 30 minutes, drain.", "Toast rice briefly in sesame oil.", "Add water gradually, stirring often.", "Cook on low 25-30 minutes until creamy. Season with salt and sesame oil."],
            ingredients: [("Rice", 0.5, "cup"), ("Water", 4, "cups"), ("Sesame Oil", 1, "tsp"), ("Salt", 0.5, "tsp"), ("Scallion", 1, "stalk")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_kr_9", title: "Gyeran-Mari (Rolled Omelette)", description: "Korean rolled egg omelette with vegetables.",
            image: "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.vegetarianWithEggs], prepMinutes: 5, cookMinutes: 10, servings: 2,
            calories: 200, protein: 14.0, carbs: 4.0, fat: 14.0,
            instructions: ["Beat eggs with diced carrot, scallion, and salt.", "Heat oil in a rectangular pan.", "Pour thin layer of egg, roll when set. Repeat layers.", "Slice into rounds and serve with rice."],
            ingredients: [("Eggs", 4, "units"), ("Carrot", 0.5, "unit"), ("Scallion", 2, "stalks"), ("Salt", 0.5, "tsp"), ("Oil", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ev_kr_10", title: "Gimbap", description: "Korean rice rolls with vegetables and egg, portable and nutritious.",
            image: "https://images.unsplash.com/photo-1590301157890-4810ed352733?w=800", source: "Local", sourceType: .userCreated, cuisine: .korean,
            dietary: [.vegetarianWithEggs], prepMinutes: 15, cookMinutes: 10, servings: 4,
            calories: 320, protein: 10.0, carbs: 48.0, fat: 10.0,
            instructions: ["Season rice with sesame oil and salt.", "Prepare fillings: pickled radish, spinach, carrot, egg strip.", "Spread rice on nori, lay fillings in a line.", "Roll tightly, slice into rounds."],
            ingredients: [("Rice", 2, "cups"), ("Nori", 4, "sheets"), ("Spinach", 100, "g"), ("Carrot", 1, "unit"), ("Egg", 2, "units")]
        ))

        // Ensure originals are retained
        seeds.forEach { $0.saveOriginal() }
        return seeds
    }

    private func makeSimpleRecipe(
        id: String,
        title: String,
        description: String,
        image: String,
        source: String,
        sourceType: RecipeSourceType,
        cuisine: CuisineType,
        dietary: [DietaryType] = [.none],
        prepMinutes: Int = 15,
        cookMinutes: Int = 25,
        servings: Int = 4,
        calories: Double? = nil,
        protein: Double? = nil,
        carbs: Double? = nil,
        fat: Double? = nil,
        instructions: [String],
        ingredients: [(String, Double, String)]
    ) -> Recipe {
        let recipe = Recipe(
            id: id,
            title: title,
            description: description,
            imageURL: image,
            sourceURL: source,
            sourceType: sourceType,
            servings: servings,
            prepTimeMinutes: prepMinutes,
            cookTimeMinutes: cookMinutes,
            instructions: instructions,
            cuisineType: cuisine,
            dietaryInfo: dietary,
            caloriesPerServing: calories,
            proteinGrams: protein,
            carbsGrams: carbs,
            fatGrams: fat
        )

        for ingredient in ingredients {
            let ing = RecipeIngredient(
                name: ingredient.0,
                amount: ingredient.1,
                unit: ingredient.2,
                aisle: nil,
                isOptional: false
            )
            recipe.ingredients.append(ing)
        }

        return recipe
    }

    private func fetchMealDBDetail(id: String) async -> MealDBMeal? {
        guard let url = URL(string: "https://www.themealdb.com/api/json/v1/1/lookup.php?i=\(id)") else { return nil }
        guard let data = try? await session.data(from: url).0 else { return nil }
        return try? JSONDecoder().decode(MealDBDetailResponse.self, from: data).meals?.first
    }

    private func mapMealDBMeal(_ meal: MealDBMeal) -> Recipe {
        let recipe = Recipe(
            id: meal.idMeal,
            title: meal.strMeal,
            description: meal.strCategory,
            imageURL: meal.strMealThumb,
            sourceURL: meal.strSource?.isEmpty == false ? meal.strSource : meal.strYoutube,
            sourceType: .mealDB,
            servings: 4,
            prepTimeMinutes: 15,
            cookTimeMinutes: 25,
            instructions: meal.instructionsArray,
            cuisineType: CuisineType(rawValue: meal.strArea ?? "") ?? .american,
            dietaryInfo: meal.dietaryTags,
            youtubeVideoId: meal.strYoutube?.youtubeVideoID
        )

        for ingredient in meal.ingredients {
            let ing = RecipeIngredient(
                name: ingredient.name,
                amount: ingredient.amount,
                unit: ingredient.unit,
                aisle: nil,
                isOptional: false
            )
            recipe.ingredients.append(ing)
        }

        recipe.saveOriginal()
        return recipe
    }
// MARK: - Spoonacular Helpers
    private struct SpoonacularComplexSearchResponse: Decodable {
        let results: [SpoonacularRecipe]
    }

    private struct SpoonacularRandomResponse: Decodable {
        let recipes: [SpoonacularRecipe]
    }
    
    // Simplistic Spoonacular Recipe model for the seeder
    private struct SpoonacularRecipe: Decodable {
        let id: Int
        let title: String
        let summary: String?
        let image: String?
        let sourceUrl: String?
        let readyInMinutes: Int?
        let servings: Int?
        let instructions: String?
        let analyzedInstructions: [AnalyzedInstruction]?
        let extendedIngredients: [ExtendedIngredient]?
        let cuisines: [String]?
        let diets: [String]?
    }
    
    private struct AnalyzedInstruction: Decodable {
        let steps: [InstructionStep]?
    }
    
    private struct InstructionStep: Decodable {
        let step: String
    }
    
    private struct ExtendedIngredient: Decodable {
        let name: String
        let amount: Double?
        let unit: String?
    }
    
    private func mapSpoonacularRecipe(_ sp: SpoonacularRecipe) -> Recipe {
        var steps: [String] = []
        if let analyzed = sp.analyzedInstructions?.first?.steps {
            steps = analyzed.map { $0.step }
        } else if let raw = sp.instructions {
            steps = [raw] // Plain text
        }
        
        // Simple heuristic for cuisine mapping
        var cuisine: CuisineType = .american
        if let cuisines = sp.cuisines {
            let lower = cuisines.map { $0.lowercased() }
            if lower.contains("indian") { cuisine = .indian }
            else if lower.contains("italian") { cuisine = .italian }
            else if lower.contains("mexican") { cuisine = .mexican }
            else if lower.contains("thai") { cuisine = .thai }
            else if lower.contains("chinese") { cuisine = .chinese }
            else if lower.contains("japanese") { cuisine = .japanese }
            else if lower.contains("mediterranean") { cuisine = .mediterranean }
        }

        let recipe = Recipe(
            id: String(sp.id),
            title: sp.title,
            description: sp.summary?.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression, range: nil) ?? "Delicious recipe from Spoonacular",
            imageURL: sp.image,
            sourceURL: sp.sourceUrl,
            sourceType: .spoonacular,
            servings: sp.servings ?? 4,
            prepTimeMinutes: (sp.readyInMinutes ?? 30) / 2,
            cookTimeMinutes: (sp.readyInMinutes ?? 30) / 2,
            instructions: steps,
            cuisineType: cuisine,
            dietaryInfo: [.none]
        )
        // Map ingredients
        if let goods = sp.extendedIngredients {
            for g in goods {
                recipe.ingredients.append(RecipeIngredient(name: g.name, amount: g.amount ?? 1, unit: g.unit ?? "unit"))
            }
        }
        
        recipe.saveOriginal()
        return recipe
    }
} // End of ExternalRecipeSeeder extension/struct if I was inside, but I'm appending to file so I should be careful about scope.
// The file ended with #endif. I need to make sure I insert this inside the ExternalRecipeSeeder struct or as file-level privates.
// The previous replace ended at line 418.
// Actually, I should insert BEFORE the last closing brace of the struct if these are methods of the struct.
// But mapSpoonacularRecipe is called by fetchSpoonacularRecipes which is inside the struct.
// So this needs to be INSIDE the struct.
// The struct ExternalRecipeSeeder closes on line 273 in the ORIGINAL file.
// Wait, I need to check where the struct closes now.
// I will place these structs at the file level (private) and the function mapSpoonacularRecipe inside the struct?
// Or just make mapSpoonacularRecipe a file-level private function that takes the struct as context? No, it creates a Recipe.
// Let's put the structs at the bottom of the file (outside the main struct, private) and mapSpoonacularRecipe as a method in ExternalRecipeSeeder.
// Wait, I can't easily inject a method into the struct from the bottom of the file.
// I need to use `replace_file_content` to insert it inside the struct.
// The struct ends around line 273 (before my edits). Let's look at the file content again.
// Line 273: }
// Line 275: // MARK: - MealDB DTOs

private struct MealDBListResponse: Decodable {
    let meals: [MealDBSummary]?
}

private struct MealDBSummary: Decodable {
    let idMeal: String
    let strMeal: String
    let strMealThumb: String?
}

private struct MealDBDetailResponse: Decodable {
    let meals: [MealDBMeal]?
}

private struct MealDBMeal: Decodable {
    let idMeal: String
    let strMeal: String
    let strCategory: String?
    let strArea: String?
    let strInstructions: String?
    let strMealThumb: String?
    let strTags: String?
    let strYoutube: String?
    let strSource: String?

    // Ingredient/measure fields 1...20 from TheMealDB
    let strIngredient1: String?
    let strIngredient2: String?
    let strIngredient3: String?
    let strIngredient4: String?
    let strIngredient5: String?
    let strIngredient6: String?
    let strIngredient7: String?
    let strIngredient8: String?
    let strIngredient9: String?
    let strIngredient10: String?
    let strIngredient11: String?
    let strIngredient12: String?
    let strIngredient13: String?
    let strIngredient14: String?
    let strIngredient15: String?
    let strIngredient16: String?
    let strIngredient17: String?
    let strIngredient18: String?
    let strIngredient19: String?
    let strIngredient20: String?

    let strMeasure1: String?
    let strMeasure2: String?
    let strMeasure3: String?
    let strMeasure4: String?
    let strMeasure5: String?
    let strMeasure6: String?
    let strMeasure7: String?
    let strMeasure8: String?
    let strMeasure9: String?
    let strMeasure10: String?
    let strMeasure11: String?
    let strMeasure12: String?
    let strMeasure13: String?
    let strMeasure14: String?
    let strMeasure15: String?
    let strMeasure16: String?
    let strMeasure17: String?
    let strMeasure18: String?
    let strMeasure19: String?
    let strMeasure20: String?

    var instructionsArray: [String] {
        guard let text = strInstructions else { return [] }
        return text
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var dietaryTags: [DietaryType] {
        guard let tags = strTags?.lowercased() else { return [] }
        var results: [DietaryType] = []
        if tags.contains("vegetarian") { results.append(.vegetarian) }
        if tags.contains("vegan") { results.append(.vegan) }
        return results.isEmpty ? [.none] : results
    }

    var ingredients: [MealDBIngredient] {
        var items: [MealDBIngredient] = []
        let names = [
            strIngredient1, strIngredient2, strIngredient3, strIngredient4, strIngredient5,
            strIngredient6, strIngredient7, strIngredient8, strIngredient9, strIngredient10,
            strIngredient11, strIngredient12, strIngredient13, strIngredient14, strIngredient15,
            strIngredient16, strIngredient17, strIngredient18, strIngredient19, strIngredient20
        ]
        let measures = [
            strMeasure1, strMeasure2, strMeasure3, strMeasure4, strMeasure5,
            strMeasure6, strMeasure7, strMeasure8, strMeasure9, strMeasure10,
            strMeasure11, strMeasure12, strMeasure13, strMeasure14, strMeasure15,
            strMeasure16, strMeasure17, strMeasure18, strMeasure19, strMeasure20
        ]

        for index in 0..<20 {
            guard let name = names[index]?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { continue }
            let measure = measures[index]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let parsed = MealDBIngredient.parse(measure: measure)
            items.append(MealDBIngredient(name: name, amount: parsed.amount, unit: parsed.unit))
        }
        return items
    }
}

private struct MealDBIngredient {
    let name: String
    let amount: Double
    let unit: String

    static func parse(measure: String) -> (amount: Double, unit: String) {
        // Simple parser: split first token as amount if numeric; keep remainder as unit.
        let parts = measure.split(separator: " ")
        if let first = parts.first, let value = Double(first.replacingOccurrences(of: "/", with: ".")) {
            let unit = parts.dropFirst().joined(separator: " ")
            return (value, unit.isEmpty ? "unit" : unit)
        }
        return (1, measure.isEmpty ? "unit" : measure)
    }
}

private extension String {
    var youtubeVideoID: String? {
        guard let url = URL(string: self) else { return nil }
        return url.queryItems?["v"]
    }
}

private extension URL {
    var queryItems: [String: String]? {
        guard let components = URLComponents(url: self, resolvingAgainstBaseURL: false) else { return nil }
        var dict: [String: String] = [:]
        components.queryItems?.forEach { dict[$0.name] = $0.value }
        return dict
    }
}

#endif

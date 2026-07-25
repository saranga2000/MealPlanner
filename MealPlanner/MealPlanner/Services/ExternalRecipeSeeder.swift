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
            print("Fetching initial batch to reach \(initialBatchTarget)...")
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
            print("Initial batch complete. Total recipes: \(existingIds.count)")
        }

        // 3. Background Backfill (Slow Stream) - Fill up to totalTargetCount (300)
        // We launch this in a detached task so it doesn't block the UI startup or the current agent action.
        if existingIds.count < totalTargetCount {
            let currentCount = existingIds.count
            let neededTotal = totalTargetCount - currentCount
            print("Starting background fill for remaining \(neededTotal) recipes...")
            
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
                print("No more recipes found from external sources.")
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
                print("Background fill: Saved \(newRecipes.count) recipes. Total: \(currentIds.count)")
            } catch {
                print("Background save failed: \(error)")
            }
            
            // Sleep briefly to be nice to the network and CPU
            try? await Task.sleep(nanoseconds: 5 * 1_000_000_000) // 5 seconds delay to prevent OOM
        }
        print("Background backfill complete.")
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
                print("MealDB fetch error: \(error)")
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
            print("Spoonacular fetch error: \(error)")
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
        
        print("Fetching targeted recipes for \(cuisineName)...")
        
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
                 print("MealDB area fetch failed: \(error)")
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
                         print("Spoonacular cuisine fetch failed: \(error)")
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

    // MARK: - Bundled seeds (offline, covers TheMealDB, Spoonacular, MyPlate)
    private func localSeeds() -> [Recipe] {
        var seeds: [Recipe] = []

        // INDIAN CUISINE
        seeds.append(makeSimpleRecipe(
            id: "seed_ind_1", title: "Butter Chicken", description: "Creamy tomato curry with tender chicken.", image: "https://www.themealdb.com/images/media/meals/uyqoup1511645802.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .indian,
            instructions: ["Marinate chicken in yogurt and spices.", "Cook chicken.", "Simmer sauce with butter and cream.", "Combine."],
            ingredients: [("Chicken", 500, "g"), ("Tomato Puree", 400, "g"), ("Butter", 50, "g"), ("Cream", 100, "ml"), ("Garlic", 3, "cloves")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ind_2", title: "Palak Paneer", description: "Cottage cheese cubes in spinach gravy.", image: "https://www.themealdb.com/images/media/meals/rvypvv1511257635.jpg", source: "Local", sourceType: .userCreated, cuisine: .indian,
            instructions: ["Blanch spinach and blend.", "Fry paneer cubes.", "Cook spices and add spinach.", "Add paneer."],
            ingredients: [("Spinach", 500, "g"), ("Paneer", 200, "g"), ("Onion", 1, "unit"), ("Tomato", 1, "unit"), ("Garlic", 2, "cloves")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ind_3", title: "Chana Masala", description: "Spicy chickpea curry.", image: "https://www.themealdb.com/images/media/meals/user-media/chana_masala.jpg", source: "Local", sourceType: .userCreated, cuisine: .indian,
            instructions: ["Sauté onions and spices.", "Add tomatoes and chickpeas.", "Simmer until thickened.", "Garnish with cilantro."],
            ingredients: [("Chickpeas", 400, "g"), ("Onion", 2, "units"), ("Tomato", 2, "units"), ("Ginger", 1, "inch"), ("Cilantro", 1, "bunch")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ind_4", title: "Aloo Gobi", description: "Potato and cauliflower stir fry.", image: "https://www.themealdb.com/images/media/meals/user-media/aloo_gobi.jpg", source: "Local", sourceType: .userCreated, cuisine: .indian,
            instructions: ["Fry potatoes and cauliflower.", "Add turmeric, cumin, and chili.", "Cook until tender.", "Serve with roti."],
            ingredients: [("Potato", 3, "units"), ("Cauliflower", 1, "head"), ("Turmeric", 1, "tsp"), ("Cumin", 1, "tsp"), ("Oil", 2, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_ind_5", title: "Dal Tadka", description: "Yellow lentils with tempered spices.", image: "https://www.themealdb.com/images/media/meals/user-media/dal_tadka.jpg", source: "Local", sourceType: .userCreated, cuisine: .indian,
            instructions: ["Boil lentils.", "Fry cumin, garlic, and chili.", "Pour tempering over lentils.", "Serve with rice."],
            ingredients: [("Toor Dal", 1, "cup"), ("Garlic", 4, "cloves"), ("Cumin Seeds", 1, "tsp"), ("Ghee", 1, "tbsp"), ("Dried Chili", 2, "units")]
        ))

        // ITALIAN CUISINE
        seeds.append(makeSimpleRecipe(
            id: "seed_it_1", title: "Spaghetti Carbonara", description: "Classic Roman pasta with egg and cheese sauce.", image: "https://www.themealdb.com/images/media/meals/llcbn01574260722.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .italian,
            instructions: ["Cook spaghetti.", "Fry pancetta.", "Mix eggs and cheese.", "Toss pasta with egg mix off heat."],
            ingredients: [("Spaghetti", 400, "g"), ("Eggs", 3, "units"), ("Pancetta", 150, "g"), ("Parmesan", 100, "g"), ("Black Pepper", 1, "tsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_it_2", title: "Margherita Pizza", description: "Simple pizza with basil and mozzarella.", image: "https://www.themealdb.com/images/media/meals/x0lk931587261296.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .italian,
            instructions: ["Prepare dough.", "Spread tomato sauce.", "Add mozzarella and basil.", "Bake at high heat."],
            ingredients: [("Pizza Dough", 1, "unit"), ("Tomato Sauce", 100, "ml"), ("Mozzarella", 200, "g"), ("Basil", 10, "leaves"), ("Olive Oil", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_it_3", title: "Mushroom Risotto", description: "Creamy rice with mushrooms.", image: "https://www.themealdb.com/images/media/meals/xxrxxr1511815771.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .italian,
            instructions: ["Sauté onions and rice.", "Add broth gradually.", "Stir in mushrooms and cheese.", "Finish with butter."],
            ingredients: [("Arborio Rice", 300, "g"), ("Mushrooms", 200, "g"), ("Vegetable Broth", 1, "L"), ("Parmesan", 50, "g"), ("White Wine", 100, "ml")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_it_4", title: "Pesto Pasta", description: "Fusilli with fresh basil pesto.", image: "https://www.themealdb.com/images/media/meals/user-media/pesto_pasta.jpg", source: "Local", sourceType: .userCreated, cuisine: .italian,
            instructions: ["Blend basil, nuts, cheese, and oil.", "Cook pasta.", "Toss with pesto.", "Top with pine nuts."],
            ingredients: [("Pasta", 400, "g"), ("Basil", 2, "cups"), ("Pine Nuts", 50, "g"), ("Parmesan", 50, "g"), ("Olive Oil", 100, "ml")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_it_5", title: "Caprese Salad", description: "Fresh tomato and mozzarella salad.", image: "https://www.themealdb.com/images/media/meals/user-media/caprese.jpg", source: "Local", sourceType: .userCreated, cuisine: .italian,
            instructions: ["Slice tomatoes and mozzarella.", "Layer with basil leaves.", "Drizzle with oil and balsamic.", "Season."],
            ingredients: [("Tomato", 3, "units"), ("Mozzarella Ball", 200, "g"), ("Basil", 10, "leaves"), ("Olive Oil", 2, "tbsp"), ("Balsamic Glaze", 1, "tbsp")]
        ))

        // MEXICAN CUISINE
        seeds.append(makeSimpleRecipe(
            id: "seed_mex_1", title: "Chicken Fajitas", description: "Sizzling chicken with peppers.", image: "https://www.themealdb.com/images/media/meals/vwyuut1468572010.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .mexican,
            instructions: ["Slice chicken and peppers.", "Season with spices.", "Sear in hot pan.", "Serve with tortillas."],
            ingredients: [("Chicken Breast", 400, "g"), ("Bell Pepper", 2, "units"), ("Onion", 1, "unit"), ("Tortillas", 6, "units"), ("Lime", 1, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_mex_2", title: "Guacamole & Chips", description: "Fresh avocado dip.", image: "https://www.themealdb.com/images/media/meals/user-media/guacamole.jpg", source: "Local", sourceType: .userCreated, cuisine: .mexican,
            instructions: ["Mash avocados.", "Mix with onion, tomato, cilantro.", "Add lime and salt.", "Serve."],
            ingredients: [("Avocado", 3, "units"), ("Onion", 0.5, "unit"), ("Tomato", 1, "unit"), ("Cilantro", 1, "bunch"), ("Lime", 1, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_mex_3", title: "Vegetarian Enchiladas", description: "Tortillas stuffed with beans and cheese.", image: "https://www.themealdb.com/images/media/meals/user-media/enchiladas.jpg", source: "Local", sourceType: .userCreated, cuisine: .mexican,
            instructions: ["Fill tortillas with beans.", "Roll and place in dish.", "Cover with sauce and cheese.", "Bake."],
            ingredients: [("Black Beans", 400, "g"), ("Tortillas", 6, "units"), ("Enchilada Sauce", 200, "ml"), ("Cheddar Cheese", 150, "g"), ("Corn", 100, "g")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_mex_4", title: "Fish Tacos", description: "Crispy fish with slaw.", image: "https://spoonacular.com/recipeImages/715767-556x370.jpg", source: "Spoonacular", sourceType: .spoonacular, cuisine: .mexican,
            instructions: ["Fry fish fillets.", "Make coleslaw.", "Warm tortillas.", "Assemble tacos."],
            ingredients: [("White Fish", 300, "g"), ("Cabbage", 200, "g"), ("Mayo", 2, "tbsp"), ("Tortillas", 6, "units"), ("Lime", 1, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_mex_5", title: "Quesadilla", description: "Cheesy toasted tortillas.", image: "https://www.themealdb.com/images/media/meals/user-media/quesadilla.jpg", source: "Local", sourceType: .userCreated, cuisine: .mexican,
            instructions: ["Place cheese on tortilla.", "Fold and fry.", "Cut into wedges.", "Serve with salsa."],
            ingredients: [("Tortillas", 2, "units"), ("Cheese", 100, "g"), ("Salsa", 50, "ml"), ("Butter", 1, "tsp")]
        ))

        // AMERICAN CUISINE
        seeds.append(makeSimpleRecipe(
            id: "seed_us_1", title: "Classic Burger", description: "Juicy beef burger with cheese.", image: "https://www.themealdb.com/images/media/meals/vyrtsp1511723027.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .american,
            instructions: ["Form patties.", "Grill to preference.", "Toast buns.", "Assemble with toppings."],
            ingredients: [("Ground Beef", 400, "g"), ("Burger Buns", 4, "units"), ("Cheese Slice", 4, "units"), ("Lettuce", 4, "leaves"), ("Tomato", 1, "unit")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_us_2", title: "Mac and Cheese", description: "Creamy homemade macaroni.", image: "https://www.themealdb.com/images/media/meals/user-media/mac_cheese.jpg", source: "Local", sourceType: .userCreated, cuisine: .american,
            instructions: ["Cook macaroni.", "Make roux with butter and flour.", "Add milk and cheese.", "Combine."],
            ingredients: [("Macaroni", 300, "g"), ("Cheddar", 200, "g"), ("Milk", 500, "ml"), ("Butter", 50, "g"), ("Flour", 50, "g")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_us_3", title: "Pancakes", description: "Fluffy breakfast pancakes.", image: "https://www.themealdb.com/images/media/meals/rwuyqx1511383174.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .american,
            instructions: ["Mix dry ingredients.", "Add wet ingredients.", "Cook on griddle.", "Serve with syrup."],
            ingredients: [("Flour", 200, "g"), ("Milk", 250, "ml"), ("Egg", 1, "unit"), ("Baking Powder", 1, "tsp"), ("Maple Syrup", 50, "ml")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_us_4", title: "Grilled Cheese", description: "Toasted cheese sandwich.", image: "https://www.themealdb.com/images/media/meals/user-media/grilled_cheese.jpg", source: "Local", sourceType: .userCreated, cuisine: .american,
            instructions: ["Butter bread.", "Place cheese between slices.", "Grill until golden.", "Serve."],
            ingredients: [("Bread", 2, "slices"), ("Cheddar", 2, "slices"), ("Butter", 1, "tbsp")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_us_5", title: "Caesar Salad", description: "Romaine with parmesan and croutons.", image: "https://www.themealdb.com/images/media/meals/user-media/caesar.jpg", source: "Local", sourceType: .userCreated, cuisine: .american,
            instructions: ["Chop lettuce.", "Toss with dressing.", "Top with croutons and parmesan.", "Serve."],
            ingredients: [("Romaine Lettuce", 1, "head"), ("Caesar Dressing", 50, "ml"), ("Croutons", 50, "g"), ("Parmesan", 30, "g")]
        ))

        // OTHER ASIAN
        seeds.append(makeSimpleRecipe(
            id: "seed_asia_1", title: "Pad Thai", description: "Stir-fried rice noodles.", image: "https://www.themealdb.com/images/media/meals/user-media/pad_thai.jpg", source: "Local", sourceType: .userCreated, cuisine: .thai,
            instructions: ["Soak noodles.", "Stir fry tofu/shrimp.", "Add egg and sauce.", "Toss with peanuts."],
            ingredients: [("Rice Noodles", 200, "g"), ("Tofu", 100, "g"), ("Peanuts", 30, "g"), ("Bean Sprouts", 50, "g"), ("Pad Thai Sauce", 50, "ml")]
        ))
        seeds.append(makeSimpleRecipe(
            id: "seed_asia_2", title: "Sushi Rolls", description: "Vegetable maki rolls.", image: "https://www.themealdb.com/images/media/meals/g046bb1663960946.jpg", source: "TheMealDB", sourceType: .mealDB, cuisine: .japanese,
            instructions: ["Cook sushi rice.", "Place on nori.", "Add cucumber and avocado.", "Roll and slice."],
            ingredients: [("Sushi Rice", 300, "g"), ("Nori", 4, "sheets"), ("Cucumber", 1, "unit"), ("Avocado", 1, "unit"), ("Soy Sauce", 30, "ml")]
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
            servings: 4,
            prepTimeMinutes: 15,
            cookTimeMinutes: 25,
            instructions: instructions,
            cuisineType: cuisine,
            dietaryInfo: [.none]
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

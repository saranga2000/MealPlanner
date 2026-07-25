import Foundation

// MARK: - Common Ingredient Model
struct CommonIngredient: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let category: IngredientCategory
    let unit: String
    var isVegetarian: Bool? = nil // nil means suitable for both
    var isSelected: Bool = true
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(name.lowercased())
    }
    
    static func == (lhs: CommonIngredient, rhs: CommonIngredient) -> Bool {
        lhs.name.lowercased() == rhs.name.lowercased()
    }
}

// MARK: - Common Ingredients Service
/// Provides pre-populated ingredient lists based on cuisine and dietary preferences
final class CommonIngredientsService {
    
    // MARK: - Get Starter Kit
    
    static func getStarterKit(
        cuisines: [CuisineType],
        dietaryRestrictions: [DietaryType]
    ) -> [CommonIngredient] {
        var ingredients: [CommonIngredient] = []
        
        // Always add universal basics
        ingredients.append(contentsOf: universalBasics)
        
        // Add cuisine-specific ingredients
        for cuisine in cuisines {
            let cuisineIngredients = ingredientsFor(cuisine: cuisine)
            ingredients.append(contentsOf: cuisineIngredients)
        }
        
        // Filter based on dietary restrictions
        ingredients = filterByDiet(ingredients, restrictions: dietaryRestrictions)
        
        // Remove duplicates (keep first occurrence)
        var seen = Set<String>()
        ingredients = ingredients.filter { ingredient in
            let key = ingredient.name.lowercased()
            if seen.contains(key) {
                return false
            }
            seen.insert(key)
            return true
        }
        
        return ingredients.sorted { $0.category.rawValue < $1.category.rawValue }
    }
    
    // MARK: - Universal Basics
    
    static let universalBasics: [CommonIngredient] = [
        // Pantry Staples
        CommonIngredient(name: "Salt", category: .spices, unit: "container"),
        CommonIngredient(name: "Black Pepper", category: .spices, unit: "container"),
        CommonIngredient(name: "Sugar", category: .pantryStaple, unit: "kg"),
        CommonIngredient(name: "All-Purpose Flour", category: .grains, unit: "kg"),
        
        // Oils & Condiments
        CommonIngredient(name: "Vegetable Oil", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Olive Oil", category: .condiments, unit: "bottle"),
        
        // Basic Produce
        CommonIngredient(name: "Onions", category: .produce, unit: "kg"),
        CommonIngredient(name: "Garlic", category: .produce, unit: "head"),
        CommonIngredient(name: "Ginger", category: .produce, unit: "piece"),
    ]
    
    // MARK: - Cuisine Specific Ingredients
    
    private static func ingredientsFor(cuisine: CuisineType) -> [CommonIngredient] {
        switch cuisine {
        case .indian:
            return indianIngredients
        case .italian:
            return italianIngredients
        case .mexican:
            return mexicanIngredients
        case .chinese:
            return chineseIngredients
        case .japanese:
            return japaneseIngredients
        case .thai:
            return thaiIngredients
        case .mediterranean:
            return mediterraneanIngredients
        case .american:
            return americanIngredients
        case .french:
            return frenchIngredients
        case .korean:
            return koreanIngredients
        case .middleEastern:
            return middleEasternIngredients
        }
    }
    
    // MARK: - Indian Cuisine
    
    static let indianIngredients: [CommonIngredient] = [
        // Staples - Grains & Flours
        CommonIngredient(name: "Basmati Rice", category: .grains, unit: "kg"),
        CommonIngredient(name: "Wheat Flour (Atta)", category: .grains, unit: "kg"),
        CommonIngredient(name: "Chickpea Flour (Besan)", category: .grains, unit: "kg"),
        CommonIngredient(name: "Semolina (Sooji/Rava)", category: .grains, unit: "kg"),
        CommonIngredient(name: "Rice Flour", category: .grains, unit: "kg"),
        
        // Staples - Lentils & Legumes
        CommonIngredient(name: "Toor Dal (Split Pigeon Peas)", category: .pantryStaple, unit: "kg"),
        CommonIngredient(name: "Chana Dal (Split Chickpeas)", category: .pantryStaple, unit: "kg"),
        CommonIngredient(name: "Moong Dal (Split Mung Beans)", category: .pantryStaple, unit: "kg"),
        CommonIngredient(name: "Masoor Dal (Red Lentils)", category: .pantryStaple, unit: "kg"),
        CommonIngredient(name: "Urad Dal (Black Gram)", category: .pantryStaple, unit: "kg"),
        CommonIngredient(name: "Rajma (Kidney Beans)", category: .pantryStaple, unit: "kg"),
        CommonIngredient(name: "Kabuli Chana (Chickpeas)", category: .pantryStaple, unit: "kg"),
        
        // Staples - Oils
        CommonIngredient(name: "Mustard Oil", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Sesame Oil (Gingelly)", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Coconut Oil", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Ghee (Clarified Butter)", category: .dairy, unit: "jar"),
        
        // Staples - Whole Spices
        CommonIngredient(name: "Cumin Seeds (Jeera)", category: .spices, unit: "container"),
        CommonIngredient(name: "Mustard Seeds", category: .spices, unit: "container"),
        CommonIngredient(name: "Coriander Seeds", category: .spices, unit: "container"),
        CommonIngredient(name: "Fenugreek Seeds (Methi)", category: .spices, unit: "container"),
        CommonIngredient(name: "Fennel Seeds (Saunf)", category: .spices, unit: "container"),
        CommonIngredient(name: "Cardamom (Elaichi)", category: .spices, unit: "container"),
        CommonIngredient(name: "Cloves (Laung)", category: .spices, unit: "container"),
        CommonIngredient(name: "Cinnamon Sticks (Dalchini)", category: .spices, unit: "container"),
        CommonIngredient(name: "Bay Leaves (Tej Patta)", category: .spices, unit: "container"),
        CommonIngredient(name: "Black Cardamom", category: .spices, unit: "container"),
        CommonIngredient(name: "Star Anise", category: .spices, unit: "container"),
        CommonIngredient(name: "Dried Red Chilies", category: .spices, unit: "pack"),
        
        // Staples - Ground Spices
        CommonIngredient(name: "Turmeric Powder (Haldi)", category: .spices, unit: "container"),
        CommonIngredient(name: "Red Chili Powder", category: .spices, unit: "container"),
        CommonIngredient(name: "Coriander Powder (Dhania)", category: .spices, unit: "container"),
        CommonIngredient(name: "Cumin Powder", category: .spices, unit: "container"),
        CommonIngredient(name: "Garam Masala", category: .spices, unit: "container"),
        CommonIngredient(name: "Chaat Masala", category: .spices, unit: "container"),
        CommonIngredient(name: "Kashmiri Red Chili Powder", category: .spices, unit: "container"),
        CommonIngredient(name: "Amchur (Dry Mango Powder)", category: .spices, unit: "container"),
        CommonIngredient(name: "Asafoetida (Hing)", category: .spices, unit: "container"),
        
        // Staples - Ready Masalas
        CommonIngredient(name: "Pav Bhaji Masala", category: .spices, unit: "container"),
        CommonIngredient(name: "Biryani Masala", category: .spices, unit: "container"),
        CommonIngredient(name: "Sambar Powder", category: .spices, unit: "container"),
        CommonIngredient(name: "Rasam Powder", category: .spices, unit: "container"),
        CommonIngredient(name: "Chole Masala", category: .spices, unit: "container"),
        CommonIngredient(name: "Kitchen King Masala", category: .spices, unit: "container"),
        
        // Staples - Other Pantry Items
        CommonIngredient(name: "Tamarind Paste", category: .condiments, unit: "jar"),
        CommonIngredient(name: "Jaggery (Gur)", category: .pantryStaple, unit: "pack"),
        CommonIngredient(name: "Papad", category: .pantryStaple, unit: "pack"),
        CommonIngredient(name: "Pickle (Achar)", category: .condiments, unit: "jar"),
        CommonIngredient(name: "Coconut (Desiccated)", category: .pantryStaple, unit: "pack"),
        CommonIngredient(name: "Cashews", category: .pantryStaple, unit: "pack"),
        CommonIngredient(name: "Raisins", category: .pantryStaple, unit: "pack"),
        
        // Produce - Fresh Vegetables
        CommonIngredient(name: "Green Chilies", category: .produce, unit: "pack"),
        CommonIngredient(name: "Fresh Coriander (Cilantro)", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Fresh Curry Leaves", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Fresh Mint Leaves", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Roma Tomatoes", category: .produce, unit: "kg"),
        CommonIngredient(name: "Potatoes", category: .produce, unit: "kg"),
        CommonIngredient(name: "Cauliflower", category: .produce, unit: "head"),
        CommonIngredient(name: "Green Peas", category: .produce, unit: "pack"),
        CommonIngredient(name: "Spinach (Palak)", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Okra (Bhindi)", category: .produce, unit: "pack"),
        CommonIngredient(name: "Eggplant (Baingan)", category: .produce, unit: "pcs"),
        CommonIngredient(name: "Drumsticks", category: .produce, unit: "pack"),
        CommonIngredient(name: "Bottle Gourd (Lauki)", category: .produce, unit: "pcs"),
        CommonIngredient(name: "Bitter Gourd (Karela)", category: .produce, unit: "pack"),
        CommonIngredient(name: "Lemon", category: .produce, unit: "pcs"),
        
        // Dairy
        CommonIngredient(name: "Paneer", category: .dairy, unit: "g"),
        CommonIngredient(name: "Yogurt (Dahi)", category: .dairy, unit: "container"),
    ]
    
    // MARK: - Italian Cuisine
    
    static let italianIngredients: [CommonIngredient] = [
        // Staples
        CommonIngredient(name: "Spaghetti", category: .grains, unit: "pack"),
        CommonIngredient(name: "Penne", category: .grains, unit: "pack"),
        CommonIngredient(name: "Arborio Rice", category: .grains, unit: "pack"),
        CommonIngredient(name: "Extra Virgin Olive Oil", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Canned San Marzano Tomatoes", category: .pantryStaple, unit: "can"),
        CommonIngredient(name: "Tomato Paste", category: .pantryStaple, unit: "can"),
        CommonIngredient(name: "Dried Oregano", category: .spices, unit: "container"),
        CommonIngredient(name: "Dried Basil", category: .spices, unit: "container"),
        CommonIngredient(name: "Red Pepper Flakes", category: .spices, unit: "container"),
        CommonIngredient(name: "Italian Seasoning", category: .spices, unit: "container"),
        CommonIngredient(name: "Balsamic Vinegar", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Capers", category: .condiments, unit: "jar"),
        CommonIngredient(name: "Anchovies", category: .pantryStaple, unit: "can", isVegetarian: false),
        CommonIngredient(name: "Pine Nuts", category: .pantryStaple, unit: "pack"),
        
        // Produce
        CommonIngredient(name: "Fresh Basil", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Fresh Rosemary", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Fresh Thyme", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Cherry Tomatoes", category: .produce, unit: "pack"),
        CommonIngredient(name: "Zucchini", category: .produce, unit: "pcs"),
        CommonIngredient(name: "Bell Peppers", category: .produce, unit: "pcs"),
        
        // Dairy
        CommonIngredient(name: "Parmesan Cheese", category: .dairy, unit: "g"),
        CommonIngredient(name: "Mozzarella", category: .dairy, unit: "g"),
        CommonIngredient(name: "Ricotta", category: .dairy, unit: "container"),
        CommonIngredient(name: "Mascarpone", category: .dairy, unit: "container"),
    ]
    
    // MARK: - Mexican Cuisine
    
    static let mexicanIngredients: [CommonIngredient] = [
        // Staples
        CommonIngredient(name: "Corn Tortillas", category: .grains, unit: "pack"),
        CommonIngredient(name: "Flour Tortillas", category: .grains, unit: "pack"),
        CommonIngredient(name: "Black Beans", category: .pantryStaple, unit: "can"),
        CommonIngredient(name: "Pinto Beans", category: .pantryStaple, unit: "can"),
        CommonIngredient(name: "Long Grain Rice", category: .grains, unit: "kg"),
        CommonIngredient(name: "Cumin", category: .spices, unit: "container"),
        CommonIngredient(name: "Chili Powder", category: .spices, unit: "container"),
        CommonIngredient(name: "Chipotle in Adobo", category: .condiments, unit: "can"),
        CommonIngredient(name: "Taco Seasoning", category: .spices, unit: "pack"),
        CommonIngredient(name: "Dried Oregano (Mexican)", category: .spices, unit: "container"),
        CommonIngredient(name: "Enchilada Sauce", category: .condiments, unit: "can"),
        CommonIngredient(name: "Salsa Verde", category: .condiments, unit: "jar"),
        
        // Produce
        CommonIngredient(name: "Jalapeños", category: .produce, unit: "pack"),
        CommonIngredient(name: "Serrano Peppers", category: .produce, unit: "pack"),
        CommonIngredient(name: "Fresh Cilantro", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Limes", category: .produce, unit: "pack"),
        CommonIngredient(name: "Avocados", category: .produce, unit: "pcs"),
        CommonIngredient(name: "Tomatillos", category: .produce, unit: "pack"),
        CommonIngredient(name: "White Onion", category: .produce, unit: "pcs"),
        
        // Dairy
        CommonIngredient(name: "Queso Fresco", category: .dairy, unit: "g"),
        CommonIngredient(name: "Cotija Cheese", category: .dairy, unit: "g"),
        CommonIngredient(name: "Mexican Crema", category: .dairy, unit: "container"),
    ]
    
    // MARK: - Chinese Cuisine
    
    static let chineseIngredients: [CommonIngredient] = [
        // Staples
        CommonIngredient(name: "Jasmine Rice", category: .grains, unit: "kg"),
        CommonIngredient(name: "Rice Noodles", category: .grains, unit: "pack"),
        CommonIngredient(name: "Soy Sauce (Light)", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Soy Sauce (Dark)", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Oyster Sauce", category: .condiments, unit: "bottle", isVegetarian: false),
        CommonIngredient(name: "Sesame Oil", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Rice Vinegar", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Shaoxing Wine", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Hoisin Sauce", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Chili Bean Paste (Doubanjiang)", category: .condiments, unit: "jar"),
        CommonIngredient(name: "Five Spice Powder", category: .spices, unit: "container"),
        CommonIngredient(name: "White Pepper", category: .spices, unit: "container"),
        CommonIngredient(name: "Cornstarch", category: .pantryStaple, unit: "pack"),
        CommonIngredient(name: "Dried Shiitake Mushrooms", category: .pantryStaple, unit: "pack"),
        
        // Produce
        CommonIngredient(name: "Bok Choy", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Napa Cabbage", category: .produce, unit: "head"),
        CommonIngredient(name: "Green Onions (Scallions)", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Bean Sprouts", category: .produce, unit: "pack"),
        CommonIngredient(name: "Fresh Ginger", category: .produce, unit: "piece"),
        CommonIngredient(name: "Snow Peas", category: .produce, unit: "pack"),
        
        // Protein
        CommonIngredient(name: "Firm Tofu", category: .protein, unit: "pack"),
    ]
    
    // MARK: - Japanese Cuisine
    
    static let japaneseIngredients: [CommonIngredient] = [
        // Staples
        CommonIngredient(name: "Japanese Short Grain Rice", category: .grains, unit: "kg"),
        CommonIngredient(name: "Sushi Rice", category: .grains, unit: "kg"),
        CommonIngredient(name: "Soy Sauce (Shoyu)", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Mirin", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Sake (Cooking)", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Rice Vinegar", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Miso Paste (White)", category: .condiments, unit: "container"),
        CommonIngredient(name: "Miso Paste (Red)", category: .condiments, unit: "container"),
        CommonIngredient(name: "Dashi Powder", category: .pantryStaple, unit: "pack"),
        CommonIngredient(name: "Nori Sheets", category: .pantryStaple, unit: "pack"),
        CommonIngredient(name: "Panko Breadcrumbs", category: .pantryStaple, unit: "pack"),
        CommonIngredient(name: "Sesame Seeds", category: .spices, unit: "container"),
        CommonIngredient(name: "Wasabi", category: .condiments, unit: "tube"),
        CommonIngredient(name: "Pickled Ginger", category: .condiments, unit: "jar"),
        CommonIngredient(name: "Tonkatsu Sauce", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Japanese Mayonnaise", category: .condiments, unit: "bottle"),
        
        // Produce
        CommonIngredient(name: "Daikon Radish", category: .produce, unit: "pcs"),
        CommonIngredient(name: "Shiso Leaves", category: .produce, unit: "pack"),
        CommonIngredient(name: "Edamame", category: .produce, unit: "pack"),
        CommonIngredient(name: "Enoki Mushrooms", category: .produce, unit: "pack"),
        CommonIngredient(name: "Shiitake Mushrooms", category: .produce, unit: "pack"),
    ]
    
    // MARK: - Thai Cuisine
    
    static let thaiIngredients: [CommonIngredient] = [
        // Staples
        CommonIngredient(name: "Jasmine Rice", category: .grains, unit: "kg"),
        CommonIngredient(name: "Rice Noodles (Pad Thai)", category: .grains, unit: "pack"),
        CommonIngredient(name: "Coconut Milk", category: .pantryStaple, unit: "can"),
        CommonIngredient(name: "Fish Sauce", category: .condiments, unit: "bottle", isVegetarian: false),
        CommonIngredient(name: "Thai Soy Sauce", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Oyster Sauce", category: .condiments, unit: "bottle", isVegetarian: false),
        CommonIngredient(name: "Red Curry Paste", category: .condiments, unit: "jar"),
        CommonIngredient(name: "Green Curry Paste", category: .condiments, unit: "jar"),
        CommonIngredient(name: "Yellow Curry Paste", category: .condiments, unit: "jar"),
        CommonIngredient(name: "Tamarind Paste", category: .condiments, unit: "jar"),
        CommonIngredient(name: "Palm Sugar", category: .pantryStaple, unit: "pack"),
        CommonIngredient(name: "Dried Shrimp", category: .pantryStaple, unit: "pack", isVegetarian: false),
        
        // Produce
        CommonIngredient(name: "Thai Basil", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Lemongrass", category: .produce, unit: "stalks"),
        CommonIngredient(name: "Galangal", category: .produce, unit: "piece"),
        CommonIngredient(name: "Kaffir Lime Leaves", category: .produce, unit: "pack"),
        CommonIngredient(name: "Thai Chilies (Bird's Eye)", category: .produce, unit: "pack"),
        CommonIngredient(name: "Fresh Cilantro", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Bean Sprouts", category: .produce, unit: "pack"),
    ]
    
    // MARK: - Mediterranean Cuisine
    
    static let mediterraneanIngredients: [CommonIngredient] = [
        // Staples
        CommonIngredient(name: "Couscous", category: .grains, unit: "pack"),
        CommonIngredient(name: "Bulgur Wheat", category: .grains, unit: "pack"),
        CommonIngredient(name: "Chickpeas (Canned)", category: .pantryStaple, unit: "can"),
        CommonIngredient(name: "Lentils (Green)", category: .pantryStaple, unit: "pack"),
        CommonIngredient(name: "Extra Virgin Olive Oil", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Tahini", category: .condiments, unit: "jar"),
        CommonIngredient(name: "Hummus", category: .condiments, unit: "container"),
        CommonIngredient(name: "Kalamata Olives", category: .condiments, unit: "jar"),
        CommonIngredient(name: "Sun-Dried Tomatoes", category: .pantryStaple, unit: "jar"),
        CommonIngredient(name: "Dried Oregano", category: .spices, unit: "container"),
        CommonIngredient(name: "Sumac", category: .spices, unit: "container"),
        CommonIngredient(name: "Za'atar", category: .spices, unit: "container"),
        CommonIngredient(name: "Harissa Paste", category: .condiments, unit: "jar"),
        
        // Produce
        CommonIngredient(name: "Fresh Parsley", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Fresh Mint", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Fresh Dill", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Lemons", category: .produce, unit: "pcs"),
        CommonIngredient(name: "Cucumbers", category: .produce, unit: "pcs"),
        CommonIngredient(name: "Tomatoes", category: .produce, unit: "kg"),
        CommonIngredient(name: "Eggplant", category: .produce, unit: "pcs"),
        
        // Dairy
        CommonIngredient(name: "Feta Cheese", category: .dairy, unit: "g"),
        CommonIngredient(name: "Greek Yogurt", category: .dairy, unit: "container"),
    ]
    
    // MARK: - American Cuisine
    
    static let americanIngredients: [CommonIngredient] = [
        // Staples
        CommonIngredient(name: "All-Purpose Flour", category: .grains, unit: "kg"),
        CommonIngredient(name: "Baking Powder", category: .pantryStaple, unit: "container"),
        CommonIngredient(name: "Baking Soda", category: .pantryStaple, unit: "container"),
        CommonIngredient(name: "Brown Sugar", category: .pantryStaple, unit: "pack"),
        CommonIngredient(name: "Maple Syrup", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Ketchup", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Yellow Mustard", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Mayonnaise", category: .condiments, unit: "jar"),
        CommonIngredient(name: "BBQ Sauce", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Hot Sauce", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Worcestershire Sauce", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Ranch Dressing", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Canned Corn", category: .pantryStaple, unit: "can"),
        CommonIngredient(name: "Canned Green Beans", category: .pantryStaple, unit: "can"),
        
        // Produce
        CommonIngredient(name: "Russet Potatoes", category: .produce, unit: "kg"),
        CommonIngredient(name: "Sweet Corn", category: .produce, unit: "pcs"),
        CommonIngredient(name: "Iceberg Lettuce", category: .produce, unit: "head"),
        CommonIngredient(name: "Celery", category: .produce, unit: "bunch"),
        
        // Dairy
        CommonIngredient(name: "American Cheese", category: .dairy, unit: "pack"),
        CommonIngredient(name: "Cheddar Cheese", category: .dairy, unit: "g"),
        CommonIngredient(name: "Butter", category: .dairy, unit: "pack"),
        CommonIngredient(name: "Sour Cream", category: .dairy, unit: "container"),
    ]
    
    // MARK: - French Cuisine
    
    static let frenchIngredients: [CommonIngredient] = [
        // Staples
        CommonIngredient(name: "All-Purpose Flour", category: .grains, unit: "kg"),
        CommonIngredient(name: "Unsalted Butter", category: .dairy, unit: "pack"),
        CommonIngredient(name: "Dijon Mustard", category: .condiments, unit: "jar"),
        CommonIngredient(name: "White Wine Vinegar", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Herbes de Provence", category: .spices, unit: "container"),
        CommonIngredient(name: "Tarragon (Dried)", category: .spices, unit: "container"),
        CommonIngredient(name: "Bay Leaves", category: .spices, unit: "container"),
        CommonIngredient(name: "Capers", category: .condiments, unit: "jar"),
        CommonIngredient(name: "Cornichons", category: .condiments, unit: "jar"),
        CommonIngredient(name: "White Wine (Cooking)", category: .condiments, unit: "bottle"),
        
        // Produce
        CommonIngredient(name: "Shallots", category: .produce, unit: "pack"),
        CommonIngredient(name: "Leeks", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Fresh Tarragon", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Fresh Chives", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Mushrooms (Button)", category: .produce, unit: "pack"),
        CommonIngredient(name: "Haricots Verts", category: .produce, unit: "pack"),
        
        // Dairy
        CommonIngredient(name: "Gruyère Cheese", category: .dairy, unit: "g"),
        CommonIngredient(name: "Brie", category: .dairy, unit: "g"),
        CommonIngredient(name: "Crème Fraîche", category: .dairy, unit: "container"),
        CommonIngredient(name: "Heavy Cream", category: .dairy, unit: "container"),
    ]
    
    // MARK: - Korean Cuisine
    
    static let koreanIngredients: [CommonIngredient] = [
        // Staples
        CommonIngredient(name: "Short Grain Rice", category: .grains, unit: "kg"),
        CommonIngredient(name: "Gochujang (Red Pepper Paste)", category: .condiments, unit: "container"),
        CommonIngredient(name: "Gochugaru (Red Pepper Flakes)", category: .spices, unit: "pack"),
        CommonIngredient(name: "Doenjang (Soybean Paste)", category: .condiments, unit: "container"),
        CommonIngredient(name: "Soy Sauce", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Sesame Oil", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Rice Vinegar", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Mirin", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Sesame Seeds", category: .spices, unit: "container"),
        CommonIngredient(name: "Dried Seaweed (Gim)", category: .pantryStaple, unit: "pack"),
        CommonIngredient(name: "Glass Noodles (Dangmyeon)", category: .grains, unit: "pack"),
        CommonIngredient(name: "Kimchi", category: .condiments, unit: "jar"),
        
        // Produce
        CommonIngredient(name: "Korean Radish (Mu)", category: .produce, unit: "pcs"),
        CommonIngredient(name: "Napa Cabbage", category: .produce, unit: "head"),
        CommonIngredient(name: "Green Onions", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Perilla Leaves", category: .produce, unit: "pack"),
        CommonIngredient(name: "Korean Chili Peppers", category: .produce, unit: "pack"),
        CommonIngredient(name: "Bean Sprouts", category: .produce, unit: "pack"),
        CommonIngredient(name: "Zucchini", category: .produce, unit: "pcs"),
        
        // Protein
        CommonIngredient(name: "Firm Tofu", category: .protein, unit: "pack"),
    ]
    
    // MARK: - Middle Eastern Cuisine
    
    static let middleEasternIngredients: [CommonIngredient] = [
        // Staples
        CommonIngredient(name: "Basmati Rice", category: .grains, unit: "kg"),
        CommonIngredient(name: "Bulgur", category: .grains, unit: "pack"),
        CommonIngredient(name: "Pita Bread", category: .grains, unit: "pack"),
        CommonIngredient(name: "Chickpeas (Canned)", category: .pantryStaple, unit: "can"),
        CommonIngredient(name: "Lentils (Red)", category: .pantryStaple, unit: "pack"),
        CommonIngredient(name: "Tahini", category: .condiments, unit: "jar"),
        CommonIngredient(name: "Pomegranate Molasses", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Rose Water", category: .condiments, unit: "bottle"),
        CommonIngredient(name: "Za'atar", category: .spices, unit: "container"),
        CommonIngredient(name: "Sumac", category: .spices, unit: "container"),
        CommonIngredient(name: "Cumin", category: .spices, unit: "container"),
        CommonIngredient(name: "Coriander (Ground)", category: .spices, unit: "container"),
        CommonIngredient(name: "Cardamom", category: .spices, unit: "container"),
        CommonIngredient(name: "Baharat Spice", category: .spices, unit: "container"),
        CommonIngredient(name: "Dried Mint", category: .spices, unit: "container"),
        
        // Produce
        CommonIngredient(name: "Fresh Parsley", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Fresh Mint", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Fresh Dill", category: .produce, unit: "bunch"),
        CommonIngredient(name: "Lemons", category: .produce, unit: "pcs"),
        CommonIngredient(name: "Cucumbers", category: .produce, unit: "pcs"),
        CommonIngredient(name: "Tomatoes", category: .produce, unit: "kg"),
        CommonIngredient(name: "Eggplant", category: .produce, unit: "pcs"),
        CommonIngredient(name: "Pomegranate", category: .produce, unit: "pcs"),
        
        // Dairy
        CommonIngredient(name: "Labneh", category: .dairy, unit: "container"),
        CommonIngredient(name: "Halloumi", category: .dairy, unit: "g"),
        CommonIngredient(name: "Feta Cheese", category: .dairy, unit: "g"),
    ]
    
    // MARK: - Dietary Filtering
    
    private static func filterByDiet(_ ingredients: [CommonIngredient], restrictions: [DietaryType]) -> [CommonIngredient] {
        var filtered = ingredients
        
        for restriction in restrictions {
            switch restriction {
            case .vegetarian:
                // Strict vegetarian - no eggs
                filtered = filtered.filter { $0.isVegetarian != false }
                let eggItems = ["egg", "eggs"]
                filtered = filtered.filter { ingredient in
                    !eggItems.contains(where: { ingredient.name.lowercased().contains($0) })
                }
            case .vegetarianWithEggs:
                // Vegetarian but eggs allowed
                filtered = filtered.filter { $0.isVegetarian != false }
            case .vegan:
                filtered = filtered.filter { $0.isVegetarian != false && $0.category != .dairy }
                let eggItems = ["egg", "eggs"]
                filtered = filtered.filter { ingredient in
                    !eggItems.contains(where: { ingredient.name.lowercased().contains($0) })
                }
            case .glutenFree:
                // Remove obvious gluten items
                let glutenItems = ["flour", "pasta", "bread", "noodle", "wheat", "ramen", "couscous", "bulgur", "orzo", "spaghetti", "penne", "lasagna", "atta", "panko", "tortilla"]
                filtered = filtered.filter { ingredient in
                    !glutenItems.contains(where: { ingredient.name.lowercased().contains($0) })
                }
            case .dairyFree:
                filtered = filtered.filter { $0.category != .dairy }
            case .none:
                break
            }
        }
        
        return filtered
    }
}

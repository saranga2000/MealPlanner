import Foundation

enum CategoryInference {
    /// Infer IngredientCategory from an ingredient name using keyword matching.
    static func inferCategory(from name: String) -> IngredientCategory {
        let lowercased = name.lowercased()

        // Produce
        let produceKeywords = ["tomato", "onion", "garlic", "pepper", "carrot", "potato", "lettuce",
                               "spinach", "broccoli", "cauliflower", "cucumber", "celery", "mushroom",
                               "apple", "banana", "orange", "lemon", "lime", "avocado", "mango",
                               "berry", "grape", "melon", "pear", "peach", "plum", "kiwi", "papaya",
                               "pineapple", "coconut", "ginger", "herb", "cilantro", "parsley", "basil",
                               "mint", "thyme", "rosemary", "dill", "chive", "scallion", "leek",
                               "cabbage", "kale", "arugula", "zucchini", "squash", "eggplant", "corn",
                               "pea", "bean", "asparagus", "artichoke", "beet", "radish", "turnip"]

        if produceKeywords.contains(where: { lowercased.contains($0) }) {
            return .produce
        }

        // Dairy
        let dairyKeywords = ["milk", "cheese", "yogurt", "cream", "butter", "egg", "curd", "paneer",
                            "cottage", "ricotta", "mozzarella", "parmesan", "cheddar", "feta", "sour cream"]

        if dairyKeywords.contains(where: { lowercased.contains($0) }) {
            return .dairy
        }

        // Protein
        let proteinKeywords = ["chicken", "beef", "pork", "lamb", "fish", "salmon", "tuna", "shrimp",
                              "prawn", "crab", "lobster", "tofu", "tempeh", "seitan", "turkey",
                              "duck", "meat", "steak", "bacon", "sausage", "ham"]

        if proteinKeywords.contains(where: { lowercased.contains($0) }) {
            return .protein
        }

        // Grains
        let grainKeywords = ["rice", "pasta", "noodle", "bread", "flour", "oat", "quinoa", "barley",
                            "wheat", "couscous", "bulgur", "cereal", "tortilla", "pita", "naan",
                            "roti", "chapati"]

        if grainKeywords.contains(where: { lowercased.contains($0) }) {
            return .grains
        }

        // Spices
        let spiceKeywords = ["salt", "pepper", "cumin", "coriander", "turmeric", "paprika", "cinnamon",
                           "nutmeg", "clove", "cardamom", "bay leaf", "oregano", "chili", "cayenne",
                           "curry", "garam masala", "five spice", "saffron", "vanilla", "mustard seed"]

        if spiceKeywords.contains(where: { lowercased.contains($0) }) {
            return .spices
        }

        // Condiments
        let condimentKeywords = ["sauce", "ketchup", "mayonnaise", "mustard", "vinegar", "oil",
                                "soy sauce", "hot sauce", "sriracha", "salsa", "dressing",
                                "honey", "syrup", "jam", "jelly", "peanut butter", "tahini"]

        if condimentKeywords.contains(where: { lowercased.contains($0) }) {
            return .condiments
        }

        // Pantry Staples
        let pantryKeywords = ["canned", "can of", "dried", "lentil", "chickpea", "black bean",
                             "kidney bean", "coconut milk", "tomato paste", "broth", "stock",
                             "baking", "sugar", "yeast"]

        if pantryKeywords.contains(where: { lowercased.contains($0) }) {
            return .pantryStaple
        }

        // Frozen
        let frozenKeywords = ["frozen", "ice cream", "popsicle", "frozen vegetable", "frozen fruit"]

        if frozenKeywords.contains(where: { lowercased.contains($0) }) {
            return .frozen
        }

        return .other
    }
}

import Foundation

// MARK: - LLM Service
final class LLMService {
    private let apiKey: String
    private let endpoint = "https://api.openai.com/v1/chat/completions"
    private let model = "gpt-4o-mini"
    
    init() {
        self.apiKey = APIKeys.openAIAPIKey
    }
    
    // MARK: - Generate Recipes
    
    func generateRecipes(
        ingredients: [String],
        dietary: [String],
        cuisines: [String],
        servings: Int,
        count: Int = 3
    ) async throws -> [Recipe] {
        let prompt = buildRecipePrompt(
            ingredients: ingredients,
            dietary: dietary,
            cuisines: cuisines,
            servings: servings,
            count: count
        )
        
        let response = try await sendChatRequest(prompt: prompt)
        return try parseRecipesFromResponse(response)
    }
    
    // MARK: - Optimize Meal Plan
    
    func optimizeMealPlan(
        recipes: [Recipe],
        preferences: UserPreferences,
        days: Int = 7
    ) async throws -> [(day: Int, recipeId: String)] {
        let recipeList = recipes.enumerated().map { (index, recipe) in
            "\(index + 1). \(recipe.title) (\(recipe.cuisineType?.rawValue ?? "Various"))"
        }.joined(separator: "\n")
        
        let prompt = """
        You are a meal planning assistant. Create a \(days)-day meal plan using these recipes:
        
        \(recipeList)
        
        Requirements:
        - Mix cuisines for variety
        - Don't repeat the same recipe within 3 days
        - Balance cooking complexity
        
        Return ONLY a JSON array with this format:
        [{"day": 1, "recipeIndex": 1}, {"day": 2, "recipeIndex": 2}, ...]
        
        Use 1-based indexing for both day and recipeIndex.
        """
        
        let response = try await sendChatRequest(prompt: prompt)
        return try parseMealPlanFromResponse(response, recipes: recipes)
    }
    
    // MARK: - Private Methods
    
    private func buildRecipePrompt(
        ingredients: [String],
        dietary: [String],
        cuisines: [String],
        servings: Int,
        count: Int
    ) -> String {
        """
        You are a professional chef. Generate \(count) recipes using these ingredients:
        
        Available ingredients: \(ingredients.joined(separator: ", "))
        Dietary restrictions: \(dietary.isEmpty ? "None" : dietary.joined(separator: ", "))
        Cuisine preferences: \(cuisines.isEmpty ? "Any" : cuisines.joined(separator: ", "))
        Servings needed: \(servings)
        
        Return ONLY a JSON array with this exact format (no markdown, no explanation):
        [
          {
            "title": "Recipe Name",
            "description": "Brief description",
            "prepTimeMinutes": 15,
            "cookTimeMinutes": 30,
            "servings": \(servings),
            "cuisineType": "Italian",
            "dietaryInfo": ["Vegetarian"],
            "ingredients": [
              {"name": "Tomato", "amount": 2, "unit": "cups"}
            ],
            "instructions": ["Step 1...", "Step 2..."]
          }
        ]
        """
    }
    
    private func sendChatRequest(prompt: String) async throws -> String {
        guard let url = URL(string: endpoint) else {
            throw AppError.apiError("Invalid URL")
        }
        
        let requestBody: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "user", "content": prompt]
            ],
            "temperature": 0.7,
            "max_tokens": 2000
        ]
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AppError.networkError("Invalid response")
        }
        
        guard httpResponse.statusCode == 200 else {
            let errorMessage = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw AppError.apiError("OpenAI API error (\(httpResponse.statusCode)): \(errorMessage)")
        }
        
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let firstChoice = choices.first,
              let message = firstChoice["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw AppError.parseError("Invalid OpenAI response format")
        }
        
        return content
    }
    
    private func parseRecipesFromResponse(_ response: String) throws -> [Recipe] {
        // Clean up response - remove markdown code blocks if present
        var cleanedResponse = response
        if cleanedResponse.hasPrefix("```json") {
            cleanedResponse = String(cleanedResponse.dropFirst(7))
        }
        if cleanedResponse.hasPrefix("```") {
            cleanedResponse = String(cleanedResponse.dropFirst(3))
        }
        if cleanedResponse.hasSuffix("```") {
            cleanedResponse = String(cleanedResponse.dropLast(3))
        }
        cleanedResponse = cleanedResponse.trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard let data = cleanedResponse.data(using: .utf8) else {
            throw AppError.parseError("Invalid response encoding")
        }
        
        let llmRecipes = try JSONDecoder().decode([LLMRecipe].self, from: data)
        return llmRecipes.map { $0.toRecipe() }
    }
    
    private func parseMealPlanFromResponse(_ response: String, recipes: [Recipe]) throws -> [(day: Int, recipeId: String)] {
        var cleanedResponse = response
        if cleanedResponse.hasPrefix("```json") {
            cleanedResponse = String(cleanedResponse.dropFirst(7))
        }
        if cleanedResponse.hasPrefix("```") {
            cleanedResponse = String(cleanedResponse.dropFirst(3))
        }
        if cleanedResponse.hasSuffix("```") {
            cleanedResponse = String(cleanedResponse.dropLast(3))
        }
        cleanedResponse = cleanedResponse.trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard let data = cleanedResponse.data(using: .utf8) else {
            throw AppError.parseError("Invalid response encoding")
        }
        
        let plans = try JSONDecoder().decode([LLMMealPlanEntry].self, from: data)
        
        return plans.compactMap { entry in
            let index = entry.recipeIndex - 1
            guard index >= 0 && index < recipes.count else { return nil }
            return (day: entry.day, recipeId: recipes[index].id)
        }
    }
}

// MARK: - LLM Response Models

struct LLMRecipe: Codable {
    let title: String
    let description: String?
    let prepTimeMinutes: Int?
    let cookTimeMinutes: Int?
    let servings: Int?
    let cuisineType: String?
    let dietaryInfo: [String]?
    let ingredients: [LLMIngredient]?
    let instructions: [String]?
    
    func toRecipe() -> Recipe {
        let recipe = Recipe(
            title: title,
            description: description,
            sourceType: .aiGenerated,
            servings: servings ?? 4,
            prepTimeMinutes: prepTimeMinutes ?? 15,
            cookTimeMinutes: cookTimeMinutes ?? 30,
            instructions: instructions ?? []
        )
        
        if let cuisineType = cuisineType,
           let cuisine = CuisineType(rawValue: cuisineType) {
            recipe.cuisineType = cuisine
        }
        
        if let dietaryInfo = dietaryInfo {
            recipe.dietaryInfo = dietaryInfo.compactMap { DietaryType(rawValue: $0) }
        }
        
        if let ingredients = ingredients {
            for ing in ingredients {
                let ingredient = RecipeIngredient(
                    name: ing.name,
                    amount: ing.amount ?? 1,
                    unit: ing.unit ?? ""
                )
                recipe.ingredients.append(ingredient)
            }
        }
        
        return recipe
    }
}

struct LLMIngredient: Codable {
    let name: String
    let amount: Double?
    let unit: String?
}

struct LLMMealPlanEntry: Codable {
    let day: Int
    let recipeIndex: Int
}

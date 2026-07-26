import Foundation

// MARK: - Editable Ingredient (form state helper)

struct EditableIngredient: Identifiable {
    let id = UUID()
    var name: String = ""
    var amount: String = "1"
    var unit: String = "unit"
}

// MARK: - Parsed Recipe (import result)

struct ParsedRecipe {
    var title: String
    var description: String
    var imageURL: String?
    var servings: Int?
    var prepMinutes: Int?
    var cookMinutes: Int?
    var ingredients: [EditableIngredient]
    var steps: [String]
    var cuisineType: CuisineType?
    var caloriesPerServing: Double?
}

// MARK: - Recipe Import Service

final class RecipeImportService {

    /// Fetch a URL and extract schema.org/Recipe JSON-LD data.
    static func importFromURL(_ urlString: String) async throws -> ParsedRecipe? {
        guard let url = URL(string: urlString) else {
            throw AppError.invalidInput("Invalid URL")
        }

        let (data, response) = try await URLSession.shared.data(from: url)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw AppError.networkError("Could not fetch the page")
        }

        guard let html = String(data: data, encoding: .utf8) else {
            throw AppError.parseError("Could not read page content")
        }

        return parseJSONLD(from: html)
    }

    /// Extract JSON-LD blocks from HTML and find a Recipe type.
    static func parseJSONLD(from html: String) -> ParsedRecipe? {
        let pattern = #"<script[^>]*type\s*=\s*["']application/ld\+json["'][^>]*>([\s\S]*?)</script>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return nil
        }

        let range = NSRange(html.startIndex..., in: html)
        let matches = regex.matches(in: html, range: range)

        for match in matches {
            guard let jsonRange = Range(match.range(at: 1), in: html) else { continue }
            let jsonString = String(html[jsonRange])

            guard let jsonData = jsonString.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: jsonData) else {
                continue
            }

            // JSON-LD can be a single object or an array
            if let dict = json as? [String: Any] {
                if let recipe = extractRecipe(from: dict) { return recipe }
                // Check @graph array
                if let graph = dict["@graph"] as? [[String: Any]] {
                    for node in graph {
                        if let recipe = extractRecipe(from: node) { return recipe }
                    }
                }
            } else if let array = json as? [[String: Any]] {
                for dict in array {
                    if let recipe = extractRecipe(from: dict) { return recipe }
                }
            }
        }

        return nil
    }

    /// Extract a ParsedRecipe from a JSON-LD dict with @type "Recipe"
    static func extractRecipe(from dict: [String: Any]) -> ParsedRecipe? {
        // @type can be a string "Recipe" or an array ["Recipe"]
        let isRecipe: Bool = {
            if let type = dict["@type"] as? String { return type == "Recipe" }
            if let types = dict["@type"] as? [String] { return types.contains("Recipe") }
            return false
        }()

        guard isRecipe else { return nil }

        let title = dict["name"] as? String ?? ""
        let description = dict["description"] as? String ?? ""

        // Image: string, array of strings, ImageObject, or array of ImageObjects
        let imageURL: String? = {
            if let str = dict["image"] as? String { return str }
            if let arr = dict["image"] as? [String] { return arr.first }
            if let obj = dict["image"] as? [String: Any] { return obj["url"] as? String }
            if let arr = dict["image"] as? [[String: Any]] { return arr.first?["url"] as? String }
            return nil
        }()

        // Servings: "recipeYield" can be "4 servings", "4", int, or array
        let servings: Int? = {
            if let str = dict["recipeYield"] as? String {
                let digits = str.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
                return Int(digits)
            }
            if let num = dict["recipeYield"] as? Int { return num }
            if let arr = dict["recipeYield"] as? [String],
               let first = arr.first {
                let digits = first.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
                return Int(digits)
            }
            return nil
        }()

        // Times: ISO 8601 duration
        let prepMinutes = parseISO8601Duration(dict["prepTime"] as? String)
        let cookMinutes = parseISO8601Duration(dict["cookTime"] as? String)

        // Ingredients
        let ingredientStrings = dict["recipeIngredient"] as? [String] ?? []
        let ingredients = ingredientStrings.map { parseIngredientString($0) }

        // Steps: array of strings, HowToStep objects, or single string
        let steps: [String] = {
            if let arr = dict["recipeInstructions"] as? [String] {
                return arr
            }
            if let arr = dict["recipeInstructions"] as? [[String: Any]] {
                return arr.compactMap { $0["text"] as? String }
            }
            if let str = dict["recipeInstructions"] as? String {
                return str.components(separatedBy: "\n")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            }
            return []
        }()

        // Calories from nutrition object
        let caloriesPerServing: Double? = {
            guard let nutrition = dict["nutrition"] as? [String: Any],
                  let calStr = nutrition["calories"] as? String else { return nil }
            let digits = calStr.components(separatedBy: CharacterSet.decimalDigits.union(CharacterSet(charactersIn: ".")).inverted).joined()
            return Double(digits)
        }()

        return ParsedRecipe(
            title: title,
            description: description,
            imageURL: imageURL,
            servings: servings,
            prepMinutes: prepMinutes,
            cookMinutes: cookMinutes,
            ingredients: ingredients,
            steps: steps,
            cuisineType: nil,
            caloriesPerServing: caloriesPerServing
        )
    }

    /// Parse ISO 8601 duration like "PT30M" or "PT1H30M" to total minutes
    static func parseISO8601Duration(_ str: String?) -> Int? {
        guard let str = str else { return nil }
        var totalMinutes = 0
        let hourPattern = #"(\d+)H"#
        let minutePattern = #"(\d+)M"#
        if let hourMatch = str.range(of: hourPattern, options: .regularExpression) {
            let digits = str[hourMatch].filter { $0.isNumber }
            totalMinutes += (Int(digits) ?? 0) * 60
        }
        if let minuteMatch = str.range(of: minutePattern, options: .regularExpression) {
            let digits = str[minuteMatch].filter { $0.isNumber }
            totalMinutes += Int(digits) ?? 0
        }
        return totalMinutes > 0 ? totalMinutes : nil
    }

    /// Best-effort parse of a free-text ingredient string like "2 cups all-purpose flour"
    static func parseIngredientString(_ str: String) -> EditableIngredient {
        let trimmed = str.trimmingCharacters(in: .whitespaces)

        let pattern = #"^([\d./]+)\s*(cups?|tbsp|tsp|tablespoons?|teaspoons?|oz|ounces?|lbs?|pounds?|g|grams?|kg|ml|liters?|cloves?|cans?|units?|pieces?|each|bunch|head|pinch)?\s*(.*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) else {
            return EditableIngredient(name: trimmed, amount: "1", unit: "unit")
        }

        let amountStr = match.range(at: 1).location != NSNotFound
            ? String(trimmed[Range(match.range(at: 1), in: trimmed)!])
            : "1"

        let unitStr: String = {
            if match.range(at: 2).location != NSNotFound,
               let r = Range(match.range(at: 2), in: trimmed) {
                return String(trimmed[r])
            }
            return "unit"
        }()

        let nameStr: String = {
            if match.range(at: 3).location != NSNotFound,
               let r = Range(match.range(at: 3), in: trimmed) {
                return String(trimmed[r]).trimmingCharacters(in: .whitespaces)
            }
            return trimmed
        }()

        // Handle fractions like "1/2"
        let amount: String = {
            if amountStr.contains("/") {
                let parts = amountStr.split(separator: "/")
                if parts.count == 2,
                   let num = Double(parts[0]),
                   let den = Double(parts[1]),
                   den != 0 {
                    return String(format: "%.2f", num / den)
                }
            }
            return amountStr
        }()

        return EditableIngredient(
            name: nameStr.isEmpty ? trimmed : nameStr,
            amount: amount,
            unit: unitStr.lowercased()
        )
    }
}

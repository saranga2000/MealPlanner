# Module 3: User Recipe Creation and URL Import

**Type:** Coding agent task
**Prerequisites:** Module 2 complete (seed data expanded, all cuisines populated)
**Output:** Users can create recipes manually via a dedicated form, and import recipes by pasting a URL from any food blog that uses JSON-LD structured data.

---

## Objective

Add two paths for users to get their own recipes into the app:

1. **Manual entry:** a form where the user types in the recipe title, description, ingredients (with amounts and units), cooking steps, cuisine, dietary tags, and optionally a photo and nutritional info. Saved as `sourceType: .userCreated`.

2. **URL import:** the user pastes a URL from a food blog or recipe site. The app fetches the page, extracts `schema.org/Recipe` JSON-LD structured data from the HTML, and pre-fills the manual entry form with the parsed data. The user reviews and edits before saving. Saved as `sourceType: .userCreated` with the source URL preserved.

Both paths end at the same saved Recipe object, fully integrated into the recipe browser, meal plan generation, and shopping list flow.

---

## New Files

### `Views/Recipes/CreateRecipeView.swift`

A SwiftUI form for creating or editing a recipe from scratch. This is a full-screen sheet presented from `RecipeBrowserView`.

**State variables:**

```swift
@Environment(\.modelContext) private var modelContext
@Environment(\.dismiss) private var dismiss

// Form fields
@State private var title: String = ""
@State private var description: String = ""
@State private var selectedCuisine: CuisineType = .american
@State private var selectedDietary: Set<DietaryType> = []
@State private var servings: Int = 4
@State private var prepMinutes: Int = 15
@State private var cookMinutes: Int = 25
@State private var ingredients: [EditableIngredient] = []
@State private var steps: [String] = [""]
@State private var caloriesPerServing: String = ""
@State private var proteinGrams: String = ""
@State private var carbsGrams: String = ""
@State private var fatGrams: String = ""

// URL import
@State private var importURL: String = ""
@State private var isImporting: Bool = false
@State private var importError: String?

// Photo
@State private var recipeImage: UIImage?
@State private var showImagePicker: Bool = false

// Validation
@State private var showValidationError: Bool = false
```

**Helper type (define inside the file or in a new Models/EditableIngredient.swift):**

```swift
struct EditableIngredient: Identifiable {
    let id = UUID()
    var name: String = ""
    var amount: String = "1"
    var unit: String = "unit"
}
```

**Form sections (in order):**

1. **Import from URL section** (top of form, collapsible)
   - TextField for URL input
   - "Import" button that calls `RecipeImportService.importFromURL()`
   - Loading indicator during import
   - Error message if import fails
   - On success: populates all form fields below with parsed data

2. **Basic Info section**
   - TextField: title (required)
   - TextField: description
   - Picker: cuisine type (all CuisineType cases)
   - Multi-select: dietary tags (ChipSelectionView or similar, using DietaryType cases)
   - Stepper: servings (1-12)
   - Stepper: prep time minutes (0-120, step 5)
   - Stepper: cook time minutes (0-180, step 5)

3. **Ingredients section**
   - List of EditableIngredient rows, each with: name TextField, amount TextField (numeric), unit TextField
   - "Add Ingredient" button appends a new empty row
   - Swipe-to-delete on each row

4. **Steps section**
   - List of numbered TextFields, each holding one instruction step
   - "Add Step" button appends a new empty row
   - Swipe-to-delete on each row

5. **Nutrition section** (optional, collapsible)
   - TextFields: calories, protein (g), carbs (g), fat (g)
   - All optional, numeric keyboard

6. **Photo section** (optional)
   - Tappable image placeholder
   - Opens photo picker (UIImagePickerController via UIViewControllerRepresentable, or PhotosPicker from PhotosUI)
   - Stores image locally (not in the Recipe model directly, save to app's documents directory, store the file path in Recipe.imageURL)

**Save action:**

```swift
private func saveRecipe() {
    // Validate: title is not empty, at least one ingredient
    guard !title.trimmingCharacters(in: .whitespaces).isEmpty else {
        showValidationError = true
        return
    }
    guard !ingredients.filter({ !$0.name.isEmpty }).isEmpty else {
        showValidationError = true
        return
    }

    let recipe = Recipe(
        id: UUID().uuidString,
        title: title.trimmingCharacters(in: .whitespaces),
        description: description,
        imageURL: savedImagePath,  // local file path or nil
        sourceURL: importURL.isEmpty ? nil : importURL,
        sourceType: .userCreated,
        servings: servings,
        prepTimeMinutes: prepMinutes,
        cookTimeMinutes: cookMinutes,
        instructions: steps.filter { !$0.isEmpty },
        cuisineType: selectedCuisine,
        dietaryInfo: selectedDietary.isEmpty ? [.none] : Array(selectedDietary),
        caloriesPerServing: Double(caloriesPerServing),
        proteinGrams: Double(proteinGrams),
        carbsGrams: Double(carbsGrams),
        fatGrams: Double(fatGrams)
    )

    for ing in ingredients where !ing.name.isEmpty {
        let ingredient = RecipeIngredient(
            name: ing.name,
            amount: Double(ing.amount) ?? 1.0,
            unit: ing.unit,
            aisle: nil,
            isOptional: false
        )
        recipe.ingredients.append(ingredient)
    }

    recipe.saveOriginal()
    modelContext.insert(recipe)
    try? modelContext.save()
    dismiss()
}
```

**Cancel action:** dismiss without saving. If the form has data, show a confirmation alert ("Discard changes?").

**Navigation bar:**
- Leading: "Cancel" button
- Trailing: "Save" button (disabled when title is empty)
- Title: "New Recipe" (or "Import Recipe" if populated from URL)

### `Services/RecipeImportService.swift`

Fetches a URL, extracts JSON-LD structured data with `@type: "Recipe"`, and returns parsed recipe fields.

```swift
import Foundation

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

final class RecipeImportService {

    /// Fetch a URL and extract schema.org/Recipe JSON-LD data.
    /// Returns nil if no Recipe structured data is found.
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

        return parseJSONLD(from: html, sourceURL: urlString)
    }

    /// Extract JSON-LD blocks from HTML and find a Recipe type.
    private static func parseJSONLD(from html: String, sourceURL: String) -> ParsedRecipe? {
        // Strategy:
        // 1. Find all <script type="application/ld+json">...</script> blocks
        // 2. Parse each as JSON
        // 3. Look for an object with "@type": "Recipe" (may be nested in @graph)
        // 4. Extract fields per schema.org/Recipe spec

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
    private static func extractRecipe(from dict: [String: Any]) -> ParsedRecipe? {
        guard let type = dict["@type"] as? String, type == "Recipe" else {
            return nil
        }

        let title = dict["name"] as? String ?? ""
        let description = dict["description"] as? String ?? ""

        // Image can be a string, array of strings, or an ImageObject
        let imageURL: String? = {
            if let str = dict["image"] as? String { return str }
            if let arr = dict["image"] as? [String] { return arr.first }
            if let obj = dict["image"] as? [String: Any] { return obj["url"] as? String }
            if let arr = dict["image"] as? [[String: Any]] { return arr.first?["url"] as? String }
            return nil
        }()

        // Servings: "recipeYield" can be a string like "4 servings" or "4" or an int
        let servings: Int? = {
            if let str = dict["recipeYield"] as? String {
                return Int(str.components(separatedBy: CharacterSet.decimalDigits.inverted).joined())
            }
            if let num = dict["recipeYield"] as? Int { return num }
            if let arr = dict["recipeYield"] as? [String] { return Int(arr.first ?? "") }
            return nil
        }()

        // Times: ISO 8601 duration "PT30M" or "PT1H30M"
        let prepMinutes = parseISO8601Duration(dict["prepTime"] as? String)
        let cookMinutes = parseISO8601Duration(dict["cookTime"] as? String)

        // Ingredients: "recipeIngredient" is an array of strings
        let ingredientStrings = dict["recipeIngredient"] as? [String] ?? []
        let ingredients = ingredientStrings.map { str in
            // Simple parse: try to extract leading number and unit
            parseIngredientString(str)
        }

        // Steps: "recipeInstructions" can be an array of strings or HowToStep objects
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
            return Double(calStr.components(separatedBy: CharacterSet.decimalDigits.union(CharacterSet(charactersIn: ".")).inverted).joined())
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
            cuisineType: nil, // User picks this in the form
            caloriesPerServing: caloriesPerServing
        )
    }

    /// Parse ISO 8601 duration like "PT30M" or "PT1H30M" to total minutes
    private static func parseISO8601Duration(_ str: String?) -> Int? {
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
    private static func parseIngredientString(_ str: String) -> EditableIngredient {
        let trimmed = str.trimmingCharacters(in: .whitespaces)

        // Try to match leading number (possibly fractional) and unit
        let pattern = #"^([\d./]+)\s*(cups?|tbsp|tsp|tablespoons?|teaspoons?|oz|ounces?|lbs?|pounds?|g|grams?|kg|ml|liters?|cloves?|cans?|units?|pieces?|each|bunch|head|pinch)?\s*(.*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) else {
            return EditableIngredient(name: trimmed, amount: "1", unit: "unit")
        }

        let amountStr = match.range(at: 1).location != NSNotFound
            ? String(trimmed[Range(match.range(at: 1), in: trimmed)!])
            : "1"

        let unitStr = match.range(at: 2).location != NSNotFound
            ? String(trimmed[Range(match.range(at: 2), in: trimmed)!])
            : "unit"

        let nameStr = match.range(at: 3).location != NSNotFound
            ? String(trimmed[Range(match.range(at: 3), in: trimmed)!]).trimmingCharacters(in: .whitespaces)
            : trimmed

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
```

---

## Modified Files

### `Views/Recipes/RecipeBrowserView.swift`

Add a "Create Recipe" option to the existing toolbar menu (the plus button).

Current toolbar menu has only "Show Matches". Add two more items:

```swift
Menu {
    Button {
        generateRecipesFromInventory()
    } label: {
        Label("Show Matches", systemImage: "sparkles")
    }

    Button {
        showCreateRecipe = true
    } label: {
        Label("Create Recipe", systemImage: "square.and.pencil")
    }

    Button {
        showImportRecipe = true
    } label: {
        Label("Import from URL", systemImage: "link")
    }
} label: {
    Image(systemName: "plus.circle.fill")
}
```

Add state variables:
```swift
@State private var showCreateRecipe = false
@State private var showImportRecipe = false
```

Add sheet modifiers:
```swift
.sheet(isPresented: $showCreateRecipe) {
    NavigationStack {
        CreateRecipeView()
    }
}
.sheet(isPresented: $showImportRecipe) {
    NavigationStack {
        CreateRecipeView(startWithURLImport: true)
    }
}
```

This means `CreateRecipeView` needs an optional init parameter:
```swift
var startWithURLImport: Bool = false
```

When `startWithURLImport` is true, the URL import section starts expanded and focused.

### `Views/Recipes/RecipeBrowserView.swift` - filter for user recipes

Add a "My Recipes" filter option to the existing cuisine filter. Users should be able to see only their created/imported recipes. Add a filter case:

In the filter section, add a chip for "My Recipes" that filters by `sourceType == .userCreated`.

---

## Edge Cases

1. **URL with no JSON-LD:** `importFromURL` returns nil. Show message: "Could not find recipe data on this page. Try pasting the recipe manually."
2. **URL with JSON-LD but unexpected format:** the parser handles single objects, arrays, and @graph wrappers. If `@type` is `["Recipe"]` (array), the `as? String` cast fails. Add a fallback: `if let types = dict["@type"] as? [String], types.contains("Recipe")`.
3. **Ingredient parsing failures:** the regex is best-effort. Unparseable ingredients default to `name: fullString, amount: "1", unit: "unit"`. The user can correct in the form.
4. **Very large recipe (30+ ingredients):** the form should scroll. Use `List` or `ScrollView`, not a fixed-height container.
5. **Duplicate recipe title:** allowed. User recipes are identified by UUID, not title.
6. **Empty steps:** filter out empty strings before saving.
7. **Network timeout on URL fetch:** caught by the `try await` and shown as an import error.

---

## Tests

### `MealPlannerTests/RecipeImportServiceTests.swift`

```swift
import XCTest
@testable import MealPlanner

final class RecipeImportServiceTests: XCTestCase {

    func testParseISO8601DurationMinutesOnly() {
        // "PT30M" -> 30
    }

    func testParseISO8601DurationHoursAndMinutes() {
        // "PT1H30M" -> 90
    }

    func testParseISO8601DurationHoursOnly() {
        // "PT2H" -> 120
    }

    func testParseIngredientStringWithAmountUnitName() {
        // "2 cups all-purpose flour" -> amount "2", unit "cups", name "all-purpose flour"
    }

    func testParseIngredientStringWithFraction() {
        // "1/2 tsp salt" -> amount "0.50", unit "tsp", name "salt"
    }

    func testParseIngredientStringNameOnly() {
        // "Fresh basil leaves" -> amount "1", unit "unit", name "Fresh basil leaves"
    }

    func testParseJSONLDBasicRecipe() {
        // Create a minimal HTML string with a valid JSON-LD <script> block
        // containing @type "Recipe", name, recipeIngredient, recipeInstructions
        // Call parseJSONLD (will need to make it internal or use @testable)
        // Assert all fields are correctly extracted
    }

    func testParseJSONLDWithGraphWrapper() {
        // JSON-LD with @graph array containing a Recipe node
        // Assert recipe is found and parsed
    }

    func testParseJSONLDNoRecipe() {
        // HTML with JSON-LD that is @type "Article", not Recipe
        // Assert returns nil
    }

    func testParseJSONLDNoStructuredData() {
        // Plain HTML with no <script type="application/ld+json">
        // Assert returns nil
    }
}
```

Run all tests:
```bash
xcodebuild test \
  -project MealPlanner/MealPlanner.xcodeproj \
  -scheme MealPlanner \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

---

## Files Created (2-3)

| File | Purpose |
|------|---------|
| `Views/Recipes/CreateRecipeView.swift` | Manual recipe entry form with URL import |
| `Services/RecipeImportService.swift` | JSON-LD parser for schema.org/Recipe |
| `MealPlannerTests/RecipeImportServiceTests.swift` | Tests for duration parsing, ingredient parsing, JSON-LD extraction |
| (optional) `Models/EditableIngredient.swift` | Helper struct for form state, can also be nested in CreateRecipeView |

## Files Modified (1)

| File | Change |
|------|--------|
| `Views/Recipes/RecipeBrowserView.swift` | Add "Create Recipe" and "Import from URL" menu items, add "My Recipes" filter chip, add sheet presentations |

---

## Definition of Done

- [ ] "Create Recipe" menu item in RecipeBrowserView opens CreateRecipeView
- [ ] User can fill out all fields and save a recipe that appears in the recipe browser
- [ ] Saved user recipe works in meal plan generation (appears when cuisine matches)
- [ ] Saved user recipe's ingredients appear in shopping list generation
- [ ] "Import from URL" opens CreateRecipeView with URL field focused
- [ ] Pasting a URL from a food blog with JSON-LD populates the form with parsed data
- [ ] User can edit parsed data before saving
- [ ] Pasting a URL without JSON-LD shows a clear error message
- [ ] "My Recipes" filter in recipe browser shows only user-created recipes
- [ ] `RecipeImportServiceTests` passes (10 test methods)
- [ ] All prior tests still pass
- [ ] Total test count: 23+ (13 prior + 10 new)

---

## After implementation is complete

1. Run all tests
2. Update `AGENTS.md` folder structure to include new files
3. Append an entry to `TIMELINE.md`
4. Update Module 3 status in `ROADMAP.md` to Complete
5. Do not begin Module 4 until steps 1-4 are done

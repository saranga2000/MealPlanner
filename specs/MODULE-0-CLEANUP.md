# Module 0: Codebase Cleanup and Stabilization

**Type:** Architect-led cleanup (requires architectural judgment, not routine coding)
**Prerequisites:** None (this is the first module)
**Output:** A clean, committed baseline that the cost-effective coding agent starts from

---

## Objective

Restructure the codebase to match the confirmed architecture in AGENTS.md. Remove dead code, fix known bugs, add nutritional data fields to the Recipe model, and commit a clean baseline. After this module, the Agents/ directory no longer exists, all live logic lives in Services/ and Utilities/, and the project compiles and passes existing tests.

---

## Changes, in dependency order

### Step 1: Create `Utilities/AppError.swift`

Copy the `AgentError` enum from `Agents/AgentProtocol.swift` into a new file. Rename it to `AppError`. Keep all cases and the `LocalizedError` conformance unchanged.

**New file:** `MealPlanner/MealPlanner/Utilities/AppError.swift`

```swift
import Foundation

enum AppError: Error, LocalizedError {
    case networkError(String)
    case apiError(String)
    case parseError(String)
    case notFound(String)
    case unauthorized
    case invalidInput(String)
    case cameraNotAvailable
    case permissionDenied
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .networkError(let message): return "Network error: \(message)"
        case .apiError(let message): return "API error: \(message)"
        case .parseError(let message): return "Parse error: \(message)"
        case .notFound(let message): return "Not found: \(message)"
        case .unauthorized: return "Unauthorized. Please check your API keys."
        case .invalidInput(let message): return "Invalid input: \(message)"
        case .cameraNotAvailable: return "Camera is not available on this device."
        case .permissionDenied: return "Permission denied. Please enable camera access in Settings."
        case .unknown(let message): return "Unknown error: \(message)"
        }
    }
}
```

Then find-and-replace `AgentError` with `AppError` across every file that references it. Files that currently reference `AgentError` (confirmed by grep):
- `Services/VisionAPIService.swift`
- `Services/BarcodeProductService.swift`
- `Services/MealPlanGeneratorService.swift`
- `Views/Inventory/CameraScanView.swift`
- Any other file that imports or references `AgentError`

Do NOT yet delete `Agents/AgentProtocol.swift`. Other types in that file (`AgentRequest`, `AgentResponse`, `AgentRequestType`, `AgentResponseStatus`, `AgentProtocol`) are still referenced. They will be removed in Step 5.

### Step 2: Create `Utilities/CategoryInference.swift`

Extract the static `inferCategory(from:)` method from `InventoryManagerAgent` into a standalone enum.

**New file:** `MealPlanner/MealPlanner/Utilities/CategoryInference.swift`

```swift
import Foundation

enum CategoryInference {
    /// Infer IngredientCategory from an ingredient name using keyword matching.
    static func inferCategory(from name: String) -> IngredientCategory {
        // Copy the entire body of InventoryManagerAgent.inferCategory(from:) here verbatim.
        // It is approximately 80 lines of keyword-matching logic.
        // Do not change the logic, only the container.
    }
}
```

Then find-and-replace all call sites of `InventoryManagerAgent.inferCategory(from:)` with `CategoryInference.inferCategory(from:)`. Confirmed call sites:
- `Services/VisionAPIService.swift` line 108
- `Services/MealPlanGeneratorService.swift` line 777
- `Services/BarcodeProductService.swift` line 204

### Step 3: Create `Services/ShoppingListService.swift`

Extract the shopping list generation logic from `ShoppingListAgent` into a standalone service. This is the diff-against-inventory and aisle-grouping logic.

**New file:** `MealPlanner/MealPlanner/Services/ShoppingListService.swift`

```swift
import Foundation

final class ShoppingListService {

    /// Generate a shopping list by diffing meal plan recipe ingredients against current inventory.
    /// Returns items the user needs to buy, grouped by aisle.
    static func generateShoppingList(
        from mealPlan: MealPlan,
        inventory: [InventoryItem]
    ) -> [ShoppingListItem] {
        // Copy the body of ShoppingListAgent.generateShoppingList(from:inventory:) here verbatim.
        // Approximately 55 lines. Do not change the logic.
    }

    /// Infer store aisle from ingredient name using keyword matching.
    static func inferAisle(for ingredientName: String) -> String {
        // Copy the body of ShoppingListAgent.inferAisle(for:) here verbatim.
        // Approximately 35 lines. Do not change the logic.
    }
}
```

### Step 4: Fix `ShoppingListView` data-casting bug

In `Views/Shopping/ShoppingListView.swift`, the `generateShoppingList(from:)` method (starting at line 264) currently calls `masterAgent.shoppingAgent.processRequest(request)` and tries to unwrap `response.data as? [String: Any]`. Replace the entire method body to call `ShoppingListService` directly:

```swift
private func generateShoppingList(from mealPlan: MealPlan) {
    // Clear existing items
    for item in shoppingItems {
        modelContext.delete(item)
    }

    // Generate new list
    let newItems = ShoppingListService.generateShoppingList(
        from: mealPlan,
        inventory: Array(inventory)
    )

    for item in newItems {
        modelContext.insert(item)
    }

    try? modelContext.save()
}
```

This removes the async Task wrapper (the operation is synchronous and local), removes the agent call, and removes the broken type cast. The method is no longer `async`.

### Step 5: Create `Services/AppState.swift` (simplified MasterAgent)

Create a new file that keeps only the live functionality from `MasterAgent`:

**New file:** `MealPlanner/MealPlanner/Services/AppState.swift`

```swift
import Foundation
import SwiftUI
import SwiftData

@MainActor
final class AppState: ObservableObject {
    // Week navigation
    @Published var currentWeekStart: Date = Date().startOfWeek

    // UI state
    @Published var isProcessing = false
    @Published var currentTask: String?
    @Published var errorMessage: String?
    @Published var showError = false

    // MARK: - Week Navigation

    func previousWeek() {
        if let newDate = Calendar.current.date(byAdding: .weekOfYear, value: -1, to: currentWeekStart) {
            currentWeekStart = newDate
        }
    }

    func nextWeek() {
        if let newDate = Calendar.current.date(byAdding: .weekOfYear, value: 1, to: currentWeekStart) {
            currentWeekStart = newDate
        }
    }

    func goToCurrentWeek() {
        currentWeekStart = Date().startOfWeek
    }

    // MARK: - Inventory

    func addToInventory(
        _ items: [RecognizedItem],
        context: ModelContext
    ) async throws {
        isProcessing = true
        currentTask = "Adding to inventory..."
        defer {
            isProcessing = false
            currentTask = nil
        }

        for item in items where item.isSelected {
            let inventoryItem = InventoryItem(
                name: item.name,
                category: item.category,
                confidenceScore: item.confidence,
                sourceType: .camera
            )
            context.insert(inventoryItem)
        }

        try context.save()
    }

    // MARK: - Error Handling

    func showError(_ message: String) {
        errorMessage = message
        showError = true
    }

    func clearError() {
        errorMessage = nil
        showError = false
    }
}
```

Then find-and-replace across all files:
- `masterAgent` (variable name) becomes `appState`
- `MasterAgent` (type name) becomes `AppState`
- `@EnvironmentObject var masterAgent: MasterAgent` becomes `@EnvironmentObject var appState: AppState`
- `@StateObject private var masterAgent = MasterAgent()` becomes `@StateObject private var appState = AppState()`
- `.environmentObject(masterAgent)` becomes `.environmentObject(appState)`

Confirmed files that reference `masterAgent` or `MasterAgent`:
- `MealPlannerApp.swift` (lines 7, 44-46)
- `ContentView.swift` (lines 7, 61)
- `Views/Home/HomeView.swift`
- `Views/Inventory/InventoryView.swift`
- `Views/Recipes/RecipeBrowserView.swift`
- `Views/Shopping/ShoppingListView.swift`
- `Views/MealPlan/MealPlanGeneratorView.swift`

In `ShoppingListView.swift`, also remove the import/usage of `masterAgent.shoppingAgent` since Step 4 already replaced that call path. The only remaining `appState` usage in ShoppingListView should be `appState.showError(...)`.

### Step 6: Add nutritional fields to Recipe model

In `Models/Recipe.swift`, add four optional Double fields to the `Recipe` class:

After line 70 (`var updatedAt: Date`), add:

```swift
    // Nutritional data (per serving, optional)
    var caloriesPerServing: Double?
    var proteinGrams: Double?
    var carbsGrams: Double?
    var fatGrams: Double?
```

In the `init(...)` method, add parameters with nil defaults:

```swift
    caloriesPerServing: Double? = nil,
    proteinGrams: Double? = nil,
    carbsGrams: Double? = nil,
    fatGrams: Double? = nil
```

And the corresponding assignments in the init body:

```swift
    self.caloriesPerServing = caloriesPerServing
    self.proteinGrams = proteinGrams
    self.carbsGrams = carbsGrams
    self.fatGrams = fatGrams
```

Add a computed property:

```swift
    var hasNutritionalData: Bool {
        caloriesPerServing != nil
    }
```

Also update `RecipeSnapshot` to include the nutritional fields so revert-to-original preserves them:

In `RecipeSnapshot`, add:
```swift
    let caloriesPerServing: Double?
    let proteinGrams: Double?
    let carbsGrams: Double?
    let fatGrams: Double?
```

In `RecipeSnapshot.init(from:)`, add:
```swift
    self.caloriesPerServing = recipe.caloriesPerServing
    self.proteinGrams = recipe.proteinGrams
    self.carbsGrams = recipe.carbsGrams
    self.fatGrams = recipe.fatGrams
```

In `RecipeSnapshot.apply(to:)`, add:
```swift
    recipe.caloriesPerServing = caloriesPerServing
    recipe.proteinGrams = proteinGrams
    recipe.carbsGrams = carbsGrams
    recipe.fatGrams = fatGrams
```

**SwiftData migration note:** because all four new fields are optional with nil defaults, SwiftData handles the lightweight migration automatically. No manual migration plan is needed. Existing persisted Recipe objects will simply have nil for these fields.

### Step 7: Delete dead files

Remove the following files from the Xcode project AND from disk:
- `Agents/AgentProtocol.swift` (AgentError is now AppError; AgentRequest/AgentResponse/AgentProtocol are no longer used by anything after Steps 4 and 5)
- `Agents/MasterAgent.swift` (replaced by AppState)
- `Agents/InventoryManagerAgent.swift` (inferCategory extracted; rest was dead)
- `Agents/RecipeAgent.swift` (fully dead, zero call sites)
- `Agents/ShoppingListAgent.swift` (logic extracted to ShoppingListService)
- `Agents/` directory itself
- `Services/SpoonacularService.swift` (zero live call sites; if ExternalRecipeSeeder.swift has a comment referencing it, remove that comment)

**Important:** removing files from an Xcode project requires editing `MealPlanner.xcodeproj/project.pbxproj`. The safest way is to open the project in Xcode and delete the files from the navigator (choosing "Move to Trash"), which updates pbxproj automatically. If working via command line only, use `xcodebuild` or a tool like `xcodeproj` (Ruby gem) to remove the file references. Do NOT hand-edit pbxproj unless no alternative exists.

### Step 8: Verify RemindersService standalone usage

`ShoppingListView` line 390 instantiates `RemindersService()` directly for export. This is correct and unaffected by the agent removal. Verify it still compiles after the `masterAgent` rename.

### Step 9: Wipe local SwiftData store

Because the Recipe model schema changed (Step 6), the first run after this module will need a fresh database. Update the reset flag in `MealPlannerApp.swift`:

Change:
```swift
let resetFlag = "didResetLocalData_v2_LocalOnly"
```
To:
```swift
let resetFlag = "didResetLocalData_v3_NutritionFields"
```

This forces `DataResetter.wipeAllData()` on the next launch, which clears the old schema data and lets `RecipePreloader` re-seed with the current schema.

---

## Files created (4)

| File | Purpose |
|------|---------|
| `Utilities/AppError.swift` | Error enum, renamed from AgentError |
| `Utilities/CategoryInference.swift` | Ingredient category inference, extracted from InventoryManagerAgent |
| `Services/ShoppingListService.swift` | Shopping list diff/aisle logic, extracted from ShoppingListAgent |
| `Services/AppState.swift` | Cross-cutting UI state, simplified from MasterAgent |

## Files deleted (7)

| File | Reason |
|------|--------|
| `Agents/AgentProtocol.swift` | All types replaced or unused |
| `Agents/MasterAgent.swift` | Replaced by AppState |
| `Agents/InventoryManagerAgent.swift` | inferCategory extracted, rest dead |
| `Agents/RecipeAgent.swift` | Zero live call sites |
| `Agents/ShoppingListAgent.swift` | Logic extracted to ShoppingListService |
| `Agents/` directory | Empty after above deletions |
| `Services/SpoonacularService.swift` | Zero live call sites |

## Files modified (estimated 12-15)

Every file that references `AgentError`, `MasterAgent`, `masterAgent`, `InventoryManagerAgent.inferCategory`, or `ShoppingListAgent`. The full list is enumerated in the steps above.

---

## Tests

After all changes, run the existing test suite:

```
xcodebuild test \
  -project MealPlanner/MealPlanner.xcodeproj \
  -scheme MealPlanner \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  2>&1 | tail -20
```

**Expected:** `MealPlanGeneratorTests` passes (3 test methods, all green). These tests do not reference any of the deleted Agent types. They call `MealPlanGeneratorService.generateMealPlan()` directly, which is unchanged.

If tests fail, check:
1. That `AppError` is importable everywhere `AgentError` was used
2. That `CategoryInference.inferCategory(from:)` call sites compile
3. That the `Recipe` model's new optional fields don't break `MealPlanGeneratorService`'s `RecipeTemplate` usage

No new tests are added in this module. Module 1 (Stabilization) adds integration tests.

---

## Definition of Done

- [ ] `Agents/` directory no longer exists
- [ ] `SpoonacularService.swift` no longer exists
- [ ] No file in the project references `AgentError`, `AgentRequest`, `AgentResponse`, `AgentProtocol`, `MasterAgent`, `RecipeAgent`, `ShoppingListAgent`, or `InventoryManagerAgent` (except `CategoryInference` which replaced the latter's only live method)
- [ ] `AppState` is the sole `ObservableObject` providing UI state
- [ ] `ShoppingListService.generateShoppingList(from:inventory:)` exists and is called from `ShoppingListView`
- [ ] `Recipe` model has `caloriesPerServing`, `proteinGrams`, `carbsGrams`, `fatGrams` (all `Double?`)
- [ ] `RecipeSnapshot` includes the four nutritional fields
- [ ] `MealPlannerApp.swift` reset flag is updated to `v3_NutritionFields`
- [ ] Project compiles with zero errors
- [ ] `MealPlanGeneratorTests` passes (3 tests, all green)
- [ ] A clean git commit is made with message: "Module 0: restructure codebase, remove agent layer, add nutritional fields"

---

## After implementation is complete

1. Run the tests specified above
2. Update `AGENTS.md` folder structure snapshot to reflect the new file layout (Agents/ gone, new files in Services/ and Utilities/)
3. Append an entry to `TIMELINE.md`
4. Update Module 0 status in `ROADMAP.md` to Complete
5. Do not begin Module 1 until steps 1-4 are done

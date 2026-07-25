# Module 1: Stabilization and QA

**Type:** Coding agent task (first module after Module 0 cleanup)
**Prerequisites:** Module 0 complete (Agents/ directory removed, AppState replaces MasterAgent, ShoppingListService exists, nutritional fields on Recipe model, project compiles, tests pass)
**Output:** Every existing screen works end-to-end on iOS Simulator. All known bugs are fixed. Integration tests validate the critical user flows.

---

## Objective

Validate that the existing app works as a usable product on the iOS Simulator before adding any new features. This means: a user can complete onboarding, view the home calendar, add ingredients to inventory, browse recipes, generate a meal plan, view the shopping list generated from that plan, and export it. Every screen must render without crashes, and the data must flow correctly between screens.

This module does NOT add new features. It fixes what's broken and validates what exists.

---

## Validation Checklist

Work through each flow in order on the iOS Simulator (iPhone 16). For each flow, log whether it passes or fails. If it fails, fix it before moving to the next flow.

### Flow 1: Fresh Install and Onboarding

1. Delete the app from the Simulator (or reset the Simulator) to trigger a fresh install
2. Launch the app
3. Verify `OnboardingView` appears (not `MainTabView`)
4. Step through onboarding:
   - Set household size to 4
   - Select dietary restriction: Vegetarian (not "Vegetarian + Eggs")
   - Select cuisines: Indian, Italian, Mexican
   - Tap the completion button
5. Verify the app navigates to `MainTabView` with the Calendar tab visible
6. Verify that re-launching the app goes directly to `MainTabView` (onboarding not shown again)

**What to fix if broken:**
- If onboarding doesn't save preferences: check that `modelContext.save()` is called in `completeOnboarding()` and that the `UserPreferences` object is inserted into the context
- If onboarding reappears on re-launch: check that `ContentView`'s `@Query private var preferences: [UserPreferences]` returns a non-empty array

### Flow 2: Inventory Management

1. Navigate to the Inventory tab
2. Tap the manual add button ("+")
3. Add "Tomatoes" as Produce
4. Add "Basmati Rice" as Grains
5. Add "Paneer" as Dairy
6. Verify all three appear as chips in the inventory view
7. Tap a chip to edit it; change the name; verify the change persists
8. Tap the delete button on a chip; verify the item disappears
9. Re-add the deleted item

**What to fix if broken:**
- If `AddIngredientModal` doesn't appear: check that the sheet presentation binding is wired correctly
- If items don't persist after adding: check `modelContext.save()` is called
- If category filter tabs don't work: check that `IngredientCategory` raw values match what's stored

### Flow 3: Camera Scan (Simulator limitation)

The iOS Simulator does not have a camera. This flow can only be partially validated.

1. Navigate to Inventory tab
2. Tap the camera button
3. Verify `CameraScanView` presents without crashing
4. On Simulator, the camera preview will be blank. Verify the UI renders (mode toggle, capture button area, recognized items area)
5. Dismiss the camera view
6. Verify the app returns to Inventory without crashes

**Note:** Real camera testing requires a physical device. Do not attempt to fix camera-specific issues on Simulator. Log them as "requires device testing" in TIMELINE.md.

### Flow 4: Recipe Browser

1. Navigate to the Recipes tab
2. Verify that seeded recipes appear (should see Indian, Italian, Mexican, American recipes at minimum)
3. Verify recipe cards show: title, image (may fail to load if URLs are dead), cuisine badge, time
4. Tap a cuisine filter; verify the list filters correctly
5. Tap a recipe card; verify `RecipeDetailView` opens with ingredients and instructions
6. In RecipeDetailView, verify the ingredient list renders with inventory-match indicators (checkmarks for items in inventory from Flow 2)
7. Navigate back to the recipe browser

**What to fix if broken:**
- If no recipes appear: check that `RecipePreloader.preloadIfNeeded()` runs on launch (it's called in `MealPlannerApp.init()`) and that `ExternalRecipeSeeder` successfully creates Recipe objects
- If images don't load: many seed URLs point to TheMealDB or external hosts. Log broken image URLs but don't block on fixing them (Module 2 will address seed data)
- If filtering crashes: check that `cuisineTypeRaw` values in seeded recipes match `CuisineType` enum raw values

### Flow 5: Meal Plan Generation

1. Navigate to the Calendar (Home) tab
2. Tap the "Generate" or meal plan creation button
3. Verify `MealPlanGeneratorView` appears
4. Select the current week
5. Tap generate
6. Verify that a meal plan is created with meals for each enabled day (lunch and dinner by default per `UserPreferences`)
7. Verify meals appear on the calendar in `HomeView`
8. Tap a meal card on the calendar; verify it navigates to the recipe detail
9. Navigate back to the calendar

**What to fix if broken:**
- If generation produces no meals: check that `MealPlanGeneratorService.generateMealPlan()` receives non-empty `inventory` and `preferences` with valid cuisine selections
- If the calendar doesn't show the generated meals: check that the `@Query` predicate in `HomeView` (line 22) correctly matches `plan.weekStartDate` against `appState.currentWeekStart` (formerly `masterAgent.currentWeekStart`)
- If week navigation arrows don't work: verify `appState.previousWeek()` and `appState.nextWeek()` are wired to the buttons in `WeekSelectorView`

### Flow 6: Shopping List Generation

This is the flow that was known-broken before Module 0. Validate the fix.

1. Ensure a meal plan exists from Flow 5
2. Navigate to the Shopping tab
3. Tap "Generate" to generate a shopping list
4. Select the meal plan from Flow 5
5. Verify that `ShoppingListService.generateShoppingList(from:inventory:)` is called (not the old agent path)
6. Verify shopping items appear, grouped by aisle
7. Verify items that ARE in inventory (from Flow 2) do NOT appear in the shopping list
8. Verify items that are NOT in inventory DO appear
9. Tap an item to toggle its "purchased" checkbox
10. Verify the toggle persists

**What to fix if broken:**
- If no items appear: this was the original bug. Verify Module 0's fix in `ShoppingListView.generateShoppingList(from:)` calls `ShoppingListService` directly and inserts the returned items into the model context
- If aisle grouping is wrong: check `ShoppingListService.inferAisle(for:)` keyword lists
- If inventory diff is wrong (items in inventory still appear): check that `ShoppingListService.generateShoppingList` correctly lowercases both ingredient names and inventory names before comparison

### Flow 7: Shopping List Export

1. With shopping list items from Flow 6 visible
2. Tap the Export button
3. Verify the export sheet appears with options (Reminders, Copy, Share)
4. Tap "Copy to Clipboard" (safest to test on Simulator)
5. Verify no crash

**Note:** Apple Reminders export requires Reminders permission. On Simulator, the permission dialog should appear. Grant it and verify items export. If the Simulator's Reminders app is not available, log as "requires device testing."

### Flow 8: Settings

1. Navigate to Settings tab
2. Change household size
3. Change default servings
4. Toggle breakfast enabled ON
5. Toggle dinner enabled OFF
6. Navigate away from Settings, then back
7. Verify all changes persisted

**What to fix if broken:**
- If changes don't persist: the SettingsView modifies `UserPreferences` in place via bindings. Check that `modelContext.save()` is called after each change (the current implementation saves inside each setter closure)

---

## Bug Fixes Required

Beyond flow validation, fix these specific issues if they survived Module 0:

### Bug 1: Empty cuisine experience

After onboarding, if the user selected Korean, Chinese, Mediterranean, or French cuisines, the recipe browser and meal plan generator will return few or zero results because the seed database has zero recipes for those cuisines.

**Fix for Module 1:** Do not add recipes (that's Module 2). Instead, ensure the app does not show an empty screen with no explanation. If filtered recipes return zero results, show a message: "No recipes available for [Cuisine] yet. Try selecting additional cuisines in Settings, or check back after an update."

Add this empty-state view to `RecipeBrowserView`'s filtered results section. Approximately 10 lines of SwiftUI.

### Bug 2: Verify AppState rename completeness

After Module 0's `MasterAgent` to `AppState` rename, grep the entire codebase for any remaining references:

```bash
grep -rn "MasterAgent\|masterAgent\|AgentError\|AgentRequest\|AgentResponse\|AgentProtocol\|InventoryManagerAgent\|RecipeAgent\|ShoppingListAgent\|SpoonacularService" --include="*.swift" .
```

The only acceptable hits are:
- Comments referencing the old architecture for historical context (acceptable but consider removing)
- `ExternalRecipeSeeder.swift` which may have a comment mentioning SpoonacularService (remove the comment)

Any non-comment reference to the old names is a Module 0 incomplete fix. Fix it.

---

## Tests to Write

### Test 1: `ShoppingListServiceTests.swift`

**New file:** `MealPlannerTests/ShoppingListServiceTests.swift`

```swift
import XCTest
@testable import MealPlanner

final class ShoppingListServiceTests: XCTestCase {

    func testGenerateShoppingListExcludesInventoryItems() {
        // Create a meal plan with one meal whose recipe needs: Tomatoes, Cream, Rice
        // Create inventory containing: Tomatoes, Rice
        // Call ShoppingListService.generateShoppingList(from:inventory:)
        // Assert: result contains Cream, does NOT contain Tomatoes or Rice
    }

    func testGenerateShoppingListCombinesQuantitiesAcrossRecipes() {
        // Create a meal plan with two meals, both needing "Onion" (1 + 2 = 3)
        // Create empty inventory
        // Call ShoppingListService.generateShoppingList(from:inventory:)
        // Assert: result contains one "Onion" item with amount 3
    }

    func testGenerateShoppingListAssignsAisles() {
        // Create a meal plan with a recipe needing: Chicken, Milk, Tomatoes
        // Call ShoppingListService.generateShoppingList(from:inventory:)
        // Assert: Chicken is in "Meat & Seafood", Milk is in "Dairy", Tomatoes is in "Produce"
    }

    func testGenerateShoppingListHandlesEmptyMealPlan() {
        // Create a meal plan with no meals
        // Call ShoppingListService.generateShoppingList(from:inventory:)
        // Assert: result is empty array, no crash
    }
}
```

Each test method should create in-memory SwiftData objects (MealPlan, PlannedMeal, Recipe, RecipeIngredient, InventoryItem) for its test case. Use `ModelContainer(for:configurations:)` with `isStoredInMemoryOnly: true`.

### Test 2: `CategoryInferenceTests.swift`

**New file:** `MealPlannerTests/CategoryInferenceTests.swift`

```swift
import XCTest
@testable import MealPlanner

final class CategoryInferenceTests: XCTestCase {

    func testProduceInference() {
        XCTAssertEqual(CategoryInference.inferCategory(from: "Tomatoes"), .produce)
        XCTAssertEqual(CategoryInference.inferCategory(from: "fresh garlic"), .produce)
        XCTAssertEqual(CategoryInference.inferCategory(from: "Red Onion"), .produce)
    }

    func testDairyInference() {
        XCTAssertEqual(CategoryInference.inferCategory(from: "Paneer"), .dairy)
        XCTAssertEqual(CategoryInference.inferCategory(from: "whole milk"), .dairy)
        XCTAssertEqual(CategoryInference.inferCategory(from: "Cheddar Cheese"), .dairy)
    }

    func testProteinInference() {
        XCTAssertEqual(CategoryInference.inferCategory(from: "Chicken breast"), .protein)
        XCTAssertEqual(CategoryInference.inferCategory(from: "firm tofu"), .protein)
    }

    func testGrainInference() {
        XCTAssertEqual(CategoryInference.inferCategory(from: "Basmati Rice"), .grains)
        XCTAssertEqual(CategoryInference.inferCategory(from: "penne pasta"), .grains)
    }

    func testSpiceInference() {
        XCTAssertEqual(CategoryInference.inferCategory(from: "Garam Masala"), .spices)
        XCTAssertEqual(CategoryInference.inferCategory(from: "ground cumin"), .spices)
    }

    func testUnknownDefaultsToOther() {
        XCTAssertEqual(CategoryInference.inferCategory(from: "xylophone"), .other)
    }
}
```

### Running all tests

```bash
xcodebuild test \
  -project MealPlanner/MealPlanner.xcodeproj \
  -scheme MealPlanner \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  2>&1 | tail -30
```

**Expected:** all tests pass (3 existing MealPlanGeneratorTests + 4 new ShoppingListServiceTests + 6 new CategoryInferenceTests = 13 total test methods).

---

## Files Created (2)

| File | Purpose |
|------|---------|
| `MealPlannerTests/ShoppingListServiceTests.swift` | Validates shopping list diff, quantity combining, aisle assignment, empty input |
| `MealPlannerTests/CategoryInferenceTests.swift` | Validates ingredient category keyword matching |

## Files Modified (estimated 1-2)

| File | Change |
|------|--------|
| `Views/Recipes/RecipeBrowserView.swift` | Add empty-state message when cuisine filter returns zero results |
| Any file with leftover old-name references from Module 0 | Fix references |

---

## Definition of Done

- [ ] All 8 validation flows pass on iOS Simulator (iPhone 16)
- [ ] No crashes during any flow
- [ ] Shopping list generation produces correct items (the previously-broken flow)
- [ ] Empty-cuisine-filter message shows in RecipeBrowserView for cuisines with no recipes
- [ ] `grep -rn "MasterAgent\|AgentError\|AgentRequest\|AgentResponse" --include="*.swift" .` returns zero non-comment hits
- [ ] `ShoppingListServiceTests` passes (4 test methods)
- [ ] `CategoryInferenceTests` passes (6 test methods)
- [ ] `MealPlanGeneratorTests` still passes (3 test methods)
- [ ] Total: 13 test methods, all green

---

## After implementation is complete

1. Run all tests and confirm 13/13 pass
2. Update `AGENTS.md` if any convention or structure changed
3. Append an entry to `TIMELINE.md` with: flows tested (pass/fail), bugs found and fixed, tests written and results
4. Update Module 1 status in `ROADMAP.md` to Complete
5. Do not begin Module 2 until steps 1-4 are done

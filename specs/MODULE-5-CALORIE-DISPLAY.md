# Module 5: Basic Calorie and Nutritional Display

**Type:** Coding agent task
**Prerequisites:** Modules 2-4 complete (seed data has nutritional values, user recipe creation supports optional nutrition entry, Instacart integration is live)
**Output:** Users can see calorie and macro information per recipe and per day on the calendar view. No goal-setting or calorie-based plan generation, display only.

---

## Objective

Surface the nutritional data that already exists in the Recipe model (added in Module 0, populated in Module 2, optionally entered in Module 3) in the UI. This is the free tier's health awareness feature. It gives users enough information to make informed choices without the paid tier's goal-based meal plan optimization.

---

## Changes

### 1. `Views/Recipes/RecipeCardView.swift` - Add calorie badge

Add a small calorie indicator to the recipe card, shown only when `recipe.hasNutritionalData` is true.

Position: bottom-right corner of the card, next to the existing time indicator.

```swift
if let calories = recipe.caloriesPerServing {
    HStack(spacing: 2) {
        Image(systemName: "flame.fill")
            .font(.caption2)
            .foregroundColor(.orange)
        Text("\(Int(calories)) cal")
            .font(.caption2)
            .foregroundColor(.secondary)
    }
}
```

### 2. `Views/Recipes/RecipeDetailView.swift` - Add nutrition section

Add a new section below the ingredients list, before the instructions, visible only when `recipe.hasNutritionalData` is true.

```swift
if recipe.hasNutritionalData {
    Section("Nutrition Per Serving") {
        NutritionSummaryView(
            calories: recipe.caloriesPerServing,
            protein: recipe.proteinGrams,
            carbs: recipe.carbsGrams,
            fat: recipe.fatGrams,
            servings: recipe.servings
        )
    }
}
```

### 3. New file: `Views/Components/NutritionSummaryView.swift`

A reusable component that displays nutritional data in a horizontal bar layout. Used in RecipeDetailView and DayNutritionView.

```swift
import SwiftUI

struct NutritionSummaryView: View {
    let calories: Double?
    let protein: Double?
    let carbs: Double?
    let fat: Double?
    let servings: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let cal = calories {
                HStack {
                    Image(systemName: "flame.fill")
                        .foregroundColor(.orange)
                    Text("\(Int(cal)) calories per serving")
                        .font(.subheadline)
                        .fontWeight(.medium)
                    Spacer()
                }
            }

            HStack(spacing: 16) {
                if let p = protein {
                    MacroChip(label: "Protein", value: p, unit: "g", color: .blue)
                }
                if let c = carbs {
                    MacroChip(label: "Carbs", value: c, unit: "g", color: .green)
                }
                if let f = fat {
                    MacroChip(label: "Fat", value: f, unit: "g", color: .yellow)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct MacroChip: View {
    let label: String
    let value: Double
    let unit: String
    let color: Color

    var body: some View {
        VStack(spacing: 2) {
            Text("\(Int(value))\(unit)")
                .font(.subheadline)
                .fontWeight(.semibold)
            Text(label)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(color.opacity(0.1))
        .cornerRadius(8)
    }
}
```

### 4. `Views/Home/HomeView.swift` - Add daily calorie total

Below the day's meal cards (or in a collapsible footer), show the total calories for that day's planned meals.

Add a computed property or helper function that sums `caloriesPerServing` across all meals for a given day in the meal plan:

```swift
private func dailyCalories(for date: Date, in mealPlan: MealPlan) -> Int? {
    let dayMeals = mealPlan.meals.filter { meal in
        Calendar.current.isDate(meal.date, inSameDayAs: date)
    }

    let recipesWithCalories = dayMeals.compactMap { meal -> Double? in
        // Get the recipe associated with this meal
        // Return its caloriesPerServing, or nil if not available
        meal.recipe?.caloriesPerServing
    }

    guard !recipesWithCalories.isEmpty else { return nil }
    return Int(recipesWithCalories.reduce(0, +))
}
```

Display this below each day row:

```swift
if let dailyCal = dailyCalories(for: date, in: currentMealPlan) {
    HStack(spacing: 4) {
        Image(systemName: "flame")
            .font(.caption2)
            .foregroundColor(.orange)
        Text("\(dailyCal) cal")
            .font(.caption2)
            .foregroundColor(.secondary)
    }
}
```

**Important:** this depends on how `MealPlan` relates to its meals and how meals reference recipes. Check the actual `MealPlan` model and `PlannedMeal` (or equivalent) before implementing. The access pattern above (`meal.recipe?.caloriesPerServing`) assumes a direct relationship. If the meal stores a recipe ID instead of a direct reference, resolve it via `@Query` or by fetching from the model context.

### 5. `Views/MealPlan/MealPlanGeneratorView.swift` - Weekly calorie summary

After a meal plan is generated (in the preview/confirmation section), show a weekly calorie summary:

```swift
private func weeklyCalorieSummary(meals: [GeneratedMeal]) -> some View {
    let totalCalories = meals.compactMap { $0.recipe?.caloriesPerServing }
        .reduce(0, +)
    let mealsWithData = meals.filter { $0.recipe?.caloriesPerServing != nil }.count

    if mealsWithData > 0 {
        return AnyView(
            VStack(alignment: .leading, spacing: 4) {
                Text("Weekly Nutrition Estimate")
                    .font(.headline)
                Text("~\(Int(totalCalories)) total calories across \(mealsWithData) meals")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                if mealsWithData < meals.count {
                    Text("\(meals.count - mealsWithData) meals missing nutrition data")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }
        )
    } else {
        return AnyView(EmptyView())
    }
}
```

**Note:** `GeneratedMeal` and `GeneratedRecipe` are types from `MealPlanGeneratorService`. Check whether `GeneratedRecipe` has access to `caloriesPerServing`. If not, it needs to be added to `GeneratedRecipe` and populated during generation from the source `Recipe` model.

---

## Edge Cases

1. **Recipe without nutritional data:** all nutrition UI elements check `hasNutritionalData` or nil-check the values. Nothing crashes, nothing shows placeholder zeros.
2. **Mixed plan (some meals have data, some don't):** daily total shows what it can and doesn't claim completeness. The weekly summary explicitly states how many meals are missing data.
3. **User-created recipe without nutrition:** the user left the optional fields empty. No calorie display for that recipe, no impact on recipes that do have data.
4. **Very high/low calorie values:** display as-is. The seed data sanity ranges (Module 2) should prevent wild values, and user-entered values are their responsibility.

---

## Tests

No new test file for this module. Validation is manual:

1. Open a seeded recipe with nutritional data in RecipeDetailView
2. Verify the "Nutrition Per Serving" section appears with calories and macro chips
3. Verify a recipe without nutritional data does NOT show the section
4. Generate a meal plan
5. Verify daily calorie totals appear in HomeView
6. Verify the weekly summary appears in MealPlanGeneratorView after generation
7. Create a user recipe without nutrition data, verify it shows no calorie badge on the card

Run existing tests to confirm nothing broke:

```bash
xcodebuild test \
  -project MealPlanner/MealPlanner.xcodeproj \
  -scheme MealPlanner \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

---

## Files Created (1)

| File | Purpose |
|------|---------|
| `Views/Components/NutritionSummaryView.swift` | Reusable calorie and macro display component |

## Files Modified (4)

| File | Change |
|------|--------|
| `Views/Recipes/RecipeCardView.swift` | Add calorie badge |
| `Views/Recipes/RecipeDetailView.swift` | Add nutrition section |
| `Views/Home/HomeView.swift` | Add daily calorie total per day row |
| `Views/MealPlan/MealPlanGeneratorView.swift` | Add weekly calorie summary after generation |

---

## Definition of Done

- [ ] Recipe cards show calorie badge when nutritional data exists
- [ ] RecipeDetailView shows nutrition section with calories and macro chips
- [ ] Recipes without nutritional data show no nutrition UI
- [ ] HomeView shows per-day calorie totals for planned meals
- [ ] MealPlanGeneratorView shows weekly calorie summary with meal-count disclaimer
- [ ] All existing tests still pass

---

## After implementation is complete

1. Run all tests
2. Update `AGENTS.md` to add `NutritionSummaryView.swift` to the folder structure
3. Append an entry to `TIMELINE.md`
4. Update Module 5 status in `ROADMAP.md` to Complete
5. Do not begin Module 6 until steps 1-4 are done

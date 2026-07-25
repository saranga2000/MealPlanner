# Module 2: Seed Data Expansion

**Type:** Coding agent task
**Prerequisites:** Module 1 complete (app stable, all flows validated)
**Output:** The seed recipe database covers all 11 supported cuisines with at least 5 recipes each, all seed recipes have nutritional data, and vegetarian filtering works correctly across all cuisines.

---

## Objective

Expand the local recipe seed database from 22 recipes (5 Indian, 5 Italian, 5 Mexican, 5 American, 1 Thai, 1 Japanese, 0 Korean, 0 Chinese, 0 Mediterranean, 0 French, 0 Middle Eastern) to at least 55 recipes (5 per cuisine). Add calorie and macro nutritional data to every seed recipe. Ensure that at least 2 recipes per cuisine are vegetarian-compatible (dietary tag `.vegetarian` or `.vegan`), so users who select vegetarian in onboarding have recipes in every cuisine.

---

## What to change

### Step 1: Update `makeSimpleRecipe` helper signature

In `Services/ExternalRecipeSeeder.swift`, the `makeSimpleRecipe` helper needs to accept the new nutritional fields added in Module 0 and proper dietary tags.

Change the function signature from:

```swift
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
```

To:

```swift
private func makeSimpleRecipe(
    id: String,
    title: String,
    description: String,
    image: String,
    source: String,
    sourceType: RecipeSourceType,
    cuisine: CuisineType,
    dietary: [DietaryType],
    prepMinutes: Int = 15,
    cookMinutes: Int = 25,
    servings: Int = 4,
    calories: Double?,
    protein: Double?,
    carbs: Double?,
    fat: Double?,
    instructions: [String],
    ingredients: [(String, Double, String)]
) -> Recipe {
```

And update the body to pass the new fields:

```swift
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
```

### Step 2: Update ALL existing seed recipes

Update every existing `makeSimpleRecipe` call in `localSeeds()` to use the new signature. For each recipe:

1. Change `dietaryInfo: [.none]` to the correct dietary tags (e.g., Palak Paneer is `.vegetarian`, Vegan Pad Thai would be `.vegan`)
2. Add nutritional estimates per serving

**Source for nutritional data:** Use USDA FoodData Central (https://fdc.nal.usda.gov/) or a reliable recipe nutrition calculator to estimate per-serving values. The numbers do not need to be medically precise. They need to be in the right ballpark (within 20% of a careful calculation). For seed data, reasonable estimates are acceptable.

**Example of an updated existing recipe:**

```swift
seeds.append(makeSimpleRecipe(
    id: "seed_ind_2", title: "Palak Paneer",
    description: "Cottage cheese cubes in spinach gravy.",
    image: "https://www.themealdb.com/images/media/meals/rvypvv1511257635.jpg",
    source: "Local", sourceType: .userCreated, cuisine: .indian,
    dietary: [.vegetarian],
    prepMinutes: 15, cookMinutes: 25, servings: 4,
    calories: 320, protein: 18, carbs: 12, fat: 24,
    instructions: [
        "Blanch spinach and blend.",
        "Fry paneer cubes.",
        "Cook spices and add spinach.",
        "Add paneer."
    ],
    ingredients: [
        ("Spinach", 500, "g"), ("Paneer", 200, "g"),
        ("Onion", 1, "unit"), ("Tomato", 1, "unit"),
        ("Garlic", 2, "cloves")
    ]
))
```

### Step 3: Add new seed recipes for missing cuisines

Add recipes to `localSeeds()` following the exact same pattern. Use `sourceType: .userCreated` and `source: "Local"` for all new hand-authored recipes.

**Required new recipes (minimum 5 per cuisine, at least 2 vegetarian per cuisine):**

#### Korean (5 new, IDs: seed_kr_1 through seed_kr_5)
Suggested recipes (agent may substitute if better options exist, but must maintain dietary diversity):
- Bibimbap (vegetarian version with tofu) - `.vegetarian`
- Kimchi Jjigae (vegetarian version with tofu) - `.vegetarian`, `.vegan`
- Japchae (glass noodle stir fry) - `.vegetarian`
- Bulgogi (beef)
- Tteokbokki (spicy rice cakes) - `.vegetarian`, `.vegan`

#### Chinese (5 new, IDs: seed_cn_1 through seed_cn_5)
- Mapo Tofu - `.vegetarian`, `.vegan`
- Vegetable Fried Rice - `.vegetarian`, `.vegan`
- Kung Pao Chicken
- Hot and Sour Soup - `.vegetarian`
- Dan Dan Noodles

#### Mediterranean (5 new, IDs: seed_med_1 through seed_med_5)
- Falafel - `.vegetarian`, `.vegan`
- Greek Salad - `.vegetarian`
- Shakshuka - `.vegetarian`
- Grilled Lamb Kofta
- Hummus and Pita - `.vegetarian`, `.vegan`

#### French (5 new, IDs: seed_fr_1 through seed_fr_5)
- Ratatouille - `.vegetarian`, `.vegan`
- Vegetable Quiche - `.vegetarian`
- Coq au Vin
- French Onion Soup - `.vegetarian`
- Croque Monsieur

#### Middle Eastern (5 new, IDs: seed_me_1 through seed_me_5)
- Mujadara (lentils and rice) - `.vegetarian`, `.vegan`
- Fattoush Salad - `.vegetarian`, `.vegan`
- Chicken Shawarma
- Baba Ganoush - `.vegetarian`, `.vegan`
- Lamb Kofta Kebabs

#### Thai (4 more, IDs: seed_th_2 through seed_th_5, seed_th_1 = existing Pad Thai)
- Green Curry (vegetarian) - `.vegetarian`, `.vegan`
- Tom Yum Soup
- Thai Basil Stir Fry - `.vegetarian`
- Mango Sticky Rice - `.vegetarian`, `.vegan`, `.glutenFree`

#### Japanese (4 more, IDs: seed_jp_2 through seed_jp_5, seed_jp_1 = existing Sushi Rolls)
- Miso Soup - `.vegetarian`, `.vegan`
- Vegetable Tempura - `.vegetarian`
- Teriyaki Chicken
- Edamame Salad - `.vegetarian`, `.vegan`, `.glutenFree`

**Total new recipes: 33**
**Total after expansion: 55 (22 existing + 33 new)**

### Step 4: Fix existing ID for Thai/Japanese

The existing Pad Thai uses ID `seed_asia_1` and Sushi Rolls uses `seed_asia_2`. Rename these to `seed_th_1` and `seed_jp_1` respectively for consistency. Since Module 0 updates the reset flag (forcing a fresh database), old IDs won't collide.

### Step 5: Update image URLs

For new recipes, use placeholder image URLs in this format:
```
https://via.placeholder.com/500x500.png?text=Recipe+Name
```

These are intentionally temporary. A future module will replace them with real images. Using broken TheMealDB URLs (as some existing seeds do) is worse than a clean placeholder, because a broken URL creates a poor visual experience while a placeholder is clearly intentional.

### Step 6: Update existing non-vegetarian Indian recipes

The founder's household is Indian vegetarian (no eggs). Currently, `seed_ind_1` is "Butter Chicken" (not vegetarian). Keep it (the app serves all users, not just vegetarians), but add one more Indian vegetarian recipe to bring the Indian vegetarian count to at least 5:

```swift
seeds.append(makeSimpleRecipe(
    id: "seed_ind_6", title: "Vegetable Biryani",
    description: "Fragrant rice with mixed vegetables and aromatic spices.",
    image: "https://via.placeholder.com/500x500.png?text=Vegetable+Biryani",
    source: "Local", sourceType: .userCreated, cuisine: .indian,
    dietary: [.vegetarian, .vegan],
    prepMinutes: 20, cookMinutes: 40, servings: 4,
    calories: 380, protein: 8, carbs: 62, fat: 12,
    instructions: [
        "Soak basmati rice for 30 minutes.",
        "Sauté onions, add vegetables and spices.",
        "Layer rice and vegetables in a pot.",
        "Seal and cook on low heat for 25 minutes."
    ],
    ingredients: [
        ("Basmati Rice", 2, "cups"), ("Mixed Vegetables", 300, "g"),
        ("Onion", 2, "units"), ("Biryani Masala", 2, "tbsp"),
        ("Ghee", 2, "tbsp"), ("Saffron", 1, "pinch"),
        ("Cilantro", 1, "bunch"), ("Mint", 0.5, "bunch")
    ]
))
```

This brings Indian to 6 recipes total (5 vegetarian: Palak Paneer, Chana Masala, Aloo Gobi, Dal Tadka, Vegetable Biryani; 1 non-vegetarian: Butter Chicken).

---

## Nutritional Data Guidelines

All nutritional values are **per serving**. Use these rough ranges as sanity checks:

| Meal type | Calories | Protein (g) | Carbs (g) | Fat (g) |
|-----------|----------|-------------|-----------|---------|
| Light salad/soup | 150-300 | 5-15 | 15-30 | 5-15 |
| Standard main dish | 300-550 | 15-35 | 30-60 | 10-25 |
| Heavy/rich dish | 500-800 | 20-40 | 40-80 | 20-40 |
| Side dish / appetizer | 100-250 | 3-10 | 10-25 | 5-15 |

If a recipe's estimated values fall outside these ranges, double-check the calculation. It might still be correct (a cream-heavy pasta can hit 800 cal), but it should be intentional.

---

## Dietary Tag Rules

Apply tags accurately. When in doubt, leave the tag off rather than incorrectly including it.

- `.vegetarian` - no meat, no fish, no poultry. Eggs and dairy are allowed.
- `.vegan` - no animal products at all (no meat, fish, dairy, eggs, honey). If a recipe is vegan, also include `.vegetarian`.
- `.glutenFree` - no wheat, barley, rye, or derivatives. Rice, corn, potato are fine.
- `.dairyFree` - no milk, cheese, butter, cream, yogurt, ghee.
- `.none` - contains meat/fish and no special restrictions. Do NOT use `.none` alongside other tags.

**Indian vegetarian note:** the founder's dietary preference is "Vegetarian (no eggs)." The app's DietaryType enum has both `.vegetarian` (allows eggs) and `.vegetarianWithEggs` (also allows eggs, confusingly named). For Indian vegetarian recipes, use `.vegetarian` and ensure the recipe does not contain eggs. The distinction matters for filtering.

---

## Tests

No new test files for this module. Validation is done by running Module 1's Flow 4 (Recipe Browser) and Flow 5 (Meal Plan Generation) after the seed data changes:

1. Build and launch on Simulator
2. Complete onboarding selecting Korean, Chinese, and Mediterranean cuisines
3. Navigate to Recipes tab
4. Filter by Korean: verify 5 recipes appear
5. Filter by Chinese: verify 5 recipes appear
6. Filter by Mediterranean: verify 5 recipes appear
7. Filter by Indian: verify 6 recipes appear
8. Run meal plan generation with Vegetarian dietary preference
9. Verify generated meals include recipes from multiple cuisines
10. Verify all meal plan recipes are tagged as vegetarian

Run existing tests to confirm nothing broke:

```bash
xcodebuild test \
  -project MealPlanner/MealPlanner.xcodeproj \
  -scheme MealPlanner \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

---

## Files Modified (1)

| File | Change |
|------|--------|
| `Services/ExternalRecipeSeeder.swift` | Updated `makeSimpleRecipe` signature, updated all existing seeds with dietary tags and nutritional data, added 34 new seed recipes (33 for missing cuisines + 1 more Indian vegetarian) |

---

## Definition of Done

- [ ] Every `CuisineType` enum case has at least 5 seed recipes
- [ ] Every seed recipe has non-nil `caloriesPerServing`, `proteinGrams`, `carbsGrams`, `fatGrams`
- [ ] Every cuisine has at least 2 recipes tagged `.vegetarian` or `.vegan`
- [ ] No recipe tagged `.vegetarian` contains meat, fish, or poultry in its ingredients
- [ ] No recipe tagged `.vegan` contains dairy, eggs, or honey in its ingredients
- [ ] Existing Pad Thai ID changed from `seed_asia_1` to `seed_th_1`
- [ ] Existing Sushi Rolls ID changed from `seed_asia_2` to `seed_jp_1`
- [ ] App builds and all existing tests pass
- [ ] Recipe browser shows correct recipes when filtered by any cuisine
- [ ] Meal plan generation with Vegetarian preference produces only vegetarian meals

---

## After implementation is complete

1. Run all tests
2. Update `AGENTS.md` only if the folder structure or a convention changed (unlikely for this module)
3. Append an entry to `TIMELINE.md` listing: number of recipes added per cuisine, total recipe count, any dietary tagging decisions made
4. Update Module 2 status in `ROADMAP.md` to Complete
5. Do not begin Module 3 until steps 1-4 are done

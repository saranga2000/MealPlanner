# Recipe Data Pipeline Strategy

This document describes how to build a rich recipe database for MealPlanner without hand-typing hundreds of recipes. The pipeline runs during development (on your Mac, not in the app) and produces a Swift file that gets compiled into the app as seed data.

---

## The Problem

The current seed database has 22 hand-written recipes. The app needs 200+ to feel substantive across 11 cuisines, with photos and nutritional data. Hand-writing each recipe is not scalable.

## The Solution: Three-Layer Pipeline

### Layer 1: TheMealDB Bulk Pull (free, immediate, ~250 recipes)

TheMealDB is a free, open, community-maintained recipe database with good photos. The app already uses it. The current code fetches recipes one at a time at runtime. Instead, we bulk-pull everything once during development and bake it into the seed data.

**What it has:** recipe name, instructions, ingredients with measurements, a 400x400 food photo, YouTube video links, cuisine area classification.

**What it lacks:** nutritional data, dietary tags, Korean recipes (TheMealDB has very few), Mediterranean as a distinct area.

**How to pull:**

TheMealDB's free API (test key `1`) supports:
- `filter.php?a=Indian` - list all Indian meals (returns ID, name, thumb)
- `lookup.php?i={id}` - get full recipe detail by ID
- `list.php?a=list` - list all available areas

The pipeline script:
1. Call `list.php?a=list` to get all areas
2. For each area that maps to our CuisineType enum (Indian, Italian, Mexican, Thai, Chinese, Japanese, French, American), call `filter.php?a={Area}`
3. For each returned meal ID, call `lookup.php?i={id}` to get the full recipe
4. Map TheMealDB areas to our CuisineType:
   - "Indian" -> .indian
   - "Italian" -> .italian
   - "Mexican" -> .mexican
   - "Thai" -> .thai
   - "Chinese" -> .chinese
   - "Japanese" -> .japanese
   - "French" -> .french
   - "American" -> .american
   - "British", "Canadian", "Dutch" -> .american (or skip)
   - "Moroccan", "Turkish", "Egyptian" -> .middleEastern
   - "Greek" -> .mediterranean
   - "Croatian" -> .mediterranean
5. Output each recipe as a `makeSimpleRecipe(...)` call

**Rate limiting:** the test key has no documented rate limit but don't abuse it. Add a 500ms delay between requests. Total pull takes ~5 minutes for 250 recipes.

**Write this as a Python or Swift script** that outputs a `.swift` file. The coding agent runs it once, reviews the output, commits the result.

Example output per recipe:
```swift
seeds.append(makeSimpleRecipe(
    id: "mealdb_52772", title: "Teriyaki Chicken Casserole",
    description: "Chicken",
    image: "https://www.themealdb.com/images/media/meals/wvpsxx1468256321.jpg",
    source: "TheMealDB", sourceType: .mealDB, cuisine: .japanese,
    dietary: [.none],
    prepMinutes: 10, cookMinutes: 35, servings: 4,
    calories: nil, protein: nil, carbs: nil, fat: nil,
    instructions: ["Preheat oven to 350.", "Combine soy sauce...", ...],
    ingredients: [("Soy Sauce", 3, "tbsp"), ("Water", 0.5, "cup"), ...]
))
```

### Layer 2: Nutritional Data Enrichment (USDA FoodData Central)

TheMealDB has zero nutritional data. We estimate it using the USDA FoodData Central API.

**USDA FoodData Central API:**
- Free, no key needed for basic access (or free key for higher rate limits)
- Endpoint: `https://api.nal.usda.gov/fdc/v1/foods/search?query={ingredient}&api_key=DEMO_KEY`
- Returns calories, protein, carbs, fat per 100g for any food item

**Estimation approach:**

For each recipe, sum the nutritional contribution of each ingredient:
1. For each ingredient, search USDA FDC for the closest match
2. Get calories/protein/carbs/fat per 100g
3. Convert using the recipe's amount and unit (e.g., 500g spinach at 23 cal/100g = 115 cal)
4. Sum across all ingredients
5. Divide by servings

This is approximate. It doesn't account for cooking methods (frying adds calories from oil absorption, etc.). But it's within 20% of reality for most recipes, which is good enough for the free tier's display-only feature.

**Practical shortcut:** rather than calling the USDA API for every ingredient in every recipe (thousands of calls), build a lookup table of the ~200 most common cooking ingredients with their per-100g nutritional values. Cache this once and reuse it across all recipes.

Common ingredients to pre-cache:
- Proteins: chicken breast, ground beef, tofu, paneer, eggs, lentils, chickpeas, salmon, shrimp
- Grains: rice (white, brown, basmati), pasta, bread, flour, oats, naan
- Produce: tomato, onion, garlic, potato, spinach, bell pepper, carrot, broccoli, mushroom, avocado
- Dairy: milk, cream, butter, ghee, yogurt, cheddar, mozzarella, parmesan
- Oils/fats: olive oil, vegetable oil, coconut oil
- Pantry: sugar, soy sauce, coconut milk, tomato paste, beans (black, kidney), corn
- Spices: negligible calories, skip (set to 0)

This lookup table is ~100 entries and covers 90%+ of recipe ingredients. Ingredients not in the table get null nutritional values.

### Layer 3: Gap-Fill for Missing Cuisines (manual + community)

TheMealDB has weak or no coverage for:
- **Korean:** very few recipes. Supplement with 10-15 hand-curated recipes (bibimbap, bulgogi, japchae, tteokbokki, kimchi jjigae, sundubu-jjigae, kimbap, dakgalbi, haemul pajeon, kongnamul-guk)
- **Mediterranean:** TheMealDB has "Greek" and "Croatian" but not "Mediterranean" as an area. Map those, plus add 5-10 more (falafel, shakshuka, hummus, tabbouleh, moussaka, baba ganoush, fattoush, spanakopita)
- **Middle Eastern:** TheMealDB has "Moroccan", "Turkish", "Egyptian" areas. Map these plus add specific dishes (shawarma, mujadara, kibbeh, mansaf)
- **Indian vegetarian:** TheMealDB has Indian recipes but many contain chicken/lamb. Filter for vegetarian, then add more (rajma, chole bhature, baingan bharta, dal makhani, paneer butter masala, samosa, dosa, idli, pav bhaji, vada pav)

For these hand-curated recipes:
- Write them in the same `makeSimpleRecipe` format
- Use Unsplash or Pexels for photos (see below)
- Estimate nutritional data using the Layer 2 lookup table

### Food Photography Strategy

For a premium feel, every recipe needs a good photo. Three sources in priority order:

1. **TheMealDB images (already have):** the ~250 recipes pulled in Layer 1 come with 400x400 food photos. These are decent quality, well-lit, and already hosted. Use TheMealDB's CDN URL directly. These images are free for use with attribution.

2. **Unsplash API (for hand-curated recipes):** Unsplash has thousands of food photos, free for commercial use, no attribution legally required (though requested). The API lets you search by keyword and get direct image URLs with dynamic resizing.
   - API endpoint: `GET https://api.unsplash.com/search/photos?query=bibimbap+korean+food&per_page=3`
   - Returns URLs in multiple sizes (raw, full, regular 1080px, small 400px, thumb 200px)
   - For seed data, use the `regular` size (1080px wide)
   - Rate limit: 50 req/hr for demo apps, apply for production (5000 req/hr) if needed
   - Run this as part of the pipeline script, not at runtime in the app

3. **Pexels API (backup):** similar to Unsplash, free, credit requested. Use if Unsplash doesn't have a good match for a specific dish.

**Important:** for launch, store the image URLs in the seed data (pointing to Unsplash/Pexels/TheMealDB CDNs). The app loads them over the network. This means the app needs network access for images even in "local-only" mode. If this is unacceptable, the pipeline should download the images and bundle them as assets in the app binary. That increases app size by ~50-100MB (200 recipes x 200-500KB per image). Decision for the founder: accept network-loaded images (smaller app, requires connectivity for images) or bundle them (larger app, works fully offline).

---

## Pipeline Implementation

Write this as a Python script (easier for data processing than Swift) that outputs a Swift file.

**File:** `tools/recipe_pipeline.py` (lives in repo but is not part of the iOS build)

**Inputs:** TheMealDB API, USDA FDC API, Unsplash API, a hand-curated YAML/JSON file for gap-fill recipes

**Output:** `MealPlanner/MealPlanner/Services/GeneratedSeeds.swift` - a file containing a single function `func generatedSeeds() -> [Recipe]` with all the `makeSimpleRecipe` calls

**Steps:**
1. Pull all recipes from TheMealDB by area
2. Map to CuisineType, skip unmappable areas
3. Tag dietary info (scan ingredients for meat/fish/dairy/eggs keywords to auto-classify)
4. Load the nutritional lookup table
5. Estimate calories/protein/carbs/fat for each recipe
6. Load hand-curated gap-fill recipes from YAML
7. For gap-fill recipes without images, search Unsplash and pick the best match
8. Generate the Swift output file
9. Print a summary: recipes per cuisine, recipes with/without nutritional data, recipes with/without images

The coding agent runs this once, reviews the output for obvious errors (wrong cuisine mapping, absurd calorie values), and commits the result. The pipeline can be re-run if TheMealDB adds new recipes or the nutritional lookup table is improved.

---

## Expected Output

| Cuisine | From TheMealDB | Hand-curated | Total |
|---------|---------------|--------------|-------|
| Indian | ~15 | 10-15 (vegetarian focus) | 25-30 |
| Italian | ~20 | 0 | 20 |
| Mexican | ~10 | 5 | 15 |
| Thai | ~10 | 3 | 13 |
| Chinese | ~15 | 5 | 20 |
| Japanese | ~10 | 5 | 15 |
| French | ~15 | 0 | 15 |
| American | ~20 | 0 | 20 |
| Korean | ~2 | 12 | 14 |
| Mediterranean | ~8 (Greek+Croatian) | 7 | 15 |
| Middle Eastern | ~10 (Moroccan+Turkish+Egyptian) | 5 | 15 |
| **Total** | **~135** | **~65** | **~200** |

200 recipes is a strong launch database. Combined with the URL import feature (Module 3), users can add any recipe they find online. The seed database is the floor, not the ceiling.

---

## What This Replaces in Module 2

The current Module 2 spec asks the coding agent to hand-write 34 recipes. With this pipeline, Module 2 becomes:
1. Build and run the pipeline script
2. Review the generated Swift file
3. Replace the current `localSeeds()` content with the generated output
4. Verify all cuisines have recipes and all dietary filters work
5. Run the pipeline's nutritional estimation
6. Spot-check a few recipes for reasonable calorie values

This is faster, produces more recipes, and produces better data than hand-writing.

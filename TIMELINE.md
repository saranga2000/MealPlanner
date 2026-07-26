# TIMELINE.md

Append-only log. Never edit past entries.

---

## Session 0 - 2026-07-24 (Sonnet 4.6)

**Module:** Pre-Module 0, architecture audit
**Files created:** AGENTS.md (v1), ROADMAP.md (v1), TIMELINE.md
**Files modified:** None (no Swift/Xcode files touched)
**Tests run:** None

**Summary:** Extracted and reviewed project zip from previous abandoned attempt. Traced call sites across all 48 Swift files to determine live vs. dead code. Confirmed build succeeds (per build_log.txt from 2026-01-16). Identified multi-agent layer as mostly dead. Established two-tier product vision (free/local + paid/cloud). Researched Instacart Developer Platform API and affiliate program. Recommended Apple-only platform scope via CloudKit.

**Deviation from spec:** Significant. See AGENTS.md "Key Architecture Decisions."

---

## Session 1 - 2026-07-24 (Opus 4.6)

**Module:** Pre-Module 0, vision alignment and artifact correction
**Files created:** AGENTS.md (v2, full rewrite), ROADMAP.md (v2, full rewrite), CLAUDE.md (stub), .continue/rules/orientation.md
**Files modified:** TIMELINE.md (this entry appended)
**Tests run:** None

**Summary:** Reviewed all Session 0 artifacts for correctness. Found and corrected factual errors: ShoppingListAgent IS live (called from ShoppingListView:274) but has a data-casting bug causing silent failure; InventoryManagerAgent is partially live (inferCategory used, scanImage is a stub). Captured founder's vision (meal kit replacement at grocery prices for underserved cuisines/diets, health-goal roadmap). Researched competitive landscape (Jow, useLadle, Eat This Much, Plan to Eat). Discovered TheMealDB has zero nutritional data, meaning Recipe model needs calorie/macro fields added now. Found seed data gaps: zero recipes for Korean, Chinese, Mediterranean, French. Found no UI for user recipe creation despite model support. Decided: nutritional fields added to model in Module 0; basic calorie display is free tier, goal-based planning is paid; user recipe creation via manual entry + URL import (JSON-LD) for free tier, photo/OCR for paid. Added stabilization/QA module to roadmap before Instacart integration. Fixed .continue config to use working rules mechanism instead of buggy file:// relative paths.

**Blockers:** None. Next step: execute Module 0 cleanup.

---

## Session 2 - 2026-07-25 (Opus 4.6)

**Module:** Pre-Module 0, remaining spec writing and grocery provider research
**Files created:** specs/MODULE-2-SEED-DATA.md, specs/MODULE-3-RECIPE-CREATION.md, specs/MODULE-5-CALORIE-DISPLAY.md, specs/MODULE-6-ANALYTICS.md, specs/MODULE-7-APPSTORE.md
**Files modified:** AGENTS.md (added grocery provider research findings), specs/MODULE-4-INSTACART.md (updated to "Instacart primary + export fallback" framing), TIMELINE.md (this entry)
**Tests run:** None

**Summary:** Researched DoorDash, Walmart, and Grubhub as alternative grocery delivery providers. Found that none have an API equivalent to Instacart's "send ingredients, get checkout URL" pattern. DoorDash developer platform is merchant-facing. Walmart Commerce API requires special approval. Grubhub is restaurant-only. Decided: Instacart is the deep integration (API-based, commission-earning), other providers supported via existing clipboard/Reminders/share sheet export. Updated Module 4 spec and AGENTS.md accordingly. Wrote all remaining free-tier module specs: Module 2 (seed data expansion, 33 new recipes across 7 cuisines, nutritional data for all), Module 3 (user recipe creation via manual form + URL import via JSON-LD parser), Module 5 (calorie and macro display in recipe cards, detail view, daily totals, weekly summary), Module 6 (TelemetryDeck analytics, 16 events across activation/retention/monetization), Module 7 (App Store submission prep including icon, launch screen, privacy labels, code signing, listing copy). All 7 free-tier module specs are now written. Phase 2 (paid tier, Modules 8-14) specs are not yet written.

**Blockers:** None. Next step: execute Module 0 cleanup, then hand Module 1 to the coding agent.

---

## Session 3 - 2026-07-25 (Opus 4.6)

**Module:** Module 0 — Codebase cleanup
**Files created:** Utilities/AppError.swift, Utilities/CategoryInference.swift, Services/ShoppingListService.swift, Services/AppState.swift
**Files deleted:** Agents/AgentProtocol.swift, Agents/MasterAgent.swift, Agents/InventoryManagerAgent.swift, Agents/RecipeAgent.swift, Agents/ShoppingListAgent.swift, Agents/ directory, Services/SpoonacularService.swift
**Files modified:** Recipe.swift (nutritional fields), MealPlannerApp.swift (AppState + reset flag v3), ContentView.swift, HomeView.swift, InventoryView.swift, RecipeBrowserView.swift, RecipeDetailView.swift, MealPlanGeneratorView.swift, AddIngredientModal.swift, ShoppingListView.swift (fixed data-casting bug + AppState), VisionAPIService.swift, BarcodeProductService.swift, CalendarService.swift, RemindersService.swift, LLMService.swift, CameraManager.swift, MealPlanGeneratorService.swift (CategoryInference rename + template fallback fix + ensureTemplates pool padding), ExternalRecipeSeeder.swift (removed SpoonacularService comment), project.pbxproj (added 4 new files, removed 6 deleted files + Agents group), AGENTS.md (v3), ROADMAP.md, TIMELINE.md
**Tests run:** 3 tests, 3 passed (MealPlanGeneratorTests)

**Summary:** Executed all 9 steps of Module 0 spec. Renamed AgentError→AppError (new file, 17+ call sites updated). Extracted CategoryInference.inferCategory() from InventoryManagerAgent (3 call sites). Extracted ShoppingListService with generateShoppingList() and inferAisle() from ShoppingListAgent. Fixed ShoppingListView data-casting bug (was silently failing: agent returned [ShoppingListItem] but view expected [String:Any] dict). Replaced MasterAgent with simplified AppState ObservableObject (8 view files updated). Added nutritional fields (caloriesPerServing, proteinGrams, carbsGrams, fatGrams) to Recipe model + RecipeSnapshot. Deleted all 5 Agent files, Agents/ directory, and SpoonacularService.swift. Updated pbxproj (hand-edited: added 4 file refs, removed 6 + group). Updated reset flag to v3_NutritionFields. Fixed 2 pre-existing test failures: MealPlanGeneratorService.generateRecipe() had no template fallback when allRecipes was empty (returned "No Recipes" placeholder), and ensureTemplates() never populated its template cache. Added template fallback with dietary filtering and pool padding via generatePlaceholderTemplates().

**Blockers:** None. Module 0 complete. Next step: Module 1 (Stabilization and QA).

---

## Session 4 - 2026-07-25 (Opus 4.6)

**Module:** Module 1 — Stabilization and QA
**Files created:** MealPlannerTests/ShoppingListServiceTests.swift (4 test methods), MealPlannerTests/CategoryInferenceTests.swift (6 test methods)
**Files modified:** Views/Recipes/RecipeBrowserView.swift (added cuisine-specific empty state message), project.pbxproj (added 2 test file refs)
**Tests run:** 13 tests, 13 passed

**Validation flows (all via code review):**
- Flow 1 (Onboarding): PASS — ContentView checks @Query preferences.isEmpty, OnboardingView creates UserPreferences with modelContext.insert/save
- Flow 2 (Inventory): PASS — InventoryView has +/edit/delete, AddIngredientModal creates InventoryItem
- Flow 3 (Camera): PASS — CameraScanView handles simulator gracefully, no force-unwraps on camera optionals
- Flow 4 (Recipe Browser): PASS — @Query fetches recipes, cuisine filter works, RecipeDetailView renders ingredients/instructions
- Flow 5 (Meal Plan): PASS — HomeView shows meals from currentWeekStart, MealPlanGeneratorView calls generateMealPlan and saves
- Flow 6 (Shopping List): PASS — ShoppingListView calls ShoppingListService.generateShoppingList directly (Module 0 fix verified), items inserted to context, grouped by aisle
- Flow 7 (Export): PASS — ExportShoppingListSheet has Reminders/Clipboard/Share, UIPasteboard for clipboard
- Flow 8 (Settings): PASS — SettingsView edits household size, servings, meal toggles with modelContext.save

**Bug fixes:**
- Bug 1: Added cuisine-specific empty state to RecipeBrowserView (shows "No [Cuisine] recipes yet" when filter returns zero)
- Bug 2: Grep confirmed zero references to MasterAgent/AgentError/AgentProtocol/etc. in Swift files

**Blockers:** None. Module 1 complete. Next step: Module 2 (Seed Data Expansion).

---

## Session 5 - 2026-07-25 (Opus 4.6)

**Module:** Module 1 (continued) — Edge case test expansion
**Files created:** None
**Files modified:** MealPlannerTests/ShoppingListServiceTests.swift (6 new test methods), MealPlannerTests/CategoryInferenceTests.swift (4 new test methods), MealPlannerTests/MealPlanGeneratorTests.swift (4 new test methods), Services/ShoppingListService.swift (added empty ingredient name guard), TIMELINE.md (this entry)
**Tests run:** 27 tests, 27 passed

**New tests added (14 total):**

ShoppingListServiceTests (6 new, 10 total):
- testEmptyIngredientNameIsSkipped — empty ingredient names filtered out (required code fix: added `guard !key.isEmpty else { continue }` in ShoppingListService)
- testCaseSensitiveInventoryMatching — "TOMATOES" in inventory matches "tomatoes" in recipe
- testAllItemsInInventoryReturnsEmptyList — all ingredients in inventory produces empty shopping list
- testDuplicateIngredientsCombineCorrectly — same ingredient across 3 recipes sums quantities (3+2+1=6)
- testSpecialCharactersInIngredientName — unicode characters (Jalapeño, Crème fraîche) handled correctly
- testVeryLargeShoppingList — 50 ingredients, none dropped

CategoryInferenceTests (4 new, 10 total):
- testEmptyStringReturnsOther — empty string returns .other
- testMixedCaseMatching — "GARAM MASALA" → .spices, "PANEER" → .dairy, "BASMATI RICE" → .grains
- testIngredientWithExtraWhitespace — "  rice  " → .grains, "  tomato  " → .produce
- testSubstringMatching — "paneer tikka" → .dairy, "chicken tikka masala" → .protein

MealPlanGeneratorTests (4 new, 7 total):
- testGenerateMealPlanWithNoMatchingRecipes — no external recipes, template fallback produces valid meals without crash
- testGenerateMealPlanWithAllMealsDisabled — breakfast/lunch/dinner all false → empty plan
- testGenerateMealPlanRespectsServingSize — defaultServings=6 propagated to generated meal
- testInventoryCoverageCalculation — 3 available + 2 missing = 60.0% coverage via MealPlanSummary

**Bug fix:** ShoppingListService.generateShoppingList did not skip empty ingredient names (produced ShoppingListItem with ingredientName ""). Added `guard !key.isEmpty else { continue }` after lowercasing.

**Blockers:** None. Module 1 edge case testing complete. Next step: Module 2 (Seed Data Expansion).

---

## Session 6 - 2026-07-25 (Opus 4.6)

**Module:** Module 1 (continued) — Integration tests
**Files created:** MealPlannerTests/IntegrationTests.swift (6 test methods)
**Files modified:** project.pbxproj (added IntegrationTests.swift file ref + build file), TIMELINE.md (this entry)
**Tests run:** 33 tests, 33 passed

**New tests added (6 integration tests using in-memory SwiftData):**

IntegrationTests (6 new, uses `ModelContainer(isStoredInMemoryOnly: true)`):
- testMealPlanToShoppingListFlow — creates 3 recipes + 2 inventory items, generates meal plan, bridges to MealPlan via `saveMealPlan()`, generates shopping list, verifies inventory exclusion
- testDietaryFilteringEndToEnd — 5 recipes (3 veg, 2 non-veg), vegetarian preferences, verifies no meat ingredients in any generated meal
- testCuisineFilteringEndToEnd — 15 recipes across 3 cuisines (Indian/Italian/Mexican), preferences set to Indian+Italian only, verifies no Mexican recipes appear
- testInventoryAwarePlanningPrefersAvailableIngredients — 10 recipes (5 with inventory overlap, 5 without), verifies plan uses available ingredients (`isAvailable` flag set)
- testShoppingListCombinesQuantitiesAcrossMultipleMeals — 3 meals all needing Onion (1+2+1), verifies single combined entry with amount 4
- testFullFlowFromPreferencesToShoppingList — full end-to-end: vegetarian Indian+Italian preferences, 10 mixed recipes, inventory of rice/onion/tomatoes, verifies dietary+cuisine filtering on plan AND inventory exclusion+aisle assignment on shopping list

**Test suite summary:**
- IntegrationTests: 6 tests
- MealPlanGeneratorTests: 7 tests
- ShoppingListServiceTests: 10 tests
- CategoryInferenceTests: 10 tests
- **Total: 33 tests, 33 passed**

**Blockers:** None. Module 1 integration testing complete. Next step: Module 2 (Seed Data Expansion).

---

## Session 7 - 2026-07-25 (Opus 4.6)

**Module:** Module 2 — Seed Data Expansion
**Files created:** tools/recipe_pipeline.py, tools/pipeline_output.swift (150 auto-generated recipes), tools/pipeline_output.json (reference)
**Files modified:** Services/ExternalRecipeSeeder.swift (makeSimpleRecipe signature update + 65 seed recipes with dietary tags and nutrition), TIMELINE.md (this entry)
**Tests run:** 33 tests, 33 passed

**Summary:** Created Python recipe pipeline (`tools/recipe_pipeline.py`) that fetches recipes from TheMealDB API, auto-tags dietary info by scanning ingredients for meat/fish/dairy/egg keywords, estimates per-serving nutritional data using a hardcoded lookup table of ~200 common ingredients, and outputs Swift `makeSimpleRecipe()` calls. Pipeline fetched 150 recipes across 7 cuisines (Chinese 27, Italian 21, Thai 27, Japanese 9, Mexican 6, Mediterranean 16, Middle Eastern 44). TheMealDB returned 0 results for Indian, French, American, and Korean areas.

Updated `makeSimpleRecipe()` signature to accept dietary, prepMinutes, cookMinutes, servings, calories, protein, carbs, fat parameters (all with defaults for backward compatibility). Updated all original 22 seed recipes with proper dietary tags and estimated nutritional data. Added 43 new seed recipes: 5 additional Indian vegetarian (Baingan Bharta, Rajma Masala, Vegetable Biryani, Samosa, Paneer Tikka), 4 more Thai (Green Curry, Tom Yum, Massaman, Pumpkin Soup), 4 more Japanese (Karaage, Teriyaki Salmon, Gohan Rice, Katsu Curry), 5 Chinese (Beef & Broccoli, Kung Pao, Egg Drop Soup, Mapo Tofu, Sesame Cucumber), 5 Mediterranean (Greek Salad, Moussaka, Spanakopita, Souvlaki, Gigantes Plaki), 5 French (Ratatouille, Quiche Lorraine, Coq au Vin, French Onion Soup, Crêpes), 5 Middle Eastern (Falafel, Shakshuka, Hummus, Lamb Tagine, Tabbouleh), 10 Korean (Bibimbap, Kimchi Jjigae, Japchae, Korean Fried Chicken, Bulgogi, Tteokbokki, Kimchi Fried Rice, Doenjang Jjigae, Pajeon, Sundubu Jjigae). Renamed seed_asia_1→seed_th_1, seed_asia_2→seed_jp_1.

**Final recipe count:** 65 seed recipes across all 11 cuisines (Indian 10, Korean 10, all others 5 each). Every recipe has dietary tags and estimated nutritional data (calories, protein, carbs, fat per serving).

**Blockers:** None. Module 2 complete. Next step: Module 3 (User Recipe Creation).

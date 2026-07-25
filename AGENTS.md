# AGENTS.md

Orientation file for coding agents. Read this first in any new session. Last updated: 2026-07-25.

---

## What This App Is

MealPlanner is an iOS app that replaces meal kit subscriptions (HelloFresh, Blue Apron) at grocery-store prices, for cuisines and dietary preferences those services don't serve.

The core loop: choose your meal plan for the week (or let the app generate one matching your inventory, cuisine, and dietary preferences), then order the ingredients from Instacart in one tap. The app handles the plan, the shopping list diff against what you already have, and the checkout handoff. The user gets the convenience of a meal kit without the cost, the limited menu, or the assumption that everyone eats American/European food.

**Primary wedge:** Indian vegetarian (no eggs), and other underserved cuisine/diet combinations. The founder's household (two working parents, two kids ages 12 and 7, Indian vegetarian) is the design target. The app generalizes to any cuisine or dietary restriction.

**Future differentiator (Phase 2):** health-goal-based meal planning. The app knows calorie and macro content per recipe. Free tier displays this information. Paid tier generates meal plans optimized for a specific health goal (weight loss via calorie deficit, blood sugar management, blood pressure management, etc.). This positions the paid tier as a health outcome, not just a feature upgrade.

## Two-Tier Product

**Free tier** - fully local, zero marginal cost to run, monetized through Instacart affiliate commissions (3% on qualifying purchases via Impact.com).
- Local recipe database (pre-seeded, plus user-created/imported recipes)
- Meal plan generation (deterministic, on-device)
- Inventory management (manual entry, barcode scan via Open Food Facts, on-device OCR of labels/text)
- Shopping list with Instacart checkout handoff (primary action, commission-earning) plus export/share for users who prefer other providers
- Basic nutritional display (calories, macros per recipe and per day)

**Grocery provider research (completed 2026-07-25):** DoorDash and Walmart were evaluated as additional providers. Neither has an API equivalent to Instacart's "send ingredients, get checkout URL" pattern. DoorDash's developer platform is merchant-facing (restaurants/stores), not app-developer-facing. Walmart's Commerce API requires special approval and is not publicly available. Grubhub is restaurant-only. For users who prefer other providers, the app exports the shopping list via clipboard/Reminders/share sheet. If DoorDash or Walmart launch an equivalent API later, adding a second provider service is a single-module addition.

**Paid tier** (subscription, pricing TBD, market range is $5-$10/mo based on competitors) - cloud-backed:
- Everything in free, plus:
- Cloud computer vision for real produce/object recognition (identify loose tomatoes, not just barcodes)
- Receipt scanning (OCR of paper grocery receipts to populate inventory)
- Health-goal-based meal plan generation (calorie deficit, sugar control, etc.)
- Multi-device sync via CloudKit
- Family sharing (shared household meal plans and inventory via CKShare)
- LLM-powered personalized recipe generation

**Go-to-market:** US and Canada only for first 3 months. Distribution and marketing are the identified hard problem. Revenue milestone before expanding scope: ~$1,000/mo from Instacart affiliate payouts.

## Competitive Landscape

Direct competitors the coding agent should be aware of (these inform feature priority, not architecture):
- **Jow** - 8M users, has Instacart integration, French/European cuisine focus. Our wedge: cuisine diversity and dietary flexibility Jow lacks.
- **useLadle** - $4.99/mo, strong Instacart integration with combined-quantity shopping lists. Good UX reference.
- **Eat This Much** - calorie/macro-targeted meal planning, but generic cuisine. Good reference for health-goal features.
- **Plan to Eat** - best-in-class recipe import from URL and grocery list. Good reference for recipe management UX.
- **eMeals** - $59.99/yr, family-oriented, connects to Instacart/Walmart/Kroger.

None of these serve the Indian vegetarian / underserved-cuisine niche well. That is the opening.

## Confirmed Tech Stack

- SwiftUI + SwiftData, iOS 17.0 minimum deployment target
- Free tier: 100% local. No backend, no API keys, no per-user cost.
- Paid tier: CloudKit (Apple-only). No custom backend server.
- Subscriptions: StoreKit 2
- Barcode lookup: Open Food Facts API (free, no key) + UPCItemDB (free trial tier)
- Camera/OCR: Apple Vision framework (on-device VNRecognizeTextRequest) for free tier
- Recipe URL import: JSON-LD parser targeting schema.org/Recipe structured data

## Key Architecture Decisions

1. **Apple-only platform via CloudKit, no custom backend.** Rationale: engineering time for a backend competes with distribution/marketing work. CloudKit gives accounts, sync, and family sharing with no server. Revisit after revenue milestone. Cross-platform would be a separate project later.

2. **The multi-agent orchestration layer has been removed (Module 0, completed 2026-07-25).** The `Agents/` directory is gone. What was extracted:
   - `ShoppingListAgent` diff/aisle logic → `Services/ShoppingListService.swift` (static methods)
   - `InventoryManagerAgent.inferCategory()` → `Utilities/CategoryInference.swift` (static method)
   - `AgentError` enum → `Utilities/AppError.swift` (renamed)
   - `MasterAgent` cross-cutting UI state → `Services/AppState.swift` (simplified `ObservableObject`)
   - `RecipeAgent`, `AgentProtocol`, `SpoonacularService` → deleted (zero live call sites)
   - `LLMService` kept (dead now, revives in paid tier)

3. **Recipe sourcing:** local pre-seeded database for free tier (seeded from TheMealDB test key plus hand-authored entries). LLM-based generation is paid-tier only. Spoonacular is dropped (no reason to reintroduce a rate-limited paid API when local seeds plus user-created recipes plus LLM generation cover the need).

4. **Nutritional data** is on the Recipe model (calories, protein, carbs, fat as optional Doubles, added in Module 0). TheMealDB has zero nutritional data, so seed recipes will need calorie/macro values estimated and hardcoded during seed data expansion (Module 2). The USDA FoodData Central API (free, 1000 req/hr) can be used offline during development to estimate values, but the app itself does not call it at runtime. Health-goal-based meal plan generation (paid tier) builds on this data later.

5. **Camera/vision:** on-device Vision framework (VNRecognizeTextRequest, OCR-based) for free tier. Covers barcode scanning and label/text reading. Does not do object recognition. Cloud vision for produce recognition is paid-tier only. Receipt scanning is paid-tier only.

6. **User recipe creation:** manual entry (title, ingredients, steps, cuisine, dietary tags, optional photo) plus URL import via JSON-LD schema.org/Recipe parsing. Both free tier. Photo/OCR of physical recipe cards deferred to paid tier.

7. **Monetization:** Instacart Developer Platform (IDP). `Create shopping list page` and `Create recipe page` endpoints return a hosted Instacart checkout URL. Affiliate commission tracked via Impact.com. IDP partner approval requires a live integration first, then review. Expect a lag between shipping and first payout.

## Current Folder Structure

```
MealPlanner/
├── MealPlanner.xcodeproj/
├── MealPlanner/
│   ├── Models/
│   │   ├── UserPreferences.swift   # Has breakfastEnabled/lunchEnabled/dinnerEnabled
│   │   ├── InventoryItem.swift     # Also contains RecognizedItem struct
│   │   ├── Recipe.swift            # Includes nutritional fields (calories, protein, carbs, fat)
│   │   ├── MealPlan.swift
│   │   └── ShoppingListItem.swift
│   ├── Services/
│   │   ├── AppState.swift                 # @MainActor ObservableObject, cross-cutting UI state
│   │   ├── MealPlanGeneratorService.swift  # Core engine, 1500+ lines, has test coverage
│   │   ├── ShoppingListService.swift       # Shopping list diff/aisle logic
│   │   ├── VisionAPIService.swift          # On-device OCR only
│   │   ├── BarcodeProductService.swift     # Open Food Facts + UPCItemDB, free
│   │   ├── CalendarService.swift           # EventKit meal plan export
│   │   ├── ExternalRecipeSeeder.swift      # Local recipe seeding
│   │   ├── RecipePreloader.swift
│   │   ├── CommonIngredientsService.swift
│   │   ├── ImageCacheService.swift
│   │   ├── RemindersService.swift          # EventKit reminders export
│   │   └── LLMService.swift               # Dead now, revived in paid tier
│   ├── Views/
│   │   ├── Home/ (HomeView, DayRowView, MealCardView, WeekSelectorView)
│   │   ├── Inventory/ (InventoryView, CameraScanView, AddIngredientModal, etc.)
│   │   ├── Recipes/ (RecipeBrowserView, RecipeCardView, RecipeDetailView)
│   │   ├── Shopping/ (ShoppingListView, ShoppingItemRow)
│   │   ├── MealPlan/ (MealPlanGeneratorView)
│   │   ├── Onboarding/ (OnboardingView)
│   │   ├── Settings/ (SettingsView)
│   │   └── Components/ (ChipSelectionView)
│   ├── Utilities/ (AppError, CategoryInference, Constants, Extensions, CameraManager, DataResetter)
│   ├── ContentView.swift
│   └── MealPlannerApp.swift
├── MealPlannerTests/
│   └── MealPlanGeneratorTests.swift
└── backend/                    # Empty, not in use
```

## Conventions

- **Error types:** `AppError` enum in `Utilities/AppError.swift`. Used across services.
- **Persistence:** SwiftData `@Model` + `@Query`. No Core Data.
- **UI state:** `AppState` is the single `@MainActor ObservableObject` holding cross-cutting state (current week, error banners, processing indicators).
- **Services:** plain `final class`, instantiated directly by Views. No dependency injection container. No protocol abstractions unless testing demands it.
- **Category/aisle inference:** keyword-matching helpers, not ML. Intentional, cheap, good enough.
- **Naming:** Swift conventions. Files named after their primary type. Views in subdirectories by screen area.

## Development Environment

- **IDE:** VS Code with Claude extension and Continue extension (connected to Ollama Cloud for cost-effective models: Kimi K2.6/K2.7, DeepSeek, Qwen)
- **Build/test:** Xcode (coding agent runs xcodebuild commands, user has zero Xcode experience)
- **Build command:** `xcodebuild -workspace MealPlannerWorkspace-ClaudeCodeCreated.xcworkspace -scheme MealPlanner -destination generic/platform=iOS build CODE_SIGN_IDENTITY= CODE_SIGNING_REQUIRED=NO`
- **Test command:** `xcodebuild test -workspace MealPlannerWorkspace-ClaudeCodeCreated.xcworkspace -scheme MealPlanner -destination 'platform=iOS Simulator,name=iPhone 16'`
- No API keys needed for free tier development
- The user does not write code or operate Xcode directly. All output must be "coding agent builds and tests via command line" complete.

## Current Module In Progress

Modules 0 and 1 complete. Module 2 (Seed Data Expansion) is next. See ROADMAP.md.

## Known Bugs

1. Seed data has zero recipes for Korean, Chinese, Mediterranean, and French cuisines. Selecting these in onboarding leads to an empty or near-empty recipe experience. (Addressed by Module 2.)
2. No UI for creating a recipe from scratch. `RecipeSourceType.userCreated` exists in the model but there is no "add recipe" screen. (Addressed by Module 3.)
3. `VisionAPIService` uses identical code for ingredient-scan and receipt-scan modes. These need to be genuinely different code paths (receipt scanning is paid-tier only).

## Known Tech Debt

- `VisionAPIService` uses identical code for ingredient-scan and receipt-scan modes. These need to be genuinely different code paths (receipt scanning is paid-tier only).
- `Specification-Claude.md` (original v1.0 spec) is superseded by this file wherever the two disagree. Kept for historical reference.
- `MealPlannerWorkspace-ClaudeCodeCreated.xcworkspace` is a Claude Code artifact; the canonical project entry is `MealPlanner.xcodeproj`.

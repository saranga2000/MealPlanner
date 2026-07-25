# Module 6: Analytics and Instrumentation

**Type:** Coding agent task
**Prerequisites:** Module 5 complete
**Output:** The app tracks activation, retention, and Instacart click-through events so the founder can measure what matters for the free tier launch.

---

## Objective

Add lightweight, privacy-respecting analytics to answer three questions:

1. **Are users completing onboarding?** (activation)
2. **Are users coming back weekly?** (retention)
3. **Are users clicking through to Instacart?** (monetization signal)

This module does not build a dashboard. It instruments the events so they're available in whatever analytics tool is chosen.

---

## Tool Selection: TelemetryDeck

Use TelemetryDeck (https://telemetrydeck.com), not Firebase Analytics.

Rationale:
- Privacy-first (no personal data collected, GDPR/CCPA compliant by design, no consent banner needed)
- Free tier: 100K signals/month, sufficient for early launch
- Swift-native SDK, one dependency, minimal integration
- No Google frameworks (Firebase adds ~10MB and pulls in Google infrastructure)
- App Store privacy nutrition label: can truthfully declare "Data Not Collected"

### Setup

1. Create a free TelemetryDeck account at https://dashboard.telemetrydeck.com
2. Create an app, get the App ID (a UUID string)
3. Add the SDK via Swift Package Manager:
   - In Xcode: File > Add Package Dependencies
   - URL: `https://github.com/TelemetryDeck/SwiftSDK`
   - Version: latest stable (currently 2.x)

### Configuration

In `Utilities/Constants.swift`, add:

```swift
struct AnalyticsConfig {
    static let telemetryDeckAppID = ""  // Set after creating TelemetryDeck account
}
```

In `MealPlannerApp.swift`, initialize TelemetryDeck in the `init()`:

```swift
import TelemetryDeck

// In init(), after existing setup:
let config = TelemetryDeck.Config(appID: AnalyticsConfig.telemetryDeckAppID)
TelemetryDeck.initialize(config: config)
```

---

## Events to Track

### `Services/AnalyticsService.swift`

A thin wrapper so event names are centralized and the coding agent doesn't scatter string literals across views.

```swift
import TelemetryDeck

enum AnalyticsEvent: String {
    // Activation
    case onboardingStarted = "onboarding.started"
    case onboardingCompleted = "onboarding.completed"
    case firstMealPlanGenerated = "mealplan.first_generated"

    // Retention
    case appOpened = "app.opened"
    case weeklyMealPlanGenerated = "mealplan.generated"

    // Monetization
    case instacartButtonTapped = "instacart.button_tapped"
    case instacartURLOpened = "instacart.url_opened"
    case instacartAPIFailed = "instacart.api_failed"

    // Engagement
    case recipeViewed = "recipe.viewed"
    case recipeCreatedManually = "recipe.created_manual"
    case recipeImportedFromURL = "recipe.imported_url"
    case shoppingListGenerated = "shoppinglist.generated"
    case inventoryItemAdded = "inventory.item_added"
    case barcodeScanUsed = "inventory.barcode_scan"
    case cameraScanUsed = "inventory.camera_scan"
}

final class AnalyticsService {
    static func track(_ event: AnalyticsEvent, parameters: [String: String] = [:]) {
        guard !AnalyticsConfig.telemetryDeckAppID.isEmpty else { return }
        TelemetryDeck.signal(event.rawValue, parameters: parameters)
    }
}
```

### Where to add tracking calls

| Event | File | Location |
|-------|------|----------|
| `onboardingStarted` | `Views/Onboarding/OnboardingView.swift` | In `onAppear` of the first onboarding step |
| `onboardingCompleted` | `Views/Onboarding/OnboardingView.swift` | In `completeOnboarding()` |
| `firstMealPlanGenerated` | `Views/MealPlan/MealPlanGeneratorView.swift` | After successful generation, only if no prior MealPlan exists in the model context |
| `appOpened` | `MealPlannerApp.swift` | In `scenePhase` `.active` handler (add if not present) |
| `weeklyMealPlanGenerated` | `Views/MealPlan/MealPlanGeneratorView.swift` | After every successful generation |
| `instacartButtonTapped` | `Views/Shopping/ShoppingListView.swift` | At the start of `orderOnInstacart()` |
| `instacartURLOpened` | `Views/Shopping/ShoppingListView.swift` | After `UIApplication.shared.open(url)` |
| `instacartAPIFailed` | `Views/Shopping/ShoppingListView.swift` | In the `catch` block, with `error` in parameters |
| `recipeViewed` | `Views/Recipes/RecipeDetailView.swift` | In `onAppear`, with `cuisine` parameter |
| `recipeCreatedManually` | `Views/Recipes/CreateRecipeView.swift` | In `saveRecipe()`, when `importURL` is empty |
| `recipeImportedFromURL` | `Views/Recipes/CreateRecipeView.swift` | In `saveRecipe()`, when `importURL` is not empty |
| `shoppingListGenerated` | `Views/Shopping/ShoppingListView.swift` | After `ShoppingListService.generateShoppingList()` |
| `inventoryItemAdded` | `Views/Inventory/AddIngredientModal.swift` | After saving a manual ingredient |
| `barcodeScanUsed` | `Views/Inventory/CameraScanView.swift` | After a barcode is successfully decoded |
| `cameraScanUsed` | `Views/Inventory/CameraScanView.swift` | After OCR text recognition completes |

Each tracking call is a single line: `AnalyticsService.track(.eventName)` or with parameters: `AnalyticsService.track(.recipeViewed, parameters: ["cuisine": recipe.cuisineTypeRaw])`.

**Do not track:** personal data, recipe contents, ingredient names, dietary preferences, or anything that identifies the user. TelemetryDeck generates anonymous user identifiers automatically. The parameters above (cuisine type, error message) are aggregate-safe.

---

## Edge Cases

1. **Empty TelemetryDeck App ID:** `AnalyticsService.track()` returns immediately without calling the SDK. No crash, no error.
2. **No network:** TelemetryDeck SDK queues events locally and sends them when connectivity returns. No special handling needed.
3. **App killed before events flush:** TelemetryDeck SDK persists the queue to disk. Events are sent on next launch.

---

## Tests

No automated tests for analytics tracking. The SDK is a third-party dependency; testing it would be integration testing against TelemetryDeck's servers.

Validation is manual:
1. Set the TelemetryDeck App ID in Constants.swift
2. Run the app on Simulator
3. Complete onboarding, generate a meal plan, view a recipe, create a recipe
4. Open TelemetryDeck dashboard
5. Verify events appear within a few minutes

Run existing tests to confirm the new dependency doesn't break anything:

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
| `Services/AnalyticsService.swift` | Centralized event tracking wrapper |

## Files Modified (8-10)

Every file listed in the "Where to add tracking calls" table above, plus `MealPlannerApp.swift` (TelemetryDeck init) and `Utilities/Constants.swift` (App ID).

---

## Definition of Done

- [ ] TelemetryDeck Swift SDK added via SPM
- [ ] `AnalyticsService` exists with all events defined as an enum
- [ ] All 16 tracking calls are placed in the correct locations
- [ ] No personal data (names, ingredients, dietary preferences) is sent in any event
- [ ] App builds and all existing tests pass with the new dependency
- [ ] Manual verification: events appear in TelemetryDeck dashboard after a test session

---

## After implementation is complete

1. Run all tests
2. Update `AGENTS.md` to note TelemetryDeck as a dependency and AnalyticsService in the folder structure
3. Append an entry to `TIMELINE.md`
4. Update Module 6 status in `ROADMAP.md` to Complete
5. Do not begin Module 7 until steps 1-4 are done

# Module 4: Grocery Ordering Integration (Walmart Primary, Kroger Secondary)

**Type:** Coding agent task
**Prerequisites:** Modules 1-3 complete (app is stable, seed data expanded, user recipe creation works)
**Output:** Users can tap "Order on Walmart" from the shopping list and be taken to a Walmart cart pre-populated with matched grocery items. Affiliate tracking earns commission. Kroger offered as an alternative. Export (clipboard/Reminders/share) remains for all other providers.

---

## Context

Instacart Developer Platform is not accepting new applications as of July 2026. Walmart replaces Instacart as the primary grocery ordering integration. The previous Module 4 spec (MODULE-4-INSTACART.md) is superseded by this file.

---

## Architecture: Provider Abstraction

Unlike the Instacart-only approach, this module supports multiple providers. Use a simple protocol so adding providers later is a one-file addition.

### `Services/GroceryOrderingService.swift`

```swift
import Foundation

/// The result of creating a grocery order: a URL the user opens to complete checkout.
struct GroceryOrderResult {
    let providerName: String
    let checkoutURL: URL
}

/// Protocol for grocery ordering providers.
protocol GroceryOrderingProvider {
    var name: String { get }
    var isAvailable: Bool { get }
    func createOrder(items: [ShoppingListItem]) async throws -> GroceryOrderResult
}

/// Registry of available providers. The first available provider is the default.
final class GroceryOrderingService {
    static let providers: [GroceryOrderingProvider] = [
        WalmartProvider(),
        KrogerProvider()
    ]

    static var defaultProvider: GroceryOrderingProvider? {
        providers.first(where: { $0.isAvailable })
    }
}
```

---

## Provider 1: Walmart (primary, commission-earning)

### How it works

1. User taps "Order on Walmart"
2. App searches Walmart's Product Search API for each ingredient to get Walmart item IDs
3. App constructs a Walmart Add-to-Cart URL with the item IDs and quantities
4. App wraps this URL in an Impact.com affiliate tracking link
5. App opens the URL in the system browser
6. User completes checkout on Walmart.com or in the Walmart app (their own account)
7. App earns affiliate commission on the sale

### Step 1: Walmart Affiliate Registration (non-code, founder does this)

1. Go to https://affiliates.walmart.com
2. Apply to join the Walmart affiliate program (free, no fees)
3. After approval, you receive an Impact.com publisher ID, ad ID, and campaign ID
4. These go into `Utilities/Constants.swift`

### `Services/WalmartProvider.swift`

```swift
import Foundation

final class WalmartProvider: GroceryOrderingProvider {
    var name: String { "Walmart" }

    var isAvailable: Bool {
        !WalmartConfig.impactPublisherID.isEmpty
    }

    /// Search Walmart for a product matching the ingredient name.
    /// Returns the first matching Walmart item ID, or nil.
    private func searchProduct(name: String) async -> String? {
        // Use Walmart Affiliate Product Search API
        // Endpoint: https://developer.api.walmart.com/api-proxy/service/affil/product/v2/search?query={name}&numItems=1
        // Returns items with itemId field
        // If no match, return nil (item will be skipped in the cart)

        let query = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name
        guard let url = URL(string: "https://developer.api.walmart.com/api-proxy/service/affil/product/v2/search?apiKey=\(WalmartConfig.affiliateAPIKey)&query=\(query)&numItems=1") else {
            return nil
        }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let result = try JSONDecoder().decode(WalmartSearchResponse.self, from: data)
            return result.items?.first?.itemId.map { String($0) }
        } catch {
            return nil
        }
    }

    func createOrder(items: [ShoppingListItem]) async throws -> GroceryOrderResult {
        guard isAvailable else {
            throw AppError.invalidInput("Walmart affiliate not configured")
        }

        // Search for each item, collect matches
        var itemPairs: [(id: String, qty: Int)] = []

        for item in items {
            if let itemId = await searchProduct(name: item.ingredientName) {
                let qty = max(1, Int(item.amount ?? 1))
                itemPairs.append((id: itemId, qty: qty))
            }
        }

        guard !itemPairs.isEmpty else {
            throw AppError.invalidInput("No matching Walmart products found for your shopping list")
        }

        // Build the add-to-cart URL
        let itemsParam = itemPairs.map { "\($0.id)_\($0.qty)" }.joined(separator: ",")
        let cartURL = "https://www.walmart.com/sc/cart/addToCart?items=\(itemsParam)"

        // Wrap in Impact.com affiliate tracking link
        let encodedCartURL = cartURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? cartURL
        let trackingURL = "https://goto.walmart.com/m/\(WalmartConfig.impactPublisherID)/\(WalmartConfig.impactAdID)/\(WalmartConfig.impactCampaignID)?veh=aff&sourceid=\(WalmartConfig.sourceID)&u=\(encodedCartURL)"

        guard let url = URL(string: trackingURL) else {
            throw AppError.parseError("Could not construct Walmart checkout URL")
        }

        return GroceryOrderResult(providerName: "Walmart", checkoutURL: url)
    }
}

// MARK: - Config

struct WalmartConfig {
    // Walmart Affiliate API Key (from walmart.io)
    static let affiliateAPIKey = ""

    // Impact.com affiliate tracking parameters (from Walmart affiliate approval)
    static let impactPublisherID = ""
    static let impactAdID = ""
    static let impactCampaignID = ""
    static let sourceID = "mealplanner_app"
}

// MARK: - Response Types

struct WalmartSearchResponse: Decodable {
    let items: [WalmartSearchItem]?
}

struct WalmartSearchItem: Decodable {
    let itemId: Int?
    let name: String?
}
```

---

## Provider 2: Kroger (secondary, no commission)

### How it works

1. User selects Kroger as their provider
2. User authenticates with their Kroger account via OAuth (one-time)
3. App searches Kroger Product API for each ingredient
4. App adds matched items to the user's Kroger cart via Cart API
5. User opens the Kroger app or website to complete checkout

### `Services/KrogerProvider.swift`

```swift
import Foundation
import AuthenticationServices

final class KrogerProvider: GroceryOrderingProvider {
    var name: String { "Kroger" }

    var isAvailable: Bool {
        !KrogerConfig.clientID.isEmpty
    }

    // OAuth token storage (Keychain in production, UserDefaults for MVP)
    private var accessToken: String? {
        get { UserDefaults.standard.string(forKey: "kroger_access_token") }
        set { UserDefaults.standard.set(newValue, forKey: "kroger_access_token") }
    }

    var isAuthenticated: Bool { accessToken != nil }

    /// Initiate Kroger OAuth flow.
    /// This opens a web view for the user to log into their Kroger account.
    func authenticate() async throws {
        // OAuth 2.0 authorization code flow
        // Authorization URL: https://api.kroger.com/v1/connect/oauth2/authorize
        // Token URL: https://api.kroger.com/v1/connect/oauth2/token
        // Scopes: cart.basic:write product.compact
        // Use ASWebAuthenticationSession for the OAuth flow

        // Implementation details:
        // 1. Build authorization URL with client_id, redirect_uri, scope
        // 2. Present ASWebAuthenticationSession
        // 3. Exchange authorization code for access token
        // 4. Store access token
        // Full OAuth implementation is ~60 lines, standard pattern
        fatalError("Implement Kroger OAuth")
    }

    func createOrder(items: [ShoppingListItem]) async throws -> GroceryOrderResult {
        guard let token = accessToken else {
            throw AppError.unauthorized
        }

        // For each item: search Kroger Product API, add to cart
        for item in items {
            if let productId = try await searchProduct(name: item.ingredientName, token: token) {
                try await addToCart(productId: productId, quantity: Int(item.amount ?? 1), token: token)
            }
        }

        // Kroger doesn't return a checkout URL. Direct user to the Kroger app/website.
        let checkoutURL = URL(string: "https://www.kroger.com/cart")!
        return GroceryOrderResult(providerName: "Kroger", checkoutURL: checkoutURL)
    }

    private func searchProduct(name: String, token: String) async throws -> String? {
        // GET https://api.kroger.com/v1/products?filter.term={name}&filter.limit=1
        // Authorization: Bearer {token}
        // Returns products[0].productId
        fatalError("Implement Kroger product search")
    }

    private func addToCart(productId: String, quantity: Int, token: String) async throws {
        // PUT https://api.kroger.com/v1/cart/add
        // Authorization: Bearer {token}
        // Body: { "items": [{ "upc": productId, "quantity": quantity }] }
        fatalError("Implement Kroger add to cart")
    }
}

struct KrogerConfig {
    // Get from https://developer.kroger.com after registration
    static let clientID = ""
    static let clientSecret = ""
    static let redirectURI = "mealplanner://kroger-callback"
}
```

**Note:** The Kroger provider has `fatalError` stubs. These are intentional. Kroger integration is secondary and can ship after Walmart. The coding agent implements the Walmart provider fully first, then circles back to Kroger. If Kroger is not ready for launch, disable it by leaving `KrogerConfig.clientID` empty (the `isAvailable` check handles this).

---

## Modified Files

### `Views/Shopping/ShoppingListView.swift`

Replace the Instacart-specific UI with a provider-aware ordering section.

Add state:
```swift
@State private var isOrdering = false
@State private var selectedProvider: GroceryOrderingProvider? = GroceryOrderingService.defaultProvider
@State private var orderError: String?
@State private var showProviderPicker = false
```

Add the ordering UI at the bottom of the shopping list (below all items, above the tab bar):

```swift
VStack(spacing: MPSpacing.sm) {
    // Primary: Order button with provider name
    if let provider = selectedProvider {
        Button {
            orderGroceries(via: provider)
        } label: {
            HStack {
                if isOrdering {
                    ProgressView()
                        .tint(.white)
                } else {
                    Image(systemName: "cart.fill")
                }
                Text("Order on \(provider.name)")
                    .fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
            .padding()
            .background(Color.mpAccent)
            .foregroundColor(.white)
            .cornerRadius(MPCornerRadius.medium)
        }
        .disabled(uncheckedItems.isEmpty || isOrdering)

        // Secondary: change provider or export
        HStack {
            Button("Change store") {
                showProviderPicker = true
            }
            .font(.mpCaption)

            Spacer()

            Button {
                exportList()
            } label: {
                Label("Export list", systemImage: "square.and.arrow.up")
                    .font(.mpCaption)
            }
        }
        .foregroundColor(.mpTextSecondary)
    } else {
        // No provider configured, export only
        Button {
            exportList()
        } label: {
            Label("Export Shopping List", systemImage: "square.and.arrow.up")
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.mpPrimary)
                .foregroundColor(.white)
                .cornerRadius(MPCornerRadius.medium)
        }
    }
}
.padding(.horizontal, MPSpacing.md)
```

Add the ordering method:
```swift
private func orderGroceries(via provider: GroceryOrderingProvider) {
    isOrdering = true
    AnalyticsService.track(.groceryOrderTapped, parameters: ["provider": provider.name])

    Task {
        do {
            let result = try await provider.createOrder(items: uncheckedItems)
            await MainActor.run {
                isOrdering = false
                AnalyticsService.track(.groceryOrderCompleted, parameters: ["provider": provider.name])
                UIApplication.shared.open(result.checkoutURL)
            }
        } catch {
            await MainActor.run {
                isOrdering = false
                AnalyticsService.track(.groceryOrderFailed, parameters: ["provider": provider.name, "error": error.localizedDescription])
                appState.showError(error.localizedDescription)
            }
        }
    }
}
```

---

## Analytics Updates

Update `AnalyticsService` event enum to replace Instacart-specific events with provider-generic ones:

```swift
// Replace these:
// case instacartButtonTapped
// case instacartURLOpened
// case instacartAPIFailed

// With:
case groceryOrderTapped = "grocery.order_tapped"
case groceryOrderCompleted = "grocery.order_completed"
case groceryOrderFailed = "grocery.order_failed"
```

---

## Edge Cases

1. **No Walmart product match for an ingredient:** skip it silently. If zero items match, show error "No matching products found." If some match and some don't, proceed with what matched and show a note: "X of Y items matched."
2. **Walmart API rate limit:** the affiliate Product Search API has rate limits. Batch searches with a small delay (200ms between calls). For a 20-item shopping list, this takes ~4 seconds.
3. **Neither provider configured:** the "Order on..." button is hidden. Only the export button shows.
4. **Kroger OAuth token expired:** catch 401, clear stored token, prompt re-authentication.
5. **Items already checked/purchased:** only unchecked items are sent.

---

## Founder Actions (non-code)

1. Register at https://affiliates.walmart.com (free)
2. After approval, get Impact.com publisher credentials
3. Register at https://developer.kroger.com (free)
4. Get Kroger API client ID and secret
5. Fill in the config values in Constants.swift

---

## Tests

### `MealPlannerTests/WalmartProviderTests.swift`

```swift
import XCTest
@testable import MealPlanner

final class WalmartProviderTests: XCTestCase {
    func testCreateOrderRejectsEmptyConfig() async {
        // WalmartConfig with empty impactPublisherID
        // Assert: isAvailable is false
    }

    func testCreateOrderRejectsEmptyItems() async {
        // Call with empty items array
        // Assert: throws AppError.invalidInput
    }

    func testAffiliateURLConstruction() {
        // Given known item IDs and Impact params
        // Assert: the constructed URL matches expected format
        // "https://goto.walmart.com/m/PUB/AD/CAMP?veh=aff&sourceid=...&u=..."
    }

    func testCartURLWithMultipleItems() {
        // Given items: [("123", 2), ("456", 1)]
        // Assert: items param is "123_2,456_1"
    }
}
```

---

## Files Created (3)

| File | Purpose |
|------|---------|
| `Services/GroceryOrderingService.swift` | Provider protocol and registry |
| `Services/WalmartProvider.swift` | Walmart affiliate integration |
| `Services/KrogerProvider.swift` | Kroger OAuth + Cart API (stubs, implemented after Walmart) |
| `MealPlannerTests/WalmartProviderTests.swift` | Tests for URL construction and config validation |

## Files Modified (2)

| File | Change |
|------|--------|
| `Views/Shopping/ShoppingListView.swift` | Provider-aware ordering UI |
| `Services/AnalyticsService.swift` | Provider-generic order events |

## Files Superseded (1)

| File | Status |
|------|--------|
| `specs/MODULE-4-INSTACART.md` | Superseded by this file. Keep for reference. |

---

## Definition of Done

- [ ] `GroceryOrderingService` protocol and registry exist
- [ ] `WalmartProvider` fully implements product search and affiliate-tracked add-to-cart URL generation
- [ ] `KrogerProvider` exists with stubs (functional implementation deferred)
- [ ] Shopping list view shows "Order on Walmart" button when configured
- [ ] Shopping list view shows "Export list" when no provider is configured
- [ ] `WalmartProviderTests` pass (4 test methods)
- [ ] All prior tests still pass
- [ ] Manual test with Walmart affiliate credentials: shopping list with 3+ items produces a working Walmart cart URL

---

## After implementation is complete

1. Run all tests
2. Update `AGENTS.md` to note Walmart/Kroger providers in folder structure and decision #7
3. Append an entry to `TIMELINE.md`
4. Update Module 4 status in `ROADMAP.md` to Complete
5. Do not begin Module 5 until steps 1-4 are done

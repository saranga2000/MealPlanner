# MealPlanner Design System

This document defines the visual language for the entire app. Every view the coding agent builds or modifies must follow these specifications. This is not a suggestion file. It is a constraint file.

---

## Design Principles

1. **Food is the hero.** Large, beautiful food photos dominate every screen where recipes are shown. UI chrome is minimal and recedes behind the imagery.
2. **Warm, not clinical.** The palette is warm and organic. No cold blues or sterile grays. The app should feel like a kitchen, not a spreadsheet.
3. **Generous whitespace.** Give content room to breathe. Tight padding makes the app feel cheap. Premium apps use space deliberately.
4. **Depth through layering.** Use shadows, overlapping elements, and subtle gradients to create a sense of depth. Flat design is fine for utilities, not for a food app.

---

## Color Palette

Define these as Color extensions in a new file `Utilities/DesignSystem.swift`:

```swift
import SwiftUI

extension Color {
    // Primary brand colors
    static let mpPrimary = Color(red: 0.20, green: 0.55, blue: 0.35)       // #338C59 - a warm, natural green
    static let mpPrimaryLight = Color(red: 0.30, green: 0.70, blue: 0.48)  // #4DB37A
    static let mpPrimaryDark = Color(red: 0.12, green: 0.40, blue: 0.24)   // #1F663D

    // Accent
    static let mpAccent = Color(red: 0.90, green: 0.45, blue: 0.15)        // #E67326 - warm orange, for CTAs
    static let mpAccentLight = Color(red: 0.95, green: 0.60, blue: 0.35)   // #F29959

    // Background layers
    static let mpBackground = Color(red: 0.98, green: 0.97, blue: 0.95)    // #FAF8F2 - warm off-white
    static let mpSurface = Color.white
    static let mpSurfaceElevated = Color.white

    // Text
    static let mpTextPrimary = Color(red: 0.15, green: 0.12, blue: 0.10)   // #26201A - warm near-black
    static let mpTextSecondary = Color(red: 0.45, green: 0.40, blue: 0.38) // #736661
    static let mpTextTertiary = Color(red: 0.65, green: 0.60, blue: 0.58)  // #A69994

    // Semantic
    static let mpCalorie = Color(red: 0.90, green: 0.45, blue: 0.15)       // same as accent, warm orange
    static let mpProtein = Color(red: 0.30, green: 0.55, blue: 0.75)       // #4D8CBF - calm blue
    static let mpCarbs = Color(red: 0.45, green: 0.70, blue: 0.40)         // #73B366 - soft green
    static let mpFat = Color(red: 0.85, green: 0.65, blue: 0.25)           // #D9A640 - amber/gold

    // Status
    static let mpSuccess = Color(red: 0.30, green: 0.70, blue: 0.40)       // #4DB366
    static let mpWarning = Color(red: 0.90, green: 0.70, blue: 0.20)       // #E6B333
    static let mpError = Color(red: 0.85, green: 0.30, blue: 0.25)         // #D94D40
}
```

**Dark mode:** define dark mode variants using `Color(uiColor: UIColor { traitCollection in ... })` or an asset catalog with dark appearances. For launch, if dark mode support is not achievable, set the app to light mode only in Info.plist: `UIUserInterfaceStyle = Light`. Do not ship a half-implemented dark mode.

---

## Typography

Use the system font (SF Pro) with deliberate weight and size choices. Do not use custom fonts for v1 (adds complexity, increases app size, risks rendering issues).

Define text styles:

```swift
extension Font {
    static let mpLargeTitle = Font.system(size: 28, weight: .bold, design: .rounded)
    static let mpTitle = Font.system(size: 22, weight: .bold, design: .rounded)
    static let mpHeadline = Font.system(size: 17, weight: .semibold)
    static let mpSubheadline = Font.system(size: 15, weight: .medium)
    static let mpBody = Font.system(size: 15, weight: .regular)
    static let mpCallout = Font.system(size: 13, weight: .medium)
    static let mpCaption = Font.system(size: 12, weight: .regular)
    static let mpCaptionBold = Font.system(size: 12, weight: .semibold)
}
```

The `.rounded` design on titles gives a friendly, approachable feel without a custom font.

---

## Spacing and Layout

```swift
enum MPSpacing {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
    static let xxl: CGFloat = 48
}

enum MPCornerRadius {
    static let small: CGFloat = 8
    static let medium: CGFloat = 12
    static let large: CGFloat = 16
    static let card: CGFloat = 20
}
```

---

## Component Styles

### Recipe Card

The recipe card is the most-seen component in the app. It must look premium.

```
┌──────────────────────────────────┐
│                                  │
│        [FOOD PHOTO]              │  <- 16:10 aspect ratio, fills width
│        (large, hero image)       │     corner radius: MPCornerRadius.card
│                                  │
│  ┌──────────────────────────┐    │
│  │ Cuisine badge  │ 30 min  │    │  <- overlaid on image bottom
│  └──────────────────────────┘    │
├──────────────────────────────────┤
│  Recipe Title                    │  <- mpHeadline, mpTextPrimary
│  Short description...            │  <- mpCaption, mpTextSecondary
│  🔥 320 cal  │ 🥬 Vegetarian    │  <- mpCaption, pill badges
└──────────────────────────────────┘
```

- The photo takes up at least 60% of the card's visual space
- Title and metadata are below the image, not overlaid (readability)
- Cuisine and time are overlaid on the image with a semi-transparent dark gradient at the bottom
- Card has a subtle shadow: `.shadow(color: .black.opacity(0.08), radius: 8, y: 4)`
- Card background: `.mpSurface` with corner radius `.card`

### Recipe Detail View

- Hero image at the top, full width, 250pt tall minimum, with a gradient fade to the content below
- Nutrition chips in a horizontal scroll below the description
- Ingredients as a clean checklist (not a plain List), with checkmarks that the user can toggle (matching against inventory)
- Instructions as numbered steps with generous line spacing

### Shopping List

- Items grouped by aisle with colored section headers
- Each item has a custom checkbox (not the default toggle), with a satisfying animation when checked
- "Order on Instacart" button: full-width, `.mpAccent` background, white text, rounded corners, with a subtle press animation (`.scaleEffect` on tap)
- The button should feel like the primary action on the screen

### Tab Bar

- Use the default SwiftUI `TabView` with SF Symbols, but tint with `.mpPrimary`
- Selected tab icon: filled variant
- Unselected: outline variant, `.mpTextTertiary`

### Empty States

Every screen that can be empty (no recipes, no inventory, no shopping list, no meal plan) must have a visually appealing empty state:
- A relevant SF Symbol illustration (large, ~60pt, `.mpTextTertiary`)
- A friendly headline ("Your kitchen is empty")
- A brief explanation and a CTA button

Do not show a blank white screen with "No data" text.

### Onboarding

- Full-screen pages with large illustrations or food photos as backgrounds
- Text overlaid with good contrast (dark gradient behind white text)
- Selection chips (cuisine, dietary) should be large touch targets (44pt minimum) with clear selected/unselected states
- Progress indicator (dots or a thin bar) at the bottom

---

## Image Handling

### Recipe Images

All recipe images load from URLs (TheMealDB CDN, Unsplash, user-provided). Handle loading states:

1. **Loading:** show a shimmer/skeleton animation, not a blank space. Use a warm gray placeholder with a subtle pulse animation.
2. **Loaded:** fade in the image with a 0.3s ease animation
3. **Failed:** show a styled placeholder (a fork-and-knife icon on a warm gray background), not a broken image icon

Use `AsyncImage` with a custom placeholder and error view:

```swift
AsyncImage(url: URL(string: recipe.imageURL ?? "")) { phase in
    switch phase {
    case .empty:
        RecipeImagePlaceholder()
            .shimmer()
    case .success(let image):
        image
            .resizable()
            .aspectRatio(contentMode: .fill)
            .transition(.opacity.animation(.easeIn(duration: 0.3)))
    case .failure:
        RecipeImagePlaceholder()
    @unknown default:
        RecipeImagePlaceholder()
    }
}
```

### Shimmer Effect

Add a reusable shimmer modifier:

```swift
struct ShimmerModifier: ViewModifier {
    @State private var phase: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .overlay(
                LinearGradient(
                    colors: [
                        .clear,
                        Color.white.opacity(0.4),
                        .clear
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .offset(x: phase)
                .mask(content)
            )
            .onAppear {
                withAnimation(.linear(duration: 1.5).repeatForever(autoreverses: false)) {
                    phase = UIScreen.main.bounds.width
                }
            }
    }
}

extension View {
    func shimmer() -> some View {
        modifier(ShimmerModifier())
    }
}
```

---

## Animations and Transitions

- **Screen transitions:** use the default NavigationStack push (don't fight the platform)
- **List item appearance:** stagger items with a slight delay (0.05s per item) using `.transition(.opacity.combined(with: .move(edge: .bottom)))`
- **Button press:** `.scaleEffect(isPressed ? 0.96 : 1.0)` with `.animation(.spring(response: 0.2))`
- **Checkbox toggle:** a brief scale pop (1.0 -> 1.2 -> 1.0) with a haptic feedback (`UIImpactFeedbackGenerator(style: .light)`)
- **Meal plan generation:** a subtle loading animation (pulsing food icons or a progress ring)

Do not overdo animations. Every animation should have a purpose (feedback, orientation, delight). If an animation doesn't clearly help the user, remove it.

---

## File to Create

### `Utilities/DesignSystem.swift`

Contains all the extensions and constants above: Color palette, Font styles, Spacing, Corner radius, RecipeImagePlaceholder view, ShimmerModifier.

This file is created as part of Module 0 (cleanup) or Module 1 (stabilization), so the design system is available before any views are modified.

---

## How This Integrates with Module Specs

- **Module 1 (Stabilization):** create `DesignSystem.swift`. Apply the color palette and typography to existing views during validation. Replace default blue tints with `.mpPrimary`, default backgrounds with `.mpBackground`.
- **Module 2 (Seed Data):** no visual changes, but ensure recipe image URLs are high-quality (TheMealDB or Unsplash, not placeholders).
- **Module 3 (Recipe Creation):** the `CreateRecipeView` form should use the design system colors, spacing, and input field styles.
- **Module 4 (Instacart):** the "Order on Instacart" button must use `.mpAccent` with the button press animation.
- **Module 5 (Calorie Display):** the `NutritionSummaryView` and `MacroChip` components use the semantic nutrition colors (`.mpCalorie`, `.mpProtein`, `.mpCarbs`, `.mpFat`).
- **Module 7 (App Store):** screenshots must showcase the design system in action. The app should look premium in every screenshot.

The design system is not a separate module. It is a constraint that applies to every module from Module 1 onward.

# Module 7: App Store Submission Prep

**Type:** Coding agent task + manual steps by the founder
**Prerequisites:** Modules 1-6 complete
**Output:** The app is ready for TestFlight distribution and App Store review submission.

---

## Objective

Prepare everything needed to submit the app to the App Store. This module splits into two parts: code/asset tasks the coding agent handles, and App Store Connect tasks the founder handles manually.

---

## Part A: Code and Asset Tasks (coding agent)

### 1. App Icon

Create a 1024x1024px app icon and generate all required sizes.

The icon should visually communicate "meal planning" at a glance. Suggested concept: a stylized plate or bowl with a calendar element (e.g., a fork and calendar grid, or a bowl with a checkmark). Do not include text in the icon (App Store guidelines prohibit it for most icon sizes).

Generate using an icon design tool or programmatically. Place all sizes in `Assets.xcassets/AppIcon.appiconset/`.

Required sizes for iOS 17+:
- 1024x1024 (App Store)
- 180x180 (@3x, iPhone)
- 120x120 (@2x, iPhone)
- 167x167 (@2x, iPad Pro)
- 152x152 (@2x, iPad)
- 76x76 (@1x, iPad)

Update `Contents.json` in `AppIcon.appiconset/` to reference all files.

**Note:** if generating a polished icon is beyond the coding agent's capability, create a simple geometric placeholder and flag it for the founder to replace with a professionally designed icon before submission.

### 2. Launch Screen

The current app may not have a custom launch screen. Add one:

In `Info.plist`, ensure `UILaunchStoryboardName` is set. For a storyboard-free approach (SwiftUI), create a simple `LaunchScreen.storyboard` with:
- Background color matching the app's primary background
- The app icon centered
- No text (loads faster, no localization needed)

### 3. Privacy Nutrition Labels

The app uses these capabilities that require App Store privacy declarations:

| Capability | Why | Privacy label declaration |
|-----------|-----|--------------------------|
| Camera (free tier) | Barcode scan, ingredient label OCR | "Data Not Collected" (images processed on-device, not stored or transmitted) |
| Photo Library (free tier) | User recipe photos | "Data Not Collected" (stored locally only) |
| Reminders (free tier) | Shopping list export to Apple Reminders | "Data Not Collected" |
| TelemetryDeck analytics | Usage analytics | "Data Not Collected" (TelemetryDeck is privacy-first, no personal identifiers) |
| Instacart API (free tier) | Shopping list handoff | "Data Used to Track You: No" (Instacart URL is opened in browser, no user data sent to our servers) |

The app does NOT use: location services, contacts, health data, advertising identifiers, or any third-party tracking SDKs.

Update `Info.plist` with the required usage description strings:

```xml
<key>NSCameraUsageDescription</key>
<string>MealPlanner uses the camera to scan barcodes and read ingredient labels.</string>
<key>NSPhotoLibraryUsageDescription</key>
<string>MealPlanner uses your photo library to add images to your recipes.</string>
<key>NSRemindersUsageDescription</key>
<string>MealPlanner can export your shopping list to Apple Reminders.</string>
```

### 4. Code Signing Configuration

The founder will need an Apple Developer account ($99/year). The coding agent should prepare the Xcode project:

In `project.pbxproj`, ensure:
- `PRODUCT_BUNDLE_IDENTIFIER` is set to a reverse-domain identifier (e.g., `com.mealplannerapp.mealplanner`)
- `DEVELOPMENT_TEAM` is left empty (the founder fills this with their team ID)
- `CODE_SIGN_STYLE` is set to `Automatic`
- `INFOPLIST_KEY_CFBundleDisplayName` is `MealPlanner`
- `MARKETING_VERSION` is `1.0.0`
- `CURRENT_PROJECT_VERSION` is `1`

### 5. Minimum Deployment Target Verification

Confirm `IPHONEOS_DEPLOYMENT_TARGET` is still `17.0` across all build configurations. iOS 17 covers iPhone XS and later, which is a reasonable floor for a 2026 launch.

### 6. Remove Development Artifacts

Before submission:
- Remove or disable any `print()` or `debugPrint()` statements
- Remove or set `InstacartService.useDevServer = false` (requires production API key)
- Ensure `TelemetryDeckAppID` is set to the production value
- Remove `Specification-Claude.md` and `Specifications-Claude-NotFormatted.md` from the Xcode project (keep in repo, just not in the built app)
- Remove `README_PUBLISHING.md` from the Xcode project
- Ensure `build_log.txt` and `fullfolderfilelist.txt` are not in the Xcode project

---

## Part B: Manual Steps (founder, not the coding agent)

These are documented here so the founder has a checklist, but the coding agent does not execute them.

### 1. Apple Developer Account
- Enroll at https://developer.apple.com/programs/ ($99/year)
- Set up the team in Xcode (Preferences > Accounts)

### 2. App Store Connect
- Create new app in App Store Connect
- Bundle ID must match what's in the Xcode project
- Set primary category: "Food & Drink"
- Secondary category: "Health & Fitness"

### 3. App Store Listing Copy

Suggested copy (founder should edit to match their voice):

**App Name:** MealPlanner
**Subtitle:** Meal kit convenience at grocery prices
**Promotional Text (170 chars, changeable without review):**
Plan your meals across any cuisine, check what you already have, and order missing ingredients from Instacart in one tap.

**Description:**
Tired of meal kit subscriptions that cost too much and never have your cuisine? MealPlanner gives you the same convenience at grocery-store prices.

Pick your cuisines (Indian, Korean, Italian, Mexican, and more), set your dietary preferences (vegetarian, vegan, gluten-free), and generate a weekly meal plan in seconds. The app checks what you already have in your kitchen, builds a shopping list of what you need, and lets you order it all from Instacart with a single tap.

Features:
- Weekly meal plans across 11 cuisines
- Vegetarian, vegan, gluten-free, and dairy-free support
- Inventory tracking via manual entry, barcode scan, or label reading
- Smart shopping lists that diff against your pantry
- One-tap Instacart ordering
- Calorie and macro display per recipe and per day
- Add your own recipes or import from any recipe website
- Export shopping lists to Reminders, clipboard, or share sheet
- 100% free, no account required

**Keywords (100 chars max):**
meal plan,grocery,recipe,vegetarian,Indian,cooking,shopping list,instacart,calories,diet

### 4. Screenshots
- Take screenshots on iPhone 16 Pro Max (6.7") and iPhone SE (4.7") simulators
- Required screens: onboarding, home/calendar with meal plan, recipe detail with nutrition, shopping list, inventory
- 5-10 screenshots per device size

### 5. TestFlight Beta
- Archive the app in Xcode (Product > Archive)
- Upload to App Store Connect
- Add internal testers (founder + family/friends)
- Test for 1-2 weeks before submitting for review

### 6. IDP Production Key
- Before App Store submission, the Instacart integration must use the production API key
- Complete the IDP partner approval process (started in Module 4)
- Update `APIKeys.instacartAPIKey` with the production key
- Set `InstacartService.useDevServer = false`

---

## Tests

No new tests. Run the full test suite one final time:

```bash
xcodebuild test \
  -project MealPlanner/MealPlanner.xcodeproj \
  -scheme MealPlanner \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

All tests must pass. This is the release candidate.

---

## Files Created (1-2)

| File | Purpose |
|------|---------|
| `LaunchScreen.storyboard` (if not already present) | Launch screen |
| App icon image files in `Assets.xcassets/AppIcon.appiconset/` | App icon at all required sizes |

## Files Modified (2-3)

| File | Change |
|------|--------|
| `Info.plist` | Privacy usage description strings, launch screen reference |
| `MealPlanner.xcodeproj/project.pbxproj` | Bundle ID, code sign settings, marketing version |
| `Assets.xcassets/AppIcon.appiconset/Contents.json` | Icon file references |

---

## Definition of Done

- [ ] App icon exists at all required sizes
- [ ] Launch screen displays correctly
- [ ] Privacy usage descriptions are in Info.plist for Camera, Photo Library, and Reminders
- [ ] Bundle identifier is set to a reverse-domain format
- [ ] Marketing version is 1.0.0
- [ ] No `print()` or debug statements remain in production code
- [ ] All spec/log/readme files are excluded from the app bundle
- [ ] All tests pass
- [ ] App archives successfully in Xcode (Product > Archive produces a valid .xcarchive)

---

## After implementation is complete

1. Run all tests
2. Update `AGENTS.md` if any structure changed
3. Append an entry to `TIMELINE.md`
4. Update Module 7 status in `ROADMAP.md` to Complete
5. Notify the founder that the free tier is ready for TestFlight

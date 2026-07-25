# MealPlanner

A meal kit replacement at grocery-store prices. Plan your weekly meals across any cuisine and dietary preference, then order the ingredients from Instacart in one tap.

## What it does

- **Inventory management:** track what you already have via manual entry, barcode scan, or on-device text/label recognition
- **Recipe database:** pre-seeded recipes across Indian, Italian, Mexican, American, Thai, Japanese, and more. Add your own recipes manually or import from any recipe URL
- **Meal plan generation:** generates a weekly plan matching your inventory, cuisine preferences, dietary restrictions, and household size
- **Shopping list:** automatically diffs what you need against what you have, groups by store aisle, and hands off to Instacart for ordering
- **Nutritional awareness:** displays calories and macros per recipe and per day (health-goal-based planning coming in a future update)

## Who it's for

Families and individuals with specific cuisine or dietary needs that meal kit services like HelloFresh and Blue Apron don't serve well. Built first for an Indian vegetarian household; designed to work for anyone.

## Status

In active development. Free tier targeting US/Canada App Store launch. See `ROADMAP.md` for module status.

## Building

Requires Xcode (iOS 17.0+ SDK). No API keys needed for the free tier.

```bash
# Build
xcodebuild -project MealPlanner/MealPlanner.xcodeproj \
  -scheme MealPlanner \
  -destination generic/platform=iOS \
  build CODE_SIGN_IDENTITY= CODE_SIGNING_REQUIRED=NO

# Test
xcodebuild test \
  -project MealPlanner/MealPlanner.xcodeproj \
  -scheme MealPlanner \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

Or open `MealPlanner/MealPlanner.xcodeproj` in Xcode and press Run.

## Project structure

- `AGENTS.md` - orientation file for coding agents (architecture decisions, conventions, known bugs)
- `ROADMAP.md` - module status board
- `TIMELINE.md` - append-only implementation log
- `specs/` - implementation specs per module
- `MealPlanner/` - Xcode project and all Swift source

## License

Not yet determined.

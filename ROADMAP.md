# ROADMAP.md

Status board. Check this first to know what's left.

Statuses: Not Started | In Progress | Complete | Blocked

---

## Phase 0 - Architect Cleanup

| # | Module | Status |
|---|--------|--------|
| 0 | Codebase cleanup: fix ShoppingListAgent data-casting bug, extract diff/aisle logic to ShoppingListService, extract inferCategory() to utility, remove dead code (RecipeAgent, SpoonacularService), simplify MasterAgent to AppState, rename AgentError to AppError, add nutritional fields (calories, protein, carbs, fat as optional Doubles) to Recipe model, remove Agents/ directory, commit clean baseline | Complete |

Module 0 is done by the Master Architect, not the coding agent. It requires architectural judgment about what to keep, extract, or delete. The coding agent begins at Module 1 against an already-cleaned, already-committed codebase.

---

## Phase 1 - Free Tier MVP (US/Canada launch)

| # | Module | Depends on | Status |
|---|--------|-----------|--------|
| 1 | Stabilization and QA: validate all screens work end-to-end on iOS Simulator (onboarding through shopping list), fix any bugs found during validation, confirm the ShoppingListService (extracted in Module 0) produces correct output, verify meal plan generation with existing tests | Module 0 | Complete |
| 2 | Seed data expansion: add recipes for Korean (5), Chinese (5), Mediterranean (5), French (5), more Thai (4), more Japanese (4) cuisines; add nutritional data (calories, protein, carbs, fat) to all existing and new seed recipes; ensure vegetarian/vegan filtering works correctly across all cuisines | Module 1 | Not Started |
| 3 | User recipe creation: manual entry screen (title, ingredients with amounts/units, steps, cuisine picker, dietary tags, optional photo, optional calorie/macro entry) plus URL import via JSON-LD schema.org/Recipe parser; new recipes saved as sourceType .userCreated; integrated into recipe browser and meal plan generation | Module 1 | Not Started |
| 4 | Instacart Developer Platform integration: ShoppingListService output mapped to IDP Create Shopping List Page and Create Recipe Page endpoints; affiliate tracking parameters (Impact.com partner ID) appended to all IDP requests; "Order on Instacart" button in ShoppingListView; IDP partner application submitted | Module 1 | Not Started |
| 5 | Basic calorie display: per-recipe calorie and macro summary in RecipeDetailView and RecipeCardView; per-day and per-week calorie totals in HomeView and MealPlanGeneratorView; no goal-based planning yet, display only | Modules 2, 3 | Not Started |
| 6 | Analytics and instrumentation: activation (onboarding complete), retention (weekly return), Instacart click-through rate; tool TBD in module spec (candidates: Firebase Analytics free tier, or TelemetryDeck for privacy-first) | Module 1 | Not Started |
| 7 | App Store submission prep: app icon, launch screen, privacy nutrition labels (camera, photo library, reminders usage), screenshots for iPhone and iPad, App Store listing copy, TestFlight beta | Modules 1-6 | Not Started |

Free tier ships and is marketed before Phase 2 begins. Revenue milestone (~$1,000/mo Instacart payouts) is the signal to invest in Phase 2, not a hard calendar date.

---

## Phase 2 - Paid Tier (subscription)

| # | Module | Depends on | Status |
|---|--------|-----------|--------|
| 8 | StoreKit 2 subscription + entitlement gating: subscription product configuration, paywall screen, receipt validation, feature gating for paid-only features | Phase 1 shipped | Not Started |
| 9 | CloudKit account + multi-device sync (private database for user data) | Module 8 | Not Started |
| 10 | Family sharing (CKShare for shared household meal plans and inventory) | Module 9 | Not Started |
| 11 | Cloud computer vision for produce/object recognition (paid-gated) | Module 8 | Not Started |
| 12 | Receipt scanning via OCR (paid-gated, split from free-tier VisionAPIService code) | Module 8 | Not Started |
| 13 | Health-goal-based meal plan generation: user sets a health goal (weight loss, sugar control, etc.) with calorie/macro targets; MealPlanGeneratorService generates plans optimized for that goal using nutritional data from Module 5 | Module 8 | Not Started |
| 14 | LLM-powered personalized recipe generation (revives LLMService, paid-gated) | Module 8 | Not Started |

---

## Not Scheduled / Future Consideration

Priority: P0 = blocker, can't ship without | P1 = necessary functionality | P2 = good to have. Everything below is P2 by default (that's why it's not scheduled) unless noted otherwise.

- [P2] DoorDash affiliate API (needs research before committing)
- [P2] Recipe photo/OCR import (scan a physical recipe card to create a recipe)
- [P2] Android or web client (requires a custom backend, separate project)
- [P2] Europe/Japan localization and market entry
- [P2] Voice input for ingredients
- [P2] YouTube cooking video integration
- [P2] Instacart in-app checkout (vs. current redirect-to-Instacart flow)
- [P2] Tabular/flowchart recipe view ("Tabular Recipe Notation" / Cooking for Engineers format — ingredients as rows, process steps as merging columns). Prototyped the visual concept; decided against building it as the default recipe view: the creator (Michael Chu) still hand-codes every one after 20+ years, it loses step nuance/technique notes, breaks down on recipes with sub-recipes or reused ingredients, and the target audience here isn't the format's native "engineer" audience. If revisited, scope it as an opt-in view for a small hand-picked set of simple recipes, not a generator for the full recipe library (current `Recipe.instructions`/`Recipe.ingredients` data model has no merge-graph structure to auto-generate from anyway).

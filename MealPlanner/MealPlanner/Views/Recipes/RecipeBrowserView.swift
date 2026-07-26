import SwiftUI
import SwiftData

struct RecipeBrowserView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject var appState: AppState
    @Query(sort: \Recipe.title) private var savedRecipes: [Recipe]
    @Query private var inventory: [InventoryItem]
    @Query private var preferences: [UserPreferences]

    private var userPreferences: UserPreferences {
        preferences.first ?? UserPreferences()
    }
    private var favoriteIds: Set<String> {
        Set(userPreferences.favoriteRecipeIds)
    }

    @State private var searchText = ""
    @State private var selectedCuisine: CuisineType? = nil
    @State private var selectedDietary: DietaryType? = nil
    @State private var searchResults: [Recipe] = []
    @State private var isSearching = false
    @State private var showFilters = false
    @State private var selectedRecipe: Recipe?
    @State private var showCreateRecipe = false
    @State private var showImportRecipe = false
    @State private var showMyRecipesOnly = false

    private var filteredRecipes: [Recipe] {
        applyFilters(to: savedRecipes)
    }

    private var displayedRecipes: [Recipe] {
        let base = searchResults.isEmpty ? savedRecipes : searchResults
        return searchResults.isEmpty ? applyFilters(to: base) : applyFilters(to: base, excludeAIGenerated: false)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Search and filters
                searchBar

                if showFilters {
                    filtersSection
                }

                // Content
                if isSearching {
                    loadingView
                } else if displayedRecipes.isEmpty {
                    emptyState
                } else {
                    recipeGrid
                }
            }
            .background(Color.mpBackground)
            .navigationTitle("Recipes")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            generateRecipesFromInventory()
                        } label: {
                            Label("Show Matches", systemImage: "sparkles")
                        }

                        Button {
                            showCreateRecipe = true
                        } label: {
                            Label("Create Recipe", systemImage: "square.and.pencil")
                        }

                        Button {
                            showImportRecipe = true
                        } label: {
                            Label("Import from URL", systemImage: "link")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Color.mpPrimary)
                    }
                }
            }
            .sheet(item: $selectedRecipe) { recipe in
                NavigationStack {
                    RecipeDetailView(recipe: recipe)
                }
            }
            .sheet(isPresented: $showCreateRecipe) {
                NavigationStack {
                    CreateRecipeView()
                }
            }
            .sheet(isPresented: $showImportRecipe) {
                NavigationStack {
                    CreateRecipeView(startWithURLImport: true)
                }
            }
        }
    }

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack(spacing: MPSpacing.md) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color.mpTextTertiary)

                TextField("Search recipes...", text: $searchText)
                    .font(.mpBody)
                    .autocorrectionDisabled()
                    .onSubmit {
                        searchOnline()
                    }

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        searchResults = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color.mpTextTertiary)
                    }
                }
            }
            .padding(MPSpacing.sm + 2)
            .background(Color.mpSurface)
            .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
            .shadow(color: .black.opacity(0.04), radius: 2, y: 1)

            Button {
                withAnimation {
                    showFilters.toggle()
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.title2)
                    .foregroundStyle(hasActiveFilters ? Color.mpPrimary : Color.mpTextTertiary)
            }
        }
        .padding(.horizontal, MPSpacing.md)
        .padding(.vertical, MPSpacing.sm)
    }

    private var hasActiveFilters: Bool {
        selectedCuisine != nil || (selectedDietary != nil && selectedDietary != .some(.none)) || showMyRecipesOnly
    }

    // MARK: - Filters Section

    private var filtersSection: some View {
        VStack(alignment: .leading, spacing: MPSpacing.md) {
            // Cuisine filter
            VStack(alignment: .leading, spacing: MPSpacing.sm) {
                Text("Cuisine")
                    .font(.mpCaptionBold)
                    .foregroundStyle(Color.mpTextSecondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: MPSpacing.sm) {
                        FilterChip(title: "All", isSelected: selectedCuisine == nil && !showMyRecipesOnly) {
                            selectedCuisine = nil
                            showMyRecipesOnly = false
                        }

                        FilterChip(title: "My Recipes", isSelected: showMyRecipesOnly, icon: "person") {
                            showMyRecipesOnly.toggle()
                            if showMyRecipesOnly { selectedCuisine = nil }
                        }

                        ForEach(CuisineType.allCases, id: \.self) { cuisine in
                            FilterChip(title: cuisine.rawValue, isSelected: selectedCuisine == cuisine) {
                                selectedCuisine = cuisine
                                showMyRecipesOnly = false
                            }
                        }
                    }
                }
            }

            // Dietary filter
            VStack(alignment: .leading, spacing: MPSpacing.sm) {
                Text("Dietary")
                    .font(.mpCaptionBold)
                    .foregroundStyle(Color.mpTextSecondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: MPSpacing.sm) {
                        FilterChip(title: "All", isSelected: selectedDietary == nil || selectedDietary == .some(.none)) {
                            selectedDietary = nil
                        }

                        ForEach(DietaryType.allCases.filter { $0 != .none }, id: \.self) { dietary in
                            FilterChip(title: dietary.rawValue, isSelected: selectedDietary == dietary) {
                                selectedDietary = dietary
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, MPSpacing.md)
        .padding(.bottom, MPSpacing.md)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: - Recipe Grid

    private var recipeGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: MPSpacing.md)], spacing: MPSpacing.md) {
                ForEach(displayedRecipes) { recipe in
                    RecipeCardView(
                        recipe: recipe,
                        isFavorite: isFavorite(recipe)
                    ) {
                        selectedRecipe = recipe
                    } onToggleFavorite: {
                        toggleFavorite(recipe)
                    }
                }
            }
            .padding(MPSpacing.md)
        }
    }

    // MARK: - Loading View

    private var loadingView: some View {
        VStack(spacing: MPSpacing.md) {
            ProgressView()
                .scaleEffect(1.5)

            Text("Searching recipes...")
                .font(.mpSubheadline)
                .foregroundStyle(Color.mpTextSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: MPSpacing.md) {
            Image(systemName: "book.closed")
                .font(.system(size: 60))
                .foregroundStyle(Color.mpTextTertiary)

            if let cuisine = selectedCuisine {
                Text("No \(cuisine.rawValue) recipes yet")
                    .font(.mpTitle)
                    .foregroundStyle(Color.mpTextPrimary)

                Text("Try selecting additional cuisines in Settings, or check back after an update.")
                    .font(.mpBody)
                    .foregroundStyle(Color.mpTextSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, MPSpacing.xxl)
            } else {
                Text("No recipes found")
                    .font(.mpTitle)
                    .foregroundStyle(Color.mpTextPrimary)

                Text("Search online or generate recipes from your inventory")
                    .font(.mpBody)
                    .foregroundStyle(Color.mpTextSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, MPSpacing.xxl)

                Button {
                    generateRecipesFromInventory()
                } label: {
                    Label("Generate Recipes", systemImage: "sparkles")
                        .font(.mpHeadline)
                        .padding(MPSpacing.md)
                        .background(Color.mpAccent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Actions

    private func isFavorite(_ recipe: Recipe) -> Bool {
        favoriteIds.contains(recipe.id) || recipe.isFavorite
    }

    private func toggleFavorite(_ recipe: Recipe) {
        guard let prefs = preferences.first else { return }
        if prefs.favoriteRecipeIds.contains(recipe.id) {
            prefs.favoriteRecipeIds.removeAll { $0 == recipe.id }
            recipe.isFavorite = false
        } else {
            prefs.favoriteRecipeIds.append(recipe.id)
            recipe.isFavorite = true
        }
        try? modelContext.save()
    }

    private func searchOnline() {
        guard !searchText.isEmpty else { return }
        isSearching = true
        let matches = savedRecipes.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
        searchResults = applyFilters(to: matches, excludeAIGenerated: false)
        isSearching = false
    }

    private func generateRecipesFromInventory() {
        isSearching = true

        Task {
            let candidates = applyFilters(to: savedRecipes, excludeAIGenerated: false)
            searchResults = candidates
            if searchResults.isEmpty {
                appState.showError("No recipes matched your current filters.")
            }
            isSearching = false
        }
    }

    // MARK: - Helpers
    private func uniqueRecipes(_ recipes: [Recipe]) -> [Recipe] {
        var seen = Set<String>()
        var output: [Recipe] = []
        for recipe in recipes {
            let lower = recipe.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lower.isEmpty { continue }
            if seen.contains(lower) { continue }
            seen.insert(lower)
            output.append(recipe)
        }
        return output
    }

    private func applyFilters(to recipes: [Recipe], excludeAIGenerated: Bool = true) -> [Recipe] {
        var filtered = uniqueRecipes(recipes)
        if excludeAIGenerated {
            filtered = filtered.filter { $0.sourceType != .aiGenerated }
        }

        if showMyRecipesOnly {
            filtered = filtered.filter { $0.sourceType == .userCreated }
        }

        if let cuisine = selectedCuisine {
            filtered = filtered.filter { $0.cuisineType == cuisine }
        }

        if let dietary = selectedDietary, dietary != .none {
            filtered = filtered.filter { $0.dietaryInfo.contains(dietary) }
        }

        if !searchText.isEmpty {
            filtered = filtered.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
        }

        return filtered
    }
}

// MARK: - RecipeSourceType Extension
extension RecipeSourceType {
    var displayName: String {
        switch self {
        case .mealDB: return "TheMealDB"
        case .spoonacular: return "Spoonacular"
        case .myPlate: return "MyPlate"
        case .aiGenerated: return "AI Generated"
        case .userCreated: return "My Recipes"
        }
    }
}

#Preview {
    RecipeBrowserView()
        .modelContainer(for: [Recipe.self, InventoryItem.self], inMemory: true)
        .environmentObject(AppState())
}

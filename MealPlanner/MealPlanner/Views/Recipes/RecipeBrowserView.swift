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
    
    private var filteredRecipes: [Recipe] {
        applyFilters(to: savedRecipes)
    }
    
    private var displayedRecipes: [Recipe] {
        let base = searchResults.isEmpty ? savedRecipes : searchResults
        // Allow AI-generated results when showing search/generated output, but still filter saved list.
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
            .navigationTitle("Recipes")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            generateRecipesFromInventory()
                        } label: {
                            Label("Show Matches", systemImage: "sparkles")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                }
            }
            .sheet(item: $selectedRecipe) { recipe in
                NavigationStack {
                    RecipeDetailView(recipe: recipe)
                }
            }
        }
    }
    
    // MARK: - Search Bar
    
    private var searchBar: some View {
        HStack(spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                
                TextField("Search recipes...", text: $searchText)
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
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(10)
            .background(Color.cardBackground)
            .cornerRadius(10)
            
            Button {
                withAnimation {
                    showFilters.toggle()
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.title2)
                    .foregroundColor(hasActiveFilters ? .accentColor : .secondary)
            }
        }
        .padding()
    }
    
    private var hasActiveFilters: Bool {
        selectedCuisine != nil || (selectedDietary != nil && selectedDietary != .some(.none))
    }
    
    // MARK: - Filters Section
    
    private var filtersSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Cuisine filter
            VStack(alignment: .leading, spacing: 6) {
                Text("Cuisine")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        FilterChip(title: "All", isSelected: selectedCuisine == nil) {
                            selectedCuisine = nil
                        }
                        
                        ForEach(CuisineType.allCases, id: \.self) { cuisine in
                            FilterChip(title: cuisine.rawValue, isSelected: selectedCuisine == cuisine) {
                                selectedCuisine = cuisine
                            }
                        }
                    }
                }
            }
            
            // Dietary filter
            VStack(alignment: .leading, spacing: 6) {
                Text("Dietary")
                    .font(.caption)
                    .foregroundColor(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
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
        .padding(.horizontal)
        .padding(.bottom)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
    
    // MARK: - Recipe Grid
    
    private var recipeGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 16)], spacing: 16) {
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
            .padding()
        }
    }
    
    // MARK: - Loading View
    
    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.5)
            
            Text("Searching recipes...")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    // MARK: - Empty State
    
    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "book.closed")
                .font(.system(size: 60))
                .foregroundColor(.secondary)

            if let cuisine = selectedCuisine {
                Text("No \(cuisine.rawValue) recipes yet")
                    .font(.title2)
                    .fontWeight(.semibold)

                Text("Try selecting additional cuisines in Settings, or check back after an update.")
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            } else {
                Text("No recipes found")
                    .font(.title2)
                    .fontWeight(.semibold)

                Text("Search online or generate recipes from your inventory")
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)

                Button {
                    generateRecipesFromInventory()
                } label: {
                    Label("Generate Recipes", systemImage: "sparkles")
                        .font(.headline)
                        .padding()
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .cornerRadius(12)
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
        // Offline/local-only: search within the Recipe tab source-of-truth
        guard !searchText.isEmpty else { return }
        isSearching = true
        let matches = savedRecipes.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
        searchResults = applyFilters(to: matches, excludeAIGenerated: false)
        isSearching = false
    }
    
    private func generateRecipesFromInventory() {
        isSearching = true
        
        Task {
            // Local-only: reuse the Recipe tab as the single source of truth.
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

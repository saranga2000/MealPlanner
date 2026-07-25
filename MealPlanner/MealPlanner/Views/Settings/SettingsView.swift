import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var preferences: [UserPreferences]
    
    @State private var showOnboarding = false
    @State private var showClearDataConfirmation = false
    @State private var apiKeyStatus: APIKeyStatus = .unknown
    
    private var userPrefs: UserPreferences? {
        preferences.first
    }
    
    var body: some View {
        NavigationStack {
            Form {
                // Household Settings
                Section("Household") {
                    HStack {
                        Label("Household Size", systemImage: "person.2")
                        Spacer()
                        Stepper("\(userPrefs?.householdSize ?? 2)", value: Binding(
                            get: { userPrefs?.householdSize ?? 2 },
                            set: { updateHouseholdSize($0) }
                        ), in: 1...12)
                    }
                    
                    HStack {
                        Label("Default Servings", systemImage: "fork.knife")
                        Spacer()
                        Stepper("\(userPrefs?.defaultServings ?? 4)", value: Binding(
                            get: { userPrefs?.defaultServings ?? 4 },
                            set: { updateDefaultServings($0) }
                        ), in: 1...12)
                    }
                }
                
                // Dietary Preferences
                Section("Dietary Preferences") {
                    NavigationLink {
                        DietaryPreferencesView(preferences: userPrefs)
                    } label: {
                        HStack {
                            Label("Dietary Restrictions", systemImage: "leaf")
                            Spacer()
                            Text("\(userPrefs?.dietaryRestrictions.count ?? 0) selected")
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    NavigationLink {
                        CuisinePreferencesView(preferences: userPrefs)
                    } label: {
                        HStack {
                            Label("Cuisine Preferences", systemImage: "globe")
                            Spacer()
                            Text("\(userPrefs?.cuisinePreferences.count ?? 0) selected")
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    NavigationLink {
                        FavoriteRecipesView(preferences: userPrefs)
                    } label: {
                        HStack {
                            Label("Weekly Favorites", systemImage: "heart.fill")
                            Spacer()
                            Text("\(userPrefs?.favoriteRecipeIds.count ?? 0) recipes")
                                .foregroundColor(.secondary)
                        }
                    }
                }
                
                // Meal Planning
                Section("Meal Planning") {
                    Toggle(isOn: Binding(
                        get: { userPrefs?.breakfastEnabled ?? false },
                        set: { updateMealEnabled(.breakfast, $0) }
                    )) {
                        Label("Breakfast", systemImage: "sunrise")
                    }
                    
                    Toggle(isOn: Binding(
                        get: { userPrefs?.lunchEnabled ?? true },
                        set: { updateMealEnabled(.lunch, $0) }
                    )) {
                        Label("Lunch", systemImage: "sun.max")
                    }
                    
                    Toggle(isOn: Binding(
                        get: { userPrefs?.dinnerEnabled ?? true },
                        set: { updateMealEnabled(.dinner, $0) }
                    )) {
                        Label("Dinner", systemImage: "moon.stars")
                    }
                }
                
                // API Configuration
                Section("API Configuration") {
                    NavigationLink {
                        APIConfigurationView()
                    } label: {
                        HStack {
                            Label("API Keys", systemImage: "key")
                            Spacer()
                            APIStatusIndicator(status: apiKeyStatus)
                        }
                    }
                }
                
                // Data Management
                Section("Data Management") {
                    Button {
                        showOnboarding = true
                    } label: {
                        Label("Re-run Onboarding", systemImage: "arrow.counterclockwise")
                    }
                    
                    Button(role: .destructive) {
                        showClearDataConfirmation = true
                    } label: {
                        Label("Clear All Data", systemImage: "trash")
                    }
                }
                
                // About
                Section("About") {
                    HStack {
                        Label("Version", systemImage: "info.circle")
                        Spacer()
                        Text("1.0.0")
                            .foregroundColor(.secondary)
                    }
                    
                    Link(destination: URL(string: "https://github.com")!) {
                        Label("GitHub", systemImage: "link")
                    }
                    
                    Link(destination: URL(string: "mailto:support@mealplanner.app")!) {
                        Label("Contact Support", systemImage: "envelope")
                    }
                }
            }
            .navigationTitle("Settings")
            .onAppear {
                checkAPIKeyStatus()
            }
            .sheet(isPresented: $showOnboarding) {
                OnboardingView()
            }
            .alert("Clear All Data?", isPresented: $showClearDataConfirmation) {
                Button("Cancel", role: .cancel) {}
                Button("Clear", role: .destructive) {
                    clearAllData()
                }
            } message: {
                Text("This will delete all your inventory, recipes, meal plans, and shopping lists. This action cannot be undone.")
            }
        }
    }
    
    // MARK: - Helpers
    
    private func updateHouseholdSize(_ size: Int) {
        if let prefs = userPrefs {
            prefs.householdSize = size
        } else {
            let newPrefs = UserPreferences()
            newPrefs.householdSize = size
            modelContext.insert(newPrefs)
        }
        try? modelContext.save()
    }
    
    private func updateDefaultServings(_ servings: Int) {
        if let prefs = userPrefs {
            prefs.defaultServings = servings
        }
        try? modelContext.save()
    }
    
    private func updateMealEnabled(_ meal: MealType, _ enabled: Bool) {
        guard let prefs = userPrefs else { return }
        
        switch meal {
        case .breakfast:
            prefs.breakfastEnabled = enabled
        case .lunch:
            prefs.lunchEnabled = enabled
        case .dinner:
            prefs.dinnerEnabled = enabled
        case .snack:
            break
        }
        
        try? modelContext.save()
    }
    
    private func checkAPIKeyStatus() {
        let hasVision = !APIKeys.googleVisionAPIKey.isEmpty && APIKeys.googleVisionAPIKey != "YOUR_GOOGLE_VISION_API_KEY"
        let hasSpoonacular = !APIKeys.spoonacularAPIKey.isEmpty && APIKeys.spoonacularAPIKey != "YOUR_SPOONACULAR_API_KEY"
        
        if hasVision && hasSpoonacular {
            apiKeyStatus = .configured
        } else if hasVision || hasSpoonacular {
            apiKeyStatus = .partial
        } else {
            apiKeyStatus = .notConfigured
        }
    }
    
    private func clearAllData() {
        // Delete all data
        try? modelContext.delete(model: InventoryItem.self)
        try? modelContext.delete(model: Recipe.self)
        try? modelContext.delete(model: MealPlan.self)
        try? modelContext.delete(model: ShoppingListItem.self)
        try? modelContext.save()
    }
}

// MARK: - API Key Status
enum APIKeyStatus {
    case unknown
    case notConfigured
    case partial
    case configured
}

struct APIStatusIndicator: View {
    let status: APIKeyStatus
    
    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
            
            Text(statusText)
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
    
    private var statusColor: Color {
        switch status {
        case .unknown: return .gray
        case .notConfigured: return .red
        case .partial: return .orange
        case .configured: return .green
        }
    }
    
    private var statusText: String {
        switch status {
        case .unknown: return "Unknown"
        case .notConfigured: return "Not Set"
        case .partial: return "Partial"
        case .configured: return "Ready"
        }
    }
}

// MARK: - Dietary Preferences View
struct DietaryPreferencesView: View {
    @Environment(\.modelContext) private var modelContext
    let preferences: UserPreferences?
    
    var body: some View {
        List {
            ForEach(DietaryType.allCases, id: \.self) { diet in
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Image(systemName: diet.icon)
                                .foregroundColor(.accentColor)
                            Text(diet.rawValue)
                        }
                        Text(diet.description)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if preferences?.dietaryRestrictions.contains(diet) ?? false {
                        Image(systemName: "checkmark")
                            .foregroundColor(.accentColor)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    toggleDietary(diet)
                }
                .padding(.vertical, 4)
            }
        }
        .navigationTitle("Dietary Restrictions")
        .onAppear {
            ensureDefaultDietary()
        }
    }
    
    private func toggleDietary(_ diet: DietaryType) {
        guard let prefs = preferences else { return }
        prefs.dietaryRestrictions = [diet]
        try? modelContext.save()
        DataResetter.wipePreferenceDependentData(context: modelContext)
    }
    
    private func ensureDefaultDietary() {
        guard let prefs = preferences else { return }
        if prefs.dietaryRestrictions.isEmpty {
            prefs.dietaryRestrictions = [.none]
            try? modelContext.save()
        }
    }
}

// MARK: - Cuisine Preferences View
struct CuisinePreferencesView: View {
    @Environment(\.modelContext) private var modelContext
    let preferences: UserPreferences?
    
    var body: some View {
        List {
            ForEach(CuisineType.allCases, id: \.self) { cuisine in
                HStack {
                    Text(cuisine.rawValue)
                    Spacer()
                    if preferences?.cuisinePreferences.contains(cuisine) ?? false {
                        Image(systemName: "checkmark")
                            .foregroundColor(.accentColor)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    toggleCuisine(cuisine)
                }
            }
        }
        .navigationTitle("Cuisine Preferences")
    }
    
    private func toggleCuisine(_ cuisine: CuisineType) {
        guard let prefs = preferences else { return }
        
        if prefs.cuisinePreferences.contains(cuisine) {
            prefs.cuisinePreferences.removeAll { $0 == cuisine }
        } else {
            prefs.cuisinePreferences.append(cuisine)
        }
        
        try? modelContext.save()
        DataResetter.wipePreferenceDependentData(context: modelContext)
    }
}

// MARK: - API Configuration View
struct APIConfigurationView: View {
    @AppStorage("googleVisionAPIKey") private var googleVisionKey = ""
    @AppStorage("spoonacularAPIKey") private var spoonacularKey = ""
    @AppStorage("openAIAPIKey") private var openAIKey = ""
    
    var body: some View {
        Form {
            Section {
                Text("API keys are required for full functionality. Get your keys from the respective service providers.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Section("Google Cloud Vision") {
                SecureField("API Key", text: $googleVisionKey)
                    .textContentType(.password)
                
                Link("Get API Key", destination: URL(string: "https://console.cloud.google.com/apis/credentials")!)
                    .font(.caption)
            }
            
            Section("Spoonacular") {
                SecureField("API Key", text: $spoonacularKey)
                    .textContentType(.password)
                
                Link("Get API Key", destination: URL(string: "https://spoonacular.com/food-api")!)
                    .font(.caption)
            }
            
            Section("OpenAI") {
                SecureField("API Key", text: $openAIKey)
                    .textContentType(.password)
                
                Link("Get API Key", destination: URL(string: "https://platform.openai.com/api-keys")!)
                    .font(.caption)
            }
        }
        .navigationTitle("API Configuration")
    }
}

// MARK: - Favorite Recipes View
struct FavoriteRecipesView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var savedRecipes: [Recipe]
    let preferences: UserPreferences?
    
    var body: some View {
        List {
            Section {
                Text("Select recipes you'd like to include in your weekly meal plans. These will be prioritized when generating meal plans.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            if savedRecipes.isEmpty {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "book.closed")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("No saved recipes yet")
                            .font(.headline)
                        Text("Generate meal plans to build your recipe collection")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                }
            } else {
                Section("Your Recipes") {
                    ForEach(savedRecipes) { recipe in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(recipe.title)
                                    .font(.body)
                                if let cuisine = recipe.cuisineType {
                                    Text(cuisine.rawValue)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                            if isRecipeFavorite(recipe) {
                                Image(systemName: "heart.fill")
                                    .foregroundColor(.red)
                            } else {
                                Image(systemName: "heart")
                                    .foregroundColor(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            toggleFavorite(recipe)
                        }
                    }
                }
            }
        }
        .navigationTitle("Weekly Favorites")
    }
    
    private func isRecipeFavorite(_ recipe: Recipe) -> Bool {
        preferences?.favoriteRecipeIds.contains(recipe.id) ?? false
    }
    
    private func toggleFavorite(_ recipe: Recipe) {
        guard let prefs = preferences else { return }
        
        let recipeId = recipe.id
        if prefs.favoriteRecipeIds.contains(recipeId) {
            prefs.favoriteRecipeIds.removeAll { $0 == recipeId }
        } else {
            prefs.favoriteRecipeIds.append(recipeId)
        }
        
        try? modelContext.save()
    }
}

#Preview {
    SettingsView()
        .modelContainer(for: UserPreferences.self, inMemory: true)
}

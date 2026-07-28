import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var preferences: [UserPreferences]

    @State private var showOnboarding = false
    @State private var showClearDataConfirmation = false
    @State private var showFeedback = false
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
                            .font(.mpBody)
                        Spacer()
                        Stepper("\(userPrefs?.householdSize ?? 2)", value: Binding(
                            get: { userPrefs?.householdSize ?? 2 },
                            set: { updateHouseholdSize($0) }
                        ), in: 1...12)
                    }

                    HStack {
                        Label("Default Servings", systemImage: "fork.knife")
                            .font(.mpBody)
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
                                .font(.mpBody)
                            Spacer()
                            Text("\(userPrefs?.dietaryRestrictions.count ?? 0) selected")
                                .font(.mpCaption)
                                .foregroundColor(.mpTextSecondary)
                        }
                    }

                    NavigationLink {
                        CuisinePreferencesView(preferences: userPrefs)
                    } label: {
                        HStack {
                            Label("Cuisine Preferences", systemImage: "globe")
                                .font(.mpBody)
                            Spacer()
                            Text("\(userPrefs?.cuisinePreferences.count ?? 0) selected")
                                .font(.mpCaption)
                                .foregroundColor(.mpTextSecondary)
                        }
                    }

                    NavigationLink {
                        FavoriteRecipesView(preferences: userPrefs)
                    } label: {
                        HStack {
                            Label("Weekly Favorites", systemImage: "heart.fill")
                                .font(.mpBody)
                            Spacer()
                            Text("\(userPrefs?.favoriteRecipeIds.count ?? 0) recipes")
                                .font(.mpCaption)
                                .foregroundColor(.mpTextSecondary)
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
                            .font(.mpBody)
                    }
                    .tint(.mpPrimary)

                    Toggle(isOn: Binding(
                        get: { userPrefs?.lunchEnabled ?? true },
                        set: { updateMealEnabled(.lunch, $0) }
                    )) {
                        Label("Lunch", systemImage: "sun.max")
                            .font(.mpBody)
                    }
                    .tint(.mpPrimary)

                    Toggle(isOn: Binding(
                        get: { userPrefs?.dinnerEnabled ?? true },
                        set: { updateMealEnabled(.dinner, $0) }
                    )) {
                        Label("Dinner", systemImage: "moon.stars")
                            .font(.mpBody)
                    }
                    .tint(.mpPrimary)
                }

                // API Configuration
                Section("API Configuration") {
                    NavigationLink {
                        APIConfigurationView()
                    } label: {
                        HStack {
                            Label("API Keys", systemImage: "key")
                                .font(.mpBody)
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
                            .font(.mpBody)
                    }

                    Button(role: .destructive) {
                        showClearDataConfirmation = true
                    } label: {
                        Label("Clear All Data", systemImage: "trash")
                            .font(.mpBody)
                    }
                }

                // Feedback
                Section("Feedback") {
                    Button {
                        showFeedback = true
                    } label: {
                        Label("Send Feedback", systemImage: "bubble.left.and.exclamationmark.bubble.right")
                            .font(.mpBody)
                    }
                }

                // About
                Section("About") {
                    HStack {
                        Label("Version", systemImage: "info.circle")
                            .font(.mpBody)
                        Spacer()
                        Text("1.0.0")
                            .font(.mpCaption)
                            .foregroundColor(.mpTextSecondary)
                    }

                    Link(destination: URL(string: "https://github.com")!) {
                        Label("GitHub", systemImage: "link")
                            .font(.mpBody)
                    }

                    Link(destination: URL(string: "mailto:support@mealplanner.app")!) {
                        Label("Contact Support", systemImage: "envelope")
                            .font(.mpBody)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.mpBackground)
            .navigationTitle("Settings")
            .onAppear {
                checkAPIKeyStatus()
            }
            .sheet(isPresented: $showOnboarding) {
                OnboardingView()
            }
            .sheet(isPresented: $showFeedback) {
                FeedbackView(currentScreen: "Settings")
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
        HStack(spacing: MPSpacing.xs) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)

            Text(statusText)
                .font(.mpCaption)
                .foregroundColor(.mpTextSecondary)
        }
    }

    private var statusColor: Color {
        switch status {
        case .unknown: return .mpTextTertiary
        case .notConfigured: return .mpError
        case .partial: return .mpWarning
        case .configured: return .mpSuccess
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
                    VStack(alignment: .leading, spacing: MPSpacing.xs) {
                        HStack {
                            Image(systemName: diet.icon)
                                .foregroundColor(.mpPrimary)
                            Text(diet.rawValue)
                                .font(.mpBody)
                        }
                        Text(diet.description)
                            .font(.mpCaption)
                            .foregroundColor(.mpTextSecondary)
                    }
                    Spacer()
                    if preferences?.dietaryRestrictions.contains(diet) ?? false {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.mpPrimary)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    toggleDietary(diet)
                }
                .padding(.vertical, MPSpacing.xs)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.mpBackground)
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
                        .font(.mpBody)
                    Spacer()
                    if preferences?.cuisinePreferences.contains(cuisine) ?? false {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.mpPrimary)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    toggleCuisine(cuisine)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.mpBackground)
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
                    .font(.mpCaption)
                    .foregroundColor(.mpTextSecondary)
            }

            Section("Google Cloud Vision") {
                SecureField("API Key", text: $googleVisionKey)
                    .textContentType(.password)
                    .font(.mpBody)

                Link("Get API Key", destination: URL(string: "https://console.cloud.google.com/apis/credentials")!)
                    .font(.mpCaption)
                    .foregroundColor(.mpPrimary)
            }

            Section("Spoonacular") {
                SecureField("API Key", text: $spoonacularKey)
                    .textContentType(.password)
                    .font(.mpBody)

                Link("Get API Key", destination: URL(string: "https://spoonacular.com/food-api")!)
                    .font(.mpCaption)
                    .foregroundColor(.mpPrimary)
            }

            Section("OpenAI") {
                SecureField("API Key", text: $openAIKey)
                    .textContentType(.password)
                    .font(.mpBody)

                Link("Get API Key", destination: URL(string: "https://platform.openai.com/api-keys")!)
                    .font(.mpCaption)
                    .foregroundColor(.mpPrimary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.mpBackground)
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
                    .font(.mpCaption)
                    .foregroundColor(.mpTextSecondary)
            }

            if savedRecipes.isEmpty {
                Section {
                    VStack(spacing: MPSpacing.sm + 4) {
                        Image(systemName: "book.closed")
                            .font(.largeTitle)
                            .foregroundColor(.mpTextTertiary)
                        Text("No saved recipes yet")
                            .font(.mpHeadline)
                            .foregroundColor(.mpTextPrimary)
                        Text("Generate meal plans to build your recipe collection")
                            .font(.mpCaption)
                            .foregroundColor(.mpTextSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, MPSpacing.lg)
                }
            } else {
                Section("Your Recipes") {
                    ForEach(savedRecipes) { recipe in
                        HStack {
                            VStack(alignment: .leading, spacing: MPSpacing.xs) {
                                Text(recipe.title)
                                    .font(.mpBody)
                                    .foregroundColor(.mpTextPrimary)
                                if let cuisine = recipe.cuisineType {
                                    Text(cuisine.rawValue)
                                        .font(.mpCaption)
                                        .foregroundColor(.mpTextSecondary)
                                }
                            }
                            Spacer()
                            if isRecipeFavorite(recipe) {
                                Image(systemName: "heart.fill")
                                    .foregroundColor(.mpError)
                            } else {
                                Image(systemName: "heart")
                                    .foregroundColor(.mpTextTertiary)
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
        .scrollContentBackground(.hidden)
        .background(Color.mpBackground)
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

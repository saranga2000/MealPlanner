import SwiftUI
import SwiftData

// MARK: - Day Meal Selection
struct DayMealSelection: Identifiable, Equatable {
    let id = UUID()
    let date: Date
    var breakfastEnabled: Bool = true
    var lunchEnabled: Bool = true
    var dinnerEnabled: Bool = true
    var breakfastEatingOut: Bool = false
    var lunchEatingOut: Bool = false
    var dinnerEatingOut: Bool = false
    
    var isEnabled: Bool {
        breakfastEnabled || lunchEnabled || dinnerEnabled
    }
    
    var dayName: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE"
        return formatter.string(from: date)
    }
    
    var shortDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }
}

struct MealPlanGeneratorView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState
    
    @Query private var inventoryItems: [InventoryItem]
    @Query private var userPreferencesQuery: [UserPreferences]
    @Query private var existingShoppingItems: [ShoppingListItem]
    @Query private var recipes: [Recipe]
    
    // State
    @State private var currentStep: GeneratorStep = .scope
    @State private var selectedScope: MealPlanScope = .fullWeek
    @State private var selectedDate: Date = Date()
    @State private var selectedMealType: MealType = .dinner
    @State private var generatedMeals: [GeneratedMeal] = []
    @State private var isGenerating = false
    @State private var showError = false
    @State private var errorMessage = ""
    
    // Day/Meal selections for full week
    @State private var daySelections: [DayMealSelection] = []
    
    // Track ingredients marked as already available
    @State private var markedAsAvailable: Set<String> = []
    
    // Week start calculation
    private var weekStartDate: Date {
        let calendar = Calendar.current
        let today = Date()
        let weekday = calendar.component(.weekday, from: today)
        // If Sunday (1) treat as end of week, otherwise get last Monday
        let daysToSubtract = weekday == 1 ? 6 : weekday - 2
        return calendar.date(byAdding: .day, value: -daysToSubtract, to: calendar.startOfDay(for: today)) ?? today
    }
    
    private var userPreferences: UserPreferences {
        userPreferencesQuery.first ?? UserPreferences()
    }

    private var favoriteRecipes: [Recipe] {
        let favoriteIds = userPreferences.favoriteRecipeIds
        return recipes.filter { favoriteIds.contains($0.id) || $0.isFavorite }
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Progress indicator
                StepProgressView(currentStep: currentStep)
                    .padding()
                
                // Content
                ScrollView {
                    VStack(spacing: 24) {
                        switch currentStep {
                        case .scope:
                            scopeSelectionView
                        case .review:
                            reviewMealsView
                        case .summary:
                            summaryView
                        }
                    }
                    .padding()
                }
                
                // Bottom buttons
                bottomButtons
            }
            .navigationTitle("Create Meal Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            .alert("Error", isPresented: $showError) {
                Button("OK") { }
            } message: {
                Text(errorMessage)
            }
            .onAppear {
                initializeDaySelections()
            }
        }
    }
    
    // MARK: - Initialize Day Selections
    private func initializeDaySelections() {
        guard daySelections.isEmpty else { return }
        
        // Match the meal type toggles from Settings
        let prefs = userPreferences
        daySelections = (0..<7).map { dayOffset in
            let date = Calendar.current.date(byAdding: .day, value: dayOffset, to: weekStartDate) ?? weekStartDate
            return DayMealSelection(
                date: date,
                breakfastEnabled: prefs.breakfastEnabled,
                lunchEnabled: prefs.lunchEnabled,
                dinnerEnabled: prefs.dinnerEnabled
            )
        }
    }
    
    // MARK: - Scope Selection
    private var scopeSelectionView: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Header
            VStack(alignment: .leading, spacing: 8) {
                Text("What would you like to plan?")
                    .font(.title2)
                    .fontWeight(.bold)
                
                Text("Choose the scope of your meal plan")
                    .foregroundColor(.secondary)
            }
            
            // Scope options
            VStack(spacing: 12) {
                ScopeOptionCard(
                    icon: "calendar",
                    title: "Full Week",
                    subtitle: "Plan meals from \(formattedWeekRange)",
                    isSelected: selectedScope == .fullWeek
                ) {
                    selectedScope = .fullWeek
                }
                
                ScopeOptionCard(
                    icon: "calendar.day.timeline.left",
                    title: "Single Day",
                    subtitle: "Plan meals for one specific day",
                    isSelected: isSingleDayScope
                ) {
                    selectedScope = .singleDay(selectedDate)
                }
                
                ScopeOptionCard(
                    icon: "fork.knife",
                    title: "Single Meal",
                    subtitle: "Plan just one meal",
                    isSelected: isSingleMealScope
                ) {
                    selectedScope = .singleMeal(selectedDate, selectedMealType)
                }
            }
            
            // Week customization for full week
            if selectedScope == .fullWeek {
                weekCustomizationView
            }
            
            // Date picker for single day/meal
            if isSingleDayScope || isSingleMealScope {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Select Date")
                        .font(.headline)
                    
                    DatePicker(
                        "Date",
                        selection: $selectedDate,
                        displayedComponents: .date
                    )
                    .datePickerStyle(.graphical)
                    .onChange(of: selectedDate) { _, newDate in
                        updateScope(with: newDate)
                    }
                }
                .padding()
                .background(Color(.systemGray6))
                .cornerRadius(12)
            }
            
            // Meal type picker for single meal
            if isSingleMealScope {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Select Meal")
                        .font(.headline)
                    
                    HStack(spacing: 12) {
                        ForEach([MealType.breakfast, .lunch, .dinner], id: \.self) { mealType in
                            MealTypeButton(
                                mealType: mealType,
                                isSelected: selectedMealType == mealType
                            ) {
                                selectedMealType = mealType
                                selectedScope = .singleMeal(selectedDate, mealType)
                            }
                        }
                    }
                }
                .padding()
                .background(Color(.systemGray6))
                .cornerRadius(12)
            }
            
            // Inventory summary
            inventorySummaryCard
            
            Spacer()
        }
    }
    
    // MARK: - Week Customization View
    private var weekCustomizationView: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "slider.horizontal.3")
                    .foregroundColor(.accentColor)
                Text("Customize Days & Meals")
                    .font(.headline)
            }
            
            Text("Tap to toggle meals, long-press for eating out")
                .font(.caption)
                .foregroundColor(.secondary)
            
            // Days grid
            VStack(spacing: 8) {
                // Header row
                HStack(spacing: 0) {
                    Text("Day")
                        .font(.caption)
                        .fontWeight(.medium)
                        .frame(width: 70, alignment: .leading)
                    
                    ForEach([("🌅", "B"), ("☀️", "L"), ("🌙", "D")], id: \.1) { emoji, label in
                        Text("\(emoji)")
                            .font(.caption)
                            .frame(maxWidth: .infinity)
                    }
                }
                .foregroundColor(.secondary)
                
                Divider()
                
                // Day rows
                ForEach($daySelections) { $day in
                    DayMealRow(selection: $day)
                }
            }
            
            // Legend
            HStack(spacing: 16) {
                LegendItem(color: .accentColor, label: "Cook")
                LegendItem(color: .orange, label: "Eating Out")
                LegendItem(color: Color(.systemGray4), label: "Skip")
            }
            .font(.caption)
        }
        .padding()
        .background(Color(.systemGray6))
        .cornerRadius(12)
    }
    
    // MARK: - Review Meals
    private var reviewMealsView: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Review Your Meal Plan")
                    .font(.title2)
                    .fontWeight(.bold)
                
                Text("Tap on any meal to change the recipe")
                    .foregroundColor(.secondary)
            }
            
            if isGenerating {
                ProgressView("Generating meals...")
                    .frame(maxWidth: .infinity, maxHeight: 200)
            } else {
                let groupedMeals = groupMealsByDate(generatedMeals)
                
                ForEach(groupedMeals.keys.sorted(), id: \.self) { date in
                    DayMealsCard(
                        date: date,
                        meals: groupedMeals[date] ?? [],
                        onRegenerateMeal: regenerateMeal
                    )
                }
            }
        }
    }
    
    // MARK: - Summary
    private var summaryView: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Plan Summary")
                    .font(.title2)
                    .fontWeight(.bold)
                
                Text("Review your meal plan before confirming")
                    .foregroundColor(.secondary)
            }
            
            let summary = MealPlanGeneratorService.calculateSummary(meals: generatedMeals)
            
            // Get names already in shopping list
            let existingShoppingNames = Set(existingShoppingItems.map { $0.ingredientName.lowercased() })
            
            // Filter missing ingredients to exclude:
            // 1. Items marked as available by user
            // 2. Items already in shopping list
            let actuallyMissing = summary.missingIngredients.filter { ingredient in
                let nameLower = ingredient.name.lowercased()
                return !markedAsAvailable.contains(nameLower) && !existingShoppingNames.contains(nameLower)
            }
            let excludedCount = summary.missingIngredients.count - actuallyMissing.count
            let totalAvailable = summary.availableIngredientsCount + excludedCount
            let totalIngredients = totalAvailable + actuallyMissing.count
            let adjustedCoverage = totalIngredients > 0 ? Double(totalAvailable) / Double(totalIngredients) * 100 : 0
            
            // Stats cards
            HStack(spacing: 12) {
                StatCard(title: "To Cook", value: "\(summary.mealsToCoook)", icon: "flame")
                if summary.eatingOutMeals > 0 {
                    StatCard(title: "Eating Out", value: "\(summary.eatingOutMeals)", icon: "fork.knife.circle")
                }
                StatCard(title: "Recipes", value: "\(summary.uniqueRecipes)", icon: "book")
            }

            // Weekly calorie summary
            if let totalCal = summary.totalCalories {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "flame.fill")
                            .foregroundColor(Color.mpCalorie)
                        Text("Weekly Nutrition")
                            .font(.headline)
                    }

                    HStack(spacing: 16) {
                        VStack(spacing: 4) {
                            Text("\(Int(totalCal))")
                                .font(.title2)
                                .fontWeight(.bold)
                                .foregroundColor(Color.mpCalorie)
                            Text("Total cal")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)

                        if let avgCal = summary.averageDailyCalories {
                            Divider().frame(height: 40)
                            VStack(spacing: 4) {
                                Text("\(Int(avgCal))")
                                    .font(.title2)
                                    .fontWeight(.bold)
                                    .foregroundColor(Color.mpCalorie)
                                Text("Avg/day")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }

                    // Per-day breakdown
                    if !summary.dailyCalories.isEmpty {
                        Divider()

                        VStack(spacing: 6) {
                            ForEach(summary.dailyCalories.keys.sorted(), id: \.self) { date in
                                if let dayCal = summary.dailyCalories[date] {
                                    HStack {
                                        Text(dayLabel(for: date))
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .frame(width: 80, alignment: .leading)

                                        ProgressView(value: min(dayCal / 2500, 1.0))
                                            .tint(Color.mpCalorie)

                                        Text("\(Int(dayCal)) cal")
                                            .font(.caption)
                                            .fontWeight(.medium)
                                            .foregroundColor(Color.mpCalorie)
                                            .frame(width: 70, alignment: .trailing)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding()
                .background(Color(.systemGray6))
                .cornerRadius(12)
            }
            
            // Inventory coverage (adjusted for marked items)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text("Inventory Coverage")
                        .font(.headline)
                    Spacer()
                    Text("\(Int(adjustedCoverage))%")
                        .font(.headline)
                        .foregroundColor(adjustedCoverage > 50 ? .green : .orange)
                }
                
                ProgressView(value: adjustedCoverage / 100)
                    .tint(adjustedCoverage > 50 ? .green : .orange)
                
                Text("\(totalAvailable) ingredients available, \(actuallyMissing.count) to buy")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding()
            .background(Color(.systemGray6))
            .cornerRadius(12)
            
            // Available ingredients from inventory
            if !summary.availableIngredients.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "refrigerator.fill")
                            .foregroundColor(.green)
                        Text("Available from Inventory (\(summary.availableIngredients.count))")
                            .font(.headline)
                    }
                    
                    FlowLayout(spacing: 8) {
                        ForEach(summary.availableIngredients.sorted(by: { $0.name < $1.name })) { ingredient in
                            Text(ingredient.name)
                                .font(.caption)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.green.opacity(0.15))
                                .foregroundColor(.green)
                                .cornerRadius(8)
                        }
                    }
                }
                .padding()
                .background(Color(.systemGray6))
                .cornerRadius(12)
            }
            
            // Missing ingredients (tappable to mark as available)
            if !actuallyMissing.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "cart.badge.plus")
                            .foregroundColor(.orange)
                        Text("Shopping Needed")
                            .font(.headline)
                        Spacer()
                        Text("Tap to mark as owned")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    FlowLayout(spacing: 8) {
                        ForEach(actuallyMissing) { ingredient in
                            Button {
                                markedAsAvailable.insert(ingredient.name.lowercased())
                            } label: {
                                Text(ingredient.name)
                                    .font(.caption)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color.orange.opacity(0.2))
                                    .foregroundColor(.orange)
                                    .cornerRadius(8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    
                    if !markedAsAvailable.isEmpty {
                        Button {
                            markedAsAvailable.removeAll()
                        } label: {
                            Label("Reset all marked items", systemImage: "arrow.counterclockwise")
                                .font(.caption)
                        }
                    }
                }
                .padding()
                .background(Color(.systemGray6))
                .cornerRadius(12)
            }
            
            // Show marked as available items
            if !markedAsAvailable.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text("Already Have (\(markedAsAvailable.count))")
                            .font(.headline)
                    }
                    
                    FlowLayout(spacing: 8) {
                        ForEach(Array(markedAsAvailable).sorted(), id: \.self) { name in
                            Button {
                                markedAsAvailable.remove(name)
                            } label: {
                                HStack(spacing: 4) {
                                    Text(name.capitalized)
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption2)
                                }
                                .font(.caption)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.green.opacity(0.2))
                                .foregroundColor(.green)
                                .cornerRadius(8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding()
                .background(Color(.systemGray6))
                .cornerRadius(12)
            }
            
            // Cuisine breakdown
            if !summary.cuisineCoverage.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "globe")
                            .foregroundColor(.blue)
                        Text("Cuisine Variety")
                            .font(.headline)
                    }
                    
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(summary.cuisineCoverage.keys), id: \.self) { cuisine in
                                HStack {
                                    Text(cuisine.emoji)
                                    Text(cuisine.rawValue)
                                    Text("(\(summary.cuisineCoverage[cuisine] ?? 0))")
                                        .foregroundColor(.secondary)
                                }
                                .font(.caption)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.blue.opacity(0.1))
                                .cornerRadius(8)
                            }
                        }
                    }
                }
                .padding()
                .background(Color(.systemGray6))
                .cornerRadius(12)
            }
        }
    }
    
    // MARK: - Inventory Summary Card
    private var inventorySummaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "refrigerator")
                    .foregroundColor(.blue)
                Text("Your Inventory")
                    .font(.headline)
                Spacer()
                Text("\(inventoryItems.count) items")
                    .foregroundColor(.secondary)
            }
            
            if inventoryItems.isEmpty {
                Text("Add ingredients to your inventory for better meal suggestions")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(inventoryItems.prefix(8)) { item in
                            Text(item.name)
                                .font(.caption)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.green.opacity(0.2))
                                .foregroundColor(.green)
                                .cornerRadius(8)
                        }
                        if inventoryItems.count > 8 {
                            Text("+\(inventoryItems.count - 8) more")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .padding()
        .background(Color(.systemGray6))
        .cornerRadius(12)
    }
    
    // MARK: - Bottom Buttons
    private var bottomButtons: some View {
        HStack(spacing: 16) {
            if currentStep != .scope {
                Button {
                    withAnimation {
                        currentStep = currentStep.previous
                    }
                } label: {
                    HStack {
                        Image(systemName: "chevron.left")
                        Text("Back")
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color(.systemGray5))
                    .foregroundColor(.primary)
                    .cornerRadius(12)
                }
            }
            
            Button {
                handleNextStep()
            } label: {
                HStack {
                    if isGenerating {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Text(currentStep == .summary ? "Create Plan" : "Continue")
                        if currentStep != .summary {
                            Image(systemName: "chevron.right")
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(isGenerating ? Color.gray : Color.accentColor)
                .foregroundColor(.white)
                .cornerRadius(12)
            }
            .disabled(isGenerating)
        }
        .padding()
        .background(Color(.systemBackground))
    }
    
    // MARK: - Helpers
    private func dayLabel(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE, MMM d"
        return formatter.string(from: date)
    }

    private var formattedWeekRange: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        let endDate = Calendar.current.date(byAdding: .day, value: 6, to: weekStartDate) ?? weekStartDate
        return "\(formatter.string(from: weekStartDate)) - \(formatter.string(from: endDate))"
    }
    
    private var isSingleDayScope: Bool {
        if case .singleDay = selectedScope { return true }
        return false
    }
    
    private var isSingleMealScope: Bool {
        if case .singleMeal = selectedScope { return true }
        return false
    }
    
    private func updateScope(with date: Date) {
        if isSingleDayScope {
            selectedScope = .singleDay(date)
        } else if isSingleMealScope {
            selectedScope = .singleMeal(date, selectedMealType)
        }
    }
    
    private func handleNextStep() {
        switch currentStep {
        case .scope:
            generateMeals()
        case .review:
            withAnimation {
                currentStep = .summary
            }
        case .summary:
            saveMealPlan()
        }
    }
    
    private func generateMeals() {
        isGenerating = true
        
        Task {
            // Give UI a moment to show spinner
            try? await Task.sleep(nanoseconds: 500 * 1_000_000)
            
            var allMeals: [GeneratedMeal] = []
            // Create a mutable copy of recipes to supplement if needed
            var availableRecipes = recipes
            let seeder = ExternalRecipeSeeder()
            
            if selectedScope == .fullWeek {
                // For full week, respect day selections
                for daySelection in daySelections {
                    let dayStart = Calendar.current.startOfDay(for: daySelection.date)
                    var dayUsedTitles: Set<String> = []
                    
                    // Helper to generate and check for uniqueness
                    func generateUniqueMeal(scope: MealPlanScope) async -> [GeneratedMeal] {
                        var attempts = 0
                        while attempts < 2 {
                            // Generate with current pool
                            let meals = MealPlanGeneratorService.generateMealPlan(
                                scope: scope,
                                inventory: inventoryItems,
                                preferences: userPreferences,
                                weekStart: weekStartDate,
                                excludeTitles: dayUsedTitles, // Crucial: Exclude what we already used TODAY
                                favoriteRecipes: favoriteRecipes,
                                recipes: availableRecipes
                            )
                            
                            guard let meal = meals.first else { return [] }
                            
                            // STRICT CHECK: If we still got a duplicate title for this day, force download
                            if dayUsedTitles.contains(meal.recipe.title) {
                                #if DEBUG
                                print("Duplicate detected: \(meal.recipe.title). Fetching fresh recipes...")
                                #endif
                                // Fetch more recipes!
                                // Pick a random cuisine to diversify
                                let cuisines: [CuisineType] = [.italian, .mexican, .american, .indian, .thai, .chinese]
                                let randomCuisine = cuisines.randomElement() ?? .american
                                
                                let newRecipes = await seeder.fetchRecipesForCuisine(randomCuisine, limit: 10, excluding: Set(availableRecipes.map { $0.id }))
                                
                                if !newRecipes.isEmpty {
                                    // Save to context and array
                                    await MainActor.run {
                                        for recipe in newRecipes {
                                            if !availableRecipes.contains(where: { $0.id == recipe.id }) {
                                                modelContext.insert(recipe)
                                                availableRecipes.append(recipe)
                                            }
                                        }
                                        try? modelContext.save()
                                    }
                                    attempts += 1
                                    continue // Retry generation
                                } else {
                                    return meals // Failed to download, accept fate
                                }
                            }
                            
                            // Success
                            dayUsedTitles.insert(meal.recipe.title)
                            return meals
                        }
                        return []
                    }
                    
                    // Breakfast
                    if daySelection.breakfastEnabled {
                        if daySelection.breakfastEatingOut {
                            allMeals.append(createEatingOutMeal(date: dayStart, mealType: .breakfast))
                        } else {
                            let results = await generateUniqueMeal(scope: .singleMeal(dayStart, .breakfast))
                            allMeals.append(contentsOf: results)
                        }
                    }
                    
                    // Lunch
                    if daySelection.lunchEnabled {
                        if daySelection.lunchEatingOut {
                            allMeals.append(createEatingOutMeal(date: dayStart, mealType: .lunch))
                        } else {
                            let results = await generateUniqueMeal(scope: .singleMeal(dayStart, .lunch))
                            allMeals.append(contentsOf: results)
                        }
                    }
                    
                    // Dinner
                    if daySelection.dinnerEnabled {
                        if daySelection.dinnerEatingOut {
                            allMeals.append(createEatingOutMeal(date: dayStart, mealType: .dinner))
                        } else {
                            let results = await generateUniqueMeal(scope: .singleMeal(dayStart, .dinner))
                            allMeals.append(contentsOf: results)
                        }
                    }
                }
                
                await MainActor.run {
                    generatedMeals = allMeals
                    isGenerating = false
                    withAnimation { currentStep = .review }
                }
                
            } else {
                // For single day or single meal, use standard generation
                // We could add the same retry logic here but usually single day is easier to satisfy
                let meals = MealPlanGeneratorService.generateMealPlan(
                    scope: selectedScope,
                    inventory: inventoryItems,
                    preferences: userPreferences,
                    weekStart: weekStartDate,
                    favoriteRecipes: favoriteRecipes,
                    recipes: recipes
                )
                
                await MainActor.run {
                    generatedMeals = meals
                    isGenerating = false
                    withAnimation { currentStep = .review }
                }
            }
        }
    }
    
    private func createEatingOutMeal(date: Date, mealType: MealType) -> GeneratedMeal {
        GeneratedMeal(
            date: date,
            mealType: mealType,
            recipe: GeneratedRecipe(
                title: "Eating Out 🍽️",
                description: "Enjoying a meal at a restaurant",
                cuisineType: nil,
                dietaryInfo: [],
                prepTimeMinutes: 0,
                cookTimeMinutes: 0,
                servings: 1,
                ingredients: [],
                instructions: ["Enjoy your meal at a restaurant!"],
                imageURL: nil,
                isEatingOut: true
            ),
            servings: 1
        )
    }
    
    private func regenerateMeal(_ meal: GeneratedMeal) {
        guard let index = generatedMeals.firstIndex(where: { $0.id == meal.id }) else { return }
        
        // Collect all current recipe titles to exclude (including the current one to ensure a different recipe)
        let excludeTitles = Set(generatedMeals.map { $0.recipe.title })
        
        let newMeals = MealPlanGeneratorService.generateMealPlan(
            scope: .singleMeal(meal.date, meal.mealType),
            inventory: inventoryItems,
            preferences: userPreferences,
            weekStart: weekStartDate,
            excludeTitles: excludeTitles,
            favoriteRecipes: favoriteRecipes,
            recipes: recipes
        )
        
        if let newMeal = newMeals.first {
            generatedMeals[index] = newMeal
        }
    }
    
    private func groupMealsByDate(_ meals: [GeneratedMeal]) -> [Date: [GeneratedMeal]] {
        Dictionary(grouping: meals) { meal in
            Calendar.current.startOfDay(for: meal.date)
        }
    }
    
    private func saveMealPlan() {
        do {
            _ = try MealPlanGeneratorService.saveMealPlan(
                meals: generatedMeals,
                weekStart: weekStartDate,
                context: modelContext
            )
            appState.currentWeekStart = weekStartDate

            // Analytics
            AnalyticsService.track(.weeklyMealPlanGenerated)
            if !UserDefaults.standard.bool(forKey: "hasGeneratedMealPlan") {
                AnalyticsService.track(.firstMealPlanGenerated)
                UserDefaults.standard.set(true, forKey: "hasGeneratedMealPlan")
            }

            // Add missing ingredients to shopping list (excluding marked as available)
            addMissingIngredientsToShoppingList()

            dismiss()
        } catch {
            errorMessage = "Failed to save meal plan: \(error.localizedDescription)"
            showError = true
        }
    }
    
    private func addMissingIngredientsToShoppingList() {
        let summary = MealPlanGeneratorService.calculateSummary(meals: generatedMeals)
        
        // Filter out ingredients marked as already available
        let ingredientsToAdd = summary.missingIngredients.filter { 
            !markedAsAvailable.contains($0.name.lowercased()) 
        }
        
        // Fetch existing shopping items
        let descriptor = FetchDescriptor<ShoppingListItem>()
        let existingItems = (try? modelContext.fetch(descriptor)) ?? []
        let existingNames = Set(existingItems.map { $0.ingredientName.lowercased() })
        
        for ingredient in ingredientsToAdd {
            // Check if item already exists
            if !existingNames.contains(ingredient.name.lowercased()) {
                // Add new shopping item
                let shoppingItem = ShoppingListItem(
                    ingredientName: ingredient.name,
                    amount: ingredient.amount,
                    unit: ingredient.unit,
                    aisle: ingredient.category.aisleName
                )
                modelContext.insert(shoppingItem)
            }
        }
        
        try? modelContext.save()
    }
}

// MARK: - Generator Step
enum GeneratorStep: Int, CaseIterable {
    case scope = 0
    case review = 1
    case summary = 2
    
    var title: String {
        switch self {
        case .scope: return "Choose Scope"
        case .review: return "Review Meals"
        case .summary: return "Summary"
        }
    }
    
    var previous: GeneratorStep {
        GeneratorStep(rawValue: max(0, rawValue - 1)) ?? .scope
    }
}

// MARK: - Step Progress View
struct StepProgressView: View {
    let currentStep: GeneratorStep
    
    var body: some View {
        HStack(spacing: 8) {
            ForEach(GeneratorStep.allCases, id: \.rawValue) { step in
                HStack(spacing: 4) {
                    Circle()
                        .fill(step.rawValue <= currentStep.rawValue ? Color.accentColor : Color(.systemGray4))
                        .frame(width: 24, height: 24)
                        .overlay {
                            if step.rawValue < currentStep.rawValue {
                                Image(systemName: "checkmark")
                                    .font(.caption2.bold())
                                    .foregroundColor(.white)
                            } else {
                                Text("\(step.rawValue + 1)")
                                    .font(.caption2.bold())
                                    .foregroundColor(step.rawValue <= currentStep.rawValue ? .white : .secondary)
                            }
                        }
                    
                    if step != .summary {
                        Rectangle()
                            .fill(step.rawValue < currentStep.rawValue ? Color.accentColor : Color(.systemGray4))
                            .frame(height: 2)
                    }
                }
            }
        }
    }
}

// MARK: - Scope Option Card
struct ScopeOptionCard: View {
    let icon: String
    let title: String
    let subtitle: String
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundColor(isSelected ? .white : .accentColor)
                    .frame(width: 44, height: 44)
                    .background(isSelected ? Color.accentColor : Color.accentColor.opacity(0.1))
                    .cornerRadius(10)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                        .foregroundColor(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(isSelected ? .accentColor : .secondary)
                    .font(.title2)
            }
            .padding()
            .background(isSelected ? Color.accentColor.opacity(0.1) : Color(.systemGray6))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Meal Type Button
struct MealTypeButton: View {
    let mealType: MealType
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Text(mealType.emoji)
                    .font(.title)
                Text(mealType.rawValue)
                    .font(.caption)
            }
            .frame(maxWidth: .infinity)
            .padding()
            .background(isSelected ? Color.accentColor.opacity(0.2) : Color(.systemGray5))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Day Meals Card
struct DayMealsCard: View {
    let date: Date
    let meals: [GeneratedMeal]
    let onRegenerateMeal: (GeneratedMeal) -> Void
    
    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMM d"
        return formatter.string(from: date)
    }
    
    private var isToday: Bool {
        Calendar.current.isDateInToday(date)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(formattedDate)
                    .font(.headline)
                if isToday {
                    Text("Today")
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .cornerRadius(4)
                }
            }
            
            ForEach(meals.sorted { $0.mealType.sortOrder < $1.mealType.sortOrder }) { meal in
                MealReviewCard(meal: meal, onRegenerate: onRegenerateMeal)
            }
        }
        .padding()
        .background(Color(.systemGray6))
        .cornerRadius(12)
    }
}

// MARK: - Meal Review Card
struct MealReviewCard: View {
    let meal: GeneratedMeal
    let onRegenerate: (GeneratedMeal) -> Void
    @State private var isExpanded = false
    @State private var showImageViewer = false
    
    var body: some View {
        if meal.recipe.isEatingOut {
            eatingOutCard
        } else {
            regularMealCard
        }
    }
    
    private var eatingOutCard: some View {
        HStack {
            Text(meal.mealType.emoji)
                .font(.title3)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(meal.mealType.rawValue)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text("Eating Out")
                    .font(.subheadline)
                    .fontWeight(.medium)
            }
            
            Spacer()
            
            Image(systemName: "fork.knife.circle.fill")
                .font(.title2)
                .foregroundColor(.orange)
        }
        .padding()
        .background(Color.orange.opacity(0.1))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.orange.opacity(0.3), lineWidth: 1)
        )
    }
    
    private var regularMealCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    // Recipe thumbnail (tappable to enlarge)
                    if let imageURL = meal.recipe.imageURL {
                        CachedAsyncImage(url: imageURL) {
                            recipePlaceholder
                        }
                        .frame(width: 60, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .onTapGesture {
                            showImageViewer = true
                        }
                    } else {
                        recipePlaceholder
                    }
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text(meal.mealType.rawValue)
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text(meal.recipe.title)
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .foregroundColor(.primary)
                            .lineLimit(2)
                    }
                    
                    Spacer()
                    
                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                            .font(.caption2)
                        Text(meal.recipe.totalTimeFormatted)
                            .font(.caption)
                    }
                    .foregroundColor(.secondary)
                    
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .foregroundColor(.secondary)
                }
            }
            .buttonStyle(.plain)
            
            if isExpanded {
                VStack(alignment: .leading, spacing: 12) {
                    Text(meal.recipe.description)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    // Ingredients preview
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ingredients")
                            .font(.caption)
                            .fontWeight(.medium)
                        
                        FlowLayout(spacing: 6) {
                            ForEach(meal.recipe.ingredients) { ingredient in
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(ingredient.isAvailable ? Color.green : Color.orange)
                                        .frame(width: 6, height: 6)
                                    Text(ingredient.name)
                                }
                                .font(.caption2)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(ingredient.isAvailable ? Color.green.opacity(0.1) : Color.orange.opacity(0.1))
                                .cornerRadius(6)
                            }
                        }
                    }
                    
                    // Action buttons
                    HStack {
                        Button {
                            onRegenerate(meal)
                        } label: {
                            Label("Different Recipe", systemImage: "arrow.triangle.2.circlepath")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.top, 8)
            }
        }
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(10)
        .fullScreenCover(isPresented: $showImageViewer) {
            if let imageURL = meal.recipe.imageURL {
                RecipeImageViewer(imageURL: imageURL, recipeTitle: meal.recipe.title)
            }
        }
    }
    
    private var recipePlaceholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.gray.opacity(0.2))
            Image(systemName: "fork.knife")
                .foregroundColor(.gray)
        }
        .frame(width: 60, height: 60)
    }
}

// MARK: - Stat Card
struct StatCard: View {
    let title: String
    let value: String
    let icon: String
    
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(.accentColor)
            Text(value)
                .font(.title)
                .fontWeight(.bold)
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Color(.systemGray6))
        .cornerRadius(12)
    }
}

// MARK: - Flow Layout
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = arrangeSubviews(proposal: proposal, subviews: subviews)
        return result.size
    }
    
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrangeSubviews(proposal: proposal, subviews: subviews)
        for (index, position) in result.positions.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y), proposal: .unspecified)
        }
    }
    
    private func arrangeSubviews(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, positions: [CGPoint]) {
        let maxWidth = proposal.width ?? .infinity
        var positions: [CGPoint] = []
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            
            if currentX + size.width > maxWidth && currentX > 0 {
                currentX = 0
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            
            positions.append(CGPoint(x: currentX, y: currentY))
            currentX += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            totalHeight = max(totalHeight, currentY + size.height)
        }
        
        return (CGSize(width: maxWidth, height: totalHeight), positions)
    }
}

// MARK: - Meal Type Extension
extension MealType {
    var sortOrder: Int {
        switch self {
        case .breakfast: return 0
        case .lunch: return 1
        case .dinner: return 2
        case .snack: return 3
        }
    }
}

// MARK: - Day Meal Row
struct DayMealRow: View {
    @Binding var selection: DayMealSelection
    
    private var dayName: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE"
        return formatter.string(from: selection.date)
    }
    
    private var dateNumber: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "d"
        return formatter.string(from: selection.date)
    }
    
    var body: some View {
        HStack(spacing: 0) {
            // Day label
            VStack(alignment: .leading, spacing: 2) {
                Text(dayName)
                    .font(.caption)
                    .fontWeight(.medium)
                Text(dateNumber)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .frame(width: 70, alignment: .leading)
            
            // Meal toggles
            MealToggleButton(
                isEnabled: selection.breakfastEnabled,
                isEatingOut: selection.breakfastEatingOut,
                emoji: "🌅"
            ) {
                toggleMeal(\.breakfastEnabled, eatingOut: \.breakfastEatingOut)
            } onLongPress: {
                toggleEatingOut(\.breakfastEatingOut, enabled: \.breakfastEnabled)
            }
            .frame(maxWidth: .infinity)
            
            MealToggleButton(
                isEnabled: selection.lunchEnabled,
                isEatingOut: selection.lunchEatingOut,
                emoji: "☀️"
            ) {
                toggleMeal(\.lunchEnabled, eatingOut: \.lunchEatingOut)
            } onLongPress: {
                toggleEatingOut(\.lunchEatingOut, enabled: \.lunchEnabled)
            }
            .frame(maxWidth: .infinity)
            
            MealToggleButton(
                isEnabled: selection.dinnerEnabled,
                isEatingOut: selection.dinnerEatingOut,
                emoji: "🌙"
            ) {
                toggleMeal(\.dinnerEnabled, eatingOut: \.dinnerEatingOut)
            } onLongPress: {
                toggleEatingOut(\.dinnerEatingOut, enabled: \.dinnerEnabled)
            }
            .frame(maxWidth: .infinity)
        }
    }
    
    private func toggleMeal(_ enabledPath: WritableKeyPath<DayMealSelection, Bool>, eatingOut: WritableKeyPath<DayMealSelection, Bool>) {
        if selection[keyPath: enabledPath] {
            // Currently enabled - disable
            selection[keyPath: enabledPath] = false
            selection[keyPath: eatingOut] = false
        } else {
            // Currently disabled - enable
            selection[keyPath: enabledPath] = true
        }
    }
    
    private func toggleEatingOut(_ eatingOutPath: WritableKeyPath<DayMealSelection, Bool>, enabled: WritableKeyPath<DayMealSelection, Bool>) {
        if !selection[keyPath: enabled] {
            // If disabled, enable as eating out
            selection[keyPath: enabled] = true
            selection[keyPath: eatingOutPath] = true
        } else {
            // Toggle eating out
            selection[keyPath: eatingOutPath].toggle()
        }
    }
}

// MARK: - Meal Toggle Button
struct MealToggleButton: View {
    let isEnabled: Bool
    let isEatingOut: Bool
    let emoji: String
    let onTap: () -> Void
    let onLongPress: () -> Void
    
    var body: some View {
        Button {
            onTap()
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(backgroundColor)
                    .frame(width: 44, height: 36)
                
                if isEnabled {
                    if isEatingOut {
                        Image(systemName: "fork.knife")
                            .font(.caption)
                            .foregroundColor(.white)
                    } else {
                        Image(systemName: "checkmark")
                            .font(.caption)
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                    }
                } else {
                    Image(systemName: "minus")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5)
                .onEnded { _ in
                    onLongPress()
                }
        )
    }
    
    private var backgroundColor: Color {
        if !isEnabled {
            return Color(.systemGray4)
        } else if isEatingOut {
            return .orange
        } else {
            return .accentColor
        }
    }
}

// MARK: - Legend Item
struct LegendItem: View {
    let color: Color
    let label: String
    
    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .foregroundColor(.secondary)
        }
    }
}

// MARK: - Preview
#Preview {
    MealPlanGeneratorView()
        .modelContainer(for: [InventoryItem.self, UserPreferences.self, MealPlan.self, Recipe.self], inMemory: true)
}

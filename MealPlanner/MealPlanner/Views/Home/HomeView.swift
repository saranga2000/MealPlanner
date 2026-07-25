import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject var appState: AppState
    @Query private var mealPlans: [MealPlan]
    @Query private var inventory: [InventoryItem]
    @Query private var preferences: [UserPreferences]
    @Query private var recipes: [Recipe]
    
    @State private var expandedDate: Date? = Date()
    @State private var showMealPlanGenerator = false
    @State private var showQuickAddSheet = false
    @State private var showClearMealPlanSheet = false
    @State private var selectedDateForQuickAdd: Date?
    @State private var selectedMealTypeForQuickAdd: MealType = .dinner
    @State private var isGenerating = false
    
    private var currentMealPlan: MealPlan? {
        mealPlans.first { plan in
            Calendar.current.isDate(plan.weekStartDate, equalTo: appState.currentWeekStart, toGranularity: .weekOfYear)
        }
    }
    
    private var daysInWeek: [Date] {
        (0..<7).compactMap {
            Calendar.current.date(byAdding: .day, value: $0, to: appState.currentWeekStart)
        }
    }
    
    private var hasMealsThisWeek: Bool {
        currentMealPlan?.meals.isEmpty == false
    }

    private var favoriteRecipes: [Recipe] {
        let favoriteIds = preferences.first?.favoriteRecipeIds ?? []
        return recipes.filter { favoriteIds.contains($0.id) || $0.isFavorite }
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                VStack(spacing: 0) {
                    // Week selector
                    WeekSelectorView(
                        currentWeekStart: appState.currentWeekStart,
                        onPrevious: { appState.previousWeek() },
                        onNext: { appState.nextWeek() },
                        onToday: { appState.goToCurrentWeek() }
                    )
                    
                    // Week days header
                    weekDaysHeader
                    
                    // Days list or empty state
                    if hasMealsThisWeek {
                        ScrollView {
                            LazyVStack(spacing: 12) {
                                ForEach(daysInWeek, id: \.self) { date in
                                    DayRowView(
                                        date: date,
                                        meals: mealsForDate(date),
                                        isExpanded: expandedDate?.isSameDay(as: date) ?? false,
                                        onTap: {
                                            withAnimation(.spring(response: 0.3)) {
                                                if expandedDate?.isSameDay(as: date) ?? false {
                                                    expandedDate = nil
                                                } else {
                                                    expandedDate = date
                                                }
                                            }
                                        },
                                        onMealComplete: { meal in
                                            markMealComplete(meal)
                                        },
                                        onAddMeal: { mealType in
                                            selectedDateForQuickAdd = date
                                            selectedMealTypeForQuickAdd = mealType
                                            showQuickAddSheet = true
                                        }
                                    )
                                }
                            }
                            .padding()
                        }
                    } else {
                        emptyStateView
                    }
                }
                
                // Floating Action Button
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        createMealPlanButton
                            .padding(.trailing, 20)
                            .padding(.bottom, 20)
                    }
                }
            }
            .navigationTitle("Meal Plan")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            showMealPlanGenerator = true
                        } label: {
                            Label("Create Weekly Plan", systemImage: "calendar.badge.plus")
                        }
                        
                        if hasMealsThisWeek {
                            Button(role: .destructive) {
                                showClearMealPlanSheet = true
                            } label: {
                                Label("Clear Meals...", systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .fullScreenCover(isPresented: $showMealPlanGenerator) {
                MealPlanGeneratorView()
            }
            .sheet(isPresented: $showQuickAddSheet) {
                if let date = selectedDateForQuickAdd {
                    QuickAddMealSheet(
                        date: date,
                        mealType: selectedMealTypeForQuickAdd,
                        inventory: inventory,
                        preferences: preferences.first,
                        existingMealsOnDay: mealsForDate(date),
                        favoriteRecipes: favoriteRecipes
                    )
                }
            }
            .sheet(isPresented: $showClearMealPlanSheet) {
                ClearMealPlanSheet(
                    mealPlan: currentMealPlan,
                    allMealPlans: mealPlans,
                    daysInWeek: daysInWeek
                )
            }
            .overlay {
                if isGenerating {
                    ProgressOverlay(message: appState.currentTask ?? "Generating...")
                }
            }
        }
        .onAppear {
            // Auto-expand today
            if let today = daysInWeek.first(where: { $0.isToday }) {
                expandedDate = today
            }
        }
    }
    
    // MARK: - Empty State
    private var emptyStateView: some View {
        VStack(spacing: 24) {
            Spacer()
            
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 80))
                .foregroundColor(.secondary.opacity(0.5))
            
            VStack(spacing: 8) {
                Text("No Meals Planned")
                    .font(.title2)
                    .fontWeight(.semibold)
                
                Text("Create a meal plan based on your inventory\nand preferences")
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            
            Button {
                showMealPlanGenerator = true
            } label: {
                HStack {
                    Image(systemName: "sparkles")
                    Text("Create Weekly Meal Plan")
                }
                .font(.headline)
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .background(Color.accentColor)
                .foregroundColor(.white)
                .cornerRadius(12)
            }
            
            // Quick stats
            HStack(spacing: 24) {
                VStack {
                    Text("\(inventory.count)")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(.green)
                    Text("Ingredients")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                Divider()
                    .frame(height: 40)
                
                VStack {
                    Text("\(preferences.first?.cuisinePreferences.count ?? 0)")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(.blue)
                    Text("Cuisines")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                Divider()
                    .frame(height: 40)
                
                VStack {
                    Text("\(preferences.first?.defaultServings ?? 2)")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(.orange)
                    Text("Servings")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding()
            .background(Color(.systemGray6))
            .cornerRadius(12)
            .padding(.horizontal, 40)
            
            Spacer()
        }
        .padding()
    }
    
    // MARK: - Create Meal Plan Button
    private var createMealPlanButton: some View {
        Button {
            showMealPlanGenerator = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                Text("Create Meal Plan")
                    .fontWeight(.semibold)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(Color.accentColor)
            .foregroundColor(.white)
            .cornerRadius(28)
            .shadow(color: .accentColor.opacity(0.4), radius: 8, y: 4)
        }
    }
    
    // MARK: - Week Days Header
    
    private var weekDaysHeader: some View {
        HStack(spacing: 0) {
            ForEach(daysInWeek, id: \.self) { date in
                VStack(spacing: 4) {
                    Text(date.shortDayOfWeek)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Text(date.dayNumber)
                        .font(.headline)
                        .fontWeight(date.isToday ? .bold : .regular)
                        .foregroundColor(date.isToday ? .white : .primary)
                        .frame(width: 32, height: 32)
                        .background(date.isToday ? Color.accentColor : Color.clear)
                        .clipShape(Circle())
                }
                .frame(maxWidth: .infinity)
                .onTapGesture {
                    withAnimation(.spring(response: 0.3)) {
                        expandedDate = date
                    }
                }
            }
        }
        .padding(.vertical, 12)
        .background(Color.cardBackground)
    }
    
    // MARK: - Helpers
    
    private func mealsForDate(_ date: Date) -> [PlannedMeal] {
        currentMealPlan?.meals(for: date) ?? []
    }
    
    private func markMealComplete(_ meal: PlannedMeal) {
        meal.isCompleted.toggle()
        try? modelContext.save()
    }
}

// MARK: - Quick Add Meal Sheet
struct QuickAddMealSheet: View {
    let date: Date
    let mealType: MealType
    let inventory: [InventoryItem]
    let preferences: UserPreferences?
    let existingMealsOnDay: [PlannedMeal]  // Pass existing meals to exclude their recipes
    let favoriteRecipes: [Recipe]
    
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var mealPlans: [MealPlan]
    
    @State private var generatedMeals: [GeneratedMeal] = []
    @State private var selectedMeal: GeneratedMeal?
    @State private var isGenerating = true
    @State private var generationError: String?
    
    private var weekStart: Date {
        date.startOfWeek
    }
    
    // Get recipe titles from existing meals on this day to exclude
    private var existingRecipeTitlesOnDay: Set<String> {
        Set(existingMealsOnDay.compactMap { $0.recipe?.title })
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                // Header
                VStack(spacing: 4) {
                    Text(mealType.emoji)
                        .font(.largeTitle)
                    Text("Add \(mealType.rawValue)")
                        .font(.title2)
                        .fontWeight(.bold)
                    Text(date.formatted(date: .abbreviated, time: .omitted))
                        .foregroundColor(.secondary)
                }
                .padding(.top)
                
                if isGenerating {
                    Spacer()
                    ProgressView("Finding recipes...")
                    Spacer()
                } else if let error = generationError {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle)
                            .foregroundColor(.orange)
                        Text(error)
                            .multilineTextAlignment(.center)
                            .foregroundColor(.secondary)
                        Button("Try Again") {
                            regenerateOptions()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding()
                    Spacer()
                } else {
                    // Recipe options
                    ScrollView {
                        VStack(spacing: 12) {
                            Text("Choose a recipe")
                                .font(.headline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            
                            ForEach(generatedMeals) { meal in
                                QuickRecipeCard(
                                    recipe: meal.recipe,
                                    isSelected: selectedMeal?.id == meal.id
                                ) {
                                    selectedMeal = meal
                                }
                            }
                            
                            Button {
                                regenerateOptions()
                            } label: {
                                Label("More Options", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .padding(.top, 8)
                        }
                        .padding()
                    }
                    
                    // Add button
                    Button {
                        addMeal()
                    } label: {
                        Text("Add to Plan")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(selectedMeal != nil ? Color.accentColor : Color.gray)
                            .foregroundColor(.white)
                            .cornerRadius(12)
                    }
                    .disabled(selectedMeal == nil)
                    .padding()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.large])
        .onAppear {
            generateOptions()
        }
    }
    
    private func generateOptions() {
        isGenerating = true
        generationError = nil
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            // Start with existing recipe titles on this day to exclude
            var excludeTitles = existingRecipeTitlesOnDay
            
            // Generate 3 unique options
            var options: [GeneratedMeal] = []
            var attempts = 0
            let maxAttempts = 10  // Prevent infinite loop
            
            while options.count < 3 && attempts < maxAttempts {
                attempts += 1
                let meals = MealPlanGeneratorService.generateMealPlan(
                    scope: .singleMeal(date, mealType),
                    inventory: inventory,
                    preferences: preferences ?? UserPreferences(),
                        weekStart: weekStart,
                        excludeTitles: excludeTitles,
                        favoriteRecipes: favoriteRecipes
                )
                if let meal = meals.first {
                    // Only add if not already in options
                    if !excludeTitles.contains(meal.recipe.title) {
                        options.append(meal)
                        excludeTitles.insert(meal.recipe.title)
                    }
                }
            }
            
            if options.isEmpty {
                generationError = "Could not generate unique recipes. Try different preferences."
            }
            
            generatedMeals = options
            selectedMeal = options.first
            isGenerating = false
        }
    }
    
    private func regenerateOptions() {
        generateOptions()
    }
    
    private func addMeal() {
        guard let meal = selectedMeal else { return }
        
        // Find or create meal plan for this week
        var mealPlan = mealPlans.first { plan in
            Calendar.current.isDate(plan.weekStartDate, equalTo: weekStart, toGranularity: .weekOfYear)
        }
        
        if mealPlan == nil {
            mealPlan = MealPlan(weekStartDate: weekStart)
            modelContext.insert(mealPlan!)
        }
        
        // Create recipe
        let recipe = Recipe(
            title: meal.recipe.title,
            description: meal.recipe.description,
            sourceType: .aiGenerated,
            servings: meal.recipe.servings,
            prepTimeMinutes: meal.recipe.prepTimeMinutes,
            cookTimeMinutes: meal.recipe.cookTimeMinutes,
            instructions: meal.recipe.instructions,
            cuisineType: meal.recipe.cuisineType,
            dietaryInfo: meal.recipe.dietaryInfo
        )
        
        for ing in meal.recipe.ingredients {
            let recipeIngredient = RecipeIngredient(
                name: ing.name,
                amount: ing.amount,
                unit: ing.unit
            )
            recipe.ingredients.append(recipeIngredient)
        }
        
        modelContext.insert(recipe)
        
        // Create planned meal
        let plannedMeal = PlannedMeal(
            date: date,
            mealType: mealType,
            servings: meal.servings,
            recipe: recipe
        )
        
        mealPlan!.meals.append(plannedMeal)
        
        // Add missing ingredients to shopping list
        addMissingIngredientsToShoppingList(from: meal)
        
        try? modelContext.save()
        dismiss()
    }
    
    private func addMissingIngredientsToShoppingList(from meal: GeneratedMeal) {
        // Get existing shopping items
        let shoppingDescriptor = FetchDescriptor<ShoppingListItem>()
        let existingShoppingItems = (try? modelContext.fetch(shoppingDescriptor)) ?? []
        let existingShoppingNames = Set(existingShoppingItems.map { $0.ingredientName.lowercased() })
        
        // Get inventory items
        let inventoryNames = Set(inventory.map { $0.name.lowercased() })
        
        // Add missing ingredients (not in inventory and not already in shopping list)
        for ingredient in meal.recipe.ingredients {
            let nameLower = ingredient.name.lowercased()
            if !ingredient.isAvailable && !inventoryNames.contains(nameLower) && !existingShoppingNames.contains(nameLower) {
                let shoppingItem = ShoppingListItem(
                    ingredientName: ingredient.name,
                    amount: ingredient.amount,
                    unit: ingredient.unit,
                    aisle: ingredient.category.aisleName
                )
                modelContext.insert(shoppingItem)
            }
        }
    }
}

// MARK: - Quick Recipe Card
struct QuickRecipeCard: View {
    let recipe: GeneratedRecipe
    let isSelected: Bool
    let onSelect: () -> Void
    
    @State private var showImageViewer = false
    
    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 12) {
                // Recipe thumbnail (tappable to enlarge)
                if let imageURL = recipe.imageURL {
                    CachedAsyncImage(url: imageURL) {
                        quickRecipePlaceholder
                    }
                    .frame(width: 70, height: 70)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .onTapGesture {
                        showImageViewer = true
                    }
                } else {
                    quickRecipePlaceholder
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(recipe.title)
                            .font(.headline)
                            .foregroundColor(.primary)
                            .lineLimit(2)
                        
                        if let cuisine = recipe.cuisineType {
                            Text("\(cuisine.emoji) \(cuisine.rawValue)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    HStack(spacing: 12) {
                        HStack(spacing: 4) {
                            Image(systemName: "clock")
                            Text(recipe.totalTimeFormatted)
                        }
                        .font(.caption)
                        .foregroundColor(.secondary)
                        
                        // Ingredient availability
                        let availableCount = recipe.ingredients.filter { $0.isAvailable }.count
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                            Text("\(availableCount)/\(recipe.ingredients.count)")
                        }
                        .font(.caption)
                        .foregroundColor(.secondary)
                    }
                }
                
                Spacer()
                
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundColor(isSelected ? .accentColor : .secondary)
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
        .fullScreenCover(isPresented: $showImageViewer) {
            if let imageURL = recipe.imageURL {
                RecipeImageViewer(imageURL: imageURL, recipeTitle: recipe.title)
            }
        }
    }
    
    private var quickRecipePlaceholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.gray.opacity(0.2))
            Image(systemName: "fork.knife")
                .foregroundColor(.gray)
        }
        .frame(width: 70, height: 70)
    }
}

// MARK: - Info Row
struct InfoRow: View {
    let icon: String
    let label: String
    let value: String
    
    var body: some View {
        HStack {
            Image(systemName: icon)
                .foregroundColor(.accentColor)
                .frame(width: 30)
            Text(label)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.medium)
        }
    }
}

// MARK: - Progress Overlay
struct ProgressOverlay: View {
    let message: String
    
    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
            
            VStack(spacing: 16) {
                ProgressView()
                    .scaleEffect(1.5)
                    .tint(.white)
                
                Text(message)
                    .font(.headline)
                    .foregroundColor(.white)
            }
            .padding(32)
            .background(Color.gray.opacity(0.9))
            .cornerRadius(16)
        }
    }
}

// MARK: - Clear Meal Plan Sheet
struct ClearMealPlanSheet: View {
    let mealPlan: MealPlan?
    let allMealPlans: [MealPlan]
    let daysInWeek: [Date]
    
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    @State private var clearMode: ClearMode = .thisWeek
    @State private var selectedDays: Set<Date> = []
    @State private var selectedMealTypes: Set<MealType> = [.breakfast, .lunch, .dinner]
    @State private var showConfirmation = false
    
    enum ClearMode: String, CaseIterable {
        case thisWeek = "This Week"
        case specificDays = "Specific Days"
        case specificMeals = "Specific Meals"
        case allWeeks = "All Weeks"
        
        var icon: String {
            switch self {
            case .thisWeek: return "calendar"
            case .specificDays: return "calendar.day.timeline.left"
            case .specificMeals: return "fork.knife"
            case .allWeeks: return "calendar.badge.minus"
            }
        }
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                // Mode selection
                VStack(alignment: .leading, spacing: 12) {
                    Text("What would you like to clear?")
                        .font(.headline)
                    
                    ForEach(ClearMode.allCases, id: \.self) { mode in
                        ClearModeButton(
                            mode: mode,
                            isSelected: clearMode == mode
                        ) {
                            clearMode = mode
                        }
                    }
                }
                .padding()
                .background(Color(.systemGray6))
                .cornerRadius(12)
                
                // Additional options based on mode
                if clearMode == .specificDays {
                    specificDaysView
                }
                
                if clearMode == .specificMeals {
                    specificMealsView
                }
                
                Spacer()
                
                // Clear button
                Button(role: .destructive) {
                    showConfirmation = true
                } label: {
                    HStack {
                        Image(systemName: "trash")
                        Text("Clear Meals")
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.red)
                    .foregroundColor(.white)
                    .cornerRadius(12)
                }
                .disabled(!canClear)
            }
            .padding()
            .navigationTitle("Clear Meal Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            .confirmationDialog("Clear Meals", isPresented: $showConfirmation, titleVisibility: .visible) {
                Button("Clear", role: .destructive) {
                    performClear()
                    dismiss()
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text(confirmationMessage)
            }
        }
        .presentationDetents([.medium, .large])
    }
    
    private var canClear: Bool {
        switch clearMode {
        case .thisWeek, .allWeeks:
            return true
        case .specificDays:
            return !selectedDays.isEmpty
        case .specificMeals:
            return !selectedMealTypes.isEmpty
        }
    }
    
    private var confirmationMessage: String {
        switch clearMode {
        case .thisWeek:
            return "This will remove all meals for this week. This action cannot be undone."
        case .specificDays:
            return "This will remove meals for \(selectedDays.count) selected day(s). This action cannot be undone."
        case .specificMeals:
            let mealNames = selectedMealTypes.map { $0.rawValue }.joined(separator: ", ")
            return "This will remove all \(mealNames) meals for this week. This action cannot be undone."
        case .allWeeks:
            return "This will remove ALL meal plans from ALL weeks. This action cannot be undone."
        }
    }
    
    private var specificDaysView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Select days to clear")
                .font(.headline)
            
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 8) {
                ForEach(daysInWeek, id: \.self) { date in
                    DaySelectionChip(
                        date: date,
                        isSelected: selectedDays.contains(date)
                    ) {
                        if selectedDays.contains(date) {
                            selectedDays.remove(date)
                        } else {
                            selectedDays.insert(date)
                        }
                    }
                }
            }
        }
        .padding()
        .background(Color(.systemGray6))
        .cornerRadius(12)
    }
    
    private var specificMealsView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Select meal types to clear")
                .font(.headline)
            
            HStack(spacing: 12) {
                ForEach([MealType.breakfast, .lunch, .dinner], id: \.self) { mealType in
                    MealTypeSelectionChip(
                        mealType: mealType,
                        isSelected: selectedMealTypes.contains(mealType)
                    ) {
                        if selectedMealTypes.contains(mealType) {
                            selectedMealTypes.remove(mealType)
                        } else {
                            selectedMealTypes.insert(mealType)
                        }
                    }
                }
            }
        }
        .padding()
        .background(Color(.systemGray6))
        .cornerRadius(12)
    }
    
    private func performClear() {
        switch clearMode {
        case .thisWeek:
            if let plan = mealPlan {
                modelContext.delete(plan)
            }
            
        case .specificDays:
            guard let plan = mealPlan else { return }
            let mealsToRemove = plan.meals.filter { meal in
                selectedDays.contains { Calendar.current.isDate($0, inSameDayAs: meal.date) }
            }
            for meal in mealsToRemove {
                if let index = plan.meals.firstIndex(where: { $0.id == meal.id }) {
                    plan.meals.remove(at: index)
                }
            }
            
        case .specificMeals:
            guard let plan = mealPlan else { return }
            let mealsToRemove = plan.meals.filter { selectedMealTypes.contains($0.mealType) }
            for meal in mealsToRemove {
                if let index = plan.meals.firstIndex(where: { $0.id == meal.id }) {
                    plan.meals.remove(at: index)
                }
            }
            
        case .allWeeks:
            for plan in allMealPlans {
                modelContext.delete(plan)
            }
        }
        
        try? modelContext.save()
    }
}

// MARK: - Clear Mode Button
struct ClearModeButton: View {
    let mode: ClearMealPlanSheet.ClearMode
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack {
                Image(systemName: mode.icon)
                    .frame(width: 30)
                Text(mode.rawValue)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.accentColor)
                }
            }
            .padding()
            .background(isSelected ? Color.accentColor.opacity(0.1) : Color(.systemBackground))
            .foregroundColor(isSelected ? .accentColor : .primary)
            .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Day Selection Chip
struct DaySelectionChip: View {
    let date: Date
    let isSelected: Bool
    let action: () -> Void
    
    private var dayName: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE"
        return formatter.string(from: date)
    }
    
    private var dayNumber: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "d"
        return formatter.string(from: date)
    }
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(dayName)
                    .font(.caption2)
                Text(dayNumber)
                    .font(.headline)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .background(isSelected ? Color.red.opacity(0.2) : Color(.systemBackground))
            .foregroundColor(isSelected ? .red : .primary)
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.red : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Meal Type Selection Chip
struct MealTypeSelectionChip: View {
    let mealType: MealType
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(mealType.emoji)
                    .font(.title2)
                Text(mealType.rawValue)
                    .font(.caption)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .background(isSelected ? Color.red.opacity(0.2) : Color(.systemBackground))
            .foregroundColor(isSelected ? .red : .primary)
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.red : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    HomeView()
        .modelContainer(for: [MealPlan.self, InventoryItem.self, UserPreferences.self], inMemory: true)
        .environmentObject(AppState())
}

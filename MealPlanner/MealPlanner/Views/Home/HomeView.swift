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
    @State private var showClearWeekAlert = false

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
                Color.mpBackground.ignoresSafeArea()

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

                    // Clear Week button
                    if hasMealsThisWeek {
                        HStack {
                            Spacer()
                            Button {
                                showClearWeekAlert = true
                            } label: {
                                HStack(spacing: MPSpacing.xs) {
                                    Image(systemName: "xmark.circle.fill")
                                    Text("Clear Week")
                                }
                                .font(.mpCaption)
                                .foregroundStyle(Color.mpError)
                                .padding(.horizontal, MPSpacing.md)
                                .padding(.vertical, MPSpacing.xs)
                                .background(Color.mpError.opacity(0.1))
                                .clipShape(Capsule())
                            }
                            .padding(.trailing, MPSpacing.md)
                            .padding(.top, MPSpacing.sm)
                        }
                    }

                    // Days list or empty state
                    if hasMealsThisWeek {
                        ScrollView {
                            LazyVStack(spacing: MPSpacing.md) {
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
                            .padding(MPSpacing.md)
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
            .alert("Clear this week's meal plan?", isPresented: $showClearWeekAlert) {
                Button("Clear Week", role: .destructive) {
                    clearCurrentWeek()
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("All meals for this week will be removed. This cannot be undone.")
            }
            .overlay {
                if isGenerating {
                    ProgressOverlay(message: appState.currentTask ?? "Generating...")
                }
            }
        }
        .onAppear {
            if let today = daysInWeek.first(where: { $0.isToday }) {
                expandedDate = today
            }
        }
    }

    // MARK: - Empty State
    private var emptyStateView: some View {
        VStack(spacing: MPSpacing.lg) {
            Spacer()

            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 60))
                .foregroundStyle(Color.mpTextTertiary)

            VStack(spacing: MPSpacing.sm) {
                Text("No Meals Planned")
                    .font(.mpTitle)
                    .foregroundStyle(Color.mpTextPrimary)

                Text("Create a meal plan based on your inventory\nand preferences")
                    .font(.mpBody)
                    .foregroundStyle(Color.mpTextSecondary)
                    .multilineTextAlignment(.center)
            }

            Button {
                showMealPlanGenerator = true
            } label: {
                HStack {
                    Image(systemName: "sparkles")
                    Text("Create Weekly Meal Plan")
                }
                .font(.mpHeadline)
                .padding(.horizontal, MPSpacing.lg)
                .padding(.vertical, 14)
                .background(Color.mpAccent)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
            }

            // Quick stats
            HStack(spacing: MPSpacing.lg) {
                VStack {
                    Text("\(inventory.count)")
                        .font(.mpTitle)
                        .foregroundStyle(Color.mpPrimary)
                    Text("Ingredients")
                        .font(.mpCaption)
                        .foregroundStyle(Color.mpTextSecondary)
                }

                Divider()
                    .frame(height: 40)

                VStack {
                    Text("\(preferences.first?.cuisinePreferences.count ?? 0)")
                        .font(.mpTitle)
                        .foregroundStyle(Color.mpProtein)
                    Text("Cuisines")
                        .font(.mpCaption)
                        .foregroundStyle(Color.mpTextSecondary)
                }

                Divider()
                    .frame(height: 40)

                VStack {
                    Text("\(preferences.first?.defaultServings ?? 2)")
                        .font(.mpTitle)
                        .foregroundStyle(Color.mpCalorie)
                    Text("Servings")
                        .font(.mpCaption)
                        .foregroundStyle(Color.mpTextSecondary)
                }
            }
            .padding(MPSpacing.md)
            .background(Color.mpSurface)
            .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
            .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
            .padding(.horizontal, MPSpacing.xxl)

            Spacer()
        }
        .padding()
    }

    // MARK: - Create Meal Plan Button
    private var createMealPlanButton: some View {
        Button {
            showMealPlanGenerator = true
        } label: {
            HStack(spacing: MPSpacing.sm) {
                Image(systemName: "sparkles")
                Text("Create Meal Plan")
                    .font(.mpHeadline)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(Color.mpAccent)
            .foregroundStyle(.white)
            .clipShape(Capsule())
            .shadow(color: Color.mpAccent.opacity(0.4), radius: 8, y: 4)
        }
    }

    // MARK: - Week Days Header

    private var weekDaysHeader: some View {
        HStack(spacing: 0) {
            ForEach(daysInWeek, id: \.self) { date in
                VStack(spacing: MPSpacing.xs) {
                    Text(date.shortDayOfWeek)
                        .font(.mpCaption)
                        .foregroundStyle(Color.mpTextSecondary)

                    Text(date.dayNumber)
                        .font(.mpHeadline)
                        .foregroundStyle(date.isToday ? .white : Color.mpTextPrimary)
                        .frame(width: 32, height: 32)
                        .background(date.isToday ? Color.mpPrimary : Color.clear)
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
        .padding(.vertical, MPSpacing.md)
        .background(Color.mpSurface)
    }

    // MARK: - Helpers

    private func mealsForDate(_ date: Date) -> [PlannedMeal] {
        currentMealPlan?.meals(for: date) ?? []
    }

    private func markMealComplete(_ meal: PlannedMeal) {
        meal.isCompleted.toggle()
        try? modelContext.save()
    }

    private func clearCurrentWeek() {
        guard let plan = currentMealPlan else { return }
        modelContext.delete(plan)
        try? modelContext.save()
    }
}

// MARK: - Quick Add Meal Sheet
struct QuickAddMealSheet: View {
    let date: Date
    let mealType: MealType
    let inventory: [InventoryItem]
    let preferences: UserPreferences?
    let existingMealsOnDay: [PlannedMeal]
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

    private var existingRecipeTitlesOnDay: Set<String> {
        Set(existingMealsOnDay.compactMap { $0.recipe?.title })
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: MPSpacing.md) {
                // Header
                VStack(spacing: MPSpacing.xs) {
                    Text(mealType.emoji)
                        .font(.largeTitle)
                    Text("Add \(mealType.rawValue)")
                        .font(.mpTitle)
                        .foregroundStyle(Color.mpTextPrimary)
                    Text(date.formatted(date: .abbreviated, time: .omitted))
                        .font(.mpBody)
                        .foregroundStyle(Color.mpTextSecondary)
                }
                .padding(.top)

                if isGenerating {
                    Spacer()
                    ProgressView("Finding recipes...")
                    Spacer()
                } else if let error = generationError {
                    Spacer()
                    VStack(spacing: MPSpacing.md) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle)
                            .foregroundStyle(Color.mpWarning)
                        Text(error)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Color.mpTextSecondary)
                        Button("Try Again") {
                            regenerateOptions()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.mpPrimary)
                    }
                    .padding()
                    Spacer()
                } else {
                    // Recipe options
                    ScrollView {
                        VStack(spacing: MPSpacing.md) {
                            Text("Choose a recipe")
                                .font(.mpHeadline)
                                .foregroundStyle(Color.mpTextPrimary)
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
                                    .foregroundStyle(Color.mpPrimary)
                            }
                            .padding(.top, MPSpacing.sm)
                        }
                        .padding()
                    }

                    // Add button
                    Button {
                        addMeal()
                    } label: {
                        Text("Add to Plan")
                            .font(.mpHeadline)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(selectedMeal != nil ? Color.mpAccent : Color.mpTextTertiary)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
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
            var excludeTitles = existingRecipeTitlesOnDay

            var options: [GeneratedMeal] = []
            var attempts = 0
            let maxAttempts = 10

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

        var mealPlan = mealPlans.first { plan in
            Calendar.current.isDate(plan.weekStartDate, equalTo: weekStart, toGranularity: .weekOfYear)
        }

        if mealPlan == nil {
            mealPlan = MealPlan(weekStartDate: weekStart)
            modelContext.insert(mealPlan!)
        }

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

        let plannedMeal = PlannedMeal(
            date: date,
            mealType: mealType,
            servings: meal.servings,
            recipe: recipe
        )

        mealPlan!.meals.append(plannedMeal)

        addMissingIngredientsToShoppingList(from: meal)

        try? modelContext.save()
        dismiss()
    }

    private func addMissingIngredientsToShoppingList(from meal: GeneratedMeal) {
        let shoppingDescriptor = FetchDescriptor<ShoppingListItem>()
        let existingShoppingItems = (try? modelContext.fetch(shoppingDescriptor)) ?? []
        let existingShoppingNames = Set(existingShoppingItems.map { $0.ingredientName.lowercased() })

        let inventoryNames = Set(inventory.map { $0.name.lowercased() })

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
            HStack(spacing: MPSpacing.md) {
                // Recipe thumbnail
                CachedAsyncImage(url: recipe.imageURL ?? RecipeImageURLs.getImageURL(for: recipe.title, cuisine: recipe.cuisineType)) {
                    quickRecipePlaceholder
                }
                .frame(width: 70, height: 70)
                .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))
                .onTapGesture {
                    showImageViewer = true
                }

                VStack(alignment: .leading, spacing: MPSpacing.sm) {
                    VStack(alignment: .leading, spacing: MPSpacing.xs) {
                        Text(recipe.title)
                            .font(.mpHeadline)
                            .foregroundStyle(Color.mpTextPrimary)
                            .lineLimit(2)

                        if let cuisine = recipe.cuisineType {
                            Text("\(cuisine.emoji) \(cuisine.rawValue)")
                                .font(.mpCaption)
                                .foregroundStyle(Color.mpTextSecondary)
                        }
                    }

                    HStack(spacing: MPSpacing.md) {
                        HStack(spacing: MPSpacing.xs) {
                            Image(systemName: "clock")
                            Text(recipe.totalTimeFormatted)
                        }
                        .font(.mpCaption)
                        .foregroundStyle(Color.mpTextSecondary)

                        let availableCount = recipe.ingredients.filter { $0.isAvailable }.count
                        HStack(spacing: MPSpacing.xs) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Color.mpSuccess)
                            Text("\(availableCount)/\(recipe.ingredients.count)")
                        }
                        .font(.mpCaption)
                        .foregroundStyle(Color.mpTextSecondary)
                    }
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? Color.mpPrimary : Color.mpTextTertiary)
            }
            .padding(MPSpacing.md)
            .background(isSelected ? Color.mpPrimary.opacity(0.08) : Color.mpSurface)
            .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
            .overlay(
                RoundedRectangle(cornerRadius: MPCornerRadius.medium)
                    .stroke(isSelected ? Color.mpPrimary : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .fullScreenCover(isPresented: $showImageViewer) {
            RecipeImageViewer(
                imageURL: recipe.imageURL ?? RecipeImageURLs.getImageURL(for: recipe.title, cuisine: recipe.cuisineType),
                recipeTitle: recipe.title
            )
        }
    }

    private var quickRecipePlaceholder: some View {
        RecipeImagePlaceholder()
            .frame(width: 70, height: 70)
            .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))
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
                .foregroundStyle(Color.mpPrimary)
                .frame(width: 30)
            Text(label)
                .foregroundStyle(Color.mpTextSecondary)
            Spacer()
            Text(value)
                .font(.mpSubheadline)
                .foregroundStyle(Color.mpTextPrimary)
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

            VStack(spacing: MPSpacing.md) {
                ProgressView()
                    .scaleEffect(1.5)
                    .tint(.white)

                Text(message)
                    .font(.mpHeadline)
                    .foregroundStyle(.white)
            }
            .padding(MPSpacing.xl)
            .background(Color.mpTextPrimary.opacity(0.9))
            .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.large))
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
                VStack(alignment: .leading, spacing: MPSpacing.md) {
                    Text("What would you like to clear?")
                        .font(.mpHeadline)
                        .foregroundStyle(Color.mpTextPrimary)

                    ForEach(ClearMode.allCases, id: \.self) { mode in
                        ClearModeButton(
                            mode: mode,
                            isSelected: clearMode == mode
                        ) {
                            clearMode = mode
                        }
                    }
                }
                .padding(MPSpacing.md)
                .background(Color.mpSurface)
                .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))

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
                    .font(.mpHeadline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.mpError)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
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
        VStack(alignment: .leading, spacing: MPSpacing.md) {
            Text("Select days to clear")
                .font(.mpHeadline)
                .foregroundStyle(Color.mpTextPrimary)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: MPSpacing.sm) {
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
        .padding(MPSpacing.md)
        .background(Color.mpSurface)
        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
    }

    private var specificMealsView: some View {
        VStack(alignment: .leading, spacing: MPSpacing.md) {
            Text("Select meal types to clear")
                .font(.mpHeadline)
                .foregroundStyle(Color.mpTextPrimary)

            HStack(spacing: MPSpacing.md) {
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
        .padding(MPSpacing.md)
        .background(Color.mpSurface)
        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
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
                    .font(.mpBody)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.mpPrimary)
                }
            }
            .padding(MPSpacing.md)
            .background(isSelected ? Color.mpPrimary.opacity(0.08) : Color.mpBackground)
            .foregroundStyle(isSelected ? Color.mpPrimary : Color.mpTextPrimary)
            .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))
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
            VStack(spacing: MPSpacing.xs) {
                Text(dayName)
                    .font(.mpCaption)
                Text(dayNumber)
                    .font(.mpHeadline)
            }
            .padding(.vertical, MPSpacing.sm)
            .padding(.horizontal, MPSpacing.md)
            .background(isSelected ? Color.mpError.opacity(0.15) : Color.mpBackground)
            .foregroundStyle(isSelected ? Color.mpError : Color.mpTextPrimary)
            .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))
            .overlay(
                RoundedRectangle(cornerRadius: MPCornerRadius.small)
                    .stroke(isSelected ? Color.mpError : Color.clear, lineWidth: 2)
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
            VStack(spacing: MPSpacing.xs) {
                Text(mealType.emoji)
                    .font(.title2)
                Text(mealType.rawValue)
                    .font(.mpCaption)
            }
            .padding(.vertical, MPSpacing.md)
            .padding(.horizontal, MPSpacing.md)
            .frame(maxWidth: .infinity)
            .background(isSelected ? Color.mpError.opacity(0.15) : Color.mpBackground)
            .foregroundStyle(isSelected ? Color.mpError : Color.mpTextPrimary)
            .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))
            .overlay(
                RoundedRectangle(cornerRadius: MPCornerRadius.small)
                    .stroke(isSelected ? Color.mpError : Color.clear, lineWidth: 2)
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

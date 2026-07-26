import SwiftUI

// MARK: - Add Ingredient Mode
enum AddIngredientMode: String, CaseIterable {
    case manual = "Manual"
    case starterKit = "Starter Kit"
    
    var icon: String {
        switch self {
        case .manual: return "pencil"
        case .starterKit: return "list.bullet.clipboard"
        }
    }
}

struct AddIngredientModal: View {
    let onAdd: (String, IngredientCategory, String, String, Date?) -> Void
    let onAddMultiple: (([(name: String, category: IngredientCategory)]) -> Void)?
    
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var appState: AppState
    
    @State private var mode: AddIngredientMode = .manual
    
    // Manual mode states
    @State private var name = ""
    @State private var category: IngredientCategory = .produce
    @State private var quantity = "1"
    @State private var unit = "pcs"
    @State private var hasExpiry = false
    @State private var expirationDate = Date().addingTimeInterval(86400 * 7)
    
    // Starter kit states
    @State private var selectedCuisines: Set<CuisineType> = []
    @State private var selectedDietary: DietaryType = .none
    @State private var starterIngredients: [CommonIngredient] = []
    @State private var showStarterList = false
    
    private let commonUnits = ["pcs", "g", "kg", "oz", "lb", "ml", "L", "cups", "tbsp", "tsp", "container", "pack", "bottle", "jar", "can", "bunch", "head", "piece", "stalks"]
    
    init(onAdd: @escaping (String, IngredientCategory, String, String, Date?) -> Void, onAddMultiple: (([(name: String, category: IngredientCategory)]) -> Void)? = nil) {
        self.onAdd = onAdd
        self.onAddMultiple = onAddMultiple
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Mode picker
                Picker("Mode", selection: $mode) {
                    ForEach(AddIngredientMode.allCases, id: \.self) { mode in
                        Label(mode.rawValue, systemImage: mode.icon)
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding()
                
                // Content based on mode
                if mode == .manual {
                    manualAddForm
                } else {
                    starterKitView
                }
            }
            .navigationTitle("Add Ingredients")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if mode == .manual {
                        Button("Add") {
                            onAdd(name, category, quantity, unit, hasExpiry ? expirationDate : nil)
                            AnalyticsService.track(.inventoryItemAdded)
                            dismiss()
                        }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .sheet(isPresented: $showStarterList) {
                StarterListEditor(
                    ingredients: $starterIngredients,
                    onConfirm: {
                        if let addMultiple = onAddMultiple {
                            let selected = starterIngredients.filter { $0.isSelected }
                                .map { (name: $0.name, category: $0.category) }
                            addMultiple(selected)
                        } else {
                            // Fallback: add one by one
                            for ingredient in starterIngredients where ingredient.isSelected {
                                onAdd(ingredient.name, ingredient.category, "1", ingredient.unit, nil)
                            }
                        }
                        dismiss()
                    }
                )
            }
        }
        .presentationDetents([.large])
    }
    
    // MARK: - Manual Add Form
    
    private var manualAddForm: some View {
        Form {
            Section("Ingredient") {
                TextField("Name", text: $name)
                    .autocorrectionDisabled()
                
                Picker("Category", selection: $category) {
                    ForEach(IngredientCategory.allCases, id: \.self) { cat in
                        HStack {
                            Text(cat.icon)
                            Text(cat.rawValue)
                        }
                        .tag(cat)
                    }
                }
            }
            
            Section("Quantity") {
                HStack {
                    TextField("Amount", text: $quantity)
                        .keyboardType(.decimalPad)
                        .frame(width: 80)
                    
                    Picker("Unit", selection: $unit) {
                        ForEach(commonUnits, id: \.self) { unit in
                            Text(unit).tag(unit)
                        }
                    }
                    .pickerStyle(.menu)
                }
                
                // Quick quantity buttons
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(["0.5", "1", "2", "5", "10"], id: \.self) { q in
                            Button(q) {
                                quantity = q
                            }
                            .buttonStyle(.bordered)
                            .tint(quantity == q ? .accentColor : .gray)
                        }
                    }
                }
            }
            
            Section("Expiration") {
                Toggle("Track Expiration", isOn: $hasExpiry)
                
                if hasExpiry {
                    DatePicker("Expires On", selection: $expirationDate, displayedComponents: .date)
                    
                    // Quick expiry buttons
                    HStack(spacing: 8) {
                        QuickExpiryButton(days: 3, currentDate: $expirationDate)
                        QuickExpiryButton(days: 7, currentDate: $expirationDate)
                        QuickExpiryButton(days: 14, currentDate: $expirationDate)
                        QuickExpiryButton(days: 30, currentDate: $expirationDate)
                    }
                }
            }
            
            // Suggested items based on category
            if !suggestedItems.isEmpty {
                Section("Suggestions") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(suggestedItems, id: \.self) { suggestion in
                                Button(suggestion) {
                                    name = suggestion
                                }
                                .buttonStyle(.bordered)
                                .tint(name == suggestion ? .accentColor : .gray)
                            }
                        }
                    }
                }
            }
        }
    }
    
    // MARK: - Starter Kit View
    
    private var starterKitView: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Select your preferred cuisines and dietary restrictions to get a personalized list of common ingredients.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
            
            Section("Cuisines") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 8) {
                    ForEach(CuisineType.allCases, id: \.self) { cuisine in
                        CuisineChip(
                            cuisine: cuisine,
                            isSelected: selectedCuisines.contains(cuisine)
                        ) {
                            if selectedCuisines.contains(cuisine) {
                                selectedCuisines.remove(cuisine)
                            } else {
                                selectedCuisines.insert(cuisine)
                            }
                        }
                    }
                }
            }
            
            Section("Dietary Preferences") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 8) {
                    ForEach(DietaryType.allCases, id: \.self) { dietary in
                        DietaryChip(
                            dietary: dietary,
                            isSelected: selectedDietary == dietary
                        ) {
                            selectedDietary = dietary
                        }
                    }
                }
            }
            
            Section {
                Button {
                    generateStarterKit()
                } label: {
                    HStack {
                        Image(systemName: "wand.and.stars")
                        Text("Generate Starter Kit")
                        Spacer()
                        if !selectedCuisines.isEmpty {
                            Text("\(selectedCuisines.count) cuisine(s)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .disabled(selectedCuisines.isEmpty)
            }
            
            // Preview count
            if !selectedCuisines.isEmpty {
                Section {
                    let previewDietary = selectedDietary == .none ? [] : [selectedDietary]
                    let previewCount = CommonIngredientsService.getStarterKit(
                        cuisines: Array(selectedCuisines),
                        dietaryRestrictions: previewDietary
                    ).count
                    
                    HStack {
                        Image(systemName: "info.circle")
                            .foregroundColor(.blue)
                        Text("This will generate approximately \(previewCount) ingredients")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
    }
    
    // MARK: - Helpers
    
    private var suggestedItems: [String] {
        switch category {
        case .produce:
            return ["Tomatoes", "Onions", "Garlic", "Lettuce", "Carrots", "Potatoes", "Bell Peppers"]
        case .protein:
            return ["Chicken Breast", "Ground Beef", "Salmon", "Eggs", "Tofu", "Shrimp"]
        case .dairy:
            return ["Milk", "Cheese", "Butter", "Yogurt", "Cream", "Sour Cream"]
        case .grains:
            return ["Rice", "Pasta", "Bread", "Flour", "Oats", "Quinoa"]
        case .pantryStaple:
            return ["Diced Tomatoes", "Black Beans", "Chickpeas", "Coconut Milk", "Tuna"]
        case .condiments:
            return ["Olive Oil", "Soy Sauce", "Mustard", "Ketchup", "Mayonnaise", "Vinegar"]
        case .spices:
            return ["Salt", "Pepper", "Cumin", "Paprika", "Oregano", "Basil", "Cinnamon"]
        case .frozen:
            return ["Frozen Peas", "Ice Cream", "Frozen Berries", "Frozen Pizza"]
        case .other:
            return []
        }
    }
    
    private func generateStarterKit() {
        starterIngredients = CommonIngredientsService.getStarterKit(
            cuisines: Array(selectedCuisines),
            dietaryRestrictions: selectedDietary == .none ? [] : [selectedDietary]
        )
        showStarterList = true
    }
}

// MARK: - Cuisine Chip
struct CuisineChip: View {
    let cuisine: CuisineType
    let isSelected: Bool
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            Text(cuisine.rawValue)
                .font(.caption)
                .fontWeight(isSelected ? .semibold : .regular)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(isSelected ? Color.accentColor : Color.gray.opacity(0.2))
                .foregroundColor(isSelected ? .white : .primary)
                .cornerRadius(16)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Dietary Chip
struct DietaryChip: View {
    let dietary: DietaryType
    let isSelected: Bool
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            Text(dietary.rawValue)
                .font(.caption)
                .fontWeight(isSelected ? .semibold : .regular)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(isSelected ? Color.green : Color.gray.opacity(0.2))
                .foregroundColor(isSelected ? .white : .primary)
                .cornerRadius(16)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Quick Expiry Button
struct QuickExpiryButton: View {
    let days: Int
    @Binding var currentDate: Date
    
    var body: some View {
        Button("\(days)d") {
            currentDate = Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date()
        }
        .buttonStyle(.bordered)
        .tint(.gray)
    }
}

// MARK: - Starter List Editor
struct StarterListEditor: View {
    @Binding var ingredients: [CommonIngredient]
    let onConfirm: () -> Void
    
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var selectedCategory: IngredientCategory?
    
    private var filteredIngredients: [CommonIngredient] {
        var result = ingredients
        
        if let category = selectedCategory {
            result = result.filter { $0.category == category }
        }
        
        if !searchText.isEmpty {
            result = result.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
        }
        
        return result
    }
    
    private var selectedCount: Int {
        ingredients.filter { $0.isSelected }.count
    }
    
    private var groupedIngredients: [IngredientCategory: [CommonIngredient]] {
        Dictionary(grouping: filteredIngredients, by: { $0.category })
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Stats bar
                HStack {
                    Text("\(selectedCount) of \(ingredients.count) selected")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    
                    Spacer()
                    
                    Button("Select All") {
                        for i in ingredients.indices {
                            ingredients[i].isSelected = true
                        }
                    }
                    .font(.caption)
                    
                    Button("Deselect All") {
                        for i in ingredients.indices {
                            ingredients[i].isSelected = false
                        }
                    }
                    .font(.caption)
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color.cardBackground)
                
                // Category filter
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        CategoryFilterChip(
                            title: "All",
                            isSelected: selectedCategory == nil,
                            count: ingredients.count
                        ) {
                            selectedCategory = nil
                        }
                        
                        ForEach(IngredientCategory.allCases, id: \.self) { category in
                            let count = ingredients.filter { $0.category == category }.count
                            if count > 0 {
                                CategoryFilterChip(
                                    title: category.rawValue,
                                    isSelected: selectedCategory == category,
                                    count: count,
                                    icon: category.icon
                                ) {
                                    selectedCategory = category
                                }
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }
                
                // Ingredient list
                List {
                    ForEach(IngredientCategory.allCases, id: \.self) { category in
                        if let categoryIngredients = groupedIngredients[category], !categoryIngredients.isEmpty {
                            Section(header: Text("\(category.icon) \(category.rawValue)")) {
                                ForEach(categoryIngredients) { ingredient in
                                    if let index = ingredients.firstIndex(where: { $0.id == ingredient.id }) {
                                        IngredientRow(ingredient: $ingredients[index])
                                    }
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
            .searchable(text: $searchText, prompt: "Search ingredients")
            .navigationTitle("Review Ingredients")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(selectedCount)") {
                        onConfirm()
                    }
                    .disabled(selectedCount == 0)
                }
            }
        }
    }
}

// MARK: - Category Filter Chip
struct CategoryFilterChip: View {
    let title: String
    let isSelected: Bool
    let count: Int
    var icon: String? = nil
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 4) {
                if let icon = icon {
                    Text(icon)
                }
                Text(title)
                    .font(.caption)
                Text("(\(count))")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(isSelected ? Color.accentColor : Color.gray.opacity(0.2))
            .foregroundColor(isSelected ? .white : .primary)
            .cornerRadius(16)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Ingredient Row
struct IngredientRow: View {
    @Binding var ingredient: CommonIngredient
    
    var body: some View {
        HStack {
            Button {
                ingredient.isSelected.toggle()
            } label: {
                Image(systemName: ingredient.isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(ingredient.isSelected ? .accentColor : .gray)
            }
            .buttonStyle(.plain)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(ingredient.name)
                    .font(.body)
                    .foregroundColor(ingredient.isSelected ? .primary : .secondary)
                
                Text(ingredient.unit)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            if let isVeg = ingredient.isVegetarian {
                Image(systemName: isVeg ? "leaf.fill" : "fork.knife")
                    .font(.caption)
                    .foregroundColor(isVeg ? .green : .orange)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            ingredient.isSelected.toggle()
        }
    }
}

#Preview {
    AddIngredientModal(onAdd: { name, category, quantity, unit, expiry in
        #if DEBUG
        print("Added: \(name)")
        #endif
    }, onAddMultiple: { ingredients in
        #if DEBUG
        print("Added \(ingredients.count) ingredients")
        #endif
    })
}

import SwiftUI
import SwiftData

struct InventoryView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject var appState: AppState
    @Query(sort: \InventoryItem.name) private var allItems: [InventoryItem]
    
    @State private var selectedCategory: IngredientCategory? = nil
    @State private var searchText = ""
    @State private var showAddModal = false
    @State private var showCamera = false
    @State private var selectedItem: InventoryItem?
    
    private var filteredItems: [InventoryItem] {
        var items = allItems
        
        if let category = selectedCategory {
            items = items.filter { $0.category == category }
        }
        
        if !searchText.isEmpty {
            items = items.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
        }
        
        return items
    }
    
    private var groupedItems: [IngredientCategory: [InventoryItem]] {
        Dictionary(grouping: filteredItems, by: { $0.category })
    }
    
    private var sortedCategories: [IngredientCategory] {
        groupedItems.keys.sorted { $0.rawValue < $1.rawValue }
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Category filter
                categoryFilter
                
                // Items list
                if filteredItems.isEmpty {
                    emptyState
                } else {
                    itemsList
                }
            }
            .navigationTitle("Inventory")
            .searchable(text: $searchText, prompt: "Search ingredients")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            showCamera = true
                        } label: {
                            Label("Scan Items", systemImage: "camera")
                        }
                        
                        Button {
                            showAddModal = true
                        } label: {
                            Label("Add Manually", systemImage: "plus")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                    }
                }
                
                ToolbarItem(placement: .secondaryAction) {
                    Button {
                        clearExpiredItems()
                    } label: {
                        Label("Clear Expired", systemImage: "trash")
                    }
                    .disabled(!hasExpiredItems)
                }
            }
            .sheet(isPresented: $showAddModal) {
                AddIngredientModal(onAdd: addItem, onAddMultiple: addMultipleItems)
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraScanView(onItemsRecognized: handleRecognizedItems)
            }
            .sheet(item: $selectedItem) { item in
                EditIngredientSheet(item: item, onSave: { updateItem(item) }, onDelete: { deleteItem(item) })
            }
        }
    }
    
    // MARK: - Category Filter
    
    private var categoryFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(
                    title: "All",
                    isSelected: selectedCategory == nil,
                    count: allItems.count
                ) {
                    withAnimation { selectedCategory = nil }
                }
                
                ForEach(IngredientCategory.allCases, id: \.self) { category in
                    let count = allItems.filter { $0.category == category }.count
                    if count > 0 {
                        FilterChip(
                            title: category.rawValue,
                            isSelected: selectedCategory == category,
                            count: count,
                            icon: category.icon
                        ) {
                            withAnimation { selectedCategory = category }
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .background(Color.cardBackground)
    }
    
    // MARK: - Items List
    
    private var itemsList: some View {
        ScrollView {
            LazyVStack(spacing: 16, pinnedViews: .sectionHeaders) {
                ForEach(sortedCategories, id: \.self) { category in
                    Section {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                            ForEach(groupedItems[category] ?? []) { item in
                                IngredientChipView(item: item) {
                                    selectedItem = item
                                }
                            }
                        }
                    } header: {
                        CategoryHeader(category: category, count: groupedItems[category]?.count ?? 0)
                    }
                }
            }
            .padding()
        }
    }
    
    // MARK: - Empty State
    
    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "refrigerator")
                .font(.system(size: 60))
                .foregroundColor(.secondary)
            
            Text("No ingredients yet")
                .font(.title2)
                .fontWeight(.semibold)
            
            Text("Scan your kitchen with the camera or add items manually")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            
            HStack(spacing: 16) {
                Button {
                    showCamera = true
                } label: {
                    Label("Scan", systemImage: "camera.fill")
                        .font(.headline)
                        .padding()
                        .frame(width: 140)
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                }
                
                Button {
                    showAddModal = true
                } label: {
                    Label("Add", systemImage: "plus")
                        .font(.headline)
                        .padding()
                        .frame(width: 140)
                        .background(Color.cardBackground)
                        .foregroundColor(.primary)
                        .cornerRadius(12)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                        )
                }
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    // MARK: - Helpers
    
    private var hasExpiredItems: Bool {
        allItems.contains { $0.isExpired }
    }
    
    private func addItem(_ name: String, category: IngredientCategory, quantity: String, unit: String, expiry: Date?) {
        let item = InventoryItem(
            name: name,
            category: category,
            expirationDate: expiry,
            quantity: quantity,
            unit: unit
        )
        modelContext.insert(item)
        try? modelContext.save()
    }
    
    private func addMultipleItems(_ ingredients: [(name: String, category: IngredientCategory)]) {
        for ingredient in ingredients {
            let item = InventoryItem(
                name: ingredient.name,
                category: ingredient.category,
                expirationDate: nil,
                quantity: "1",
                unit: ""
            )
            modelContext.insert(item)
        }
        try? modelContext.save()
    }
    
    private func handleRecognizedItems(_ items: [RecognizedItem]) {
        Task {
            try? await appState.addToInventory(items, context: modelContext)
        }
    }
    
    private func updateItem(_ item: InventoryItem) {
        try? modelContext.save()
    }
    
    private func deleteItem(_ item: InventoryItem) {
        modelContext.delete(item)
        try? modelContext.save()
        selectedItem = nil
    }
    
    private func clearExpiredItems() {
        let expired = allItems.filter { $0.isExpired }
        for item in expired {
            modelContext.delete(item)
        }
        try? modelContext.save()
    }
}

// MARK: - Filter Chip
struct FilterChip: View {
    let title: String
    let isSelected: Bool
    var count: Int = 0
    var icon: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: MPSpacing.xs) {
                if let icon = icon {
                    Text(icon)
                        .font(.mpCaption)
                }

                Text(title)
                    .font(.mpSubheadline)

                if count > 0 {
                    Text("\(count)")
                        .font(.mpCaption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(isSelected ? Color.white.opacity(0.3) : Color.mpTextTertiary.opacity(0.2))
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, MPSpacing.md)
            .padding(.vertical, MPSpacing.sm)
            .background(isSelected ? Color.mpPrimary : Color.mpSurface)
            .foregroundStyle(isSelected ? .white : Color.mpTextPrimary)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(isSelected ? Color.clear : Color.mpTextTertiary.opacity(0.3), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Category Header
struct CategoryHeader: View {
    let category: IngredientCategory
    let count: Int
    
    var body: some View {
        HStack {
            Text(category.icon)
            Text(category.rawValue)
                .font(.headline)
            Text("(\(count))")
                .font(.subheadline)
                .foregroundColor(.secondary)
            Spacer()
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .background(Color(UIColor.systemBackground))
    }
}

// MARK: - Edit Ingredient Sheet
struct EditIngredientSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: InventoryItem
    let onSave: () -> Void
    let onDelete: () -> Void
    
    @State private var name: String
    @State private var category: IngredientCategory
    @State private var quantity: String
    @State private var unit: String
    @State private var expirationDate: Date?
    @State private var hasExpiry: Bool
    
    init(item: InventoryItem, onSave: @escaping () -> Void, onDelete: @escaping () -> Void) {
        self.item = item
        self.onSave = onSave
        self.onDelete = onDelete
        _name = State(initialValue: item.name)
        _category = State(initialValue: item.category)
        _quantity = State(initialValue: item.quantity)
        _unit = State(initialValue: item.unit)
        _expirationDate = State(initialValue: item.expirationDate)
        _hasExpiry = State(initialValue: item.expirationDate != nil)
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Details") {
                    TextField("Name", text: $name)
                    
                    Picker("Category", selection: $category) {
                        ForEach(IngredientCategory.allCases, id: \.self) { cat in
                            Text("\(cat.icon) \(cat.rawValue)").tag(cat)
                        }
                    }
                    
                    HStack {
                        TextField("Quantity", text: $quantity)
                            .keyboardType(.decimalPad)
                            .frame(width: 80)
                        
                        TextField("Unit", text: $unit)
                    }
                }
                
                Section("Expiration") {
                    Toggle("Has Expiration Date", isOn: $hasExpiry)
                    
                    if hasExpiry {
                        DatePicker("Expires", selection: Binding(
                            get: { expirationDate ?? Date() },
                            set: { expirationDate = $0 }
                        ), displayedComponents: .date)
                    }
                }
                
                Section {
                    Button("Delete Item", role: .destructive) {
                        onDelete()
                        dismiss()
                    }
                }
            }
            .navigationTitle("Edit Ingredient")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveChanges()
                        dismiss()
                    }
                    .disabled(name.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
    
    private func saveChanges() {
        item.name = name
        item.category = category
        item.quantity = quantity
        item.unit = unit
        item.expirationDate = hasExpiry ? expirationDate : nil
        onSave()
    }
}

#Preview {
    InventoryView()
        .modelContainer(for: InventoryItem.self, inMemory: true)
        .environmentObject(AppState())
}

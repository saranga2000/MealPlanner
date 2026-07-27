import SwiftUI
import SwiftData

struct ShoppingListView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject var appState: AppState
    @Query(sort: \ShoppingListItem.ingredientName) private var shoppingItems: [ShoppingListItem]
    @Query private var mealPlans: [MealPlan]
    @Query private var inventory: [InventoryItem]
    
    @State private var showGenerateSheet = false
    @State private var showExportSheet = false
    @State private var selectedAisle: String? = nil
    
    private var uncheckedItems: [ShoppingListItem] {
        shoppingItems.filter { !$0.isPurchased }
    }
    
    private var checkedItems: [ShoppingListItem] {
        shoppingItems.filter { $0.isPurchased }
    }
    
    private var groupedItems: [String: [ShoppingListItem]] {
        Dictionary(grouping: uncheckedItems, by: { $0.aisle ?? "Other" })
    }
    
    private var sortedAisles: [String] {
        groupedItems.keys.sorted()
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Aisle filter
                if !shoppingItems.isEmpty {
                    aisleFilter
                }
                
                // List content
                if shoppingItems.isEmpty {
                    emptyState
                } else {
                    shoppingList
                }
            }
            .navigationTitle("Shopping List")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            showGenerateSheet = true
                        } label: {
                            Label("Generate from Meal Plan", systemImage: "sparkles")
                        }
                        
                        Button {
                            showExportSheet = true
                        } label: {
                            Label("Export to Reminders", systemImage: "square.and.arrow.up")
                        }
                        .disabled(uncheckedItems.isEmpty)
                        
                        Divider()
                        
                        Button(role: .destructive) {
                            clearCheckedItems()
                        } label: {
                            Label("Clear Checked Items", systemImage: "trash")
                        }
                        .disabled(checkedItems.isEmpty)
                        
                        Button(role: .destructive) {
                            clearAllItems()
                        } label: {
                            Label("Clear All", systemImage: "trash.fill")
                        }
                        .disabled(shoppingItems.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        addManualItem()
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showGenerateSheet) {
                GenerateShoppingListSheet(
                    mealPlans: mealPlans,
                    inventory: inventory,
                    onGenerate: generateShoppingList
                )
            }
            .sheet(isPresented: $showExportSheet) {
                ExportShoppingListSheet(items: uncheckedItems)
            }
        }
    }
    
    // MARK: - Aisle Filter
    
    private var aisleFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: MPSpacing.sm) {
                FilterChip(
                    title: "All",
                    isSelected: selectedAisle == nil,
                    count: uncheckedItems.count
                ) {
                    selectedAisle = nil
                }

                ForEach(sortedAisles, id: \.self) { aisle in
                    let count = groupedItems[aisle]?.count ?? 0
                    FilterChip(
                        title: aisle,
                        isSelected: selectedAisle == aisle,
                        count: count
                    ) {
                        selectedAisle = aisle
                    }
                }
            }
            .padding(.horizontal, MPSpacing.md)
            .padding(.vertical, MPSpacing.sm)
        }
        .background(Color.mpSurface)
    }
    
    // MARK: - Shopping List
    
    private var shoppingList: some View {
        List {
            // Unchecked items by aisle
            ForEach(displayedAisles, id: \.self) { aisle in
                Section(aisle) {
                    ForEach(groupedItems[aisle] ?? []) { item in
                        ShoppingItemRow(
                            item: item,
                            onToggle: { toggleItem(item) },
                            onEdit: { editItem(item) },
                            onDelete: { deleteItem(item) }
                        )
                    }
                }
            }
            
            // Checked items
            if !checkedItems.isEmpty {
                Section("Completed") {
                    ForEach(checkedItems) { item in
                        ShoppingItemRow(
                            item: item,
                            onToggle: { toggleItem(item) },
                            onEdit: { editItem(item) },
                            onDelete: { deleteItem(item) }
                        )
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }
    
    private var displayedAisles: [String] {
        if let selected = selectedAisle {
            return [selected]
        }
        return sortedAisles
    }
    
    // MARK: - Empty State
    
    private var emptyState: some View {
        VStack(spacing: MPSpacing.md) {
            Image(systemName: "cart")
                .font(.system(size: 60))
                .foregroundColor(.mpTextTertiary)

            Text("Shopping list is empty")
                .font(.mpTitle)
                .foregroundColor(.mpTextPrimary)

            Text("Generate a list from your meal plan or add items manually")
                .font(.mpBody)
                .foregroundColor(.mpTextSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            HStack(spacing: MPSpacing.md) {
                Button {
                    showGenerateSheet = true
                } label: {
                    Label("Generate", systemImage: "sparkles")
                        .font(.mpHeadline)
                        .padding()
                        .frame(width: 140)
                        .background(Color.mpAccent)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
                }

                Button {
                    addManualItem()
                } label: {
                    Label("Add", systemImage: "plus")
                        .font(.mpHeadline)
                        .padding()
                        .frame(width: 140)
                        .background(Color.mpSurface)
                        .foregroundColor(.mpTextPrimary)
                        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
                        .overlay(
                            RoundedRectangle(cornerRadius: MPCornerRadius.medium)
                                .stroke(Color.mpTextTertiary.opacity(0.3), lineWidth: 1)
                        )
                }
            }
            .padding(.top, MPSpacing.sm)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.mpBackground)
    }
    
    // MARK: - Actions
    
    private func toggleItem(_ item: ShoppingListItem) {
        item.isPurchased.toggle()
        try? modelContext.save()
    }
    
    private func editItem(_ item: ShoppingListItem) {
        // TODO: Show edit sheet
    }
    
    private func deleteItem(_ item: ShoppingListItem) {
        modelContext.delete(item)
        try? modelContext.save()
    }
    
    private func addManualItem() {
        let newItem = ShoppingListItem(ingredientName: "New Item")
        modelContext.insert(newItem)
        try? modelContext.save()
    }
    
    private func clearCheckedItems() {
        for item in checkedItems {
            modelContext.delete(item)
        }
        try? modelContext.save()
    }
    
    private func clearAllItems() {
        for item in shoppingItems {
            modelContext.delete(item)
        }
        try? modelContext.save()
    }
    
    private func generateShoppingList(from mealPlan: MealPlan) {
        // Clear existing items
        for item in shoppingItems {
            modelContext.delete(item)
        }

        // Generate new list
        let newItems = ShoppingListService.generateShoppingList(
            from: mealPlan,
            inventory: Array(inventory)
        )

        for item in newItems {
            modelContext.insert(item)
        }

        try? modelContext.save()
        AnalyticsService.track(.shoppingListGenerated)
    }
}

// MARK: - Generate Shopping List Sheet
struct GenerateShoppingListSheet: View {
    @Environment(\.dismiss) private var dismiss
    
    let mealPlans: [MealPlan]
    let inventory: [InventoryItem]
    let onGenerate: (MealPlan) -> Void
    
    @State private var selectedPlan: MealPlan?
    
    var body: some View {
        NavigationStack {
            VStack(spacing: MPSpacing.lg) {
                Image(systemName: "cart.badge.plus")
                    .font(.system(size: 60))
                    .foregroundColor(.mpAccent)

                Text("Generate Shopping List")
                    .font(.mpTitle)
                    .foregroundColor(.mpTextPrimary)

                Text("Select a meal plan to generate your shopping list. We'll compare against your current inventory.")
                    .font(.mpBody)
                    .foregroundColor(.mpTextSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                if mealPlans.isEmpty {
                    Text("No meal plans available")
                        .font(.mpBody)
                        .foregroundColor(.mpTextSecondary)
                        .padding()
                } else {
                    List(mealPlans, selection: $selectedPlan) { plan in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(plan.weekRangeString)
                                    .font(.mpHeadline)
                                    .foregroundColor(.mpTextPrimary)
                                Text("\(plan.meals.count) meals")
                                    .font(.mpCaption)
                                    .foregroundColor(.mpTextSecondary)
                            }

                            Spacer()

                            if selectedPlan?.id == plan.id {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.mpPrimary)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedPlan = plan
                        }
                    }
                    .listStyle(.insetGrouped)
                    .frame(maxHeight: 200)
                }

                Spacer()

                Button {
                    if let plan = selectedPlan {
                        onGenerate(plan)
                        dismiss()
                    }
                } label: {
                    Text("Generate List")
                        .font(.mpHeadline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(selectedPlan != nil ? Color.mpAccent : Color.mpTextTertiary)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
                }
                .disabled(selectedPlan == nil)
                .padding(.horizontal)
            }
            .padding(.vertical)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Export Shopping List Sheet
struct ExportShoppingListSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var remindersService = RemindersService()
    
    let items: [ShoppingListItem]
    
    @State private var exportFormat: ExportFormat = .reminders
    @State private var listName = "Shopping List"
    @State private var isExporting = false
    @State private var exportError: String?
    @State private var exportSuccess = false
    
    enum ExportFormat: String, CaseIterable {
        case reminders = "Apple Reminders"
        case clipboard = "Copy to Clipboard"
        case share = "Share"
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Export Format") {
                    Picker("Format", selection: $exportFormat) {
                        ForEach(ExportFormat.allCases, id: \.self) { format in
                            Text(format.rawValue).tag(format)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                
                if exportFormat == .reminders {
                    Section("List Name") {
                        TextField("Name", text: $listName)
                    }
                }
                
                Section("Items (\(items.count))") {
                    ForEach(items.prefix(5)) { item in
                        Text("• \(item.ingredientName)")
                            .font(.mpCaption)
                    }

                    if items.count > 5 {
                        Text("... and \(items.count - 5) more")
                            .font(.mpCaption)
                            .foregroundColor(.mpTextSecondary)
                    }
                }

                if let error = exportError {
                    Section {
                        Text(error)
                            .foregroundColor(.mpError)
                    }
                }
            }
            .navigationTitle("Export List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Export") {
                        exportList()
                    }
                    .disabled(isExporting)
                }
            }
            .alert("Exported!", isPresented: $exportSuccess) {
                Button("OK") { dismiss() }
            } message: {
                Text("Shopping list has been exported successfully.")
            }
        }
        .presentationDetents([.medium])
    }
    
    private func exportList() {
        isExporting = true
        exportError = nil
        
        Task {
            do {
                switch exportFormat {
                case .reminders:
                    try await remindersService.exportToReminders(items: items, listName: listName)
                    exportSuccess = true
                    
                case .clipboard:
                    let text = remindersService.generateShareableText(items: items)
                    UIPasteboard.general.string = text
                    exportSuccess = true
                    
                case .share:
                    // Handle share sheet separately
                    let text = remindersService.generateShareableText(items: items)
                    UIPasteboard.general.string = text
                    exportSuccess = true
                }
            } catch {
                exportError = error.localizedDescription
            }
            
            isExporting = false
        }
    }
}

// MARK: - MealPlan Extension
extension MealPlan {
    var weekRangeString: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        let start = formatter.string(from: weekStartDate)
        let end = formatter.string(from: weekEndDate)
        return "\(start) - \(end)"
    }
}

#Preview {
    ShoppingListView()
        .modelContainer(for: [ShoppingListItem.self, MealPlan.self, InventoryItem.self], inMemory: true)
        .environmentObject(AppState())
}

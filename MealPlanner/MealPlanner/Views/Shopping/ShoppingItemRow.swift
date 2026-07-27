import SwiftUI

struct ShoppingItemRow: View {
    let item: ShoppingListItem
    let onToggle: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    
    @State private var showEditSheet = false
    
    var body: some View {
        HStack(spacing: MPSpacing.sm + 4) {
            // Checkbox with haptic feedback
            Button {
                let generator = UIImpactFeedbackGenerator(style: .light)
                generator.impactOccurred()
                onToggle()
            } label: {
                Image(systemName: item.isPurchased ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundColor(item.isPurchased ? .mpSuccess : .mpTextTertiary)
            }
            .buttonStyle(.plain)

            // Item info
            VStack(alignment: .leading, spacing: MPSpacing.xs) {
                Text(item.ingredientName)
                    .font(.mpBody)
                    .strikethrough(item.isPurchased)
                    .foregroundColor(item.isPurchased ? .mpTextTertiary : .mpTextPrimary)

                HStack(spacing: MPSpacing.sm) {
                    if let displayAmount = item.displayAmount {
                        Text(displayAmount)
                            .font(.mpCaption)
                            .foregroundColor(.mpTextSecondary)
                    }

                    if !item.linkedRecipeIds.isEmpty {
                        Text("• \(item.recipeCountText)")
                            .font(.mpCaption)
                            .foregroundColor(.mpAccent)
                    }
                }
            }

            Spacer()
        }
        .padding(.vertical, MPSpacing.xs)
        .contentShape(Rectangle())
        .swipeActions(edge: .trailing) {
            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
            }
            
            Button(action: { showEditSheet = true }) {
                Label("Edit", systemImage: "pencil")
            }
            .tint(.orange)
        }
        .sheet(isPresented: $showEditSheet) {
            EditShoppingItemSheet(item: item)
        }
    }
}

// MARK: - Edit Shopping Item Sheet
struct EditShoppingItemSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    
    let item: ShoppingListItem
    
    @State private var ingredientName: String
    @State private var amount: Double
    @State private var unit: String
    @State private var aisle: String
    
    private let commonUnits = ["pcs", "g", "kg", "oz", "lb", "ml", "L", "cups", "tbsp", "tsp", "bunch", "can"]
    private let commonAisles = ["Produce", "Meat & Seafood", "Dairy", "Bakery", "Frozen", "Canned Goods", "Condiments", "Snacks", "Beverages", "Other"]
    
    init(item: ShoppingListItem) {
        self.item = item
        _ingredientName = State(initialValue: item.ingredientName)
        _amount = State(initialValue: item.amount ?? 1)
        _unit = State(initialValue: item.unit ?? "pcs")
        _aisle = State(initialValue: item.aisle ?? "Other")
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Item") {
                    TextField("Name", text: $ingredientName)
                    
                    HStack {
                        TextField("Amount", value: $amount, format: .number)
                            .keyboardType(.decimalPad)
                            .frame(width: 80)
                        
                        Picker("Unit", selection: $unit) {
                            ForEach(commonUnits, id: \.self) { u in
                                Text(u).tag(u)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                }
                
                Section("Organization") {
                    Picker("Aisle", selection: $aisle) {
                        ForEach(commonAisles, id: \.self) { a in
                            Text(a).tag(a)
                        }
                    }
                }
            }
            .navigationTitle("Edit Item")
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
                    .disabled(ingredientName.isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
    
    private func saveChanges() {
        item.ingredientName = ingredientName
        item.amount = amount
        item.unit = unit
        item.aisle = aisle
        
        try? modelContext.save()
    }
}

// MARK: - Compact Shopping Item (for inline display)
struct CompactShoppingItem: View {
    let item: ShoppingListItem

    var body: some View {
        HStack(spacing: MPSpacing.xs) {
            if item.isPurchased {
                Image(systemName: "checkmark")
                    .font(.mpCaption)
                    .foregroundColor(.mpSuccess)
            }

            Text(item.ingredientName)
                .font(.mpCaption)
                .strikethrough(item.isPurchased)

            if let displayAmount = item.displayAmount {
                Text("(\(displayAmount))")
                    .font(.system(size: 11))
                    .foregroundColor(.mpTextSecondary)
            }
        }
    }
}

#Preview {
    List {
        ShoppingItemRow(
            item: ShoppingListItem(
                ingredientName: "Chicken Breast",
                amount: 500,
                unit: "g",
                aisle: "Meat & Seafood"
            ),
            onToggle: {},
            onEdit: {},
            onDelete: {}
        )
        
        ShoppingItemRow(
            item: ShoppingListItem(
                ingredientName: "Tomatoes",
                amount: 6,
                unit: "pcs",
                aisle: "Produce"
            ),
            onToggle: {},
            onEdit: {},
            onDelete: {}
        )
        
        ShoppingItemRow(
            item: ShoppingListItem(
                ingredientName: "Olive Oil",
                amount: 1,
                unit: "bottle",
                aisle: "Condiments"
            ),
            onToggle: {},
            onEdit: {},
            onDelete: {}
        )
    }
}

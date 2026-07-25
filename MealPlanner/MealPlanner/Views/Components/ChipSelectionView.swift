import SwiftUI

struct ChipSelectionView<Item: Hashable>: View {
    let items: [Item]
    @Binding var selectedItems: Set<Item>
    var singleSelection: Binding<Item?>? = nil
    let itemLabel: (Item) -> String
    let itemIcon: (Item) -> String?
    var selectionHandler: ((Item, inout Set<Item>) -> Void)? = nil
    
    private let columns = [
        GridItem(.adaptive(minimum: 100), spacing: 12)
    ]
    
    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(items, id: \.self) { item in
                ChipButton(
                    label: itemLabel(item),
                    icon: itemIcon(item),
                    isSelected: isItemSelected(item)
                ) {
                    toggleSelection(item)
                }
            }
        }
    }
    
    private func toggleSelection(_ item: Item) {
        withAnimation(.easeInOut(duration: 0.2)) {
            if let handler = selectionHandler {
                var updated = selectedItems
                handler(item, &updated)
                selectedItems = updated
                singleSelection?.wrappedValue = updated.first
                return
            }

            if let singleSelection = singleSelection {
                selectedItems = [item]
                singleSelection.wrappedValue = item
                return
            } else {
                if selectedItems.contains(item) {
                    selectedItems.remove(item)
                } else {
                    selectedItems.insert(item)
                }
            }
        }
    }

    private func isItemSelected(_ item: Item) -> Bool {
        if let single = singleSelection?.wrappedValue {
            return single == item
        }
        return selectedItems.contains(item)
    }
}

struct ChipButton: View {
    let label: String
    let icon: String?
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.caption)
                }
                Text(label)
                    .font(.subheadline)
                    .fontWeight(isSelected ? .semibold : .regular)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(isSelected ? Color.accentColor : Color.gray.opacity(0.15))
            .foregroundColor(isSelected ? .white : .primary)
            .cornerRadius(AppConstants.chipCornerRadius)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Simple Chip View (non-interactive)
struct SimpleChip: View {
    let label: String
    var icon: String? = nil
    var color: Color = .accentColor
    var onDelete: (() -> Void)? = nil
    
    var body: some View {
        HStack(spacing: 6) {
            if let icon = icon {
                Text(icon)
                    .font(.caption)
            }
            
            Text(label)
                .font(.subheadline)
                .fontWeight(.medium)
            
            if let onDelete = onDelete {
                Button(action: onDelete) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.8))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(color)
        .foregroundColor(.white)
        .cornerRadius(AppConstants.chipCornerRadius)
    }
}

// MARK: - Preview
#Preview {
    VStack(spacing: 24) {
        ChipSelectionView(
            items: CuisineType.allCases,
            selectedItems: .constant([.indian, .italian]),
            itemLabel: { "\($0.icon) \($0.rawValue)" },
            itemIcon: { _ in nil }
        )
        
        HStack {
            SimpleChip(label: "Tomatoes", icon: "🍅")
            SimpleChip(label: "Onions", icon: "🧅", onDelete: {})
        }
    }
    .padding()
}

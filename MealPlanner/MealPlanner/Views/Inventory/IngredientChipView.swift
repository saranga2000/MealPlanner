import SwiftUI

struct IngredientChipView: View {
    let item: InventoryItem
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 4) {
                Text(item.category.icon)
                    .font(.title2)
                
                Text(item.name)
                    .font(.caption)
                    .fontWeight(.medium)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                
                if !item.quantity.isEmpty {
                    Text("\(item.quantity) \(item.unit)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                
                if item.isExpired {
                    Label("Expired", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundColor(.red)
                } else if item.isExpiringSoon {
                    Label("Expiring", systemImage: "clock")
                        .font(.caption2)
                        .foregroundColor(.orange)
                }
            }
            .frame(minWidth: 90, minHeight: 90)
            .padding(8)
            .background(chipBackgroundColor)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(borderColor, lineWidth: item.isExpired ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
    }
    
    private var chipBackgroundColor: Color {
        if item.isExpired {
            return Color.red.opacity(0.1)
        } else if item.isExpiringSoon {
            return Color.orange.opacity(0.1)
        }
        return Color.cardBackground
    }
    
    private var borderColor: Color {
        if item.isExpired {
            return Color.red.opacity(0.5)
        } else if item.isExpiringSoon {
            return Color.orange.opacity(0.5)
        }
        return Color.gray.opacity(0.2)
    }
}

// MARK: - Inventory Item Extension
extension InventoryItem {
    var isExpiringSoon: Bool {
        guard let expiry = expirationDate else { return false }
        let threeDaysFromNow = Calendar.current.date(byAdding: .day, value: 3, to: Date()) ?? Date()
        return expiry > Date() && expiry <= threeDaysFromNow
    }
}

// MARK: - Compact Chip for Selection
struct SelectableIngredientChip: View {
    let item: InventoryItem
    let isSelected: Bool
    let onToggle: () -> Void
    
    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 6) {
                Text(item.category.icon)
                    .font(.caption)
                
                Text(item.name)
                    .font(.caption)
                    .lineLimit(1)
                
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundColor(.green)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isSelected ? Color.accentColor.opacity(0.2) : Color.cardBackground)
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(isSelected ? Color.accentColor : Color.gray.opacity(0.2), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    VStack(spacing: 16) {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 8) {
            IngredientChipView(
                item: InventoryItem(
                    name: "Tomatoes",
                    category: .produce,
                    sourceType: .camera
                ),
                onTap: {}
            )
            
            IngredientChipView(
                item: InventoryItem(
                    name: "Chicken Breast",
                    category: .protein,
                    sourceType: .manual,
                    expirationDate: Date().addingTimeInterval(-86400)
                ),
                onTap: {}
            )
            
            IngredientChipView(
                item: InventoryItem(
                    name: "Milk",
                    category: .dairy,
                    sourceType: .camera,
                    expirationDate: Date().addingTimeInterval(86400 * 2)
                ),
                onTap: {}
            )
        }
        .padding()
    }
}

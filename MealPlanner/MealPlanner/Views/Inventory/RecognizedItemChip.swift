import SwiftUI

struct RecognizedItemChip: View {
    let item: RecognizedItem
    let isSelected: Bool
    let onToggle: () -> Void
    
    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 6) {
                // Category icon or checkmark
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                } else {
                    Text(item.category.icon)
                }
                
                // Item name
                Text(item.name)
                    .font(.subheadline)
                    .fontWeight(.medium)
                
                // Confidence indicator
                ConfidenceDot(confidence: Double(item.confidence))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(isSelected ? Color.green.opacity(0.2) : Color.white.opacity(0.15))
            .foregroundColor(isSelected ? .green : .white)
            .cornerRadius(20)
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .stroke(isSelected ? Color.green : Color.white.opacity(0.3), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Confidence Dot
struct ConfidenceDot: View {
    let confidence: Double
    
    var body: some View {
        Circle()
            .fill(confidenceColor)
            .frame(width: 8, height: 8)
    }
    
    private var confidenceColor: Color {
        if confidence > 0.8 {
            return .green
        } else if confidence > 0.6 {
            return .orange
        } else {
            return .red
        }
    }
}

// MARK: - Editable Recognized Item Chip
struct EditableRecognizedItemChip: View {
    @Binding var item: RecognizedItem
    let onDelete: () -> Void
    
    @State private var isEditing = false
    @State private var editedName: String
    
    init(item: Binding<RecognizedItem>, onDelete: @escaping () -> Void) {
        self._item = item
        self.onDelete = onDelete
        self._editedName = State(initialValue: item.wrappedValue.name)
    }
    
    var body: some View {
        HStack(spacing: 8) {
            Text(item.category.icon)
            
            if isEditing {
                TextField("Name", text: $editedName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 100)
                    .onSubmit {
                        item.name = editedName
                        isEditing = false
                    }
            } else {
                Text(item.name)
                    .font(.subheadline)
                    .onTapGesture {
                        isEditing = true
                    }
            }
            
            Button(action: onDelete) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.gray)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.cardBackground)
        .cornerRadius(16)
    }
}

// MARK: - Recognized Items List
struct RecognizedItemsList: View {
    @Binding var items: [RecognizedItem]
    @Binding var selectedItems: Set<UUID>
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Detected Items")
                    .font(.headline)
                
                Spacer()
                
                Button(selectedItems.count == items.count ? "Deselect All" : "Select All") {
                    if selectedItems.count == items.count {
                        selectedItems.removeAll()
                    } else {
                        selectedItems = Set(items.map { $0.id })
                    }
                }
                .font(.caption)
            }
            
            ForEach(items) { item in
                HStack {
                    Button {
                        if selectedItems.contains(item.id) {
                            selectedItems.remove(item.id)
                        } else {
                            selectedItems.insert(item.id)
                        }
                    } label: {
                        Image(systemName: selectedItems.contains(item.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(selectedItems.contains(item.id) ? .green : .gray)
                    }
                    
                    Text(item.category.icon)
                    
                    Text(item.name)
                        .font(.subheadline)
                    
                    Spacer()
                    
                    HStack(spacing: 4) {
                        ConfidenceDot(confidence: Double(item.confidence))
                        Text("\(Int(item.confidence * 100))%")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding()
        .background(Color.cardBackground)
        .cornerRadius(12)
    }
}

#Preview {
    ZStack {
        Color.gray.opacity(0.8)
        
        VStack(spacing: 16) {
            HStack {
                RecognizedItemChip(
                    item: RecognizedItem(name: "Tomatoes", confidence: 0.92, boundingBox: .zero, category: .produce),
                    isSelected: true,
                    onToggle: {}
                )
                
                RecognizedItemChip(
                    item: RecognizedItem(name: "Chicken", confidence: 0.78, boundingBox: .zero, category: .protein),
                    isSelected: false,
                    onToggle: {}
                )
                
                RecognizedItemChip(
                    item: RecognizedItem(name: "Unknown", confidence: 0.45, boundingBox: .zero, category: .other),
                    isSelected: false,
                    onToggle: {}
                )
            }
        }
        .padding()
    }
}

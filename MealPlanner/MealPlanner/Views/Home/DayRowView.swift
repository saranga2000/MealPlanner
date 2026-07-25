import SwiftUI

struct DayRowView: View {
    let date: Date
    let meals: [PlannedMeal]
    let isExpanded: Bool
    let onTap: () -> Void
    let onMealComplete: (PlannedMeal) -> Void
    var onAddMeal: ((MealType) -> Void)?
    
    private var hasMeals: Bool {
        !meals.isEmpty
    }
    
    private var completedCount: Int {
        meals.filter { $0.isCompleted }.count
    }
    
    private var isPast: Bool {
        Calendar.current.compare(date, to: Date(), toGranularity: .day) == .orderedAscending
    }
    
    private var missingMealTypes: [MealType] {
        let existingTypes = Set(meals.map { $0.mealType })
        return [.breakfast, .lunch, .dinner].filter { !existingTypes.contains($0) }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            Button(action: onTap) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(date.fullDayName)
                            .font(.headline)
                            .foregroundColor(date.isToday ? .accentColor : .primary)
                        
                        Text(date.formattedDate)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    Spacer()
                    
                    // Meal indicators
                    HStack(spacing: 8) {
                        ForEach([MealType.breakfast, .lunch, .dinner], id: \.self) { mealType in
                            if let meal = meals.first(where: { $0.mealType == mealType }) {
                                MealIndicator(
                                    mealType: mealType,
                                    isCompleted: meal.isCompleted
                                )
                            } else {
                                MealIndicator(
                                    mealType: mealType,
                                    isEmpty: true
                                )
                            }
                        }
                    }
                    
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding()
                .background(date.isToday ? Color.accentColor.opacity(0.1) : Color.cardBackground)
                .cornerRadius(isExpanded ? 12 : 12)
            }
            .buttonStyle(.plain)
            
            // Expanded content
            if isExpanded {
                VStack(spacing: 8) {
                    if hasMeals {
                        ForEach(meals.sorted { $0.mealType.sortOrder < $1.mealType.sortOrder }) { meal in
                            MealCardView(
                                meal: meal,
                                isPast: isPast,
                                onToggleComplete: { onMealComplete(meal) }
                            )
                        }
                    }
                    
                    // Add meal buttons for missing meal types
                    if !isPast || date.isToday, let addMeal = onAddMeal {
                        if !missingMealTypes.isEmpty {
                            VStack(spacing: 8) {
                                if meals.isEmpty {
                                    Text("No meals planned")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                        .padding(.top, 8)
                                }
                                
                                HStack(spacing: 12) {
                                    ForEach(missingMealTypes, id: \.self) { mealType in
                                        Button {
                                            addMeal(mealType)
                                        } label: {
                                            HStack(spacing: 6) {
                                                Text(mealType.emoji)
                                                Text("Add \(mealType.rawValue)")
                                                    .font(.caption)
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(mealType.color.opacity(0.15))
                                            .foregroundColor(mealType.color)
                                            .cornerRadius(8)
                                        }
                                    }
                                }
                                .padding(.vertical, 8)
                            }
                        }
                    } else if meals.isEmpty {
                        EmptyMealsView(date: date, onAddMeal: nil)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 12)
                .background(Color.cardBackground)
                .cornerRadius(12, corners: [.bottomLeft, .bottomRight])
            }
        }
        .background(Color.cardBackground)
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
        .opacity(isPast && !date.isToday ? 0.7 : 1)
    }
}

// MARK: - Meal Indicator
struct MealIndicator: View {
    let mealType: MealType
    var isCompleted: Bool = false
    var isEmpty: Bool = false
    
    var body: some View {
        ZStack {
            Circle()
                .fill(isEmpty ? Color.gray.opacity(0.2) : mealType.color.opacity(isCompleted ? 1 : 0.3))
                .frame(width: 24, height: 24)
            
            if isCompleted {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.white)
            } else if !isEmpty {
                Text(mealType.shortName)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(mealType.color)
            }
        }
    }
}

// MARK: - Empty Meals View
struct EmptyMealsView: View {
    let date: Date
    var onAddMeal: ((MealType) -> Void)?
    
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "fork.knife")
                .font(.title)
                .foregroundColor(.secondary)
            
            Text("No meals planned")
                .font(.subheadline)
                .foregroundColor(.secondary)
            
            if let addMeal = onAddMeal {
                HStack(spacing: 8) {
                    ForEach([MealType.breakfast, .lunch, .dinner], id: \.self) { mealType in
                        Button {
                            addMeal(mealType)
                        } label: {
                            Text("Add \(mealType.rawValue)")
                                .font(.caption)
                                .foregroundColor(.accentColor)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

// MARK: - MealType Extension
extension MealType {
    var color: Color {
        switch self {
        case .breakfast: return .orange
        case .lunch: return .green
        case .dinner: return .indigo
        case .snack: return .purple
        }
    }
    
    var shortName: String {
        switch self {
        case .breakfast: return "B"
        case .lunch: return "L"
        case .dinner: return "D"
        case .snack: return "S"
        }
    }
}

#Preview {
    VStack {
        DayRowView(
            date: Date(),
            meals: [
                PlannedMeal(
                    date: Date(),
                    mealType: .breakfast,
                    recipe: Recipe(title: "Avocado Toast", sourceType: .aiGenerated)
                ),
                PlannedMeal(
                    date: Date(),
                    mealType: .lunch,
                    recipe: Recipe(title: "Caesar Salad", sourceType: .aiGenerated)
                )
            ],
            isExpanded: true,
            onTap: {},
            onMealComplete: { _ in },
            onAddMeal: { _ in }
        )
        
        DayRowView(
            date: Date().addingTimeInterval(86400),
            meals: [],
            isExpanded: false,
            onTap: {},
            onMealComplete: { _ in },
            onAddMeal: { _ in }
        )
    }
    .padding()
}

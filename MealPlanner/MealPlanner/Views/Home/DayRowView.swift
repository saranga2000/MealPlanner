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

    private var dailyCalories: Int? {
        let cals = meals.compactMap { $0.recipe?.caloriesPerServing }
        return cals.isEmpty ? nil : Int(cals.reduce(0, +))
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            Button(action: onTap) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(date.fullDayName)
                            .font(.mpHeadline)
                            .foregroundStyle(date.isToday ? Color.mpPrimary : Color.mpTextPrimary)

                        HStack(spacing: MPSpacing.sm) {
                            Text(date.formattedDate)
                                .font(.mpCaption)
                                .foregroundStyle(Color.mpTextSecondary)

                            if let cal = dailyCalories {
                                HStack(spacing: 2) {
                                    Image(systemName: "flame.fill")
                                        .font(.caption2)
                                    Text("\(cal) cal")
                                        .font(.mpCaptionBold)
                                }
                                .foregroundStyle(Color.mpCalorie)
                            }
                        }
                    }

                    Spacer()

                    // Meal indicators
                    HStack(spacing: MPSpacing.sm) {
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
                        .foregroundStyle(Color.mpTextTertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(MPSpacing.md)
                .background(date.isToday ? Color.mpPrimary.opacity(0.08) : Color.mpSurface)
                .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
            }
            .buttonStyle(.plain)

            // Expanded content
            if isExpanded {
                VStack(spacing: MPSpacing.sm) {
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
                            VStack(spacing: MPSpacing.sm) {
                                if meals.isEmpty {
                                    Text("No meals planned")
                                        .font(.mpSubheadline)
                                        .foregroundStyle(Color.mpTextSecondary)
                                        .padding(.top, MPSpacing.sm)
                                }

                                HStack(spacing: MPSpacing.md) {
                                    ForEach(missingMealTypes, id: \.self) { mealType in
                                        Button {
                                            addMeal(mealType)
                                        } label: {
                                            HStack(spacing: 6) {
                                                Text(mealType.emoji)
                                                Text("Add \(mealType.rawValue)")
                                                    .font(.mpCaption)
                                            }
                                            .padding(.horizontal, MPSpacing.md)
                                            .padding(.vertical, MPSpacing.sm)
                                            .background(mealType.color.opacity(0.15))
                                            .foregroundStyle(mealType.color)
                                            .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))
                                        }
                                    }
                                }
                                .padding(.vertical, MPSpacing.sm)
                            }
                        }
                    } else if meals.isEmpty {
                        EmptyMealsView(date: date, onAddMeal: nil)
                    }
                }
                .padding(.horizontal, MPSpacing.md)
                .padding(.bottom, MPSpacing.md)
                .background(Color.mpSurface)
                .clipShape(
                    .rect(
                        topLeadingRadius: 0,
                        bottomLeadingRadius: MPCornerRadius.medium,
                        bottomTrailingRadius: MPCornerRadius.medium,
                        topTrailingRadius: 0
                    )
                )
            }
        }
        .background(Color.mpSurface)
        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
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
                .fill(isEmpty ? Color.mpTextTertiary.opacity(0.2) : mealType.color.opacity(isCompleted ? 1 : 0.3))
                .frame(width: 24, height: 24)

            if isCompleted {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
            } else if !isEmpty {
                Text(mealType.shortName)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(mealType.color)
            }
        }
    }
}

// MARK: - Empty Meals View
struct EmptyMealsView: View {
    let date: Date
    var onAddMeal: ((MealType) -> Void)?

    var body: some View {
        VStack(spacing: MPSpacing.sm) {
            Image(systemName: "fork.knife")
                .font(.title)
                .foregroundStyle(Color.mpTextTertiary)

            Text("No meals planned")
                .font(.mpSubheadline)
                .foregroundStyle(Color.mpTextSecondary)

            if let addMeal = onAddMeal {
                HStack(spacing: MPSpacing.sm) {
                    ForEach([MealType.breakfast, .lunch, .dinner], id: \.self) { mealType in
                        Button {
                            addMeal(mealType)
                        } label: {
                            Text("Add \(mealType.rawValue)")
                                .font(.mpCaption)
                                .foregroundStyle(Color.mpPrimary)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, MPSpacing.lg)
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
    .background(Color.mpBackground)
}

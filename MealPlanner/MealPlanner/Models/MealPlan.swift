import Foundation
import SwiftData

// MARK: - Meal Type
enum MealType: String, Codable, CaseIterable, Identifiable {
    case breakfast = "Breakfast"
    case lunch = "Lunch"
    case dinner = "Dinner"
    case snack = "Snack"
    
    var id: String { rawValue }
    
    var icon: String {
        switch self {
        case .breakfast: return "sunrise"
        case .lunch: return "sun.max"
        case .dinner: return "moon.stars"
        case .snack: return "takeoutbag.and.cup.and.straw"
        }
    }
    
    var emoji: String {
        switch self {
        case .breakfast: return "🌅"
        case .lunch: return "☀️"
        case .dinner: return "🌙"
        case .snack: return "🍿"
        }
    }
}

// MARK: - Planned Meal Model
@Model
final class PlannedMeal {
    var id: UUID
    var date: Date
    var mealTypeRaw: String
    var servings: Int
    var isCompleted: Bool
    var isEatingOut: Bool
    var notes: String?
    
    @Relationship
    var recipe: Recipe?
    
    @Relationship(inverse: \MealPlan.meals)
    var mealPlan: MealPlan?
    
    init(
        date: Date,
        mealType: MealType,
        servings: Int = 4,
        recipe: Recipe? = nil,
        isEatingOut: Bool = false
    ) {
        self.id = UUID()
        self.date = date
        self.mealTypeRaw = mealType.rawValue
        self.servings = servings
        self.isCompleted = false
        self.isEatingOut = isEatingOut
        self.recipe = recipe
    }
    
    var mealType: MealType {
        get {
            MealType(rawValue: mealTypeRaw) ?? .lunch
        }
        set {
            mealTypeRaw = newValue.rawValue
        }
    }
}

// MARK: - Meal Plan Model
@Model
final class MealPlan {
    var id: UUID
    var weekStartDate: Date
    var createdAt: Date
    var updatedAt: Date
    
    @Relationship(deleteRule: .cascade)
    var meals: [PlannedMeal]
    
    init(weekStartDate: Date) {
        self.id = UUID()
        self.weekStartDate = weekStartDate.startOfWeek
        self.createdAt = Date()
        self.updatedAt = Date()
        self.meals = []
    }
    
    var weekEndDate: Date {
        Calendar.current.date(byAdding: .day, value: 6, to: weekStartDate) ?? weekStartDate
    }
    
    var weekDateRange: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        let start = formatter.string(from: weekStartDate)
        let end = formatter.string(from: weekEndDate)
        let year = Calendar.current.component(.year, from: weekStartDate)
        return "\(start) - \(end), \(year)"
    }
    
    func meals(for date: Date) -> [PlannedMeal] {
        meals.filter { Calendar.current.isDate($0.date, inSameDayAs: date) }
    }
    
    func meal(for date: Date, type: MealType) -> PlannedMeal? {
        meals.first { 
            Calendar.current.isDate($0.date, inSameDayAs: date) && $0.mealType == type
        }
    }
    
    func daysInWeek() -> [Date] {
        (0..<7).compactMap { 
            Calendar.current.date(byAdding: .day, value: $0, to: weekStartDate)
        }
    }
}

// MARK: - Date Extension for Week Calculation (specific to MealPlan)
extension Date {
    var endOfWeek: Date {
        Calendar.current.date(byAdding: .day, value: 6, to: startOfWeek) ?? self
    }
    
    var dayOfWeek: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE"
        return formatter.string(from: self)
    }
    
    var monthAndDay: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter.string(from: self)
    }
}

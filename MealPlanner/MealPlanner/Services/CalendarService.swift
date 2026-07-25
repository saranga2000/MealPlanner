import Foundation
#if canImport(SwiftData) && canImport(EventKit)
import EventKit

// MARK: - Calendar Service
final class CalendarService {
    private let eventStore = EKEventStore()
    private let calendarName = "MealPlanner"
    
    func exportMealPlan(_ mealPlan: MealPlan) async throws {
        let authorized = try await requestAccess()
        guard authorized else {
            throw AppError.permissionDenied
        }
        let calendar = try findOrCreateCalendar()
        try clearExistingEvents(for: mealPlan, calendar: calendar)
        try createEvents(for: mealPlan, in: calendar)
    }
    
    // MARK: - Access
    private func requestAccess() async throws -> Bool {
        if #available(iOS 17.0, *) {
            return try await eventStore.requestWriteOnlyAccessToEvents()
        } else {
            return try await eventStore.requestAccess(to: .event)
        }
    }
    
    // MARK: - Event Creation
    private func createEvents(for mealPlan: MealPlan, in calendar: EKCalendar) throws {
        for meal in mealPlan.meals where !meal.isEatingOut {
            let event = EKEvent(eventStore: eventStore)
            event.calendar = calendar
            event.title = meal.recipe?.title ?? "Meal"
            let start = startDate(for: meal)
            event.startDate = start
            event.endDate = start.addingTimeInterval(60 * 60) // 1 hour block
            if let recipe = meal.recipe {
                event.notes = "Servings: \(meal.servings)\nCuisine: \(recipe.cuisineType?.rawValue ?? "")\nDietary: \(recipe.dietaryInfo.map { $0.rawValue }.joined(separator: ", "))"
            }
            try eventStore.save(event, span: .thisEvent, commit: false)
        }
        try eventStore.commit()
    }
    
    private func startDate(for meal: PlannedMeal) -> Date {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: meal.date)
        let hour: Int
        switch meal.mealType {
        case .breakfast: hour = 8
        case .lunch: hour = 13
        case .dinner: hour = 19
        case .snack: hour = 15
        }
        components.hour = hour
        components.minute = 0
        return calendar.date(from: components) ?? meal.date
    }
    
    // MARK: - Calendar helpers
    private func findOrCreateCalendar() throws -> EKCalendar {
        if let existing = eventStore.calendars(for: .event).first(where: { $0.title == calendarName }) {
            return existing
        }
        let calendar = EKCalendar(for: .event, eventStore: eventStore)
        calendar.title = calendarName
        if let source = eventStore.defaultCalendarForNewEvents?.source {
            calendar.source = source
        } else if let localSource = eventStore.sources.first(where: { $0.sourceType == .local }) {
            calendar.source = localSource
        } else if let first = eventStore.sources.first {
            calendar.source = first
        }
        try eventStore.saveCalendar(calendar, commit: true)
        return calendar
    }
    
    private func clearExistingEvents(for mealPlan: MealPlan, calendar: EKCalendar) throws {
        let start = mealPlan.weekStartDate
        let end = mealPlan.weekEndDate
        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: [calendar])
        let events = eventStore.events(matching: predicate)
        for event in events {
            try eventStore.remove(event, span: .thisEvent, commit: false)
        }
        try eventStore.commit()
    }
}

#endif

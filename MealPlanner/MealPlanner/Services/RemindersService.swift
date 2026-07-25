import Foundation
import EventKit

// MARK: - Reminders Service
final class RemindersService: ObservableObject {
    private let eventStore = EKEventStore()
    
    // MARK: - Request Access
    
    func requestAccess() async throws -> Bool {
        if #available(iOS 17.0, *) {
            return try await eventStore.requestFullAccessToReminders()
        } else {
            return try await eventStore.requestAccess(to: .reminder)
        }
    }
    
    // MARK: - Export to Reminders
    
    func exportToReminders(items: [ShoppingListItem], listName: String = "Grocery Shopping") async throws {
        let hasAccess = try await requestAccess()
        guard hasAccess else {
            throw AppError.permissionDenied
        }
        
        // Find or create the list
        let list = try findOrCreateList(named: listName)
        
        // Add items as reminders
        for item in items where !item.isPurchased {
            let reminder = EKReminder(eventStore: eventStore)
            reminder.title = item.ingredientName
            
            if let amount = item.displayAmount {
                reminder.notes = "Amount: \(amount)"
            }
            
            reminder.calendar = list
            
            try eventStore.save(reminder, commit: false)
        }
        
        try eventStore.commit()
    }
    
    // MARK: - Generate Shareable Text
    
    func generateShareableText(items: [ShoppingListItem], title: String = "Shopping List") -> String {
        let categorized = ShoppingListCategory.categorize(items.filter { !$0.isPurchased })
        
        var text = "📝 \(title)\n"
        text += String(repeating: "─", count: 20) + "\n\n"
        
        for category in categorized {
            text += "\(category.icon) \(category.name)\n"
            for item in category.items {
                let checkbox = item.isPurchased ? "☑" : "☐"
                var line = "\(checkbox) \(item.ingredientName)"
                if let amount = item.displayAmount {
                    line += " (\(amount))"
                }
                text += "  \(line)\n"
            }
            text += "\n"
        }
        
        return text
    }
    
    // MARK: - Private Methods
    
    private func findOrCreateList(named name: String) throws -> EKCalendar {
        // Try to find existing list
        let calendars = eventStore.calendars(for: .reminder)
        if let existing = calendars.first(where: { $0.title == name }) {
            return existing
        }
        
        // Create new list
        let newList = EKCalendar(for: .reminder, eventStore: eventStore)
        newList.title = name
        
        // Find a source for the calendar
        if let source = eventStore.defaultCalendarForNewReminders()?.source {
            newList.source = source
        } else if let source = eventStore.sources.first(where: { $0.sourceType == .local }) {
            newList.source = source
        } else if let source = eventStore.sources.first {
            newList.source = source
        } else {
            throw AppError.apiError("No calendar source available")
        }
        
        try eventStore.saveCalendar(newList, commit: true)
        return newList
    }
}

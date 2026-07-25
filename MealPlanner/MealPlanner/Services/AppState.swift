import Foundation
import SwiftUI
import SwiftData

@MainActor
final class AppState: ObservableObject {
    // Week navigation
    @Published var currentWeekStart: Date = Date().startOfWeek

    // UI state
    @Published var isProcessing = false
    @Published var currentTask: String?
    @Published var errorMessage: String?
    @Published var showError = false

    // MARK: - Week Navigation

    func previousWeek() {
        if let newDate = Calendar.current.date(byAdding: .weekOfYear, value: -1, to: currentWeekStart) {
            currentWeekStart = newDate
        }
    }

    func nextWeek() {
        if let newDate = Calendar.current.date(byAdding: .weekOfYear, value: 1, to: currentWeekStart) {
            currentWeekStart = newDate
        }
    }

    func goToCurrentWeek() {
        currentWeekStart = Date().startOfWeek
    }

    // MARK: - Inventory

    func addToInventory(
        _ items: [RecognizedItem],
        context: ModelContext
    ) async throws {
        isProcessing = true
        currentTask = "Adding to inventory..."
        defer {
            isProcessing = false
            currentTask = nil
        }

        for item in items where item.isSelected {
            let inventoryItem = InventoryItem(
                name: item.name,
                category: item.category,
                confidenceScore: item.confidence,
                sourceType: .camera
            )
            context.insert(inventoryItem)
        }

        try context.save()
    }

    // MARK: - Error Handling

    func showError(_ message: String) {
        errorMessage = message
        showError = true
    }

    func clearError() {
        errorMessage = nil
        showError = false
    }
}

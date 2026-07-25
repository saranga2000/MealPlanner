import Foundation
#if canImport(SwiftData)
import SwiftData

/// Seeds the local recipe store with placeholder recipes when none exist.
/// Downloads real recipes from external sources and seeds the store when empty.
enum RecipePreloader {
    static func preloadIfNeeded(modelContainer: ModelContainer) async {
        let seeder = ExternalRecipeSeeder()
        await seeder.seedIfNeeded(modelContainer: modelContainer)
    }
}

#endif

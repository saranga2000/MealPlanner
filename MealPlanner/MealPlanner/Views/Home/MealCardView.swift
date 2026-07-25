import SwiftUI

struct MealCardView: View {
    let meal: PlannedMeal
    let isPast: Bool
    let onToggleComplete: () -> Void
    
    @State private var showDetail = false
    
    var body: some View {
        if meal.isEatingOut {
            eatingOutCard
        } else {
            regularMealCard
        }
    }
    
    // MARK: - Eating Out Card
    private var eatingOutCard: some View {
        HStack(spacing: 12) {
            // Meal type indicator
            VStack {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 8, height: 8)
                
                Rectangle()
                    .fill(Color.orange.opacity(0.3))
                    .frame(width: 2)
            }
            .frame(height: 60)
            
            // Content
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(meal.mealType.rawValue.capitalized)
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundColor(.orange)
                        .textCase(.uppercase)
                    
                    Spacer()
                    
                    if meal.isCompleted {
                        Label("Done", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                }
                
                HStack(spacing: 8) {
                    Image(systemName: "fork.knife.circle.fill")
                        .font(.title3)
                        .foregroundColor(.orange)
                    
                    Text("Eating Out")
                        .font(.headline)
                        .strikethrough(meal.isCompleted)
                        .foregroundColor(meal.isCompleted ? .secondary : .primary)
                }
            }
            
            Spacer()
            
            // Completion button
            Button(action: onToggleComplete) {
                Image(systemName: meal.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundColor(meal.isCompleted ? .green : .gray)
            }
        }
        .padding()
        .background(Color.orange.opacity(0.1))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.orange.opacity(0.3), lineWidth: 1)
        )
    }
    
    // MARK: - Regular Meal Card
    private var regularMealCard: some View {
        HStack(spacing: 12) {
            // Recipe thumbnail
            if let recipe = meal.recipe {
                let imageURL = recipe.imageURL ?? RecipeImageURLs.getImageURL(for: recipe.title, cuisine: recipe.cuisineType)
                CachedAsyncImage(url: imageURL) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(meal.mealType.color.opacity(0.2))
                        .overlay(
                            Image(systemName: "fork.knife")
                                .foregroundColor(meal.mealType.color)
                        )
                }
                .frame(width: 60, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                // Meal type indicator (fallback when no recipe)
                VStack {
                    Circle()
                        .fill(meal.mealType.color)
                        .frame(width: 8, height: 8)
                    
                    Rectangle()
                        .fill(meal.mealType.color.opacity(0.3))
                        .frame(width: 2)
                }
                .frame(height: 80)
            }
            
            // Content
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(meal.mealType.rawValue.capitalized)
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundColor(meal.mealType.color)
                        .textCase(.uppercase)
                    
                    Spacer()
                    
                    if meal.isCompleted {
                        Label("Done", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                }
                
                Text(meal.recipe?.title ?? "No recipe")
                    .font(.headline)
                    .lineLimit(2)
                    .strikethrough(meal.isCompleted)
                    .foregroundColor(meal.isCompleted ? .secondary : .primary)
                
                HStack(spacing: 12) {
                    if let recipe = meal.recipe {
                        Label("\(recipe.servings)", systemImage: "person.2")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        Label("\(recipe.prepTimeMinutes + recipe.cookTimeMinutes) min", systemImage: "clock")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        if let cuisineType = recipe.cuisineType {
                            Text(cuisineType.rawValue)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            
            Spacer()
            
            // Action buttons
            VStack(spacing: 8) {
                Button(action: onToggleComplete) {
                    Image(systemName: meal.isCompleted ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundColor(meal.isCompleted ? .green : .gray)
                }
                
                Button {
                    showDetail = true
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding()
        .background(Color.cardBackground.opacity(0.5))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(meal.mealType.color.opacity(0.2), lineWidth: 1)
        )
        .sheet(isPresented: $showDetail) {
            if let recipe = meal.recipe {
                NavigationStack {
                    RecipeDetailView(recipe: recipe)
                }
            }
        }
    }
}

// MARK: - Compact Meal Card (for overview)
struct CompactMealCard: View {
    let meal: PlannedMeal
    
    var body: some View {
        HStack(spacing: 8) {
            // Small thumbnail
            if let recipe = meal.recipe {
                let imageURL = recipe.imageURL ?? RecipeImageURLs.getImageURL(for: recipe.title, cuisine: recipe.cuisineType)
                CachedAsyncImage(url: imageURL) {
                    Circle()
                        .fill(meal.mealType.color.opacity(0.2))
                }
                .frame(width: 28, height: 28)
                .clipShape(Circle())
            } else {
                Circle()
                    .fill(meal.mealType.color)
                    .frame(width: 8, height: 8)
            }
            
            Text(meal.recipe?.title ?? "No recipe")
                .font(.subheadline)
                .lineLimit(1)
            
            Spacer()
            
            if meal.isCompleted {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundColor(.green)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(Color.cardBackground)
        .cornerRadius(8)
    }
}

// MARK: - Meal Type Picker
struct MealTypePicker: View {
    @Binding var selectedType: MealType
    
    var body: some View {
        HStack(spacing: 8) {
            ForEach(MealType.allCases, id: \.self) { type in
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        selectedType = type
                    }
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(type.color)
                            .frame(width: 8, height: 8)
                        
                        Text(type.rawValue.capitalized)
                            .font(.subheadline)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(selectedType == type ? type.color.opacity(0.2) : Color.cardBackground)
                    .cornerRadius(20)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20)
                            .stroke(selectedType == type ? type.color : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

#Preview {
    VStack(spacing: 16) {
        MealCardView(
            meal: PlannedMeal(
                date: Date(),
                mealType: .lunch,
                recipe: Recipe(
                    title: "Mediterranean Chicken Salad with Feta",
                    sourceType: .spoonacular,
                    instructions: ["Cook chicken", "Prepare salad", "Add feta"]
                )
            ),
            isPast: false,
            onToggleComplete: {}
        )
        
        MealCardView(
            meal: PlannedMeal(
                date: Date(),
                mealType: .breakfast,
                recipe: Recipe(
                    title: "Avocado Toast",
                    sourceType: .aiGenerated
                )
            ),
            isPast: true,
            onToggleComplete: {}
        )
    }
    .padding()
}

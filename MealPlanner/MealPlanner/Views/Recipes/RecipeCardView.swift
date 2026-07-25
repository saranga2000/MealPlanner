import SwiftUI

struct RecipeCardView: View {
    let recipe: Recipe
    let isFavorite: Bool
    let onTap: () -> Void
    let onToggleFavorite: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                // Image placeholder or actual image
                ZStack {
                    Rectangle()
                        .fill(Color.gray.opacity(0.2))
                    
                    if let imageURL = recipe.imageURL, let url = URL(string: imageURL) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                            case .failure:
                                imagePlaceholder
                            case .empty:
                                ProgressView()
                            @unknown default:
                                imagePlaceholder
                            }
                        }
                    } else {
                        imagePlaceholder
                    }
                    
                    // Source badge
                    VStack {
                        HStack {
                            favoriteButton
                            Spacer()
                            if recipe.youtubeVideoId != nil {
                                Image(systemName: "play.circle.fill")
                                    .font(.title2)
                                    .foregroundColor(.white)
                                    .shadow(radius: 2)
                                    .padding(8)
                            }
                            SourceBadge(source: recipe.sourceType)
                                .padding(8)
                        }
                        Spacer()
                    }
                }
                .frame(height: 120)
                .clipped()
                .cornerRadius(12, corners: [.topLeft, .topRight])
                
                // Content
                VStack(alignment: .leading, spacing: 4) {
                    Text(recipe.title)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    
                    HStack(spacing: 8) {
                        Label("\(recipe.prepTimeMinutes + recipe.cookTimeMinutes) min", systemImage: "clock")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        Label("\(recipe.servings)", systemImage: "person.2")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    if let cuisine = recipe.cuisineType {
                        Text(cuisine.rawValue)
                            .font(.caption2)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.1))
                            .foregroundColor(.accentColor)
                            .cornerRadius(4)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .background(Color.cardBackground)
            .cornerRadius(12)
            .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
    }

    private var favoriteButton: some View {
        Button(action: onToggleFavorite) {
            Image(systemName: isFavorite ? "heart.fill" : "heart")
                .font(.caption)
                .foregroundColor(isFavorite ? .red : .white)
                .padding(6)
                .background(Color.black.opacity(0.25))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
    }
    
    private var imagePlaceholder: some View {
        VStack {
            Image(systemName: "fork.knife")
                .font(.title)
                .foregroundColor(.gray)
        }
    }
}

// MARK: - Source Badge
struct SourceBadge: View {
    let source: RecipeSourceType
    
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: iconName)
                .font(.caption2)
            
            Text(source.displayName)
                .font(.caption2)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(backgroundColor.opacity(0.9))
        .foregroundColor(.white)
        .cornerRadius(4)
    }
    
    private var iconName: String {
        switch source {
        case .mealDB: return "book.closed"
        case .spoonacular: return "globe"
        case .myPlate: return "fork.knife.circle"
        case .aiGenerated: return "sparkles"
        case .userCreated: return "person"
        }
    }
    
    private var backgroundColor: Color {
        switch source {
        case .mealDB: return .orange
        case .spoonacular: return .blue
        case .myPlate: return .pink
        case .aiGenerated: return .purple
        case .userCreated: return .green
        }
    }
}

// MARK: - Compact Recipe Card (for lists)
struct CompactRecipeCard: View {
    let recipe: Recipe
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                // Thumbnail
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.gray.opacity(0.2))
                    
                    if let imageURL = recipe.imageURL, let url = URL(string: imageURL) {
                        AsyncImage(url: url) { image in
                            image.resizable().aspectRatio(contentMode: .fill)
                        } placeholder: {
                            Image(systemName: "fork.knife")
                                .foregroundColor(.gray)
                        }
                    } else {
                        Image(systemName: "fork.knife")
                            .foregroundColor(.gray)
                    }
                }
                .frame(width: 60, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                
                // Info
                VStack(alignment: .leading, spacing: 4) {
                    Text(recipe.title)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .lineLimit(2)
                    
                    HStack(spacing: 8) {
                        Label("\(recipe.totalTimeMinutes) min", systemImage: "clock")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        SourceBadge(source: recipe.sourceType)
                    }
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding()
            .background(Color.cardBackground)
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Recipe extension for total time
extension Recipe {
    var totalTime: Int {
        prepTimeMinutes + cookTimeMinutes
    }
}

#Preview {
    VStack(spacing: 16) {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160))], spacing: 16) {
            RecipeCardView(
                recipe: Recipe(
                    title: "Mediterranean Chicken Salad",
                    sourceType: .spoonacular,
                    prepTimeMinutes: 15,
                    cookTimeMinutes: 25,
                    cuisineType: .mediterranean
                ),
                isFavorite: true,
                onTap: {},
                onToggleFavorite: {}
            )
            
            RecipeCardView(
                recipe: Recipe(
                    title: "Quick Pasta Primavera",
                    sourceType: .aiGenerated,
                    prepTimeMinutes: 10,
                    cookTimeMinutes: 20,
                    cuisineType: .italian
                ),
                isFavorite: false,
                onTap: {},
                onToggleFavorite: {}
            )
        }
        
        CompactRecipeCard(
            recipe: Recipe(
                title: "Grilled Salmon with Lemon",
                sourceType: .userCreated,
                prepTimeMinutes: 10,
                cookTimeMinutes: 15
            ),
            onTap: {}
        )
    }
    .padding()
}

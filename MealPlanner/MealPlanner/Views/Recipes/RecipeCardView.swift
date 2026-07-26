import SwiftUI

struct RecipeCardView: View {
    let recipe: Recipe
    let isFavorite: Bool
    let onTap: () -> Void
    let onToggleFavorite: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 0) {
                // Food photo — 16:10 aspect ratio, fills 60% of card
                ZStack(alignment: .bottom) {
                    // Image layer
                    if let imageURL = recipe.imageURL, let url = URL(string: imageURL) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .transition(.opacity.animation(.easeIn(duration: 0.25)))
                            case .failure:
                                RecipeImagePlaceholder()
                            case .empty:
                                RecipeImagePlaceholder()
                                    .shimmer()
                            @unknown default:
                                RecipeImagePlaceholder()
                            }
                        }
                    } else {
                        RecipeImagePlaceholder()
                    }

                    // Gradient overlay at bottom for cuisine badge + cook time
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.6)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 56)

                    // Bottom overlay content: cuisine badge + cook time
                    HStack {
                        if let cuisine = recipe.cuisineType {
                            Text(cuisine.rawValue)
                                .font(.mpCaptionBold)
                                .foregroundStyle(.white)
                                .padding(.horizontal, MPSpacing.sm)
                                .padding(.vertical, MPSpacing.xs)
                                .background(.white.opacity(0.2))
                                .clipShape(Capsule())
                        }
                        Spacer()
                        Label(recipe.totalTimeFormatted, systemImage: "clock")
                            .font(.mpCaptionBold)
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, MPSpacing.sm)
                    .padding(.bottom, MPSpacing.sm)

                    // Top overlay: favorite + source badge
                    VStack {
                        HStack {
                            favoriteButton
                            Spacer()
                            if recipe.youtubeVideoId != nil {
                                Image(systemName: "play.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.white)
                                    .shadow(radius: 2)
                            }
                            SourceBadge(source: recipe.sourceType)
                        }
                        .padding(MPSpacing.sm)
                        Spacer()
                    }
                }
                .aspectRatio(16.0/10.0, contentMode: .fill)
                .clipped()

                // Content section
                VStack(alignment: .leading, spacing: MPSpacing.xs) {
                    Text(recipe.title)
                        .font(.mpHeadline)
                        .foregroundStyle(Color.mpTextPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if let desc = recipe.descriptionText, !desc.isEmpty {
                        Text(desc)
                            .font(.mpCaption)
                            .foregroundStyle(Color.mpTextSecondary)
                            .lineLimit(2)
                    }

                    // Calorie badge + dietary pill
                    HStack(spacing: MPSpacing.sm) {
                        if recipe.hasNutritionalData, let cal = recipe.caloriesPerServing {
                            HStack(spacing: MPSpacing.xs) {
                                Image(systemName: "flame.fill")
                                    .font(.caption2)
                                    .foregroundStyle(Color.mpCalorie)
                                Text("\(Int(cal)) cal")
                                    .font(.mpCaptionBold)
                                    .foregroundStyle(Color.mpCalorie)
                            }
                        }

                        if let pill = dietaryPillText {
                            Text(pill)
                                .font(.mpCaptionBold)
                                .foregroundStyle(Color.mpPrimary)
                                .padding(.horizontal, MPSpacing.sm)
                                .padding(.vertical, 2)
                                .background(Color.mpPrimary.opacity(0.12))
                                .clipShape(Capsule())
                        }

                        Spacer()
                    }
                }
                .padding(.horizontal, MPSpacing.md)
                .padding(.vertical, MPSpacing.sm)
            }
            .background(Color.mpSurface)
            .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.card))
            .shadow(color: .black.opacity(0.08), radius: 8, y: 4)
        }
        .buttonStyle(.plain)
    }

    private var dietaryPillText: String? {
        let dietary = recipe.dietaryInfo.filter { $0 != .none }
        if dietary.contains(.vegan) { return "Vegan" }
        if dietary.contains(.vegetarian) || dietary.contains(.vegetarianWithEggs) { return "Veg" }
        if dietary.contains(.glutenFree) { return "GF" }
        if dietary.contains(.dairyFree) { return "DF" }
        return nil
    }

    private var favoriteButton: some View {
        Button(action: onToggleFavorite) {
            Image(systemName: isFavorite ? "heart.fill" : "heart")
                .font(.caption)
                .foregroundStyle(isFavorite ? .red : .white)
                .padding(6)
                .background(.black.opacity(0.25))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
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
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))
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
            HStack(spacing: MPSpacing.md) {
                // Thumbnail
                ZStack {
                    if let imageURL = recipe.imageURL, let url = URL(string: imageURL) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().aspectRatio(contentMode: .fill)
                            case .failure:
                                RecipeImagePlaceholder()
                            case .empty:
                                RecipeImagePlaceholder().shimmer()
                            @unknown default:
                                RecipeImagePlaceholder()
                            }
                        }
                    } else {
                        RecipeImagePlaceholder()
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))

                // Info
                VStack(alignment: .leading, spacing: MPSpacing.xs) {
                    Text(recipe.title)
                        .font(.mpSubheadline)
                        .foregroundStyle(Color.mpTextPrimary)
                        .lineLimit(2)

                    HStack(spacing: MPSpacing.sm) {
                        Label(recipe.totalTimeFormatted, systemImage: "clock")
                            .font(.mpCaption)
                            .foregroundStyle(Color.mpTextSecondary)

                        if recipe.hasNutritionalData, let cal = recipe.caloriesPerServing {
                            HStack(spacing: 2) {
                                Image(systemName: "flame.fill")
                                    .font(.caption2)
                                Text("\(Int(cal)) cal")
                                    .font(.mpCaption)
                            }
                            .foregroundStyle(Color.mpCalorie)
                        }
                    }
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(Color.mpTextTertiary)
            }
            .padding(MPSpacing.md)
            .background(Color.mpSurface)
            .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
            .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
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
                    cuisineType: .mediterranean,
                    caloriesPerServing: 380,
                    proteinGrams: 28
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
                    cuisineType: .italian,
                    caloriesPerServing: 420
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
                cookTimeMinutes: 15,
                caloriesPerServing: 310
            ),
            onTap: {}
        )
    }
    .padding()
    .background(Color.mpBackground)
}

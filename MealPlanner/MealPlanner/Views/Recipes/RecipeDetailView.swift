import SwiftUI
import SwiftData
import SafariServices

struct RecipeDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var appState: AppState

    let recipe: Recipe

    @State private var servingsMultiplier: Double = 1.0
    @State private var showAddToMealPlan = false
    @State private var showEditSheet = false
    @State private var isPlaying = false
    @State private var showVideo = false

    private var adjustedServings: Int {
        Int(Double(recipe.servings) * servingsMultiplier)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Hero image with gradient fade
                headerImage

                VStack(alignment: .leading, spacing: MPSpacing.lg) {
                    // Title and metadata
                    titleSection

                    // Nutrition summary
                    if recipe.hasNutritionalData {
                        nutritionSection
                    }

                    // Quick info
                    quickInfoSection

                    // Servings adjuster
                    servingsSection

                    Divider()

                    // Ingredients
                    ingredientsSection

                    Divider()

                    // Instructions
                    instructionsSection

                    // YouTube video
                    if recipe.youtubeVideoId != nil {
                        Divider()
                        videoSection
                    }
                }
                .padding(.horizontal, MPSpacing.md)
                .padding(.vertical, MPSpacing.lg)
            }
        }
        .background(Color.mpBackground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        showAddToMealPlan = true
                    } label: {
                        Label("Add to Meal Plan", systemImage: "calendar.badge.plus")
                    }

                    if recipe.sourceType == .userCreated || recipe.sourceType == .aiGenerated {
                        Button {
                            showEditSheet = true
                        } label: {
                            Label("Edit Recipe", systemImage: "pencil")
                        }
                    }

                    if recipe.hasSnapshot {
                        Button {
                            revertToOriginal()
                        } label: {
                            Label("Revert to Original", systemImage: "arrow.uturn.backward")
                        }
                    }

                    Divider()

                    Button(role: .destructive) {
                        deleteRecipe()
                    } label: {
                        Label("Delete Recipe", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .onAppear {
            AnalyticsService.track(.recipeViewed, parameters: ["cuisine": recipe.cuisineType?.rawValue ?? "unknown"])
        }
        .sheet(isPresented: $showAddToMealPlan) {
            AddToMealPlanSheet(recipe: recipe)
        }
        .sheet(isPresented: $showEditSheet) {
            EditRecipeSheet(recipe: recipe)
        }
        .sheet(isPresented: $showVideo) {
            if let url = videoURL {
                SafariView(url: url)
            }
        }
    }

    // MARK: - Header Image

    private var headerImage: some View {
        ZStack(alignment: .bottomLeading) {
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

            // Gradient fade to content
            LinearGradient(
                colors: [.clear, .clear, Color.mpBackground.opacity(0.6), Color.mpBackground],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .frame(minHeight: 250)
        .frame(height: 280)
        .clipped()
    }

    // MARK: - Title Section

    private var titleSection: some View {
        VStack(alignment: .leading, spacing: MPSpacing.sm) {
            HStack(spacing: MPSpacing.sm) {
                SourceBadge(source: recipe.sourceType)

                if let cuisine = recipe.cuisineType {
                    Text(cuisine.rawValue)
                        .font(.mpCaptionBold)
                        .padding(.horizontal, MPSpacing.sm)
                        .padding(.vertical, MPSpacing.xs)
                        .background(Color.mpPrimary.opacity(0.12))
                        .foregroundStyle(Color.mpPrimary)
                        .clipShape(Capsule())
                }

                if let pill = dietaryPillText {
                    Text(pill)
                        .font(.mpCaptionBold)
                        .padding(.horizontal, MPSpacing.sm)
                        .padding(.vertical, MPSpacing.xs)
                        .background(Color.mpPrimary.opacity(0.12))
                        .foregroundStyle(Color.mpPrimary)
                        .clipShape(Capsule())
                }
            }

            Text(recipe.title)
                .font(.mpLargeTitle)
                .foregroundStyle(Color.mpTextPrimary)

            if let description = recipe.descriptionText, !description.isEmpty {
                Text(description)
                    .font(.mpBody)
                    .foregroundStyle(Color.mpTextSecondary)
            }
        }
    }

    // MARK: - Nutrition Section

    private var nutritionSection: some View {
        VStack(alignment: .leading, spacing: MPSpacing.sm) {
            Text("Nutrition per serving")
                .font(.mpCallout)
                .foregroundStyle(Color.mpTextTertiary)

            HStack(spacing: MPSpacing.sm) {
                if let cal = recipe.caloriesPerServing {
                    MacroChip(label: "cal", value: "\(Int(cal))", color: .mpCalorie)
                }
                if let protein = recipe.proteinGrams {
                    MacroChip(label: "protein", value: "\(Int(protein))g", color: .mpProtein)
                }
                if let carbs = recipe.carbsGrams {
                    MacroChip(label: "carbs", value: "\(Int(carbs))g", color: .mpCarbs)
                }
                if let fat = recipe.fatGrams {
                    MacroChip(label: "fat", value: "\(Int(fat))g", color: .mpFat)
                }
            }
        }
        .padding(MPSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.mpSurface)
        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
        .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
    }

    // MARK: - Quick Info Section

    private var quickInfoSection: some View {
        HStack(spacing: MPSpacing.lg) {
            QuickInfoItem(icon: "clock", title: "Prep", value: "\(recipe.prepTimeMinutes) min")
            QuickInfoItem(icon: "flame", title: "Cook", value: "\(recipe.cookTimeMinutes) min")
            QuickInfoItem(icon: "person.2", title: "Serves", value: "\(recipe.servings)")
        }
        .padding(MPSpacing.md)
        .frame(maxWidth: .infinity)
        .background(Color.mpSurface)
        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
        .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
    }

    // MARK: - Servings Section

    private var servingsSection: some View {
        VStack(alignment: .leading, spacing: MPSpacing.sm) {
            Text("Adjust Servings")
                .font(.mpHeadline)
                .foregroundStyle(Color.mpTextPrimary)

            HStack {
                Button {
                    if servingsMultiplier > 0.5 {
                        servingsMultiplier -= 0.5
                    }
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Color.mpPrimary)
                }

                Spacer()

                Text("\(adjustedServings) servings")
                    .font(.mpTitle)
                    .foregroundStyle(Color.mpTextPrimary)

                Spacer()

                Button {
                    servingsMultiplier += 0.5
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Color.mpPrimary)
                }
            }
            .padding(MPSpacing.md)
            .background(Color.mpSurface)
            .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
        }
    }

    // MARK: - Ingredients Section

    private var ingredientsSection: some View {
        VStack(alignment: .leading, spacing: MPSpacing.md) {
            HStack {
                Text("Ingredients")
                    .font(.mpTitle)
                    .foregroundStyle(Color.mpTextPrimary)

                Spacer()

                Button {
                    copyIngredients()
                } label: {
                    Image(systemName: "doc.on.doc")
                        .foregroundStyle(Color.mpPrimary)
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(recipe.ingredients) { ingredient in
                    HStack(alignment: .center, spacing: MPSpacing.md) {
                        Image(systemName: "checkmark.circle")
                            .font(.body)
                            .foregroundStyle(Color.mpPrimary)

                        HStack(spacing: MPSpacing.xs) {
                            Text(formatAmount(ingredient.amount * servingsMultiplier))
                                .font(.mpSubheadline)
                                .foregroundStyle(Color.mpTextPrimary)

                            Text(ingredient.unit)
                                .font(.mpBody)
                                .foregroundStyle(Color.mpTextSecondary)

                            Text(ingredient.name)
                                .font(.mpBody)
                                .foregroundStyle(Color.mpTextPrimary)
                        }

                        Spacer()
                    }
                    .padding(.vertical, MPSpacing.sm)

                    if ingredient.id != recipe.ingredients.last?.id {
                        Divider()
                    }
                }
            }
            .padding(MPSpacing.md)
            .background(Color.mpSurface)
            .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
        }
    }

    // MARK: - Instructions Section

    private var instructionsSection: some View {
        VStack(alignment: .leading, spacing: MPSpacing.md) {
            Text("Instructions")
                .font(.mpTitle)
                .foregroundStyle(Color.mpTextPrimary)

            VStack(alignment: .leading, spacing: MPSpacing.md) {
                ForEach(Array(recipe.instructions.enumerated()), id: \.offset) { index, instruction in
                    HStack(alignment: .top, spacing: MPSpacing.md) {
                        Text("\(index + 1)")
                            .font(.mpCaptionBold)
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Color.mpPrimary)
                            .clipShape(Circle())

                        Text(instruction)
                            .font(.mpBody)
                            .foregroundStyle(Color.mpTextPrimary)
                    }
                }
            }
        }
    }

    // MARK: - Notes Section

    private func notesSection(_ notes: String) -> some View {
        VStack(alignment: .leading, spacing: MPSpacing.sm) {
            Text("Notes")
                .font(.mpTitle)
                .foregroundStyle(Color.mpTextPrimary)

            Text(notes)
                .font(.mpBody)
                .foregroundStyle(Color.mpTextSecondary)
                .padding(MPSpacing.md)
                .background(Color.mpSurface)
                .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
        }
    }

    // MARK: - Video Section

    private var videoSection: some View {
        VStack(alignment: .leading, spacing: MPSpacing.sm) {
            Text("Video Tutorial")
                .font(.mpTitle)
                .foregroundStyle(Color.mpTextPrimary)

            if let videoID = recipe.youtubeVideoId {
                YouTubeView(videoID: videoID)
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
            } else if videoURL != nil {
                Button {
                    showVideo = true
                } label: {
                   videoThumbnailView
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var videoThumbnailView: some View {
        ZStack {
            RoundedRectangle(cornerRadius: MPCornerRadius.medium)
                .fill(Color.mpSurface)
                .frame(height: 200)
                .overlay(
                    AsyncImage(url: videoThumbnailURL) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        case .failure:
                            RecipeImagePlaceholder()
                        case .empty:
                            RecipeImagePlaceholder().shimmer()
                        @unknown default:
                            Color.clear
                        }
                    }
                )
                .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))

            Image(systemName: "play.circle.fill")
                .font(.system(size: 60))
                .foregroundStyle(Color.mpPrimary)
                .shadow(radius: 4)
        }
    }

    // MARK: - Helpers

    private var dietaryPillText: String? {
        let dietary = recipe.dietaryInfo.filter { $0 != .none }
        if dietary.contains(.vegan) { return "Vegan" }
        if dietary.contains(.vegetarian) || dietary.contains(.vegetarianWithEggs) { return "Veg" }
        if dietary.contains(.glutenFree) { return "GF" }
        if dietary.contains(.dairyFree) { return "DF" }
        return nil
    }

    private func formatAmount(_ amount: Double) -> String {
        if amount == floor(amount) {
            return "\(Int(amount))"
        }
        return String(format: "%.1f", amount)
    }

    private func copyIngredients() {
        let text = recipe.ingredients.map { ingredient in
            "\(formatAmount(ingredient.amount * servingsMultiplier)) \(ingredient.unit) \(ingredient.name)"
        }.joined(separator: "\n")

        UIPasteboard.general.string = text
    }

    private var videoURL: URL? {
        if let id = recipe.youtubeVideoId, let url = URL(string: "https://www.youtube.com/watch?v=\(id)") {
            return url
        }
        if let source = recipe.sourceURL, source.lowercased().contains("youtube"), let url = URL(string: source) {
            return url
        }
        return nil
    }

    private var videoThumbnailURL: URL? {
        guard let id = recipe.youtubeVideoId else { return nil }
        return URL(string: "https://img.youtube.com/vi/\(id)/hqdefault.jpg")
    }

    private func revertToOriginal() {
        recipe.revertToOriginal()
        try? modelContext.save()
    }

    private func deleteRecipe() {
        modelContext.delete(recipe)
        try? modelContext.save()
        dismiss()
    }
}

// MARK: - YouTube Player
import WebKit

struct YouTubeView: UIViewRepresentable {
    let videoID: String

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let embedHTML = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
        body { margin: 0; background-color: black; }
        .video-container { position: relative; padding-bottom: 56.25%; height: 0; overflow: hidden; }
        .video-container iframe { position: absolute; top: 0; left: 0; width: 100%; height: 100%; }
        </style>
        </head>
        <body>
        <div class="video-container">
        <iframe width="100%" height="100%" src="https://www.youtube.com/embed/\(videoID)?playsinline=1" frameborder="0" allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture" allowfullscreen></iframe>
        </div>
        </body>
        </html>
        """
        uiView.loadHTMLString(embedHTML, baseURL: nil)
    }
}

// MARK: - Safari View for external videos
private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.dismissButtonStyle = .close
        return controller
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

// MARK: - Quick Info Item
struct QuickInfoItem: View {
    let icon: String
    let title: String
    let value: String

    var body: some View {
        VStack(spacing: MPSpacing.xs) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(Color.mpPrimary)

            Text(value)
                .font(.mpSubheadline)
                .foregroundStyle(Color.mpTextPrimary)

            Text(title)
                .font(.mpCaption)
                .foregroundStyle(Color.mpTextSecondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Add to Meal Plan Sheet
struct AddToMealPlanSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let recipe: Recipe

    @State private var selectedDate = Date()
    @State private var selectedMealType: MealType = .lunch

    var body: some View {
        NavigationStack {
            Form {
                Section("When") {
                    DatePicker("Date", selection: $selectedDate, displayedComponents: .date)

                    Picker("Meal", selection: $selectedMealType) {
                        ForEach(MealType.allCases, id: \.self) { type in
                            Text(type.rawValue.capitalized).tag(type)
                        }
                    }
                }

                Section("Recipe") {
                    HStack {
                        Text(recipe.title)
                        Spacer()
                        Text("\(recipe.servings) servings")
                            .foregroundStyle(Color.mpTextSecondary)
                    }
                }
            }
            .navigationTitle("Add to Meal Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        addToMealPlan()
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func addToMealPlan() {
        let weekStart = selectedDate.startOfWeek

        let fetchDescriptor = FetchDescriptor<MealPlan>(
            predicate: #Predicate { plan in
                plan.weekStartDate == weekStart
            }
        )

        let existingPlans = try? modelContext.fetch(fetchDescriptor)
        let mealPlan = existingPlans?.first ?? MealPlan(weekStartDate: weekStart)

        if existingPlans?.isEmpty ?? true {
            modelContext.insert(mealPlan)
        }

        let plannedMeal = PlannedMeal(
            date: selectedDate,
            mealType: selectedMealType,
            servings: recipe.servings,
            recipe: recipe
        )

        mealPlan.meals.append(plannedMeal)
        try? modelContext.save()
    }
}

// MARK: - Edit Recipe Sheet
struct EditRecipeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let recipe: Recipe

    @State private var title: String
    @State private var instructions: [String]

    init(recipe: Recipe) {
        self.recipe = recipe
        _title = State(initialValue: recipe.title)
        _instructions = State(initialValue: recipe.instructions)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    TextField("Recipe title", text: $title)
                }

                Section("Instructions") {
                    ForEach(instructions.indices, id: \.self) { index in
                        TextField("Step \(index + 1)", text: $instructions[index])
                    }
                    .onDelete { indexSet in
                        instructions.remove(atOffsets: indexSet)
                    }
                    .onMove { from, to in
                        instructions.move(fromOffsets: from, toOffset: to)
                    }

                    Button("Add Step") {
                        instructions.append("")
                    }
                }
            }
            .navigationTitle("Edit Recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveChanges()
                        dismiss()
                    }
                    .disabled(title.isEmpty)
                }
            }
        }
    }

    private func saveChanges() {
        if !recipe.hasSnapshot {
            recipe.saveOriginal()
        }

        recipe.title = title
        recipe.instructions = instructions.filter { !$0.isEmpty }
        recipe.isModified = true
        recipe.updatedAt = Date()

        try? modelContext.save()
    }
}

#Preview {
    NavigationStack {
        RecipeDetailView(
            recipe: Recipe(
                title: "Mediterranean Chicken Salad with Feta and Olives",
                sourceType: .spoonacular,
                prepTimeMinutes: 15,
                cookTimeMinutes: 25,
                instructions: [
                    "Season chicken breasts with salt, pepper, and dried oregano.",
                    "Grill chicken over medium-high heat for 6-7 minutes per side until cooked through.",
                    "Let chicken rest for 5 minutes, then slice into strips.",
                    "In a large bowl, combine mixed greens, tomatoes, and olives.",
                    "Whisk together olive oil, lemon juice, and a pinch of salt for the dressing.",
                    "Top salad with sliced chicken and crumbled feta.",
                    "Drizzle with dressing and serve immediately."
                ],
                cuisineType: .mediterranean,
                caloriesPerServing: 380,
                proteinGrams: 32,
                carbsGrams: 18,
                fatGrams: 22
            )
        )
    }
    .environmentObject(AppState())
}

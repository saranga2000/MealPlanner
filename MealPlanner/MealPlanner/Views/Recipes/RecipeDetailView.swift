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
                // Header image
                headerImage
                
                VStack(alignment: .leading, spacing: 24) {
                    // Title and metadata
                    titleSection
                    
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
                    
                    // YouTube video placeholder
                    if recipe.youtubeVideoId != nil {
                        Divider()
                        videoSection
                    }
                }
                .padding()
            }
        }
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
                    default:
                        imagePlaceholder
                    }
                }
            } else {
                imagePlaceholder
            }
            
            // Gradient overlay
            LinearGradient(
                colors: [.clear, .black.opacity(0.5)],
                startPoint: .center,
                endPoint: .bottom
            )
        }
        .frame(height: 250)
        .clipped()
    }
    
    private var imagePlaceholder: some View {
        ZStack {
            Color.gray.opacity(0.2)
            Image(systemName: "fork.knife")
                .font(.system(size: 50))
                .foregroundColor(.gray)
        }
    }
    
    // MARK: - Title Section
    
    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SourceBadge(source: recipe.sourceType)
                
                if let cuisine = recipe.cuisineType {
                    Text(cuisine.rawValue)
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.1))
                        .foregroundColor(.accentColor)
                        .cornerRadius(4)
                }
            }
            
            Text(recipe.title)
                .font(.title)
                .fontWeight(.bold)
            
            if let description = recipe.descriptionText {
                Text(description)
                    .font(.body)
                    .foregroundColor(.secondary)
            }
        }
    }
    
    // MARK: - Quick Info Section
    
    private var quickInfoSection: some View {
        HStack(spacing: 24) {
            QuickInfoItem(icon: "clock", title: "Prep", value: "\(recipe.prepTimeMinutes) min")
            QuickInfoItem(icon: "flame", title: "Cook", value: "\(recipe.cookTimeMinutes) min")
            QuickInfoItem(icon: "person.2", title: "Serves", value: "\(recipe.servings)")
        }
        .padding()
        .background(Color.cardBackground)
        .cornerRadius(12)
    }
    
    // MARK: - Servings Section
    
    private var servingsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Adjust Servings")
                .font(.headline)
            
            HStack {
                Button {
                    if servingsMultiplier > 0.5 {
                        servingsMultiplier -= 0.5
                    }
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.title2)
                        .foregroundColor(.accentColor)
                }
                
                Spacer()
                
                Text("\(adjustedServings) servings")
                    .font(.title3)
                    .fontWeight(.semibold)
                
                Spacer()
                
                Button {
                    servingsMultiplier += 0.5
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundColor(.accentColor)
                }
            }
            .padding()
            .background(Color.cardBackground)
            .cornerRadius(12)
        }
    }
    
    // MARK: - Ingredients Section
    
    private var ingredientsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Ingredients")
                    .font(.title2)
                    .fontWeight(.bold)
                
                Spacer()
                
                Button {
                    copyIngredients()
                } label: {
                    Image(systemName: "doc.on.doc")
                        .foregroundColor(.accentColor)
                }
            }
            
            VStack(alignment: .leading, spacing: 8) {
                ForEach(recipe.ingredients) { ingredient in
                    HStack(alignment: .top, spacing: 12) {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 6, height: 6)
                            .padding(.top, 6)
                        
                        HStack(spacing: 4) {
                            Text(formatAmount(ingredient.amount * servingsMultiplier))
                                .fontWeight(.medium)
                            
                            Text(ingredient.unit)
                                .foregroundColor(.secondary)
                            
                            Text(ingredient.name)
                        }
                    }
                }
            }
        }
    }
    
    // MARK: - Instructions Section
    
    private var instructionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Instructions")
                .font(.title2)
                .fontWeight(.bold)
            
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Array(recipe.instructions.enumerated()), id: \.offset) { index, instruction in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(index + 1)")
                            .font(.headline)
                            .foregroundColor(.white)
                            .frame(width: 28, height: 28)
                            .background(Color.accentColor)
                            .clipShape(Circle())
                        
                        Text(instruction)
                            .font(.body)
                    }
                }
            }
        }
    }
    
    // MARK: - Notes Section
    
    private func notesSection(_ notes: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notes")
                .font(.title2)
                .fontWeight(.bold)
            
            Text(notes)
                .font(.body)
                .foregroundColor(.secondary)
                .padding()
                .background(Color.cardBackground)
                .cornerRadius(12)
        }
    }
    
    // MARK: - Video Section
    
    // MARK: - Video Section
    
    private var videoSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Video Tutorial")
                .font(.title2)
                .fontWeight(.bold)
            
            if let videoID = recipe.youtubeVideoId {
                YouTubeView(videoID: videoID)
                    .frame(height: 220)
                    .cornerRadius(12)
            } else if let url = videoURL {
                // Fallback for non-YouTube URLs or if ID parsing failed but URL exists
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
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.cardBackground)
                .frame(height: 200)
                .overlay(
                    AsyncImage(url: videoThumbnailURL) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        case .failure:
                            Color.gray.opacity(0.3)
                        case .empty:
                            ProgressView()
                        @unknown default:
                            Color.clear
                        }
                    }
                )
                .clipped()
            
            Image(systemName: "play.circle.fill")
                .font(.system(size: 60))
                .foregroundColor(.accentColor)
                .shadow(radius: 4)
        }
    }
    
    // MARK: - Helpers
    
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
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(.accentColor)
            
            Text(value)
                .font(.subheadline)
                .fontWeight(.semibold)
            
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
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
                            .foregroundColor(.secondary)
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
        // Find or create meal plan for the week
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
        // Save snapshot if this is first edit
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
                cuisineType: .mediterranean
            )
        )
    }
    .environmentObject(AppState())
}

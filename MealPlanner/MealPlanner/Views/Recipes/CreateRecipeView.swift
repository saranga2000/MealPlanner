import SwiftUI
import PhotosUI

struct CreateRecipeView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    var startWithURLImport: Bool = false

    // Form fields
    @State private var title: String = ""
    @State private var descriptionText: String = ""
    @State private var selectedCuisine: CuisineType = .american
    @State private var selectedDietary: Set<DietaryType> = []
    @State private var servings: Int = 4
    @State private var prepMinutes: Int = 15
    @State private var cookMinutes: Int = 25
    @State private var ingredients: [EditableIngredient] = [EditableIngredient()]
    @State private var steps: [String] = [""]
    @State private var caloriesPerServing: String = ""
    @State private var proteinGrams: String = ""
    @State private var carbsGrams: String = ""
    @State private var fatGrams: String = ""

    // URL import
    @State private var importURL: String = ""
    @State private var isImporting: Bool = false
    @State private var importError: String?
    @State private var showImportSection: Bool = false

    // Photo
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var recipeImage: UIImage?
    @State private var savedImagePath: String?

    // Validation
    @State private var showValidationError: Bool = false
    @State private var validationMessage: String = ""
    @State private var showDiscardAlert: Bool = false

    // Nutrition section
    @State private var showNutrition: Bool = false

    private var hasData: Bool {
        !title.isEmpty || ingredients.contains(where: { !$0.name.isEmpty }) || steps.contains(where: { !$0.isEmpty })
    }

    private var navTitle: String {
        importURL.isEmpty ? "New Recipe" : "Import Recipe"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: MPSpacing.lg) {
                // 1. URL Import Section
                urlImportSection

                // 2. Basic Info
                basicInfoSection

                // 3. Ingredients
                ingredientsSection

                // 4. Steps
                stepsSection

                // 5. Nutrition (collapsible)
                nutritionSection

                // 6. Photo
                photoSection
            }
            .padding(MPSpacing.md)
        }
        .background(Color.mpBackground)
        .navigationTitle(navTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    if hasData {
                        showDiscardAlert = true
                    } else {
                        dismiss()
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    saveRecipe()
                }
                .font(.mpHeadline)
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .alert("Discard Changes?", isPresented: $showDiscardAlert) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) { }
        } message: {
            Text("You have unsaved changes that will be lost.")
        }
        .alert("Missing Info", isPresented: $showValidationError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(validationMessage)
        }
        .onAppear {
            if startWithURLImport {
                showImportSection = true
            }
        }
    }

    // MARK: - URL Import Section

    private var urlImportSection: some View {
        VStack(alignment: .leading, spacing: MPSpacing.sm) {
            Button {
                withAnimation { showImportSection.toggle() }
            } label: {
                HStack {
                    Image(systemName: "link")
                    Text("Import from URL")
                        .font(.mpHeadline)
                    Spacer()
                    Image(systemName: showImportSection ? "chevron.up" : "chevron.down")
                        .font(.caption)
                }
                .foregroundStyle(Color.mpPrimary)
            }

            if showImportSection {
                VStack(alignment: .leading, spacing: MPSpacing.sm) {
                    HStack(spacing: MPSpacing.sm) {
                        TextField("Paste recipe URL...", text: $importURL)
                            .font(.mpBody)
                            .textContentType(.URL)
                            .autocapitalization(.none)
                            .autocorrectionDisabled()
                            .padding(MPSpacing.sm)
                            .background(Color.mpSurface)
                            .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))
                            .overlay(
                                RoundedRectangle(cornerRadius: MPCornerRadius.small)
                                    .stroke(Color.mpTextTertiary.opacity(0.3), lineWidth: 1)
                            )

                        Button {
                            importFromURL()
                        } label: {
                            if isImporting {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Text("Import")
                                    .font(.mpCaptionBold)
                            }
                        }
                        .padding(.horizontal, MPSpacing.md)
                        .padding(.vertical, MPSpacing.sm)
                        .background(importURL.isEmpty ? Color.mpTextTertiary : Color.mpPrimary)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))
                        .disabled(importURL.isEmpty || isImporting)
                    }

                    if let error = importError {
                        Text(error)
                            .font(.mpCaption)
                            .foregroundStyle(Color.mpError)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(MPSpacing.md)
        .background(Color.mpSurface)
        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
        .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
    }

    // MARK: - Basic Info Section

    private var basicInfoSection: some View {
        VStack(alignment: .leading, spacing: MPSpacing.md) {
            Text("Basic Info")
                .font(.mpTitle)
                .foregroundStyle(Color.mpTextPrimary)

            VStack(alignment: .leading, spacing: MPSpacing.sm) {
                Text("Title")
                    .font(.mpCaptionBold)
                    .foregroundStyle(Color.mpTextSecondary)
                TextField("Recipe title", text: $title)
                    .font(.mpBody)
                    .padding(MPSpacing.sm)
                    .background(Color.mpSurface)
                    .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))
                    .overlay(
                        RoundedRectangle(cornerRadius: MPCornerRadius.small)
                            .stroke(Color.mpTextTertiary.opacity(0.3), lineWidth: 1)
                    )
            }

            VStack(alignment: .leading, spacing: MPSpacing.sm) {
                Text("Description")
                    .font(.mpCaptionBold)
                    .foregroundStyle(Color.mpTextSecondary)
                TextField("Brief description (optional)", text: $descriptionText, axis: .vertical)
                    .font(.mpBody)
                    .lineLimit(3...5)
                    .padding(MPSpacing.sm)
                    .background(Color.mpSurface)
                    .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))
                    .overlay(
                        RoundedRectangle(cornerRadius: MPCornerRadius.small)
                            .stroke(Color.mpTextTertiary.opacity(0.3), lineWidth: 1)
                    )
            }

            // Cuisine picker
            HStack {
                Text("Cuisine")
                    .font(.mpSubheadline)
                    .foregroundStyle(Color.mpTextPrimary)
                Spacer()
                Picker("Cuisine", selection: $selectedCuisine) {
                    ForEach(CuisineType.allCases, id: \.self) { cuisine in
                        Text(cuisine.rawValue).tag(cuisine)
                    }
                }
                .tint(Color.mpPrimary)
            }

            // Dietary tags
            VStack(alignment: .leading, spacing: MPSpacing.sm) {
                Text("Dietary")
                    .font(.mpCaptionBold)
                    .foregroundStyle(Color.mpTextSecondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: MPSpacing.sm) {
                        ForEach(DietaryType.allCases.filter { $0 != .none }, id: \.self) { diet in
                            Button {
                                if selectedDietary.contains(diet) {
                                    selectedDietary.remove(diet)
                                } else {
                                    selectedDietary.insert(diet)
                                }
                            } label: {
                                Text(diet.rawValue)
                                    .font(.mpCaptionBold)
                                    .padding(.horizontal, MPSpacing.md)
                                    .padding(.vertical, MPSpacing.sm)
                                    .background(selectedDietary.contains(diet) ? Color.mpPrimary : Color.mpSurface)
                                    .foregroundStyle(selectedDietary.contains(diet) ? .white : Color.mpTextPrimary)
                                    .clipShape(Capsule())
                                    .overlay(
                                        Capsule()
                                            .stroke(selectedDietary.contains(diet) ? Color.clear : Color.mpTextTertiary.opacity(0.3), lineWidth: 1)
                                    )
                            }
                        }
                    }
                }
            }

            // Servings & times
            Stepper("Servings: \(servings)", value: $servings, in: 1...12)
                .font(.mpSubheadline)
                .foregroundStyle(Color.mpTextPrimary)

            Stepper("Prep: \(prepMinutes) min", value: $prepMinutes, in: 0...120, step: 5)
                .font(.mpSubheadline)
                .foregroundStyle(Color.mpTextPrimary)

            Stepper("Cook: \(cookMinutes) min", value: $cookMinutes, in: 0...180, step: 5)
                .font(.mpSubheadline)
                .foregroundStyle(Color.mpTextPrimary)
        }
    }

    // MARK: - Ingredients Section

    private var ingredientsSection: some View {
        VStack(alignment: .leading, spacing: MPSpacing.md) {
            Text("Ingredients")
                .font(.mpTitle)
                .foregroundStyle(Color.mpTextPrimary)

            ForEach(ingredients.indices, id: \.self) { index in
                HStack(spacing: MPSpacing.sm) {
                    TextField("Qty", text: $ingredients[index].amount)
                        .font(.mpBody)
                        .keyboardType(.decimalPad)
                        .frame(width: 50)
                        .padding(MPSpacing.sm)
                        .background(Color.mpSurface)
                        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))
                        .overlay(
                            RoundedRectangle(cornerRadius: MPCornerRadius.small)
                                .stroke(Color.mpTextTertiary.opacity(0.3), lineWidth: 1)
                        )

                    TextField("Unit", text: $ingredients[index].unit)
                        .font(.mpBody)
                        .frame(width: 60)
                        .padding(MPSpacing.sm)
                        .background(Color.mpSurface)
                        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))
                        .overlay(
                            RoundedRectangle(cornerRadius: MPCornerRadius.small)
                                .stroke(Color.mpTextTertiary.opacity(0.3), lineWidth: 1)
                        )

                    TextField("Ingredient name", text: $ingredients[index].name)
                        .font(.mpBody)
                        .padding(MPSpacing.sm)
                        .background(Color.mpSurface)
                        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))
                        .overlay(
                            RoundedRectangle(cornerRadius: MPCornerRadius.small)
                                .stroke(Color.mpTextTertiary.opacity(0.3), lineWidth: 1)
                        )

                    Button {
                        if ingredients.count > 1 {
                            ingredients.remove(at: index)
                        }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundStyle(Color.mpError)
                    }
                }
            }

            Button {
                ingredients.append(EditableIngredient())
            } label: {
                Label("Add Ingredient", systemImage: "plus.circle.fill")
                    .font(.mpSubheadline)
                    .foregroundStyle(Color.mpPrimary)
            }
        }
    }

    // MARK: - Steps Section

    private var stepsSection: some View {
        VStack(alignment: .leading, spacing: MPSpacing.md) {
            Text("Steps")
                .font(.mpTitle)
                .foregroundStyle(Color.mpTextPrimary)

            ForEach(steps.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: MPSpacing.sm) {
                    Text("\(index + 1)")
                        .font(.mpCaptionBold)
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(Color.mpPrimary)
                        .clipShape(Circle())
                        .padding(.top, MPSpacing.sm)

                    TextField("Describe this step...", text: $steps[index], axis: .vertical)
                        .font(.mpBody)
                        .lineLimit(2...5)
                        .padding(MPSpacing.sm)
                        .background(Color.mpSurface)
                        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))
                        .overlay(
                            RoundedRectangle(cornerRadius: MPCornerRadius.small)
                                .stroke(Color.mpTextTertiary.opacity(0.3), lineWidth: 1)
                        )

                    Button {
                        if steps.count > 1 {
                            steps.remove(at: index)
                        }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundStyle(Color.mpError)
                    }
                    .padding(.top, MPSpacing.sm)
                }
            }

            Button {
                steps.append("")
            } label: {
                Label("Add Step", systemImage: "plus.circle.fill")
                    .font(.mpSubheadline)
                    .foregroundStyle(Color.mpPrimary)
            }
        }
    }

    // MARK: - Nutrition Section

    private var nutritionSection: some View {
        VStack(alignment: .leading, spacing: MPSpacing.sm) {
            Button {
                withAnimation { showNutrition.toggle() }
            } label: {
                HStack {
                    Text("Nutrition (optional)")
                        .font(.mpHeadline)
                    Spacer()
                    Image(systemName: showNutrition ? "chevron.up" : "chevron.down")
                        .font(.caption)
                }
                .foregroundStyle(Color.mpTextPrimary)
            }

            if showNutrition {
                HStack(spacing: MPSpacing.sm) {
                    nutritionField("Cal", text: $caloriesPerServing, color: .mpCalorie)
                    nutritionField("Protein (g)", text: $proteinGrams, color: .mpProtein)
                    nutritionField("Carbs (g)", text: $carbsGrams, color: .mpCarbs)
                    nutritionField("Fat (g)", text: $fatGrams, color: .mpFat)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(MPSpacing.md)
        .background(Color.mpSurface)
        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
        .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
    }

    private func nutritionField(_ label: String, text: Binding<String>, color: Color) -> some View {
        VStack(spacing: MPSpacing.xs) {
            TextField("0", text: text)
                .font(.mpBody)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.center)
                .padding(MPSpacing.sm)
                .background(color.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))
            Text(label)
                .font(.mpCaption)
                .foregroundStyle(color)
        }
    }

    // MARK: - Photo Section

    private var photoSection: some View {
        VStack(alignment: .leading, spacing: MPSpacing.sm) {
            Text("Photo (optional)")
                .font(.mpHeadline)
                .foregroundStyle(Color.mpTextPrimary)

            PhotosPicker(selection: $selectedPhoto, matching: .images) {
                if let recipeImage {
                    Image(uiImage: recipeImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(height: 180)
                        .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: MPCornerRadius.medium)
                            .fill(Color.mpSurface)
                            .frame(height: 120)
                            .overlay(
                                RoundedRectangle(cornerRadius: MPCornerRadius.medium)
                                    .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8]))
                                    .foregroundStyle(Color.mpTextTertiary.opacity(0.4))
                            )
                        VStack(spacing: MPSpacing.sm) {
                            Image(systemName: "camera.fill")
                                .font(.title2)
                                .foregroundStyle(Color.mpTextTertiary)
                            Text("Tap to add photo")
                                .font(.mpCaption)
                                .foregroundStyle(Color.mpTextTertiary)
                        }
                    }
                }
            }
            .onChange(of: selectedPhoto) { _, newValue in
                loadPhoto(from: newValue)
            }
        }
    }

    // MARK: - Actions

    private func importFromURL() {
        guard !importURL.isEmpty else { return }
        isImporting = true
        importError = nil

        Task {
            do {
                if let parsed = try await RecipeImportService.importFromURL(importURL) {
                    await MainActor.run {
                        title = parsed.title
                        descriptionText = parsed.description
                        if let s = parsed.servings { servings = s }
                        if let p = parsed.prepMinutes { prepMinutes = p }
                        if let c = parsed.cookMinutes { cookMinutes = c }
                        if !parsed.ingredients.isEmpty { ingredients = parsed.ingredients }
                        if !parsed.steps.isEmpty { steps = parsed.steps }
                        if let cal = parsed.caloriesPerServing {
                            caloriesPerServing = "\(Int(cal))"
                            showNutrition = true
                        }
                        if let cuisine = parsed.cuisineType { selectedCuisine = cuisine }
                        isImporting = false
                    }
                } else {
                    await MainActor.run {
                        importError = "Could not find recipe data on this page. Try pasting the recipe manually."
                        isImporting = false
                    }
                }
            } catch {
                await MainActor.run {
                    importError = error.localizedDescription
                    isImporting = false
                }
            }
        }
    }

    private func saveRecipe() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespaces)
        guard !trimmedTitle.isEmpty else {
            validationMessage = "Please enter a recipe title."
            showValidationError = true
            return
        }

        let validIngredients = ingredients.filter { !$0.name.isEmpty }
        guard !validIngredients.isEmpty else {
            validationMessage = "Please add at least one ingredient."
            showValidationError = true
            return
        }

        let recipe = Recipe(
            id: UUID().uuidString,
            title: trimmedTitle,
            description: descriptionText.isEmpty ? nil : descriptionText,
            imageURL: savedImagePath,
            sourceURL: importURL.isEmpty ? nil : importURL,
            sourceType: .userCreated,
            servings: servings,
            prepTimeMinutes: prepMinutes,
            cookTimeMinutes: cookMinutes,
            instructions: steps.filter { !$0.isEmpty },
            cuisineType: selectedCuisine,
            dietaryInfo: selectedDietary.isEmpty ? [.none] : Array(selectedDietary),
            caloriesPerServing: Double(caloriesPerServing),
            proteinGrams: Double(proteinGrams),
            carbsGrams: Double(carbsGrams),
            fatGrams: Double(fatGrams)
        )

        for ing in validIngredients {
            let ingredient = RecipeIngredient(
                name: ing.name,
                amount: Double(ing.amount) ?? 1.0,
                unit: ing.unit,
                aisle: nil,
                isOptional: false
            )
            recipe.ingredients.append(ingredient)
        }

        recipe.saveOriginal()
        modelContext.insert(recipe)
        try? modelContext.save()

        if importURL.isEmpty {
            AnalyticsService.track(.recipeCreatedManually)
        } else {
            AnalyticsService.track(.recipeImportedFromURL)
        }

        dismiss()
    }

    private func loadPhoto(from item: PhotosPickerItem?) {
        guard let item else { return }
        item.loadTransferable(type: Data.self) { result in
            if case .success(let data) = result, let data,
               let image = UIImage(data: data) {
                Task { @MainActor in
                    recipeImage = image
                    savedImagePath = saveImageToDocuments(image)
                }
            }
        }
    }

    private func saveImageToDocuments(_ image: UIImage) -> String? {
        guard let data = image.jpegData(compressionQuality: 0.8) else { return nil }
        let filename = "recipe_\(UUID().uuidString).jpg"
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        guard let fileURL = documentsURL?.appendingPathComponent(filename) else { return nil }
        do {
            try data.write(to: fileURL)
            return fileURL.absoluteString
        } catch {
            return nil
        }
    }
}

#Preview {
    NavigationStack {
        CreateRecipeView()
    }
}

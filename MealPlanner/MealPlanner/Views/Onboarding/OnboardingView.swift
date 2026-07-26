import SwiftUI
import SwiftData

struct OnboardingView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var currentPage = 0
    @State private var householdSize = 2
    @State private var selectedDietary: DietaryType = .none
    @State private var selectedCuisines: Set<CuisineType> = []
    
    private let totalPages = 4
    
    var body: some View {
        VStack(spacing: 0) {
            // Progress indicator
            HStack(spacing: 8) {
                ForEach(0..<totalPages, id: \.self) { index in
                    Circle()
                        .fill(index <= currentPage ? Color.accentColor : Color.gray.opacity(0.3))
                        .frame(width: 10, height: 10)
                }
            }
            .padding(.top, 20)
            
            TabView(selection: $currentPage) {
                // Page 1: Welcome
                welcomePage
                    .tag(0)
                
                // Page 2: Household Size
                householdPage
                    .tag(1)
                
                // Page 3: Dietary Restrictions
                dietaryPage
                    .tag(2)
                
                // Page 4: Cuisine Preferences
                cuisinePage
                    .tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.easeInOut, value: currentPage)
            
            // Navigation buttons
            HStack {
                if currentPage > 0 {
                    Button("Back") {
                        withAnimation {
                            currentPage -= 1
                        }
                    }
                    .foregroundColor(.secondary)
                }
                
                Spacer()
                
                Button(currentPage == totalPages - 1 ? "Get Started" : "Next") {
                    if currentPage == totalPages - 1 {
                        completeOnboarding()
                    } else {
                        withAnimation {
                            currentPage += 1
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
        }
        .background(Color.appBackground)
        .onAppear {
            AnalyticsService.track(.onboardingStarted)
        }
    }
    
    // MARK: - Pages
    
    private var welcomePage: some View {
        VStack(spacing: 24) {
            Spacer()
            
            Image(systemName: "fork.knife.circle.fill")
                .font(.system(size: 100))
                .foregroundColor(.accentColor)
            
            Text("Welcome to MealPlanner")
                .font(.largeTitle)
                .fontWeight(.bold)
            
            Text("Plan your weekly meals with AI-powered recipe suggestions based on what you have in your kitchen.")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            
            Spacer()
            
            VStack(spacing: 16) {
                FeatureRow(icon: "camera.fill", title: "Scan Ingredients", description: "Use your camera to identify groceries")
                FeatureRow(icon: "book.fill", title: "Smart Recipes", description: "Get recipes based on what you have")
                FeatureRow(icon: "calendar", title: "Weekly Planning", description: "Plan your meals for the entire week")
            }
            .padding(.horizontal, 24)
            
            Spacer()
        }
    }
    
    private var householdPage: some View {
        VStack(spacing: 24) {
            Spacer()
            
            Image(systemName: "person.2.fill")
                .font(.system(size: 80))
                .foregroundColor(.accentColor)
            
            Text("Household Size")
                .font(.largeTitle)
                .fontWeight(.bold)
            
            Text("How many people will you be cooking for?")
                .font(.body)
                .foregroundColor(.secondary)
            
            Spacer()
            
            HStack(spacing: 12) {
                ForEach(1...6, id: \.self) { size in
                    Button {
                        householdSize = size
                    } label: {
                        Text(size == 6 ? "6+" : "\(size)")
                            .font(.title2)
                            .fontWeight(.semibold)
                            .frame(width: 50, height: 50)
                            .background(householdSize == size ? Color.accentColor : Color.gray.opacity(0.2))
                            .foregroundColor(householdSize == size ? .white : .primary)
                            .clipShape(Circle())
                    }
                }
            }
            
            Text("\(householdSize == 6 ? "6+" : "\(householdSize)") \(householdSize == 1 ? "person" : "people")")
                .font(.headline)
                .foregroundColor(.secondary)
            
            Spacer()
            Spacer()
        }
    }
    
    private var dietaryPage: some View {
        VStack(spacing: 24) {
            Spacer()
            
            Image(systemName: "leaf.fill")
                .font(.system(size: 80))
                .foregroundColor(.green)
            
            Text("Dietary Restrictions")
                .font(.largeTitle)
                .fontWeight(.bold)
            
            Text("Choose one (optional)")
                .font(.body)
                .foregroundColor(.secondary)
            
            Spacer()
            
            ChipSelectionView(
                items: DietaryType.allCases,
                selectedItems: Binding(
                    get: { [selectedDietary] },
                    set: { newValue in selectedDietary = newValue.first ?? .none }
                ),
                singleSelection: Binding(
                    get: { selectedDietary },
                    set: { selectedDietary = $0 ?? .none }
                ),
                itemLabel: { $0.rawValue },
                itemIcon: { $0.icon }
            )
            .padding(.horizontal, 24)
            
            Spacer()
            Spacer()
        }
    }
    
    private var cuisinePage: some View {
        VStack(spacing: 24) {
            Spacer()
            
            Text("🍽️")
                .font(.system(size: 80))
            
            Text("Cuisine Preferences")
                .font(.largeTitle)
                .fontWeight(.bold)
            
            Text("Select your favorite cuisines")
                .font(.body)
                .foregroundColor(.secondary)
            
            Spacer()
            
            ScrollView {
                ChipSelectionView(
                    items: CuisineType.allCases,
                    selectedItems: $selectedCuisines,
                    itemLabel: { "\($0.icon) \($0.rawValue)" },
                    itemIcon: { _ in nil }
                )
            }
            .padding(.horizontal, 24)
            
            if selectedCuisines.isEmpty {
                Text("Select at least one cuisine")
                    .font(.caption)
                    .foregroundColor(.orange)
            }
            
            Spacer()
        }
    }
    
    // MARK: - Complete Onboarding
    
    private func completeOnboarding() {
        AnalyticsService.track(.onboardingCompleted)
        // Ensure cuisines have a value; default to all when none chosen
        DataResetter.wipePreferenceDependentData(context: modelContext)
        let preferences = UserPreferences(
            householdSize: householdSize,
            dietaryRestrictions: [selectedDietary],
            cuisinePreferences: selectedCuisines.isEmpty ? CuisineType.allCases : Array(selectedCuisines),
            defaultServings: householdSize,
            mealsToPlan: "lunch" // Phase 1: lunch only
        )
        
        modelContext.insert(preferences)
        
        do {
            try modelContext.save()
        } catch {
            #if DEBUG
            print("Error saving preferences: \(error)")
            #endif
        }
    }

}

// MARK: - Feature Row
struct FeatureRow: View {
    let icon: String
    let title: String
    let description: String
    
    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(.accentColor)
                .frame(width: 40)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(description)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
        }
    }
}

#Preview {
    OnboardingView()
        .modelContainer(for: UserPreferences.self, inMemory: true)
}

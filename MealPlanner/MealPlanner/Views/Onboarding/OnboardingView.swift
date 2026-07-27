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
            HStack(spacing: MPSpacing.sm) {
                ForEach(0..<totalPages, id: \.self) { index in
                    Capsule()
                        .fill(index <= currentPage ? Color.mpPrimary : Color.mpTextTertiary.opacity(0.3))
                        .frame(width: index == currentPage ? 24 : 10, height: 10)
                        .animation(.spring(response: 0.3), value: currentPage)
                }
            }
            .padding(.top, MPSpacing.lg)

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
                    .font(.mpSubheadline)
                    .foregroundColor(.mpTextSecondary)
                }

                Spacer()

                Button {
                    if currentPage == totalPages - 1 {
                        completeOnboarding()
                    } else {
                        withAnimation {
                            currentPage += 1
                        }
                    }
                } label: {
                    Text(currentPage == totalPages - 1 ? "Get Started" : "Next")
                        .font(.mpHeadline)
                        .foregroundColor(.white)
                        .padding(.horizontal, MPSpacing.lg)
                        .padding(.vertical, MPSpacing.sm + 4)
                        .background(Color.mpAccent)
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, MPSpacing.lg)
            .padding(.bottom, 40)
        }
        .background(Color.mpBackground)
        .onAppear {
            AnalyticsService.track(.onboardingStarted)
        }
    }
    
    // MARK: - Pages
    
    private var welcomePage: some View {
        VStack(spacing: MPSpacing.lg) {
            Spacer()

            Image(systemName: "fork.knife.circle.fill")
                .font(.system(size: 100))
                .foregroundStyle(
                    LinearGradient(colors: [.mpPrimary, .mpPrimaryLight], startPoint: .topLeading, endPoint: .bottomTrailing)
                )

            Text("Welcome to MealPlanner")
                .font(.mpLargeTitle)
                .foregroundColor(.mpTextPrimary)

            Text("Plan your weekly meals with AI-powered recipe suggestions based on what you have in your kitchen.")
                .font(.mpBody)
                .foregroundColor(.mpTextSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, MPSpacing.xl)

            Spacer()

            VStack(spacing: MPSpacing.md) {
                FeatureRow(icon: "camera.fill", title: "Scan Ingredients", description: "Use your camera to identify groceries")
                FeatureRow(icon: "book.fill", title: "Smart Recipes", description: "Get recipes based on what you have")
                FeatureRow(icon: "calendar", title: "Weekly Planning", description: "Plan your meals for the entire week")
            }
            .padding(.horizontal, MPSpacing.lg)

            Spacer()
        }
    }
    
    private var householdPage: some View {
        VStack(spacing: MPSpacing.lg) {
            Spacer()

            Image(systemName: "person.2.fill")
                .font(.system(size: 80))
                .foregroundColor(.mpPrimary)

            Text("Household Size")
                .font(.mpLargeTitle)
                .foregroundColor(.mpTextPrimary)

            Text("How many people will you be cooking for?")
                .font(.mpBody)
                .foregroundColor(.mpTextSecondary)

            Spacer()

            HStack(spacing: MPSpacing.sm + 4) {
                ForEach(1...6, id: \.self) { size in
                    Button {
                        householdSize = size
                    } label: {
                        Text(size == 6 ? "6+" : "\(size)")
                            .font(.mpHeadline)
                            .frame(width: 50, height: 50)
                            .background(householdSize == size ? Color.mpPrimary : Color.mpSurface)
                            .foregroundColor(householdSize == size ? .white : .mpTextPrimary)
                            .clipShape(Circle())
                            .overlay(
                                Circle()
                                    .stroke(householdSize == size ? Color.clear : Color.mpTextTertiary.opacity(0.3), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            Text("\(householdSize == 6 ? "6+" : "\(householdSize)") \(householdSize == 1 ? "person" : "people")")
                .font(.mpSubheadline)
                .foregroundColor(.mpTextSecondary)

            Spacer()
            Spacer()
        }
    }
    
    private var dietaryPage: some View {
        VStack(spacing: MPSpacing.lg) {
            Spacer()

            Image(systemName: "leaf.fill")
                .font(.system(size: 80))
                .foregroundColor(.mpPrimary)

            Text("Dietary Restrictions")
                .font(.mpLargeTitle)
                .foregroundColor(.mpTextPrimary)

            Text("Choose one (optional)")
                .font(.mpBody)
                .foregroundColor(.mpTextSecondary)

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
            .padding(.horizontal, MPSpacing.lg)

            Spacer()
            Spacer()
        }
    }
    
    private var cuisinePage: some View {
        VStack(spacing: MPSpacing.lg) {
            Spacer()

            Text("🍽️")
                .font(.system(size: 80))

            Text("Cuisine Preferences")
                .font(.mpLargeTitle)
                .foregroundColor(.mpTextPrimary)

            Text("Select your favorite cuisines")
                .font(.mpBody)
                .foregroundColor(.mpTextSecondary)

            Spacer()

            ScrollView {
                ChipSelectionView(
                    items: CuisineType.allCases,
                    selectedItems: $selectedCuisines,
                    itemLabel: { "\($0.icon) \($0.rawValue)" },
                    itemIcon: { _ in nil }
                )
            }
            .padding(.horizontal, MPSpacing.lg)

            if selectedCuisines.isEmpty {
                Text("Select at least one cuisine")
                    .font(.mpCaption)
                    .foregroundColor(.mpWarning)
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
        HStack(spacing: MPSpacing.md) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(.mpPrimary)
                .frame(width: 44, height: 44)
                .background(Color.mpPrimary.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.small))

            VStack(alignment: .leading, spacing: MPSpacing.xs) {
                Text(title)
                    .font(.mpHeadline)
                    .foregroundColor(.mpTextPrimary)
                Text(description)
                    .font(.mpCaption)
                    .foregroundColor(.mpTextSecondary)
            }

            Spacer()
        }
    }
}

#Preview {
    OnboardingView()
        .modelContainer(for: UserPreferences.self, inMemory: true)
}

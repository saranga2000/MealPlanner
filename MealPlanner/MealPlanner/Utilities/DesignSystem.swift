import SwiftUI

// MARK: - Color Palette

extension Color {
    // Primary brand colors
    static let mpPrimary = Color(red: 0.20, green: 0.55, blue: 0.35)       // #338C59 - warm, natural green
    static let mpPrimaryLight = Color(red: 0.30, green: 0.70, blue: 0.48)  // #4DB37A
    static let mpPrimaryDark = Color(red: 0.12, green: 0.40, blue: 0.24)   // #1F663D

    // Accent
    static let mpAccent = Color(red: 0.90, green: 0.45, blue: 0.15)        // #E67326 - warm orange, for CTAs
    static let mpAccentLight = Color(red: 0.95, green: 0.60, blue: 0.35)   // #F29959

    // Background layers
    static let mpBackground = Color(red: 0.98, green: 0.97, blue: 0.95)    // #FAF8F2 - warm off-white
    static let mpSurface = Color.white
    static let mpSurfaceElevated = Color.white

    // Text
    static let mpTextPrimary = Color(red: 0.15, green: 0.12, blue: 0.10)   // #26201A - warm near-black
    static let mpTextSecondary = Color(red: 0.45, green: 0.40, blue: 0.38) // #736661
    static let mpTextTertiary = Color(red: 0.65, green: 0.60, blue: 0.58)  // #A69994

    // Semantic — nutrition
    static let mpCalorie = Color(red: 0.90, green: 0.45, blue: 0.15)       // warm orange (same as accent)
    static let mpProtein = Color(red: 0.30, green: 0.55, blue: 0.75)       // #4D8CBF - calm blue
    static let mpCarbs = Color(red: 0.45, green: 0.70, blue: 0.40)         // #73B366 - soft green
    static let mpFat = Color(red: 0.85, green: 0.65, blue: 0.25)           // #D9A640 - amber/gold

    // Status
    static let mpSuccess = Color(red: 0.30, green: 0.70, blue: 0.40)       // #4DB366
    static let mpWarning = Color(red: 0.90, green: 0.70, blue: 0.20)       // #E6B333
    static let mpError = Color(red: 0.85, green: 0.30, blue: 0.25)         // #D94D40
}

// MARK: - Typography

extension Font {
    static let mpLargeTitle = Font.system(size: 28, weight: .bold, design: .rounded)
    static let mpTitle = Font.system(size: 22, weight: .bold, design: .rounded)
    static let mpHeadline = Font.system(size: 17, weight: .semibold)
    static let mpSubheadline = Font.system(size: 15, weight: .medium)
    static let mpBody = Font.system(size: 15, weight: .regular)
    static let mpCallout = Font.system(size: 13, weight: .medium)
    static let mpCaption = Font.system(size: 12, weight: .regular)
    static let mpCaptionBold = Font.system(size: 12, weight: .semibold)
}

// MARK: - Spacing

enum MPSpacing {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
    static let xxl: CGFloat = 48
}

// MARK: - Corner Radius

enum MPCornerRadius {
    static let small: CGFloat = 8
    static let medium: CGFloat = 12
    static let large: CGFloat = 16
    static let card: CGFloat = 20
}

// MARK: - Recipe Image Placeholder

struct RecipeImagePlaceholder: View {
    var body: some View {
        ZStack {
            Color(red: 0.92, green: 0.90, blue: 0.87) // warm gray
            Image(systemName: "fork.knife")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Color.mpTextTertiary)
        }
    }
}

// MARK: - Macro Chip

struct MacroChip: View {
    let label: String
    let value: String
    let color: Color

    var body: some View {
        HStack(spacing: MPSpacing.xs) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text("\(value) \(label)")
                .font(.mpCaptionBold)
                .foregroundStyle(Color.mpTextSecondary)
        }
        .padding(.horizontal, MPSpacing.sm)
        .padding(.vertical, MPSpacing.xs)
        .background(color.opacity(0.12))
        .clipShape(Capsule())
    }
}

// MARK: - Shimmer Modifier

struct ShimmerModifier: ViewModifier {
    @State private var phase: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .overlay(
                LinearGradient(
                    colors: [
                        .clear,
                        Color.white.opacity(0.4),
                        .clear
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .offset(x: phase)
                .mask(content)
            )
            .onAppear {
                withAnimation(.linear(duration: 1.5).repeatForever(autoreverses: false)) {
                    phase = UIScreen.main.bounds.width
                }
            }
    }
}

extension View {
    func shimmer() -> some View {
        modifier(ShimmerModifier())
    }
}

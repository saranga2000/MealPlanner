import SwiftUI

struct BoundingBoxOverlay: View {
    let items: [RecognizedItem]
    let selectedItems: Set<UUID>
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ForEach(items) { item in
                    BoundingBoxView(
                        item: item,
                        isSelected: selectedItems.contains(item.id),
                        frame: convertBoundingBox(item.boundingBox, in: geometry.size)
                    )
                }
            }
        }
    }
    
    // Convert normalized bounding box to screen coordinates
    private func convertBoundingBox(_ box: CGRect, in size: CGSize) -> CGRect {
        // Vision API returns normalized coordinates (0-1)
        // Y is inverted (origin at bottom-left in Vision, top-left in SwiftUI)
        let x = box.minX * size.width
        let y = (1 - box.maxY) * size.height  // Flip Y coordinate
        let width = box.width * size.width
        let height = box.height * size.height
        
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

// MARK: - Individual Bounding Box
struct BoundingBoxView: View {
    let item: RecognizedItem
    let isSelected: Bool
    let frame: CGRect
    
    @State private var isAnimating = false
    
    var body: some View {
        ZStack(alignment: .topLeading) {
            // Bounding box rectangle
            RoundedRectangle(cornerRadius: 4)
                .stroke(boxColor, lineWidth: isSelected ? 3 : 2)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(boxColor.opacity(isSelected ? 0.2 : 0.1))
                )
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
            
            // Label tag
            HStack(spacing: 4) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption2)
                }
                
                Text(item.name)
                    .font(.caption2)
                    .fontWeight(.medium)
                
                Text("\(Int(item.confidence * 100))%")
                    .font(.caption2)
                    .opacity(0.7)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(boxColor)
            .foregroundColor(.white)
            .cornerRadius(4)
            .position(x: frame.minX + 50, y: frame.minY - 10)
            
            // Corner indicators for selected items
            if isSelected {
                // Top-left
                CornerIndicator()
                    .position(x: frame.minX, y: frame.minY)
                
                // Top-right
                CornerIndicator()
                    .rotationEffect(.degrees(90))
                    .position(x: frame.maxX, y: frame.minY)
                
                // Bottom-left
                CornerIndicator()
                    .rotationEffect(.degrees(-90))
                    .position(x: frame.minX, y: frame.maxY)
                
                // Bottom-right
                CornerIndicator()
                    .rotationEffect(.degrees(180))
                    .position(x: frame.maxX, y: frame.maxY)
            }
        }
        .animation(.spring(response: 0.3), value: isSelected)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) {
                isAnimating = true
            }
        }
    }
    
    private var boxColor: Color {
        if isSelected {
            return .green
        }
        
        // Color based on confidence
        if item.confidence > 0.8 {
            return .green
        } else if item.confidence > 0.6 {
            return .orange
        } else {
            return .red
        }
    }
}

// MARK: - Corner Indicator
struct CornerIndicator: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 12))
            path.addLine(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: 12, y: 0))
        }
        .stroke(Color.green, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        .frame(width: 12, height: 12)
    }
}

// MARK: - Scanning Animation Overlay
struct ScanningOverlay: View {
    @State private var offset: CGFloat = 0
    
    var body: some View {
        GeometryReader { geometry in
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [.clear, .green.opacity(0.3), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 100)
                .offset(y: offset)
                .onAppear {
                    withAnimation(.linear(duration: 2).repeatForever(autoreverses: false)) {
                        offset = geometry.size.height
                    }
                }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Focus Indicator
struct FocusIndicatorView: View {
    let position: CGPoint
    @State private var scale: CGFloat = 1.5
    @State private var opacity: Double = 1
    
    var body: some View {
        ZStack {
            // Outer ring
            Circle()
                .stroke(Color.yellow, lineWidth: 2)
                .frame(width: 80, height: 80)
                .scaleEffect(scale)
                .opacity(opacity)
            
            // Inner crosshair
            Group {
                Rectangle()
                    .fill(Color.yellow)
                    .frame(width: 30, height: 2)
                
                Rectangle()
                    .fill(Color.yellow)
                    .frame(width: 2, height: 30)
            }
            .opacity(opacity)
        }
        .position(position)
        .onAppear {
            withAnimation(.easeOut(duration: 0.3)) {
                scale = 1
            }
            withAnimation(.easeOut(duration: 0.8).delay(0.3)) {
                opacity = 0
            }
        }
    }
}

#Preview {
    ZStack {
        Color.black
        
        BoundingBoxOverlay(
            items: [
                RecognizedItem(
                    name: "Apple",
                    confidence: 0.92,
                    boundingBox: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.25),
                    category: .produce
                ),
                RecognizedItem(
                    name: "Banana",
                    confidence: 0.78,
                    boundingBox: CGRect(x: 0.5, y: 0.4, width: 0.4, height: 0.3),
                    category: .produce
                ),
                RecognizedItem(
                    name: "Orange",
                    confidence: 0.55,
                    boundingBox: CGRect(x: 0.2, y: 0.6, width: 0.25, height: 0.2),
                    category: .produce
                )
            ],
            selectedItems: []
        )
    }
}

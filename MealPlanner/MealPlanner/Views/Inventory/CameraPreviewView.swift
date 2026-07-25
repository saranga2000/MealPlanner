import SwiftUI
import AVFoundation

struct CameraPreviewView: View {
    @ObservedObject var cameraManager: CameraManager
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if cameraManager.isSessionConfigured {
                    CameraPreviewRepresentable(cameraManager: cameraManager)
                } else {
                    // Show placeholder while initializing
                    CameraPlaceholderView(status: cameraManager.status)
                }
            }
        }
    }
}

// MARK: - Camera Placeholder (for simulator/preview or while initializing)
struct CameraPlaceholderView: View {
    let status: CameraScanStatus
    
    var body: some View {
        ZStack {
            Color.black
            
            VStack(spacing: 16) {
                if status == .initializing {
                    ProgressView()
                        .scaleEffect(1.5)
                        .tint(.white)
                } else {
                    Image(systemName: status.icon)
                        .font(.system(size: 60))
                        .foregroundColor(status.color.opacity(0.7))
                }
                
                Text(status.displayText)
                    .font(.headline)
                    .foregroundColor(.white.opacity(0.8))
                
                #if targetEnvironment(simulator)
                Text("Camera not available in simulator")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.5))
                #endif
            }
        }
    }
}

#Preview {
    CameraPlaceholderView(status: .initializing)
}

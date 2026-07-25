@preconcurrency import AVFoundation
import UIKit
import SwiftUI
import CoreImage

// MARK: - Camera Scan Status
enum CameraScanStatus: Equatable {
    case initializing
    case ready
    case capturing
    case analyzing
    case detected(count: Int)
    case awaitingConfirmation
    case error(String)
    
    var displayText: String {
        switch self {
        case .initializing: return "Initializing camera..."
        case .ready: return "Point camera at ingredients"
        case .capturing: return "Capturing image..."
        case .analyzing: return "Analyzing image..."
        case .detected(let count): return "\(count) items detected"
        case .awaitingConfirmation: return "Review and confirm items"
        case .error(let message): return "Error: \(message)"
        }
    }
    
    var icon: String {
        switch self {
        case .initializing: return "gear"
        case .ready: return "camera.viewfinder"
        case .capturing: return "camera.shutter.button"
        case .analyzing: return "magnifyingglass"
        case .detected: return "checkmark.circle"
        case .awaitingConfirmation: return "hand.tap"
        case .error: return "exclamationmark.triangle"
        }
    }
    
    var color: Color {
        switch self {
        case .initializing: return .orange
        case .ready: return .blue
        case .capturing: return .yellow
        case .analyzing: return .purple
        case .detected: return .green
        case .awaitingConfirmation: return .cyan
        case .error: return .red
        }
    }
}

// MARK: - Frame Handler Protocol
protocol CameraFrameHandler: AnyObject {
    func cameraManager(_ manager: CameraManager, didCaptureFrame image: UIImage)
}

// MARK: - Camera Manager
@MainActor
final class CameraManager: NSObject, ObservableObject {
    @Published var isAuthorized = false
    @Published var isCameraAvailable = false
    @Published var isSessionRunning = false
    @Published var isSessionConfigured = false
    @Published var capturedImage: UIImage?
    @Published var error: String?
    @Published var status: CameraScanStatus = .initializing
    @Published var latestFrame: UIImage?
    
    // Real-time scanning
    @Published var isRealTimeEnabled = true
    var frameHandler: CameraFrameHandler?
    private var lastFrameTime: Date = .distantPast
    private let frameInterval: TimeInterval = 3.0 // Analyze every 3 seconds to avoid API rate limits
    private var isAnalyzingFrame = false
    
    private var captureSession: AVCaptureSession?
    private var photoOutput: AVCapturePhotoOutput?
    private var videoOutput: AVCaptureVideoDataOutput?
    private var videoPreviewLayer: AVCaptureVideoPreviewLayer?
    private let videoOutputQueue = DispatchQueue(label: "com.mealplanner.videooutput", qos: .userInteractive)
    
    private var photoContinuation: CheckedContinuation<UIImage, Error>?
    
    override init() {
        super.init()
        checkCameraAvailability()
    }
    
    // MARK: - Setup
    
    func checkCameraAvailability() {
        isCameraAvailable = UIImagePickerController.isSourceTypeAvailable(.camera)
    }
    
    func requestAuthorization() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            isAuthorized = true
            return true
            
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            isAuthorized = granted
            return granted
            
        case .denied, .restricted:
            isAuthorized = false
            return false
            
        @unknown default:
            isAuthorized = false
            return false
        }
    }
    
    func setupCaptureSession() async throws {
        status = .initializing
        
        guard await requestAuthorization() else {
            status = .error("Camera permission denied")
            throw AppError.permissionDenied
        }
        
        guard isCameraAvailable else {
            status = .error("Camera not available")
            throw AppError.cameraNotAvailable
        }
        
        let session = AVCaptureSession()
        session.sessionPreset = .photo
        
        // Setup input
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            status = .error("Camera not found")
            throw AppError.cameraNotAvailable
        }
        
        let input = try AVCaptureDeviceInput(device: camera)
        
        guard session.canAddInput(input) else {
            status = .error("Cannot add camera input")
            throw AppError.cameraNotAvailable
        }
        session.addInput(input)
        
        // Setup photo output
        let output = AVCapturePhotoOutput()
        output.maxPhotoQualityPrioritization = .quality
        
        guard session.canAddOutput(output) else {
            status = .error("Cannot add photo output")
            throw AppError.cameraNotAvailable
        }
        session.addOutput(output)
        
        // Setup video data output for real-time frame capture
        let videoDataOutput = AVCaptureVideoDataOutput()
        videoDataOutput.setSampleBufferDelegate(self, queue: videoOutputQueue)
        videoDataOutput.alwaysDiscardsLateVideoFrames = true
        videoDataOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        
        if session.canAddOutput(videoDataOutput) {
            session.addOutput(videoDataOutput)
            self.videoOutput = videoDataOutput
        }
        
        self.captureSession = session
        self.photoOutput = output
        self.isSessionConfigured = true
        
        // Create preview layer after session is configured
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        self.videoPreviewLayer = layer
    }
    
    func startSession() {
        guard let session = captureSession, !session.isRunning else { return }
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            session.startRunning()
            
            DispatchQueue.main.async {
                self?.isSessionRunning = true
                self?.status = .ready
            }
        }
    }
    
    func stopSession() {
        guard let session = captureSession, session.isRunning else { return }
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            session.stopRunning()
            
            DispatchQueue.main.async {
                self?.isSessionRunning = false
            }
        }
    }
    
    // MARK: - Convenience methods for CameraScanView
    
    func configure() async {
        do {
            try await setupCaptureSession()
        } catch {
            self.error = error.localizedDescription
            self.status = .error(error.localizedDescription)
        }
    }
    
    func start() async {
        startSession()
    }
    
    func stop() async {
        stopSession()
    }
    
    func toggleFlash(_ enabled: Bool) {
        guard let device = AVCaptureDevice.default(for: .video),
              device.hasTorch else { return }
        
        do {
            try device.lockForConfiguration()
            device.torchMode = enabled ? .on : .off
            device.unlockForConfiguration()
        } catch {
            self.error = "Failed to toggle flash"
        }
    }
    
    // MARK: - Capture Photo
    
    func capturePhoto() async throws -> UIImage {
        guard let photoOutput = photoOutput else {
            throw AppError.cameraNotAvailable
        }
        
        status = .capturing
        
        return try await withCheckedThrowingContinuation { continuation in
            self.photoContinuation = continuation
            
            let settings = AVCapturePhotoSettings()
            settings.photoQualityPrioritization = .quality
            
            photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }
    
    // MARK: - Preview Layer
    
    func getPreviewLayer() -> AVCaptureVideoPreviewLayer? {
        return videoPreviewLayer
    }
    
    var previewLayer: AVCaptureVideoPreviewLayer? {
        return videoPreviewLayer
    }
}

// MARK: - AVCapturePhotoCaptureDelegate
extension CameraManager: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        Task { @MainActor in
            if let error = error {
                status = .error(error.localizedDescription)
                photoContinuation?.resume(throwing: error)
                photoContinuation = nil
                return
            }
            
            guard let imageData = photo.fileDataRepresentation(),
                  let image = UIImage(data: imageData) else {
                let error = AppError.parseError("Failed to process captured image")
                status = .error("Failed to process image")
                photoContinuation?.resume(throwing: error)
                photoContinuation = nil
                return
            }
            
            capturedImage = image
            status = .analyzing
            photoContinuation?.resume(returning: image)
            photoContinuation = nil
        }
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate
extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        // Check if enough time has passed since last frame analysis
        let now = Date()
        
        Task { @MainActor in
            // Skip if not enough time has passed or already analyzing
            guard isRealTimeEnabled,
                  !isAnalyzingFrame,
                  now.timeIntervalSince(lastFrameTime) >= frameInterval else {
                return
            }
            
            // Convert sample buffer to UIImage
            guard let image = imageFromSampleBuffer(sampleBuffer) else {
                return
            }
            
            lastFrameTime = now
            latestFrame = image
            
            // Notify frame handler for analysis
            frameHandler?.cameraManager(self, didCaptureFrame: image)
        }
    }
    
    nonisolated private func imageFromSampleBuffer(_ sampleBuffer: CMSampleBuffer) -> UIImage? {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return nil
        }
        
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let context = CIContext()
        
        guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else {
            return nil
        }
        
        // Rotate image to correct orientation
        return UIImage(cgImage: cgImage, scale: 1.0, orientation: .right)
    }
}

// MARK: - Camera Preview Representable
struct CameraPreviewRepresentable: UIViewRepresentable {
    @ObservedObject var cameraManager: CameraManager
    
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .black
        return view
    }
    
    func updateUIView(_ uiView: UIView, context: Context) {
        // Only add preview layer when session is configured
        guard cameraManager.isSessionConfigured,
              let previewLayer = cameraManager.previewLayer else {
            return
        }
        
        // Check if layer is already added
        if previewLayer.superlayer != uiView.layer {
            // Remove any existing sublayers
            uiView.layer.sublayers?.forEach { $0.removeFromSuperlayer() }
            
            previewLayer.frame = uiView.bounds
            uiView.layer.addSublayer(previewLayer)
        }
        
        // Update frame on layout changes
        DispatchQueue.main.async {
            previewLayer.frame = uiView.bounds
        }
    }
}

import SwiftUI
import AVFoundation
import PhotosUI

// MARK: - Scan Mode
enum ScanMode: String, CaseIterable {
    case ingredient = "Ingredients"
    case barcode = "Barcode"
    
    var icon: String {
        switch self {
        case .ingredient: return "carrot"
        case .barcode: return "barcode.viewfinder"
        }
    }
}

struct CameraScanView: View {
    let onItemsRecognized: ([RecognizedItem]) -> Void
    
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel = CameraScanViewModel()
    
    @State private var recognizedItems: [RecognizedItem] = []
    @State private var selectedItems: Set<UUID> = []
    @State private var showConfirmation = false
    @State private var flashEnabled = false
    @State private var scanMode: ScanMode = .ingredient
    @State private var showPhotoPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var realTimeEnabled = true
    
    var body: some View {
        ZStack {
            // Camera preview
            CameraPreviewView(cameraManager: viewModel.cameraManager)
                .ignoresSafeArea()
            
            // Bounding box overlays (only for ingredient mode)
            if scanMode == .ingredient {
                BoundingBoxOverlay(items: recognizedItems, selectedItems: selectedItems)
            }
            
            // UI Overlay
            VStack(spacing: 0) {
                // Top bar with status
                topBar
                
                Spacer()
                
                // Real-time toggle (only for ingredient mode)
                if scanMode == .ingredient {
                    realTimeToggle
                        .padding(.bottom, 8)
                }
                
                // Status indicator
                statusIndicator
                    .padding(.bottom, 16)
                
                // Detected items list (real-time)
                if !recognizedItems.isEmpty {
                    detectedItemsList
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                
                // Bottom controls
                bottomControls
            }
        }
        .animation(.spring(response: 0.3), value: recognizedItems.count)
        .animation(.spring(response: 0.3), value: viewModel.status)
        .onAppear {
            viewModel.startCamera()
        }
        .onDisappear {
            viewModel.stopCamera()
        }
        .onChange(of: viewModel.recognizedItems) { _, newItems in
            withAnimation(.spring(response: 0.3)) {
                recognizedItems = newItems
                // Auto-select items with good confidence
                selectedItems = Set(newItems.filter { $0.confidence > 0.6 }.map { $0.id })
                if !newItems.isEmpty {
                    viewModel.cameraManager.status = .detected(count: newItems.count)
                }
            }
        }
        .onChange(of: viewModel.scannedProduct) { _, product in
            if let product = product {
                // Convert barcode product to recognized item
                let item = RecognizedItem(
                    name: product.name,
                    confidence: 1.0,
                    boundingBox: .zero,
                    category: product.category
                )
                withAnimation {
                    recognizedItems = [item]
                    selectedItems = [item.id]
                    viewModel.cameraManager.status = .detected(count: 1)
                }
            }
        }
        .sheet(isPresented: $showConfirmation) {
            ConfirmItemsSheet(
                items: recognizedItems.filter { selectedItems.contains($0.id) },
                onConfirm: { confirmedItems in
                    onItemsRecognized(confirmedItems)
                    dismiss()
                },
                onCancel: {
                    showConfirmation = false
                }
            )
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $selectedPhotoItem, matching: .images)
        .onChange(of: selectedPhotoItem) { _, item in
            if let item = item {
                loadPhoto(from: item)
            }
        }
    }
    
    // MARK: - Top Bar
    
    private var topBar: some View {
        VStack(spacing: 12) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.title2)
                        .foregroundColor(.white)
                        .padding(12)
                        .background(Color.black.opacity(0.5))
                        .clipShape(Circle())
                }
                
                Spacer()
                
                // Scan mode picker
                Picker("Mode", selection: $scanMode) {
                    ForEach(ScanMode.allCases, id: \.self) { mode in
                        Label(mode.rawValue, systemImage: mode.icon)
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
                
                Spacer()
                
                Button {
                    flashEnabled.toggle()
                    viewModel.cameraManager.toggleFlash(flashEnabled)
                } label: {
                    Image(systemName: flashEnabled ? "bolt.fill" : "bolt.slash")
                        .font(.title2)
                        .foregroundColor(flashEnabled ? .yellow : .white)
                        .padding(12)
                        .background(Color.black.opacity(0.5))
                        .clipShape(Circle())
                }
            }
        }
        .padding()
        .background(
            LinearGradient(
                colors: [Color.black.opacity(0.7), Color.clear],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
    
    // MARK: - Status Indicator
    
    private var statusIndicator: some View {
        HStack(spacing: 8) {
            if viewModel.status == .analyzing || viewModel.status == .capturing || viewModel.status == .initializing {
                ProgressView()
                    .tint(.white)
            } else {
                Image(systemName: viewModel.status.icon)
                    .foregroundColor(viewModel.status.color)
            }
            
            Text(viewModel.status.displayText)
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundColor(.white)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.6))
        .cornerRadius(20)
    }
    
    // MARK: - Real-time Toggle
    
    private var realTimeToggle: some View {
        Button {
            realTimeEnabled.toggle()
            viewModel.toggleRealTime(realTimeEnabled)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: realTimeEnabled ? "waveform.circle.fill" : "waveform.circle")
                    .foregroundColor(realTimeEnabled ? .green : .gray)
                
                Text(realTimeEnabled ? "Auto-scan ON" : "Auto-scan OFF")
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.5))
            .cornerRadius(15)
        }
    }
    
    // MARK: - Detected Items List
    
    private var detectedItemsList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Detected Items")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.white.opacity(0.9))
                
                Spacer()
                
                Text("\(selectedItems.count)/\(recognizedItems.count) selected")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.7))
            }
            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(recognizedItems) { item in
                        DetectedItemChip(
                            item: item,
                            isSelected: selectedItems.contains(item.id),
                            onToggle: {
                                withAnimation(.spring(response: 0.2)) {
                                    if selectedItems.contains(item.id) {
                                        selectedItems.remove(item.id)
                                    } else {
                                        selectedItems.insert(item.id)
                                    }
                                }
                            }
                        )
                    }
                }
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.black.opacity(0.7))
        )
        .padding(.horizontal)
    }
    
    // MARK: - Bottom Controls
    
    private var bottomControls: some View {
        VStack(spacing: 16) {
            HStack(spacing: 24) {
                // Gallery button
                Button {
                    showPhotoPicker = true
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "photo.on.rectangle")
                            .font(.title2)
                        Text("Gallery")
                            .font(.caption2)
                    }
                    .foregroundColor(.white)
                    .frame(width: 60, height: 60)
                    .background(Color.black.opacity(0.5))
                    .clipShape(Circle())
                }
                
                // Capture/Scan button
                Button {
                    if scanMode == .ingredient {
                        viewModel.captureAndAnalyze()
                    } else {
                        viewModel.scanBarcode()
                    }
                } label: {
                    ZStack {
                        Circle()
                            .stroke(viewModel.status.color, lineWidth: 4)
                            .frame(width: 80, height: 80)
                        
                        if viewModel.isProcessing {
                            ProgressView()
                                .scaleEffect(1.5)
                                .tint(.white)
                        } else {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 68, height: 68)
                            
                            Image(systemName: scanMode == .ingredient ? "camera" : "barcode.viewfinder")
                                .font(.title)
                                .foregroundColor(.black)
                        }
                    }
                }
                .disabled(viewModel.isProcessing)
                
                // Confirm button
                Button {
                    viewModel.cameraManager.status = .awaitingConfirmation
                    showConfirmation = true
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "checkmark")
                            .font(.title2)
                        Text("Confirm")
                            .font(.caption2)
                    }
                    .foregroundColor(selectedItems.isEmpty ? .gray : .white)
                    .frame(width: 60, height: 60)
                    .background(selectedItems.isEmpty ? Color.gray.opacity(0.3) : Color.green)
                    .clipShape(Circle())
                }
                .disabled(selectedItems.isEmpty)
            }
            .padding(.bottom, 30)
        }
        .padding()
        .background(
            LinearGradient(
                colors: [Color.clear, Color.black.opacity(0.8)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
    
    // MARK: - Helpers
    
    private func loadPhoto(from item: PhotosPickerItem) {
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                await viewModel.analyzeImage(image)
            }
        }
    }
}

// MARK: - Detected Item Chip
struct DetectedItemChip: View {
    let item: RecognizedItem
    let isSelected: Bool
    let onToggle: () -> Void
    
    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 6) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(isSelected ? .green : .white.opacity(0.6))
                
                Text(item.category.icon)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundColor(.white)
                    
                    Text("\(Int(item.confidence * 100))%")
                        .font(.caption2)
                        .foregroundColor(confidenceColor)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? Color.green.opacity(0.3) : Color.white.opacity(0.15))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(isSelected ? Color.green : Color.clear, lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }
    
    private var confidenceColor: Color {
        if item.confidence >= 0.8 {
            return .green
        } else if item.confidence >= 0.6 {
            return .yellow
        } else {
            return .red
        }
    }
}

// MARK: - Camera Scan View Model
@MainActor
class CameraScanViewModel: ObservableObject, CameraFrameHandler {
    let cameraManager = CameraManager()
    private let visionService = VisionAPIService()
    private let barcodeService = BarcodeProductService()
    
    @Published var recognizedItems: [RecognizedItem] = []
    @Published var scannedProduct: BarcodeProduct?
    @Published var isProcessing = false
    @Published var error: String?
    @Published var isRealTimeEnabled = true
    
    private var isAnalyzingRealTimeFrame = false
    
    var status: CameraScanStatus {
        cameraManager.status
    }
    
    init() {
        // Set self as frame handler after initialization
        Task { @MainActor in
            cameraManager.frameHandler = self
        }
    }
    
    func startCamera() {
        Task {
            await cameraManager.configure()
            cameraManager.isRealTimeEnabled = isRealTimeEnabled
            await cameraManager.start()
        }
    }
    
    func stopCamera() {
        Task {
            await cameraManager.stop()
        }
    }
    
    // MARK: - CameraFrameHandler
    
    nonisolated func cameraManager(_ manager: CameraManager, didCaptureFrame image: UIImage) {
        Task { @MainActor in
            await analyzeRealTimeFrame(image)
        }
    }
    
    private func analyzeRealTimeFrame(_ image: UIImage) async {
        guard !isAnalyzingRealTimeFrame, !isProcessing else { return }
        
        isAnalyzingRealTimeFrame = true
        cameraManager.status = .analyzing
        
        do {
            let items = try await visionService.analyzeImage(image)
            
            // Only update if we found items
            if !items.isEmpty {
                recognizedItems = items
                cameraManager.status = .detected(count: items.count)
            } else {
                cameraManager.status = .ready
            }
        } catch {
            // Don't show errors for real-time analysis - just continue
            cameraManager.status = .ready
            #if DEBUG
            print("Real-time analysis error: \(error.localizedDescription)")
            #endif
        }
        
        isAnalyzingRealTimeFrame = false
    }
    
    func captureAndAnalyze() {
        guard !isProcessing else { return }
        isProcessing = true
        
        // Temporarily disable real-time to avoid conflicts
        cameraManager.isRealTimeEnabled = false
        
        Task {
            do {
                cameraManager.status = .capturing
                let image = try await cameraManager.capturePhoto()
                
                cameraManager.status = .analyzing
                let items = try await visionService.analyzeImage(image)
                recognizedItems = items
                AnalyticsService.track(.cameraScanUsed)

                if items.isEmpty {
                    cameraManager.status = .ready
                } else {
                    cameraManager.status = .detected(count: items.count)
                }
            } catch {
                self.error = error.localizedDescription
                cameraManager.status = .error(error.localizedDescription)
            }
            
            // Re-enable real-time
            cameraManager.isRealTimeEnabled = isRealTimeEnabled
            isProcessing = false
        }
    }
    
    func scanBarcode() {
        guard !isProcessing else { return }
        isProcessing = true
        
        // Temporarily disable real-time
        cameraManager.isRealTimeEnabled = false
        
        Task {
            do {
                cameraManager.status = .capturing
                let image = try await cameraManager.capturePhoto()
                
                cameraManager.status = .analyzing
                if let product = try await barcodeService.lookupFromImage(image) {
                    scannedProduct = product
                    cameraManager.status = .detected(count: 1)
                    AnalyticsService.track(.barcodeScanUsed)
                } else {
                    cameraManager.status = .error("No barcode found")
                }
            } catch {
                self.error = error.localizedDescription
                cameraManager.status = .error(error.localizedDescription)
            }
            
            // Re-enable real-time
            cameraManager.isRealTimeEnabled = isRealTimeEnabled
            isProcessing = false
        }
    }
    
    func analyzeImage(_ image: UIImage) async {
        isProcessing = true
        cameraManager.isRealTimeEnabled = false
        cameraManager.status = .analyzing
        
        do {
            let items = try await visionService.analyzeImage(image)
            recognizedItems = items
            
            if items.isEmpty {
                cameraManager.status = .ready
            } else {
                cameraManager.status = .detected(count: items.count)
            }
        } catch {
            self.error = error.localizedDescription
            cameraManager.status = .error(error.localizedDescription)
        }
        
        cameraManager.isRealTimeEnabled = isRealTimeEnabled
        isProcessing = false
    }
    
    func toggleRealTime(_ enabled: Bool) {
        isRealTimeEnabled = enabled
        cameraManager.isRealTimeEnabled = enabled
    }
}

// MARK: - Confirm Items Sheet
struct ConfirmItemsSheet: View {
    let items: [RecognizedItem]
    let onConfirm: ([RecognizedItem]) -> Void
    let onCancel: () -> Void
    
    @State private var editedItems: [RecognizedItem]
    
    init(items: [RecognizedItem], onConfirm: @escaping ([RecognizedItem]) -> Void, onCancel: @escaping () -> Void) {
        self.items = items
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        _editedItems = State(initialValue: items)
    }
    
    var body: some View {
        NavigationStack {
            List {
                ForEach($editedItems) { $item in
                    HStack {
                        Text(item.category.icon)
                            .font(.title2)
                        
                        VStack(alignment: .leading, spacing: 4) {
                            TextField("Name", text: $item.name)
                                .font(.headline)
                            
                            HStack {
                                ConfidenceBadge(confidence: item.confidence)
                                
                                Text("• \(item.category.rawValue)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { indexSet in
                    editedItems.remove(atOffsets: indexSet)
                }
            }
            .navigationTitle("Confirm Items")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(editedItems.count)") {
                        onConfirm(editedItems)
                    }
                    .disabled(editedItems.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Confidence Badge
struct ConfidenceBadge: View {
    let confidence: Float
    
    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "chart.bar.fill")
                .font(.caption2)
            Text("\(Int(confidence * 100))%")
                .font(.caption)
        }
        .foregroundColor(confidenceColor)
    }
    
    private var confidenceColor: Color {
        if confidence >= 0.8 {
            return .green
        } else if confidence >= 0.6 {
            return .orange
        } else {
            return .red
        }
    }
}

#Preview {
    CameraScanView { items in
        #if DEBUG
        print("Recognized: \(items)")
        #endif
    }
}

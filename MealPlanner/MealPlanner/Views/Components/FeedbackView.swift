import SwiftUI

struct FeedbackView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var feedbackText = ""
    @State private var severity: FeedbackSeverity = .bug
    @State private var screenshot: UIImage?
    @State private var isSending = false
    @State private var toastMessage: String?
    @State private var toastIsError = false

    var currentScreen: String = "Unknown"

    var body: some View {
        NavigationStack {
            Form {
                Section("What happened?") {
                    TextEditor(text: $feedbackText)
                        .frame(minHeight: 120)
                        .font(.mpBody)
                }

                Section("Severity") {
                    Picker("Severity", selection: $severity) {
                        ForEach(FeedbackSeverity.allCases, id: \.self) { sev in
                            Text(sev.rawValue).tag(sev)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Screenshot") {
                    if let screenshot {
                        VStack(spacing: MPSpacing.sm) {
                            Image(uiImage: screenshot)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxHeight: 200)
                                .clipShape(RoundedRectangle(cornerRadius: MPCornerRadius.medium))

                            Button(role: .destructive) {
                                self.screenshot = nil
                            } label: {
                                Label("Remove Screenshot", systemImage: "xmark.circle.fill")
                                    .font(.mpCaption)
                            }
                        }
                    } else {
                        Button {
                            screenshot = FeedbackService.captureScreenshot()
                        } label: {
                            Label("Attach Screenshot", systemImage: "camera.viewfinder")
                                .font(.mpBody)
                                .foregroundStyle(Color.mpPrimary)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.mpBackground)
            .navigationTitle("Send Feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        sendFeedback()
                    } label: {
                        if isSending {
                            ProgressView()
                        } else {
                            Text("Send")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(feedbackText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending)
                }
            }
            .overlay(alignment: .bottom) {
                if let toast = toastMessage {
                    toastView(message: toast, isError: toastIsError)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .padding(.bottom, MPSpacing.lg)
                }
            }
        }
    }

    private func sendFeedback() {
        isSending = true
        Task {
            do {
                try await FeedbackService.submit(
                    feedback: feedbackText,
                    severity: severity.rawValue,
                    screenshot: screenshot,
                    currentScreen: currentScreen
                )
                await MainActor.run {
                    showToast("Feedback sent! Thank you.", isError: false)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        dismiss()
                    }
                }
            } catch {
                await MainActor.run {
                    showToast(error.localizedDescription, isError: true)
                    isSending = false
                }
            }
        }
    }

    private func showToast(_ message: String, isError: Bool) {
        withAnimation(.spring(response: 0.35)) {
            toastMessage = message
            toastIsError = isError
        }
        if !isError {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                withAnimation { toastMessage = nil }
            }
        }
    }

    private func toastView(message: String, isError: Bool) -> some View {
        HStack(spacing: MPSpacing.sm) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? Color.mpError : Color.mpSuccess)
            Text(message)
                .font(.mpCallout)
                .foregroundStyle(Color.mpTextPrimary)
        }
        .padding(.horizontal, MPSpacing.md)
        .padding(.vertical, MPSpacing.sm + 2)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.1), radius: 8, y: 4)
    }
}

#Preview {
    FeedbackView(currentScreen: "Settings")
}

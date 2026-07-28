import UIKit

enum FeedbackSeverity: String, CaseIterable {
    case bug = "Bug"
    case annoyance = "Annoyance"
    case suggestion = "Suggestion"
}

struct FeedbackService {

    static func captureScreenshot() -> UIImage? {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = scene.windows.first(where: { $0.isKeyWindow }) else {
            return nil
        }
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        return renderer.image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    static func submit(
        feedback: String,
        severity: String,
        screenshot: UIImage?,
        currentScreen: String
    ) async throws {
        let webhookURL = FeedbackConfig.webhookURL
        guard !webhookURL.isEmpty, let url = URL(string: webhookURL) else {
            throw FeedbackError.noWebhookConfigured
        }

        var payload: [String: Any] = [
            "timestamp": ISO8601DateFormatter().string(from: Date()),
            "device": UIDevice.current.model,
            "iosVersion": UIDevice.current.systemVersion,
            "currentScreen": currentScreen,
            "feedback": feedback,
            "severity": severity
        ]

        if let screenshot,
           let pngData = screenshot.pngData() {
            payload["screenshot"] = pngData.base64EncodedString()
        }

        let jsonData = try JSONSerialization.data(withJSONObject: payload)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = jsonData
        request.timeoutInterval = 10

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            throw FeedbackError.serverError
        }
    }

    enum FeedbackError: LocalizedError {
        case noWebhookConfigured
        case serverError

        var errorDescription: String? {
            switch self {
            case .noWebhookConfigured:
                return "No feedback webhook URL configured."
            case .serverError:
                return "Server returned an error. Please try again."
            }
        }
    }
}

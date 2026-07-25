import Foundation

enum AppError: Error, LocalizedError {
    case networkError(String)
    case apiError(String)
    case parseError(String)
    case notFound(String)
    case unauthorized
    case invalidInput(String)
    case cameraNotAvailable
    case permissionDenied
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .networkError(let message): return "Network error: \(message)"
        case .apiError(let message): return "API error: \(message)"
        case .parseError(let message): return "Parse error: \(message)"
        case .notFound(let message): return "Not found: \(message)"
        case .unauthorized: return "Unauthorized. Please check your API keys."
        case .invalidInput(let message): return "Invalid input: \(message)"
        case .cameraNotAvailable: return "Camera is not available on this device."
        case .permissionDenied: return "Permission denied. Please enable camera access in Settings."
        case .unknown(let message): return "Unknown error: \(message)"
        }
    }
}

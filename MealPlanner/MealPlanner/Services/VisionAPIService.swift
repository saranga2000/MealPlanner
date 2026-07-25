import Foundation
import UIKit
import Vision

// MARK: - Vision API Service (Local Only)
final class VisionAPIService {
    // No API keys needed for local Apple Vision
    
    init() {}
    
    // MARK: - Analyze Image (Ingredients)
    
    func analyzeImage(_ image: UIImage) async throws -> [RecognizedItem] {
        guard let cgImage = image.cgImage else {
            throw AppError.invalidInput("Could not get CGImage from input")
        }
        
        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error = error {
                    continuation.resume(throwing: AppError.parseError("Vision error: \(error.localizedDescription)"))
                    return
                }
                
                guard let observations = request.results as? [VNRecognizedTextObservation] else {
                    continuation.resume(returning: [])
                    return
                }
                
                let items = self.processObservations(observations)
                continuation.resume(returning: items)
            }
            
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: AppError.parseError("Failed to perform request: \(error.localizedDescription)"))
            }
        }
    }
    
    // MARK: - Receipt Scanning
    
    func recognizeReceiptText(from imageData: Data) async throws -> [RecognizedItem] {
        guard let image = UIImage(data: imageData), let cgImage = image.cgImage else {
             throw AppError.invalidInput("Invalid image data")
        }
        
        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error = error {
                    continuation.resume(throwing: AppError.parseError("Vision error: \(error.localizedDescription)"))
                    return
                }
                
                guard let observations = request.results as? [VNRecognizedTextObservation] else {
                    continuation.resume(returning: [])
                    return
                }
                
                // For receipts, we might want to capture more text, but sticking to food items for now
                let items = self.processObservations(observations)
                continuation.resume(returning: items)
            }
            
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: AppError.parseError("Failed to perform request: \(error.localizedDescription)"))
            }
        }
    }
     
    // MARK: - Helpers
    
    private func processObservations(_ observations: [VNRecognizedTextObservation]) -> [RecognizedItem] {
        var items: [RecognizedItem] = []
        var addedNames: Set<String> = []
        
        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }
            
            let text = candidate.string
            // Split by newlines or commas if multiple items appear
            let components = text.components(separatedBy: CharacterSet(charactersIn: "\n,"))
            
            for rawName in components {
                let normalizedName = normalizeIngredientName(rawName)
                
                guard isFoodRelated(normalizedName),
                      !addedNames.contains(normalizedName.lowercased()) else { continue }
                
                // Convert normalized rect (bottom-left origin) to UI rect
                let boundingBox = observation.boundingBox
                
                let item = RecognizedItem(
                    name: normalizedName,
                    confidence: candidate.confidence,
                    boundingBox: boundingBox,
                    category: CategoryInference.inferCategory(from: normalizedName)
                )
                
                items.append(item)
                addedNames.insert(normalizedName.lowercased())
            }
        }
        
        return items.sorted { $0.confidence > $1.confidence }
    }
    
    private func normalizeIngredientName(_ name: String) -> String {
        // Remove common prefixes/suffixes and normalize
        var normalized = name.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Remove numbers/quantities if they appear at start (simple heuristic)
        // e.g. "2 Onions" -> "Onions"
        if let first = normalized.split(separator: " ").first, Double(first) != nil {
             normalized = normalized.components(separatedBy: " ").dropFirst().joined(separator: " ")
        }
        
        normalized = normalized.capitalized
        return normalized
    }
    
    private func isFoodRelated(_ name: String) -> Bool {
        let lowercased = name.lowercased()
        if lowercased.count < 3 { return false } // Too short
        
        // Non-food items to filter out
        let nonFoodKeywords = [
            "total", "tax", "change", "due", "visa", "mastercard", "cash",
            "receipt", "thank", "visit", "store", "market", "lane", "date",
            "time", "subtotal", "balance", "item", "qty", "price", "amount",
            "discount", "save", "coupon", "telephone", "phone", "tel", "fax",
            "www", "http", "com", "net", "org", "email", "address", "street",
            "avenue", "road", "blvd", "drive"
        ]
        
        if nonFoodKeywords.contains(where: { lowercased.contains($0) }) {
            return false
        }
        
        // Positive list - if it contains known food words, keep it
        // This is a simplified list; in a real app, use a larger dictionary or ML model
        let foodKeywords = [
            // Vegetables
            "vegetable", "tomato", "onion", "garlic", "pepper", "carrot", "potato",
            "lettuce", "spinach", "broccoli", "cauliflower", "cucumber", "celery",
            "mushroom", "cabbage", "kale", "zucchini", "squash", "eggplant", "corn",
            "pea", "bean", "asparagus", "artichoke", "beet", "radish", "avocado",
            
            // Fruits
            "fruit", "apple", "banana", "orange", "lemon", "lime", "mango",
            "berry", "grape", "melon", "pear", "peach", "plum", "kiwi", "papaya",
            "pineapple", "coconut", "strawberry", "blueberry", "raspberry",
            
            // Proteins
            "meat", "chicken", "beef", "pork", "fish", "salmon", "tuna", "shrimp",
            "egg", "tofu", "turkey", "steak", "bacon", "sausage", "ham",
            
            // Dairy
            "milk", "cheese", "yogurt", "cream", "butter", "paneer", "cheddar",
            "mozzarella", "parmesan",
            
            // Grains
            "rice", "pasta", "bread", "flour", "noodle", "wheat", "oat", "tortilla",
            "bun", "bagel", "cereal",
            
            // Pantry
            "oil", "sauce", "vinegar", "sugar", "salt", "honey", "spice", "herb",
            "chocolate", "snack", "chip", "cookie", "cracker", "nut", "seed"
        ]
        
        return foodKeywords.contains(where: { lowercased.contains($0) })
    }
}

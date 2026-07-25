import Foundation
import UIKit
import Vision

// MARK: - Barcode Product Model
struct BarcodeProduct: Equatable {
    let barcode: String
    let name: String
    let brand: String?
    let category: IngredientCategory
    let imageURL: String?
    
    init(barcode: String, name: String, brand: String? = nil, category: IngredientCategory = .other, imageURL: String? = nil) {
        self.barcode = barcode
        self.name = name
        self.brand = brand
        self.category = category
        self.imageURL = imageURL
    }
}

// MARK: - Barcode Product Service
/// Uses Open Food Facts API (free, open-source food database)
final class BarcodeProductService {
    private let baseURL = "https://world.openfoodfacts.org/api/v2/product"
    
    // MARK: - Lookup from Image
    
    func lookupFromImage(_ image: UIImage) async throws -> BarcodeProduct? {
        // First, detect barcode from image using Vision
        guard let barcode = try await detectBarcode(in: image) else {
            return nil
        }
        
        return try await lookupProduct(barcode: barcode)
    }
    
    // MARK: - Detect Barcode
    
    private func detectBarcode(in image: UIImage) async throws -> String? {
        guard let cgImage = image.cgImage else {
            throw AppError.invalidInput("Invalid image")
        }
        
        return try await withCheckedThrowingContinuation { continuation in
            let request = VNDetectBarcodesRequest { request, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                
                guard let results = request.results as? [VNBarcodeObservation],
                      let barcode = results.first?.payloadStringValue else {
                    continuation.resume(returning: nil)
                    return
                }
                
                continuation.resume(returning: barcode)
            }
            
            // Configure for common product barcodes
            request.symbologies = [.ean8, .ean13, .upce, .code128, .code39, .code93, .itf14]
            
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
    
    // MARK: - Lookup Product
    
    func lookupProduct(barcode: String) async throws -> BarcodeProduct? {
        let urlString = "\(baseURL)/\(barcode).json"
        
        guard let url = URL(string: urlString) else {
            throw AppError.invalidInput("Invalid URL")
        }
        
        var request = URLRequest(url: url)
        request.setValue("MealPlannerApp/1.0", forHTTPHeaderField: "User-Agent")
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AppError.networkError("Invalid response")
        }
        
        guard httpResponse.statusCode == 200 else {
            if httpResponse.statusCode == 404 {
                return nil // Product not found
            }
            throw AppError.apiError("API error: \(httpResponse.statusCode)")
        }
        
        return try parseOpenFoodFactsResponse(data, barcode: barcode)
    }
    
    // MARK: - Parse Response
    
    private func parseOpenFoodFactsResponse(_ data: Data, barcode: String) throws -> BarcodeProduct? {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = json["status"] as? Int,
              status == 1,
              let product = json["product"] as? [String: Any] else {
            return nil
        }
        
        // Extract product name
        let name = product["product_name"] as? String
            ?? product["product_name_en"] as? String
            ?? product["generic_name"] as? String
            ?? "Unknown Product"
        
        // Extract brand
        let brand = product["brands"] as? String
        
        // Extract image
        let imageURL = product["image_url"] as? String
            ?? product["image_front_url"] as? String
        
        // Determine category from product data
        let category = inferCategory(from: product)
        
        return BarcodeProduct(
            barcode: barcode,
            name: name,
            brand: brand,
            category: category,
            imageURL: imageURL
        )
    }
    
    private func inferCategory(from product: [String: Any]) -> IngredientCategory {
        // Use categories from Open Food Facts
        let categories = (product["categories_tags"] as? [String]) ?? []
        let categoriesString = categories.joined(separator: " ").lowercased()
        
        // Also check the main category
        let mainCategory = (product["main_category"] as? String)?.lowercased() ?? ""
        let combined = categoriesString + " " + mainCategory
        
        // Map to our categories
        if combined.contains("fruit") || combined.contains("vegetable") || combined.contains("produce") {
            return .produce
        } else if combined.contains("meat") || combined.contains("poultry") || combined.contains("fish") || combined.contains("seafood") || combined.contains("protein") {
            return .protein
        } else if combined.contains("dairy") || combined.contains("milk") || combined.contains("cheese") || combined.contains("yogurt") {
            return .dairy
        } else if combined.contains("grain") || combined.contains("bread") || combined.contains("pasta") || combined.contains("cereal") || combined.contains("rice") {
            return .grains
        } else if combined.contains("frozen") {
            return .frozen
        } else if combined.contains("condiment") || combined.contains("sauce") || combined.contains("oil") || combined.contains("vinegar") {
            return .condiments
        } else if combined.contains("spice") || combined.contains("herb") || combined.contains("seasoning") {
            return .spices
        } else if combined.contains("canned") || combined.contains("pantry") || combined.contains("snack") {
            return .pantryStaple
        }
        
        return .other
    }
}

// MARK: - Alternative: UPC Item DB (backup service)
extension BarcodeProductService {
    /// Alternative lookup using UPC Item DB (also free)
    func lookupFromUPCItemDB(barcode: String) async throws -> BarcodeProduct? {
        let urlString = "https://api.upcitemdb.com/prod/trial/lookup?upc=\(barcode)"
        
        guard let url = URL(string: urlString) else {
            throw AppError.invalidInput("Invalid URL")
        }
        
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            return nil
        }
        
        return try parseUPCItemDBResponse(data, barcode: barcode)
    }
    
    private func parseUPCItemDBResponse(_ data: Data, barcode: String) throws -> BarcodeProduct? {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["items"] as? [[String: Any]],
              let firstItem = items.first else {
            return nil
        }
        
        let name = firstItem["title"] as? String ?? "Unknown Product"
        let brand = firstItem["brand"] as? String
        let imageURL = (firstItem["images"] as? [String])?.first
        
        // Infer category from title and brand
        let category = CategoryInference.inferCategory(from: name)
        
        return BarcodeProduct(
            barcode: barcode,
            name: name,
            brand: brand,
            category: category,
            imageURL: imageURL
        )
    }
}

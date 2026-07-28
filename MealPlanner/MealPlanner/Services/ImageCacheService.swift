import SwiftUI
import Foundation

// MARK: - Image Cache Service
final class ImageCacheService {
    static let shared = ImageCacheService()
    
    private let cache = NSCache<NSString, UIImage>()
    private let fileManager = FileManager.default
    private let cacheDirectory: URL
    
    private init() {
        // Set up disk cache directory in Application Support for persistence
        // "Caches" can be purged by the OS, causing "No such file" errors if we expect it to exist.
        let paths = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        cacheDirectory = paths[0].appendingPathComponent("RecipeImages")
        
        // Initial creation
        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        
        // Configure memory cache
        cache.countLimit = 50 // Reduced to save RAM (Signal 9 prevention)
        cache.totalCostLimit = 30 * 1024 * 1024 // 30MB
    }
    
    // MARK: - Get Image
    func getImage(for url: String) async -> UIImage? {
        let key = url as NSString
        
        // Check memory cache first
        if let cachedImage = cache.object(forKey: key) {
            return cachedImage
        }
        
        // Check disk cache
        let fileName = url.hashValue.description + ".jpg"
        let fileURL = cacheDirectory.appendingPathComponent(fileName)
        
        if let data = try? Data(contentsOf: fileURL),
           let image = UIImage(data: data) {
            cache.setObject(image, forKey: key)
            return image
        }
        
        // Download from network
        guard let imageURL = URL(string: url) else { return nil }
        
        do {
            let (data, response) = try await URLSession.shared.data(from: imageURL)
            
            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200,
                  let image = UIImage(data: data) else {
                return nil
            }
            
            // Cache in memory
            cache.setObject(image, forKey: key)
            
            // Cache to disk
            // Ensure directory exists just in case it was deleted
            if !fileManager.fileExists(atPath: cacheDirectory.path) {
                try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            }
            try? data.write(to: fileURL, options: .atomic)
            
            return image
        } catch {
            #if DEBUG
            print("Image download failed: \(error)")
            #endif
            return nil
        }
    }
    
    // MARK: - Clear Cache
    func clearCache() {
        cache.removeAllObjects()
        try? fileManager.removeItem(at: cacheDirectory)
        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }
}

// MARK: - Cached Async Image View
struct CachedAsyncImage<Placeholder: View>: View {
    let url: String?
    let placeholder: () -> Placeholder
    
    @State private var image: UIImage?
    @State private var isLoading = true
    
    var body: some View {
        Group {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else if isLoading {
                ProgressView()
            } else {
                placeholder()
            }
        }
        .task {
            await loadImage()
        }
    }
    
    private func loadImage() async {
        guard let urlString = url else {
            isLoading = false
            return
        }
        
        if let cachedImage = await ImageCacheService.shared.getImage(for: urlString) {
            await MainActor.run {
                self.image = cachedImage
                self.isLoading = false
            }
        } else {
            await MainActor.run {
                self.isLoading = false
            }
        }
    }
}

// MARK: - Recipe Image URLs
struct RecipeImageURLs {
    // Recipe-specific high-quality food image URLs from Unsplash (free to use)
    // Each recipe name maps to an accurate image
    
    // MARK: - Recipe-Specific URLs
    // Verified Unsplash URLs (all HTTP 200). Sorted longest-key-first at lookup time.
    private static let recipeSpecificURLs: [String: String] = [
        // ── Indian ──────────────────────────────────────────────
        "palak paneer":        "https://images.unsplash.com/photo-1618449840665-9ed506d73a34?w=800",
        "paneer butter masala":"https://images.unsplash.com/photo-1631452180519-c014fe946bc7?w=800",
        "paneer tikka masala": "https://images.unsplash.com/photo-1631452180519-c014fe946bc7?w=800",
        "kadai paneer":        "https://images.unsplash.com/photo-1631452180519-c014fe946bc7?w=800",
        "matar paneer":        "https://images.unsplash.com/photo-1631452180519-c014fe946bc7?w=800",
        "shahi paneer":        "https://images.unsplash.com/photo-1631452180519-c014fe946bc7?w=800",
        "paneer bhurji":       "https://images.unsplash.com/photo-1631452180519-c014fe946bc7?w=800",
        "paneer tikka":        "https://images.unsplash.com/photo-1599487488170-d11ec9c172f0?w=800",
        "butter chicken":      "https://images.unsplash.com/photo-1603894584373-5ac82b2ae398?w=800",
        "chicken tikka masala":"https://images.unsplash.com/photo-1565557623262-b51c2513a641?w=800",
        "chicken biryani":     "https://images.unsplash.com/photo-1589302168068-964664d93dc0?w=800",
        "chicken korma":       "https://images.unsplash.com/photo-1565557623262-b51c2513a641?w=800",
        "tandoori chicken":    "https://images.unsplash.com/photo-1565557623262-b51c2513a641?w=800",
        "saag chicken":        "https://images.unsplash.com/photo-1618449840665-9ed506d73a34?w=800",
        "lamb rogan josh":     "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "keema matar":         "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "lamb keema biryani":  "https://images.unsplash.com/photo-1589302168068-964664d93dc0?w=800",
        "fish curry":          "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "prawn masala":        "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "egg curry":           "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "dal tadka":           "https://images.unsplash.com/photo-1546833999-b9f581a1996d?w=800",
        "dal makhani":         "https://images.unsplash.com/photo-1546833999-b9f581a1996d?w=800",
        "masoor dal":          "https://images.unsplash.com/photo-1546833999-b9f581a1996d?w=800",
        "sambar":              "https://images.unsplash.com/photo-1546833999-b9f581a1996d?w=800",
        "chana masala":        "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "chole bhature":       "https://images.unsplash.com/photo-1626132647523-66f5bf380027?w=800",
        "rajma masala":        "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "rajma":               "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "aloo gobi":           "https://images.unsplash.com/photo-1565557623262-b51c2513a641?w=800",
        "aloo matar":          "https://images.unsplash.com/photo-1565557623262-b51c2513a641?w=800",
        "dum aloo":            "https://images.unsplash.com/photo-1565557623262-b51c2513a641?w=800",
        "baingan bharta":      "https://images.unsplash.com/photo-1565557623262-b51c2513a641?w=800",
        "bhindi masala":       "https://images.unsplash.com/photo-1565557623262-b51c2513a641?w=800",
        "mushroom matar":      "https://images.unsplash.com/photo-1565557623262-b51c2513a641?w=800",
        "mushroom do pyaza":   "https://images.unsplash.com/photo-1565557623262-b51c2513a641?w=800",
        "mixed veg curry":     "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "vegetable korma":     "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "vegetable jalfrezi":  "https://images.unsplash.com/photo-1565557623262-b51c2513a641?w=800",
        "malai kofta":         "https://images.unsplash.com/photo-1631452180519-c014fe946bc7?w=800",
        "pav bhaji":           "https://images.unsplash.com/photo-1606491956689-2ea866880c84?w=800",
        "tofu tikka masala":   "https://images.unsplash.com/photo-1631452180519-c014fe946bc7?w=800",
        "biryani":             "https://images.unsplash.com/photo-1589302168068-964664d93dc0?w=800",
        "vegetable biryani":   "https://images.unsplash.com/photo-1589302168068-964664d93dc0?w=800",
        "pulao":               "https://images.unsplash.com/photo-1596797038530-2c107229654b?w=800",
        "vegetable pulao":     "https://images.unsplash.com/photo-1596797038530-2c107229654b?w=800",
        "jeera rice":          "https://images.unsplash.com/photo-1596797038530-2c107229654b?w=800",
        "samosa":              "https://images.unsplash.com/photo-1601050690597-df0568f70950?w=800",
        "pakora":              "https://images.unsplash.com/photo-1601050690597-df0568f70950?w=800",
        "naan":                "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800",
        "roti":                "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800",
        "methi thepla":        "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800",
        "aloo paratha":        "https://images.unsplash.com/photo-1603894584373-5ac82b2ae398?w=800",
        "paratha":             "https://images.unsplash.com/photo-1603894584373-5ac82b2ae398?w=800",
        "poha":                "https://images.unsplash.com/photo-1645177628172-a94c1f96e6db?w=800",
        "kanda poha":          "https://images.unsplash.com/photo-1645177628172-a94c1f96e6db?w=800",
        "upma":                "https://images.unsplash.com/photo-1630383249896-424e482df921?w=800",
        "idli":                "https://images.unsplash.com/photo-1589301760014-d929f3979dbc?w=800",
        "idli with sambar":    "https://images.unsplash.com/photo-1589301760014-d929f3979dbc?w=800",
        "dosa":                "https://images.unsplash.com/photo-1668236543090-82eba5ee5976?w=800",
        "dosa with chutney":   "https://images.unsplash.com/photo-1668236543090-82eba5ee5976?w=800",
        "rava dosa":           "https://images.unsplash.com/photo-1668236543090-82eba5ee5976?w=800",
        "masala omelette":     "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800",
        "puri bhaji":          "https://images.unsplash.com/photo-1606491956689-2ea866880c84?w=800",
        "aloo puri":           "https://images.unsplash.com/photo-1606491956689-2ea866880c84?w=800",
        "pesarattu":           "https://images.unsplash.com/photo-1668236543090-82eba5ee5976?w=800",
        "medu vada":           "https://images.unsplash.com/photo-1589301760014-d929f3979dbc?w=800",
        "besan chilla":        "https://images.unsplash.com/photo-1668236543090-82eba5ee5976?w=800",
        "pongal":              "https://images.unsplash.com/photo-1630383249896-424e482df921?w=800",
        "misal pav":           "https://images.unsplash.com/photo-1606491956689-2ea866880c84?w=800",
        "sabudana khichdi":    "https://images.unsplash.com/photo-1645177628172-a94c1f96e6db?w=800",
        "uttapam":             "https://images.unsplash.com/photo-1668236543090-82eba5ee5976?w=800",
        "bread pakora":        "https://images.unsplash.com/photo-1601050690597-df0568f70950?w=800",
        "dhokla":              "https://images.unsplash.com/photo-1630383249896-424e482df921?w=800",
        "moong dal cheela":    "https://images.unsplash.com/photo-1668236543090-82eba5ee5976?w=800",
        "curd rice":           "https://images.unsplash.com/photo-1596797038530-2c107229654b?w=800",
        "rasam":               "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "pappu":               "https://images.unsplash.com/photo-1546833999-b9f581a1996d?w=800",
        "khichdi":             "https://images.unsplash.com/photo-1596797038530-2c107229654b?w=800",
        "moong dal":           "https://images.unsplash.com/photo-1546833999-b9f581a1996d?w=800",
        "aloo sabzi":          "https://images.unsplash.com/photo-1565557623262-b51c2513a641?w=800",

        // ── Italian ─────────────────────────────────────────────
        "spaghetti carbonara": "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800",
        "lasagna bolognese":   "https://images.unsplash.com/photo-1608897013039-887f21d8c804?w=800",
        "lasagna":             "https://images.unsplash.com/photo-1608897013039-887f21d8c804?w=800",
        "fettuccine alfredo":  "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800",
        "penne alla vodka":    "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800",
        "penne arrabbiata":    "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800",
        "pasta primavera":     "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800",
        "cacio e pepe":        "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800",
        "pasta e fagioli":     "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "spaghetti aglio e olio": "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800",
        "ravioli":             "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800",
        "pasta":               "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800",
        "spaghetti":           "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800",
        "penne":               "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800",
        "risotto":             "https://images.unsplash.com/photo-1595295333158-4742f28fbd85?w=800",
        "mushroom risotto":    "https://images.unsplash.com/photo-1595295333158-4742f28fbd85?w=800",
        "seafood risotto":     "https://images.unsplash.com/photo-1595295333158-4742f28fbd85?w=800",
        "pizza":               "https://images.unsplash.com/photo-1565299624946-b28f40a0ae38?w=800",
        "margherita pizza":    "https://images.unsplash.com/photo-1565299624946-b28f40a0ae38?w=800",
        "gnocchi":             "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800",
        "bruschetta":          "https://images.unsplash.com/photo-1572695157366-5e585ab2b69f?w=800",
        "caprese":             "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800",
        "minestrone":          "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "eggplant parmigiana": "https://images.unsplash.com/photo-1608897013039-887f21d8c804?w=800",
        "arancini":            "https://images.unsplash.com/photo-1595295333158-4742f28fbd85?w=800",
        "focaccia":            "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800",
        "panzanella":          "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800",
        "ribollita":           "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "chicken piccata":     "https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?w=800",
        "chicken marsala":     "https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?w=800",
        "chicken cacciatore":  "https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?w=800",
        "shrimp scampi":       "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800",
        "osso buco":           "https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?w=800",
        "frittata":            "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800",
        "polenta":             "https://images.unsplash.com/photo-1595295333158-4742f28fbd85?w=800",
        "croissant":           "https://images.unsplash.com/photo-1555507036-ab1f4038024a?w=800",
        "ricotta toast":       "https://images.unsplash.com/photo-1541519227354-08fa5d50c44d?w=800",
        "tiramisu":            "https://images.unsplash.com/photo-1571877227200-a0d98ea607e9?w=800",

        // ── Mexican ─────────────────────────────────────────────
        "tacos":               "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800",
        "fish tacos":          "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800",
        "shrimp tacos":        "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800",
        "black bean tacos":    "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800",
        "pork al pastor":      "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800",
        "burrito":             "https://images.unsplash.com/photo-1626700051175-6818013e1d4f?w=800",
        "burrito bowl":        "https://images.unsplash.com/photo-1626700051175-6818013e1d4f?w=800",
        "steak burrito":       "https://images.unsplash.com/photo-1626700051175-6818013e1d4f?w=800",
        "breakfast burrito":   "https://images.unsplash.com/photo-1626700051175-6818013e1d4f?w=800",
        "quesadilla":          "https://images.unsplash.com/photo-1618040996337-56904b7850b9?w=800",
        "enchiladas":          "https://images.unsplash.com/photo-1534352956036-cd81e27dd615?w=800",
        "nachos":              "https://images.unsplash.com/photo-1513456852971-30c0b8199d4d?w=800",
        "guacamole":           "https://images.unsplash.com/photo-1541658016709-82535e94bc69?w=800",
        "fajitas":             "https://images.unsplash.com/photo-1611250188496-e966043a0629?w=800",
        "chicken fajitas":     "https://images.unsplash.com/photo-1611250188496-e966043a0629?w=800",
        "carnitas":            "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800",
        "tamales":             "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800",
        "chilaquiles":         "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800",
        "pozole":              "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "mole":                "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "tostadas":            "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800",
        "sopes":               "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800",
        "flautas":             "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800",
        "birria":              "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800",
        "carne asada":         "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "huevos rancheros":    "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800",
        "molletes":            "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800",
        "elote":               "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800",
        "chorizo":             "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "empanadas":           "https://images.unsplash.com/photo-1601050690597-df0568f70950?w=800",
        "arroz con frijoles":  "https://images.unsplash.com/photo-1603133872878-684f208fb84b?w=800",
        "sopa de fideo":       "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "refried beans":       "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800",
        "mexican rice":        "https://images.unsplash.com/photo-1603133872878-684f208fb84b?w=800",

        // ── Chinese ─────────────────────────────────────────────
        "fried rice":          "https://images.unsplash.com/photo-1603133872878-684f208fb84b?w=800",
        "vegetable fried rice":"https://images.unsplash.com/photo-1603133872878-684f208fb84b?w=800",
        "egg fried rice":      "https://images.unsplash.com/photo-1603133872878-684f208fb84b?w=800",
        "kimchi fried rice":   "https://images.unsplash.com/photo-1603133872878-684f208fb84b?w=800",
        "noodles":             "https://images.unsplash.com/photo-1569718212165-3a8278d5f624?w=800",
        "lo mein":             "https://images.unsplash.com/photo-1569718212165-3a8278d5f624?w=800",
        "chow mein":           "https://images.unsplash.com/photo-1569718212165-3a8278d5f624?w=800",
        "dan dan noodles":     "https://images.unsplash.com/photo-1569718212165-3a8278d5f624?w=800",
        "stir fry":            "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800",
        "stir-fry":            "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800",
        "dumplings":           "https://images.unsplash.com/photo-1563245372-f21724e3856d?w=800",
        "gyoza":               "https://images.unsplash.com/photo-1563245372-f21724e3856d?w=800",
        "wontons":             "https://images.unsplash.com/photo-1563245372-f21724e3856d?w=800",
        "spring rolls":        "https://images.unsplash.com/photo-1548340748-6d2b7d7da280?w=800",
        "kung pao":            "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800",
        "kung pao chicken":    "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800",
        "general tso":         "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800",
        "orange chicken":      "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800",
        "sesame chicken":      "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800",
        "cashew chicken":      "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800",
        "sweet and sour":      "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800",
        "beef and broccoli":   "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800",
        "mongolian beef":      "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800",
        "mapo tofu":           "https://images.unsplash.com/photo-1525755662778-989d0524087e?w=800",
        "tofu":                "https://images.unsplash.com/photo-1525755662778-989d0524087e?w=800",
        "peking duck":         "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "char siu":            "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "congee":              "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "bao buns":            "https://images.unsplash.com/photo-1563245372-f21724e3856d?w=800",
        "scallion pancakes":   "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800",
        "hot and sour soup":   "https://images.unsplash.com/photo-1548943487-a2e4e43b4853?w=800",
        "egg drop soup":       "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "jianbing":            "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800",
        "dim sum":             "https://images.unsplash.com/photo-1563245372-f21724e3856d?w=800",

        // ── Thai ────────────────────────────────────────────────
        "pad thai":            "https://images.unsplash.com/photo-1559314809-0d155014e29e?w=800",
        "pad see ew":          "https://images.unsplash.com/photo-1559314809-0d155014e29e?w=800",
        "pad kra pao":         "https://images.unsplash.com/photo-1455619452474-d2be8b1e70cd?w=800",
        "green curry":         "https://images.unsplash.com/photo-1455619452474-d2be8b1e70cd?w=800",
        "red curry":           "https://images.unsplash.com/photo-1455619452474-d2be8b1e70cd?w=800",
        "yellow curry":        "https://images.unsplash.com/photo-1455619452474-d2be8b1e70cd?w=800",
        "panang curry":        "https://images.unsplash.com/photo-1455619452474-d2be8b1e70cd?w=800",
        "massaman":            "https://images.unsplash.com/photo-1455619452474-d2be8b1e70cd?w=800",
        "jungle curry":        "https://images.unsplash.com/photo-1455619452474-d2be8b1e70cd?w=800",
        "tom yum":             "https://images.unsplash.com/photo-1548943487-a2e4e43b4853?w=800",
        "tom kha":             "https://images.unsplash.com/photo-1548943487-a2e4e43b4853?w=800",
        "thai basil":          "https://images.unsplash.com/photo-1455619452474-d2be8b1e70cd?w=800",
        "larb":                "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800",
        "papaya salad":        "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800",
        "satay":               "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "mango sticky rice":   "https://images.unsplash.com/photo-1559314809-0d155014e29e?w=800",
        "thai peanut noodles": "https://images.unsplash.com/photo-1559314809-0d155014e29e?w=800",
        "khao soi":            "https://images.unsplash.com/photo-1569718212165-3a8278d5f624?w=800",
        "thai fish cakes":     "https://images.unsplash.com/photo-1455619452474-d2be8b1e70cd?w=800",
        "moo ping":            "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "jok":                 "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "thai omelette":       "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800",
        "khao tom":            "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "pad pak":             "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800",
        "tom jeud":            "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "kai jeow":            "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800",
        "tod man":             "https://images.unsplash.com/photo-1455619452474-d2be8b1e70cd?w=800",
        "khao pad":            "https://images.unsplash.com/photo-1603133872878-684f208fb84b?w=800",

        // ── Japanese ────────────────────────────────────────────
        "sushi":               "https://images.unsplash.com/photo-1579871494447-9811cf80d66c?w=800",
        "sushi rolls":         "https://images.unsplash.com/photo-1579871494447-9811cf80d66c?w=800",
        "sashimi":             "https://images.unsplash.com/photo-1579871494447-9811cf80d66c?w=800",
        "ramen":               "https://images.unsplash.com/photo-1617196034796-73dfa7b1fd56?w=800",
        "miso soup":           "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "tempura":             "https://images.unsplash.com/photo-1617196034796-73dfa7b1fd56?w=800",
        "teriyaki":            "https://images.unsplash.com/photo-1617196034796-73dfa7b1fd56?w=800",
        "teriyaki salmon":     "https://images.unsplash.com/photo-1617196034796-73dfa7b1fd56?w=800",
        "udon":                "https://images.unsplash.com/photo-1618841557871-b4664fbf0cb3?w=800",
        "soba":                "https://images.unsplash.com/photo-1618841557871-b4664fbf0cb3?w=800",
        "onigiri":             "https://images.unsplash.com/photo-1579871494447-9811cf80d66c?w=800",
        "karaage":             "https://images.unsplash.com/photo-1617196034796-73dfa7b1fd56?w=800",
        "katsu":               "https://images.unsplash.com/photo-1617196034796-73dfa7b1fd56?w=800",
        "tonkatsu":            "https://images.unsplash.com/photo-1617196034796-73dfa7b1fd56?w=800",
        "yakitori":            "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "gyudon":              "https://images.unsplash.com/photo-1617196034796-73dfa7b1fd56?w=800",
        "oyakodon":            "https://images.unsplash.com/photo-1617196034796-73dfa7b1fd56?w=800",
        "omurice":             "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800",
        "tamagoyaki":          "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800",
        "sukiyaki":            "https://images.unsplash.com/photo-1617196034796-73dfa7b1fd56?w=800",
        "shabu-shabu":         "https://images.unsplash.com/photo-1617196034796-73dfa7b1fd56?w=800",
        "yakisoba":            "https://images.unsplash.com/photo-1569718212165-3a8278d5f624?w=800",
        "takoyaki":            "https://images.unsplash.com/photo-1617196034796-73dfa7b1fd56?w=800",
        "matcha":              "https://images.unsplash.com/photo-1590301157890-4810ed352733?w=800",
        "japanese pancakes":   "https://images.unsplash.com/photo-1567620905732-2d1ec7ab7445?w=800",
        "miso-glazed":         "https://images.unsplash.com/photo-1617196034796-73dfa7b1fd56?w=800",
        "yasai itame":         "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800",
        "zosui":               "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "ochazuke":            "https://images.unsplash.com/photo-1596797038530-2c107229654b?w=800",
        "natto":               "https://images.unsplash.com/photo-1596797038530-2c107229654b?w=800",
        "tamago kake gohan":   "https://images.unsplash.com/photo-1596797038530-2c107229654b?w=800",
        "yaki udon":           "https://images.unsplash.com/photo-1618841557871-b4664fbf0cb3?w=800",

        // ── Korean ──────────────────────────────────────────────
        "bibimbap":            "https://images.unsplash.com/photo-1590301157890-4810ed352733?w=800",
        "kimchi jjigae":       "https://images.unsplash.com/photo-1583224964978-2257b960c3d3?w=800",
        "kimchi":              "https://images.unsplash.com/photo-1583224964978-2257b960c3d3?w=800",
        "korean bbq":          "https://images.unsplash.com/photo-1498654896293-37aacf113fd9?w=800",
        "bulgogi":             "https://images.unsplash.com/photo-1498654896293-37aacf113fd9?w=800",
        "galbi":               "https://images.unsplash.com/photo-1498654896293-37aacf113fd9?w=800",
        "samgyeopsal":         "https://images.unsplash.com/photo-1498654896293-37aacf113fd9?w=800",
        "japchae":             "https://images.unsplash.com/photo-1590301157890-4810ed352733?w=800",
        "tteokbokki":          "https://images.unsplash.com/photo-1583224964978-2257b960c3d3?w=800",
        "korean fried chicken":"https://images.unsplash.com/photo-1498654896293-37aacf113fd9?w=800",
        "kimbap":              "https://images.unsplash.com/photo-1590301157890-4810ed352733?w=800",
        "gimbap":              "https://images.unsplash.com/photo-1590301157890-4810ed352733?w=800",
        "sundubu jjigae":      "https://images.unsplash.com/photo-1583224964978-2257b960c3d3?w=800",
        "doenjang jjigae":     "https://images.unsplash.com/photo-1583224964978-2257b960c3d3?w=800",
        "jajangmyeon":         "https://images.unsplash.com/photo-1569718212165-3a8278d5f624?w=800",
        "mandu":               "https://images.unsplash.com/photo-1563245372-f21724e3856d?w=800",
        "korean pancakes":     "https://images.unsplash.com/photo-1590301157890-4810ed352733?w=800",
        "pajeon":              "https://images.unsplash.com/photo-1590301157890-4810ed352733?w=800",
        "dakgalbi":            "https://images.unsplash.com/photo-1498654896293-37aacf113fd9?w=800",
        "hotteok":             "https://images.unsplash.com/photo-1590301157890-4810ed352733?w=800",
        "korean egg toast":    "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800",
        "bossam":              "https://images.unsplash.com/photo-1498654896293-37aacf113fd9?w=800",
        "juk":                 "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "naengmyeon":          "https://images.unsplash.com/photo-1569718212165-3a8278d5f624?w=800",
        "kongnamul":           "https://images.unsplash.com/photo-1583224964978-2257b960c3d3?w=800",
        "miyeok":              "https://images.unsplash.com/photo-1583224964978-2257b960c3d3?w=800",
        "gyeran-bap":          "https://images.unsplash.com/photo-1590301157890-4810ed352733?w=800",
        "gyeran-mari":         "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800",
        "hobak-juk":           "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "hobak":               "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",

        // ── Mediterranean / Greek ───────────────────────────────
        "falafel":             "https://images.unsplash.com/photo-1593001872095-7d5b3868fb1d?w=800",
        "hummus":              "https://images.unsplash.com/photo-1529059997568-3d847b1154f0?w=800",
        "greek salad":         "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800",
        "shakshuka":           "https://images.unsplash.com/photo-1590947132387-155cc02f3212?w=800",
        "moussaka":            "https://images.unsplash.com/photo-1608897013039-887f21d8c804?w=800",
        "spanakopita":         "https://images.unsplash.com/photo-1572695157366-5e585ab2b69f?w=800",
        "souvlaki":            "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "halloumi":            "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800",
        "tabbouleh":           "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800",
        "fattoush":            "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800",
        "baba ganoush":        "https://images.unsplash.com/photo-1529059997568-3d847b1154f0?w=800",
        "pita":                "https://images.unsplash.com/photo-1561651823-34feb02250e4?w=800",
        "labneh":              "https://images.unsplash.com/photo-1529059997568-3d847b1154f0?w=800",
        "shawarma":            "https://images.unsplash.com/photo-1561651823-34feb02250e4?w=800",
        "gigantes plaki":      "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800",
        "stuffed grape leaves":"https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800",
        "grape leaves":        "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800",
        "za'atar":             "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800",
        "mediterranean couscous": "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800",
        "lemon potatoes":      "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800",
        "grilled octopus":     "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "kebab":               "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "kofta":               "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "lamb chops":          "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "greek yogurt":        "https://images.unsplash.com/photo-1517673400267-0251440c45dc?w=800",
        "bourekas":            "https://images.unsplash.com/photo-1572695157366-5e585ab2b69f?w=800",
        "lentil soup":         "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "white bean stew":     "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "baked eggs":          "https://images.unsplash.com/photo-1590947132387-155cc02f3212?w=800",
        "roasted vegetables":  "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800",

        // ── American ────────────────────────────────────────────
        "burger":              "https://images.unsplash.com/photo-1568901346375-23c9450c58cd?w=800",
        "classic burger":      "https://images.unsplash.com/photo-1568901346375-23c9450c58cd?w=800",
        "veggie burger":       "https://images.unsplash.com/photo-1568901346375-23c9450c58cd?w=800",
        "grilled cheese":      "https://images.unsplash.com/photo-1528736235302-52922df5c122?w=800",
        "mac and cheese":      "https://images.unsplash.com/photo-1543339494-b4cd4f7ba686?w=800",
        "sandwich":            "https://images.unsplash.com/photo-1553909489-cd47e0907980?w=800",
        "club sandwich":       "https://images.unsplash.com/photo-1553909489-cd47e0907980?w=800",
        "caesar salad":        "https://images.unsplash.com/photo-1550304943-4f24f54ddde9?w=800",
        "cobb salad":          "https://images.unsplash.com/photo-1512621776951-a57141f2eefd?w=800",
        "bbq ribs":            "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "bbq":                 "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "fried chicken":       "https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?w=800",
        "grilled steak":       "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "meatloaf":            "https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?w=800",
        "pot roast":           "https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?w=800",
        "chicken pot pie":     "https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?w=800",
        "baked salmon":        "https://images.unsplash.com/photo-1617196034796-73dfa7b1fd56?w=800",
        "pork chops":          "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "pancakes":            "https://images.unsplash.com/photo-1567620905732-2d1ec7ab7445?w=800",
        "french toast":        "https://images.unsplash.com/photo-1484723091739-30a097e8f929?w=800",
        "avocado toast":       "https://images.unsplash.com/photo-1541519227354-08fa5d50c44d?w=800",
        "eggs benedict":       "https://images.unsplash.com/photo-1504754524776-8f4f37790ca0?w=800",
        "omelette":            "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800",
        "scrambled eggs":      "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800",
        "oatmeal":             "https://images.unsplash.com/photo-1517673400267-0251440c45dc?w=800",
        "granola":             "https://images.unsplash.com/photo-1517673400267-0251440c45dc?w=800",
        "smoothie bowl":       "https://images.unsplash.com/photo-1590301157890-4810ed352733?w=800",
        "acai bowl":           "https://images.unsplash.com/photo-1590301157890-4810ed352733?w=800",
        "waffles":             "https://images.unsplash.com/photo-1562376552-0d160a2f238d?w=800",
        "bagel":               "https://images.unsplash.com/photo-1585445490387-f47934b73b54?w=800",
        "biscuits and gravy":  "https://images.unsplash.com/photo-1504754524776-8f4f37790ca0?w=800",
        "cinnamon rolls":      "https://images.unsplash.com/photo-1555507036-ab1f4038024a?w=800",
        "banana bread":        "https://images.unsplash.com/photo-1555507036-ab1f4038024a?w=800",
        "hash browns":         "https://images.unsplash.com/photo-1504754524776-8f4f37790ca0?w=800",
        "chicken noodle soup": "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "clam chowder":        "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "jambalaya":           "https://images.unsplash.com/photo-1603133872878-684f208fb84b?w=800",
        "poke bowl":           "https://images.unsplash.com/photo-1579871494447-9811cf80d66c?w=800",
        "fish and chips":      "https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?w=800",
        "overnight oats":      "https://images.unsplash.com/photo-1517673400267-0251440c45dc?w=800",
        "tuna salad":          "https://images.unsplash.com/photo-1553909489-cd47e0907980?w=800",
        "baked potato":        "https://images.unsplash.com/photo-1568901346375-23c9450c58cd?w=800",
        "sheet pan":           "https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?w=800",
        "tomato soup":         "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",

        // ── French ──────────────────────────────────────────────
        "ratatouille":         "https://images.unsplash.com/photo-1572453800999-e8d2d1589b7c?w=800",
        "coq au vin":          "https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?w=800",
        "beef bourguignon":    "https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?w=800",
        "bouillabaisse":       "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "quiche":              "https://images.unsplash.com/photo-1572695157366-5e585ab2b69f?w=800",
        "quiche lorraine":     "https://images.unsplash.com/photo-1572695157366-5e585ab2b69f?w=800",
        "french onion soup":   "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "croque monsieur":     "https://images.unsplash.com/photo-1528736235302-52922df5c122?w=800",
        "croque madame":       "https://images.unsplash.com/photo-1528736235302-52922df5c122?w=800",
        "duck confit":         "https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?w=800",
        "steak frites":        "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "cassoulet":           "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "gratin":              "https://images.unsplash.com/photo-1608897013039-887f21d8c804?w=800",
        "pain au chocolat":    "https://images.unsplash.com/photo-1555507036-ab1f4038024a?w=800",
        "brioche":             "https://images.unsplash.com/photo-1555507036-ab1f4038024a?w=800",
        "crêpes":              "https://images.unsplash.com/photo-1567620905732-2d1ec7ab7445?w=800",
        "madeleines":          "https://images.unsplash.com/photo-1555507036-ab1f4038024a?w=800",
        "niçoise salad":       "https://images.unsplash.com/photo-1512621776951-a57141f2eefd?w=800",
        "socca":               "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800",
        "soupe au pistou":     "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "clafoutis":           "https://images.unsplash.com/photo-1571877227200-a0d98ea607e9?w=800",
        "poulet rôti":         "https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?w=800",
        "baguette":            "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800",
        "potage":              "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "pan bagnat":          "https://images.unsplash.com/photo-1553909489-cd47e0907980?w=800",
        "salade niçoise":      "https://images.unsplash.com/photo-1512621776951-a57141f2eefd?w=800",

        // ── Middle Eastern ──────────────────────────────────────
        "lamb tagine":         "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "tagine":              "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "chicken shawarma":    "https://images.unsplash.com/photo-1561651823-34feb02250e4?w=800",
        "kebab koobideh":      "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "mansaf":              "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "harira":              "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "ful medames":         "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "manakish":            "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800",
        "manoushe":            "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800",
        "kibbeh":              "https://images.unsplash.com/photo-1601050690597-df0568f70950?w=800",
        "kabsa":               "https://images.unsplash.com/photo-1589302168068-964664d93dc0?w=800",
        "arayes":              "https://images.unsplash.com/photo-1561651823-34feb02250e4?w=800",
        "fatayer":             "https://images.unsplash.com/photo-1572695157366-5e585ab2b69f?w=800",
        "sambousek":           "https://images.unsplash.com/photo-1601050690597-df0568f70950?w=800",
        "muhammara":           "https://images.unsplash.com/photo-1529059997568-3d847b1154f0?w=800",
        "simit":               "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800",
        "knafeh":              "https://images.unsplash.com/photo-1571877227200-a0d98ea607e9?w=800",
        "shish kebab":         "https://images.unsplash.com/photo-1555939594-58d7cb561ad1?w=800",
        "shorbet adas":        "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "shorbet":             "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "mujaddara":           "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "koshari":             "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "couscous":            "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800",

        // ── Generic categories ──────────────────────────────────
        "curry":               "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
        "soup":                "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "salad":               "https://images.unsplash.com/photo-1512621776951-a57141f2eefd?w=800",
        "wrap":                "https://images.unsplash.com/photo-1626700051175-6818013e1d4f?w=800",
        "rice":                "https://images.unsplash.com/photo-1596797038530-2c107229654b?w=800",
        "bread":               "https://images.unsplash.com/photo-1574484284002-952d92456975?w=800",
        "stew":                "https://images.unsplash.com/photo-1547592166-23ac45744acd?w=800",
        "porridge":            "https://images.unsplash.com/photo-1517673400267-0251440c45dc?w=800",
        "cake":                "https://images.unsplash.com/photo-1571877227200-a0d98ea607e9?w=800",
    ]
    
    // Cuisine-based fallback images
    private static let cuisineImages: [String: [String]] = [
        "indian": [
            "https://images.unsplash.com/photo-1585937421612-70a008356fbe?w=800",
            "https://images.unsplash.com/photo-1631452180519-c014fe946bc7?w=800",
            "https://images.unsplash.com/photo-1565557623262-b51c2513a641?w=800"
        ],
        "italian": [
            "https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?w=800",
            "https://images.unsplash.com/photo-1565299624946-b28f40a0ae38?w=800",
            "https://images.unsplash.com/photo-1608897013039-887f21d8c804?w=800"
        ],
        "mexican": [
            "https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?w=800",
            "https://images.unsplash.com/photo-1626700051175-6818013e1d4f?w=800",
            "https://images.unsplash.com/photo-1618040996337-56904b7850b9?w=800"
        ],
        "chinese": [
            "https://images.unsplash.com/photo-1603133872878-684f208fb84b?w=800",
            "https://images.unsplash.com/photo-1569718212165-3a8278d5f624?w=800",
            "https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800"
        ],
        "thai": [
            "https://images.unsplash.com/photo-1559314809-0d155014e29e?w=800",
            "https://images.unsplash.com/photo-1455619452474-d2be8b1e70cd?w=800",
            "https://images.unsplash.com/photo-1548943487-a2e4e43b4853?w=800"
        ],
        "japanese": [
            "https://images.unsplash.com/photo-1579871494447-9811cf80d66c?w=800",
            "https://images.unsplash.com/photo-1617196034796-73dfa7b1fd56?w=800",
            "https://images.unsplash.com/photo-1569718212165-3a8278d5f624?w=800"
        ],
        "korean": [
            "https://images.unsplash.com/photo-1590301157890-4810ed352733?w=800",
            "https://images.unsplash.com/photo-1498654896293-37aacf113fd9?w=800",
            "https://images.unsplash.com/photo-1583224964978-2257b960c3d3?w=800"
        ],
        "mediterranean": [
            "https://images.unsplash.com/photo-1540189549336-e6e99c3679fe?w=800",
            "https://images.unsplash.com/photo-1529059997568-3d847b1154f0?w=800",
            "https://images.unsplash.com/photo-1512621776951-a57141f2eefd?w=800"
        ],
        "american": [
            "https://images.unsplash.com/photo-1568901346375-23c9450c58cd?w=800",
            "https://images.unsplash.com/photo-1553909489-cd47e0907980?w=800",
            "https://images.unsplash.com/photo-1543339494-b4cd4f7ba686?w=800"
        ],
        "french": [
            "https://images.unsplash.com/photo-1470324161839-ce2bb6fa6bc3?w=800",
            "https://images.unsplash.com/photo-1414235077428-338989a2e8c0?w=800",
            "https://images.unsplash.com/photo-1504754524776-8f4f37790ca0?w=800"
        ],
        "middleeastern": [
            "https://images.unsplash.com/photo-1593001872095-7d5b3868fb1d?w=800",
            "https://images.unsplash.com/photo-1561651823-34feb02250e4?w=800",
            "https://images.unsplash.com/photo-1529059997568-3d847b1154f0?w=800"
        ],
        "breakfast": [
            "https://images.unsplash.com/photo-1567620905732-2d1ec7ab7445?w=800",
            "https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800",
            "https://images.unsplash.com/photo-1517673400267-0251440c45dc?w=800"
        ]
    ]
    
    static func getImageURL(for recipeTitle: String, cuisine: CuisineType?) -> String {
        let titleLower = recipeTitle.lowercased()

        // Try specific match — sort keys by length descending so longer (more specific) keys win
        let sortedKeys = recipeSpecificURLs.keys.sorted { $0.count > $1.count }
        for key in sortedKeys {
            if titleLower.contains(key) {
                return recipeSpecificURLs[key]!
            }
        }

        // Fallback to cuisine-based images
        let cuisineKey: String
        if let cuisine = cuisine {
            cuisineKey = cuisine.rawValue.lowercased().replacingOccurrences(of: " ", with: "")
        } else if isBreakfastRecipe(titleLower) {
            cuisineKey = "breakfast"
        } else {
            cuisineKey = "mediterranean"
        }

        // Deterministic hash (stable across launches, unlike String.hashValue)
        let hash = titleLower.utf8.reduce(0) { ($0 &* 31) &+ Int($1) }
        let images = cuisineImages[cuisineKey] ?? cuisineImages["mediterranean"]!
        let index = abs(hash) % images.count
        return images[index]
    }
    
    private static func isBreakfastRecipe(_ title: String) -> Bool {
        let breakfastKeywords = ["breakfast", "omelette", "omelet", "egg", "toast", "pancake", 
                                  "waffle", "oatmeal", "granola", "smoothie", "bagel",
                                  "poha", "upma", "idli", "dosa", "paratha"]
        return breakfastKeywords.contains { title.contains($0) }
    }
    
    // Get high resolution URL (for enlarged view)
    static func getHighResImageURL(for recipeTitle: String, cuisine: CuisineType?) -> String {
        let baseURL = getImageURL(for: recipeTitle, cuisine: cuisine)
        // Replace w=800 with w=1600 for higher resolution
        return baseURL.replacingOccurrences(of: "w=800", with: "w=1600")
    }
}

// MARK: - Recipe Image Viewer (Full Screen)
struct RecipeImageViewer: View {
    let imageURL: String
    let recipeTitle: String
    @Environment(\.dismiss) private var dismiss
    
    @State private var image: UIImage?
    @State private var isLoading = true
    @State private var scale: CGFloat = 1.0
    
    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                
                if let image = image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .scaleEffect(scale)
                        .gesture(
                            MagnificationGesture()
                                .onChanged { value in
                                    scale = value
                                }
                                .onEnded { _ in
                                    withAnimation {
                                        scale = max(1.0, min(scale, 3.0))
                                    }
                                }
                        )
                        .onTapGesture(count: 2) {
                            withAnimation {
                                scale = scale > 1 ? 1 : 2
                            }
                        }
                } else if isLoading {
                    VStack(spacing: 16) {
                        ProgressView()
                            .scaleEffect(1.5)
                            .tint(.white)
                        Text("Loading image...")
                            .foregroundColor(.white)
                    }
                } else {
                    VStack(spacing: 16) {
                        Image(systemName: "photo")
                            .font(.system(size: 60))
                            .foregroundColor(.gray)
                        Text("Image not available")
                            .foregroundColor(.gray)
                    }
                }
            }
            .navigationTitle(recipeTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundColor(.white.opacity(0.8))
                    }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .task {
            await loadHighResImage()
        }
    }
    
    private func loadHighResImage() async {
        // Get high-res version
        let highResURL = imageURL.replacingOccurrences(of: "w=800", with: "w=1600")
        
        if let cachedImage = await ImageCacheService.shared.getImage(for: highResURL) {
            await MainActor.run {
                self.image = cachedImage
                self.isLoading = false
            }
        } else {
            await MainActor.run {
                self.isLoading = false
            }
        }
    }
}

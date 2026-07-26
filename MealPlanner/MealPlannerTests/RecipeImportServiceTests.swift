import XCTest
@testable import MealPlanner

final class RecipeImportServiceTests: XCTestCase {

    // MARK: - ISO 8601 Duration Parsing

    func testParseISO8601DurationMinutesOnly() {
        let result = RecipeImportService.parseISO8601Duration("PT30M")
        XCTAssertEqual(result, 30)
    }

    func testParseISO8601DurationHoursAndMinutes() {
        let result = RecipeImportService.parseISO8601Duration("PT1H30M")
        XCTAssertEqual(result, 90)
    }

    func testParseISO8601DurationHoursOnly() {
        let result = RecipeImportService.parseISO8601Duration("PT2H")
        XCTAssertEqual(result, 120)
    }

    func testParseISO8601DurationNilInput() {
        let result = RecipeImportService.parseISO8601Duration(nil)
        XCTAssertNil(result)
    }

    func testParseISO8601DurationInvalidString() {
        let result = RecipeImportService.parseISO8601Duration("not a duration")
        XCTAssertNil(result)
    }

    // MARK: - Ingredient String Parsing

    func testParseIngredientStringWithAmountUnitName() {
        let result = RecipeImportService.parseIngredientString("2 cups all-purpose flour")
        XCTAssertEqual(result.amount, "2")
        XCTAssertEqual(result.unit, "cups")
        XCTAssertEqual(result.name, "all-purpose flour")
    }

    func testParseIngredientStringWithFraction() {
        let result = RecipeImportService.parseIngredientString("1/2 tsp salt")
        XCTAssertEqual(result.amount, "0.50")
        XCTAssertEqual(result.unit, "tsp")
        XCTAssertEqual(result.name, "salt")
    }

    func testParseIngredientStringNameOnly() {
        let result = RecipeImportService.parseIngredientString("Fresh basil leaves")
        XCTAssertEqual(result.amount, "1")
        XCTAssertEqual(result.unit, "unit")
        XCTAssertEqual(result.name, "Fresh basil leaves")
    }

    func testParseIngredientStringWithGrams() {
        let result = RecipeImportService.parseIngredientString("200 g chicken breast")
        XCTAssertEqual(result.amount, "200")
        XCTAssertEqual(result.unit, "g")
        XCTAssertEqual(result.name, "chicken breast")
    }

    func testParseIngredientStringWithOunces() {
        let result = RecipeImportService.parseIngredientString("14 oz canned tomatoes")
        XCTAssertEqual(result.amount, "14")
        XCTAssertEqual(result.unit, "oz")
        XCTAssertEqual(result.name, "canned tomatoes")
    }

    func testParseIngredientStringEmptyString() {
        let result = RecipeImportService.parseIngredientString("")
        XCTAssertEqual(result.amount, "1")
        XCTAssertEqual(result.unit, "unit")
    }

    // MARK: - JSON-LD Parsing

    func testParseJSONLDBasicRecipe() {
        let html = """
        <html><head>
        <script type="application/ld+json">
        {
            "@type": "Recipe",
            "name": "Test Pasta",
            "description": "A simple pasta dish",
            "recipeYield": "4 servings",
            "prepTime": "PT15M",
            "cookTime": "PT20M",
            "recipeIngredient": ["2 cups pasta", "1 tbsp olive oil", "3 cloves garlic"],
            "recipeInstructions": [
                {"@type": "HowToStep", "text": "Boil water"},
                {"@type": "HowToStep", "text": "Cook pasta"},
                {"@type": "HowToStep", "text": "Add sauce"}
            ],
            "image": "https://example.com/pasta.jpg",
            "nutrition": {
                "@type": "NutritionInformation",
                "calories": "350 calories"
            }
        }
        </script>
        </head><body></body></html>
        """

        let result = RecipeImportService.parseJSONLD(from: html)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.title, "Test Pasta")
        XCTAssertEqual(result?.description, "A simple pasta dish")
        XCTAssertEqual(result?.servings, 4)
        XCTAssertEqual(result?.prepMinutes, 15)
        XCTAssertEqual(result?.cookMinutes, 20)
        XCTAssertEqual(result?.ingredients.count, 3)
        XCTAssertEqual(result?.steps.count, 3)
        XCTAssertEqual(result?.steps.first, "Boil water")
        XCTAssertEqual(result?.imageURL, "https://example.com/pasta.jpg")
        XCTAssertEqual(result?.caloriesPerServing, 350)
    }

    func testParseJSONLDWithGraphWrapper() {
        let html = """
        <html><head>
        <script type="application/ld+json">
        {
            "@context": "https://schema.org",
            "@graph": [
                {"@type": "WebPage", "name": "My Blog"},
                {
                    "@type": "Recipe",
                    "name": "Graph Soup",
                    "recipeIngredient": ["1 cup water"],
                    "recipeInstructions": ["Boil it"]
                }
            ]
        }
        </script>
        </head><body></body></html>
        """

        let result = RecipeImportService.parseJSONLD(from: html)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.title, "Graph Soup")
        XCTAssertEqual(result?.ingredients.count, 1)
        XCTAssertEqual(result?.steps.count, 1)
    }

    func testParseJSONLDNoRecipe() {
        let html = """
        <html><head>
        <script type="application/ld+json">
        {"@type": "Article", "name": "Not a recipe"}
        </script>
        </head><body></body></html>
        """

        let result = RecipeImportService.parseJSONLD(from: html)
        XCTAssertNil(result)
    }

    func testParseJSONLDNoStructuredData() {
        let html = "<html><head><title>No JSON-LD</title></head><body><p>Hello</p></body></html>"
        let result = RecipeImportService.parseJSONLD(from: html)
        XCTAssertNil(result)
    }

    func testParseJSONLDWithArrayType() {
        // Edge case: @type is an array like ["Recipe"]
        let html = """
        <html><head>
        <script type="application/ld+json">
        {
            "@type": ["Recipe"],
            "name": "Array Type Recipe",
            "recipeIngredient": ["1 cup flour"],
            "recipeInstructions": ["Mix well"]
        }
        </script>
        </head><body></body></html>
        """

        let result = RecipeImportService.parseJSONLD(from: html)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.title, "Array Type Recipe")
    }

    func testParseJSONLDWithStringInstructions() {
        // Edge case: recipeInstructions as a single string
        let html = """
        <html><head>
        <script type="application/ld+json">
        {
            "@type": "Recipe",
            "name": "Simple Recipe",
            "recipeIngredient": ["1 egg"],
            "recipeInstructions": "Step one: crack the egg.\\nStep two: fry it."
        }
        </script>
        </head><body></body></html>
        """

        let result = RecipeImportService.parseJSONLD(from: html)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.steps.count, 2)
        XCTAssertEqual(result?.steps.first, "Step one: crack the egg.")
    }

    func testParseJSONLDWithImageObjectArray() {
        let html = """
        <html><head>
        <script type="application/ld+json">
        {
            "@type": "Recipe",
            "name": "Image Object Recipe",
            "image": [{"@type": "ImageObject", "url": "https://example.com/img.jpg"}],
            "recipeIngredient": [],
            "recipeInstructions": []
        }
        </script>
        </head><body></body></html>
        """

        let result = RecipeImportService.parseJSONLD(from: html)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.imageURL, "https://example.com/img.jpg")
    }

    func testParseJSONLDMultipleScriptTags() {
        // Recipe is in the second script tag, not the first
        let html = """
        <html><head>
        <script type="application/ld+json">
        {"@type": "WebSite", "name": "Food Blog"}
        </script>
        <script type="application/ld+json">
        {"@type": "Recipe", "name": "Second Tag Recipe", "recipeIngredient": ["1 cup rice"], "recipeInstructions": ["Cook rice"]}
        </script>
        </head><body></body></html>
        """

        let result = RecipeImportService.parseJSONLD(from: html)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.title, "Second Tag Recipe")
    }

    func testParseJSONLDArrayOfRecipes() {
        // JSON-LD as a top-level array
        let html = """
        <html><head>
        <script type="application/ld+json">
        [
            {"@type": "Organization", "name": "Blog Inc"},
            {"@type": "Recipe", "name": "Array Recipe", "recipeIngredient": ["salt"], "recipeInstructions": ["Add salt"]}
        ]
        </script>
        </head><body></body></html>
        """

        let result = RecipeImportService.parseJSONLD(from: html)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.title, "Array Recipe")
    }
}

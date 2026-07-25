#if canImport(XCTest)
import XCTest
@testable import MealPlanner

final class CategoryInferenceTests: XCTestCase {

    func testProduceInference() {
        XCTAssertEqual(CategoryInference.inferCategory(from: "Tomatoes"), .produce)
        XCTAssertEqual(CategoryInference.inferCategory(from: "fresh garlic"), .produce)
        XCTAssertEqual(CategoryInference.inferCategory(from: "Red Onion"), .produce)
    }

    func testDairyInference() {
        XCTAssertEqual(CategoryInference.inferCategory(from: "Paneer"), .dairy)
        XCTAssertEqual(CategoryInference.inferCategory(from: "whole milk"), .dairy)
        XCTAssertEqual(CategoryInference.inferCategory(from: "Cheddar Cheese"), .dairy)
    }

    func testProteinInference() {
        XCTAssertEqual(CategoryInference.inferCategory(from: "Chicken breast"), .protein)
        XCTAssertEqual(CategoryInference.inferCategory(from: "firm tofu"), .protein)
    }

    func testGrainInference() {
        XCTAssertEqual(CategoryInference.inferCategory(from: "Basmati Rice"), .grains)
        XCTAssertEqual(CategoryInference.inferCategory(from: "penne pasta"), .grains)
    }

    func testSpiceInference() {
        XCTAssertEqual(CategoryInference.inferCategory(from: "Garam Masala"), .spices)
        XCTAssertEqual(CategoryInference.inferCategory(from: "ground cumin"), .spices)
    }

    func testUnknownDefaultsToOther() {
        XCTAssertEqual(CategoryInference.inferCategory(from: "xylophone"), .other)
    }
}
#endif

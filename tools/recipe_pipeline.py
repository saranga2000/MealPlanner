#!/usr/bin/env python3
"""
Recipe Pipeline — TheMealDB → Swift seed data
Fetches recipes from TheMealDB API, auto-tags dietary info,
estimates nutritional data, and outputs Swift makeSimpleRecipe() calls.
"""

import json
import time
import urllib.request
import urllib.error
import ssl
import sys
import re
from collections import defaultdict

# macOS Python often lacks the default CA bundle — create an unverified context
# (acceptable here: we're only reading a public recipe API, not handling auth)
_ssl_ctx = ssl.create_default_context()
try:
    import certifi
    _ssl_ctx.load_verify_locations(certifi.where())
except ImportError:
    _ssl_ctx.check_hostname = False
    _ssl_ctx.verify_mode = ssl.CERT_NONE

# ─── TheMealDB Area → CuisineType mapping ───────────────────────────────────
AREA_TO_CUISINE = {
    "Indian": "indian",
    "Italian": "italian",
    "Mexican": "mexican",
    "Thai": "thai",
    "Chinese": "chinese",
    "Japanese": "japanese",
    "French": "french",
    "American": "american",
    "Moroccan": "middleEastern",
    "Turkish": "middleEastern",
    "Egyptian": "middleEastern",
    "Greek": "mediterranean",
    "Croatian": "mediterranean",
}

# Areas to skip entirely (not in our CuisineType enum)
SKIP_AREAS = {"British", "Canadian", "Dutch", "Irish", "Jamaican", "Kenyan",
              "Malaysian", "Filipino", "Polish", "Portuguese", "Russian",
              "Spanish", "Tunisian", "Vietnamese", "Unknown"}

# CuisineType Swift enum case names
CUISINE_SWIFT = {
    "indian": ".indian",
    "italian": ".italian",
    "mexican": ".mexican",
    "thai": ".thai",
    "chinese": ".chinese",
    "japanese": ".japanese",
    "french": ".french",
    "american": ".american",
    "middleEastern": ".middleEastern",
    "mediterranean": ".mediterranean",
    "korean": ".korean",
}

# ─── Meat/fish/dairy/egg keywords for dietary auto-tagging ───────────────────
MEAT_KEYWORDS = [
    "chicken", "beef", "pork", "lamb", "mutton", "duck", "turkey", "bacon",
    "sausage", "ham", "veal", "venison", "goat", "rabbit", "prosciutto",
    "pancetta", "chorizo", "salami", "pepperoni", "mince", "steak",
    "ground beef", "ground pork", "ground turkey", "ribs", "brisket",
]

FISH_KEYWORDS = [
    "fish", "salmon", "tuna", "shrimp", "prawn", "cod", "tilapia", "crab",
    "lobster", "clam", "mussel", "oyster", "anchovy", "anchovies", "sardine",
    "mackerel", "squid", "calamari", "octopus", "scallop", "haddock",
    "trout", "bass", "halibut", "snapper", "mahi", "swordfish", "catfish",
]

DAIRY_KEYWORDS = [
    "milk", "cream", "butter", "cheese", "yogurt", "yoghurt", "ghee",
    "paneer", "ricotta", "mozzarella", "parmesan", "cheddar", "feta",
    "gouda", "brie", "mascarpone", "sour cream", "crème fraîche",
    "whipping cream", "double cream", "single cream", "condensed milk",
    "evaporated milk", "buttermilk", "clotted cream",
]

EGG_KEYWORDS = [
    "egg", "eggs", "egg yolk", "egg white", "yolk", "meringue",
]

# ─── Nutritional lookup table (per 100g) ─────────────────────────────────────
# Format: ingredient_keyword → (calories, protein_g, carbs_g, fat_g)
NUTRITION_DB = {
    # Proteins
    "chicken": (165, 31, 0, 3.6),
    "chicken breast": (165, 31, 0, 3.6),
    "chicken thigh": (209, 26, 0, 10.9),
    "beef": (250, 26, 0, 15),
    "ground beef": (250, 26, 0, 15),
    "steak": (271, 26, 0, 18),
    "pork": (242, 27, 0, 14),
    "lamb": (294, 25, 0, 21),
    "mutton": (294, 25, 0, 21),
    "duck": (337, 19, 0, 28),
    "turkey": (189, 29, 0, 7),
    "bacon": (541, 37, 1, 42),
    "sausage": (301, 12, 2, 27),
    "ham": (145, 21, 1, 6),
    "salmon": (208, 20, 0, 13),
    "tuna": (132, 29, 0, 1),
    "shrimp": (99, 24, 0.2, 0.3),
    "prawn": (99, 24, 0.2, 0.3),
    "cod": (82, 18, 0, 0.7),
    "fish": (136, 20, 0, 6),
    "tilapia": (96, 20, 0, 1.7),
    "crab": (97, 19, 0, 1.5),
    "lobster": (89, 19, 0, 0.9),
    "squid": (92, 15.6, 3.1, 1.4),
    "tofu": (76, 8, 1.9, 4.8),
    "tempeh": (192, 20, 7.6, 11),
    "paneer": (265, 18, 1.2, 21),
    "egg": (155, 13, 1.1, 11),
    "eggs": (155, 13, 1.1, 11),

    # Dairy
    "milk": (42, 3.4, 5, 1),
    "cream": (340, 2, 3, 36),
    "butter": (717, 0.9, 0.1, 81),
    "ghee": (900, 0, 0, 100),
    "cheese": (402, 25, 1.3, 33),
    "cheddar": (402, 25, 1.3, 33),
    "parmesan": (431, 38, 4, 29),
    "mozzarella": (280, 28, 3.1, 17),
    "feta": (264, 14, 4, 21),
    "ricotta": (174, 11, 3, 13),
    "yogurt": (59, 10, 3.6, 0.4),
    "yoghurt": (59, 10, 3.6, 0.4),
    "sour cream": (198, 2.4, 4.6, 19.4),
    "mascarpone": (429, 5, 4, 44),
    "condensed milk": (321, 8, 54, 9),
    "coconut milk": (230, 2.3, 6, 24),
    "coconut cream": (330, 3.6, 7, 34),

    # Grains & starches
    "rice": (130, 2.7, 28, 0.3),
    "basmati rice": (130, 2.7, 28, 0.3),
    "sushi rice": (130, 2.7, 28, 0.3),
    "pasta": (131, 5, 25, 1.1),
    "spaghetti": (131, 5, 25, 1.1),
    "noodles": (138, 4.5, 25, 2.1),
    "rice noodles": (109, 0.9, 25, 0.2),
    "bread": (265, 9, 49, 3.2),
    "flour": (364, 10, 76, 1),
    "tortilla": (306, 8, 50, 8.3),
    "pizza dough": (266, 8, 50, 3.5),
    "oats": (389, 17, 66, 7),
    "couscous": (112, 3.8, 23, 0.2),
    "quinoa": (120, 4.4, 21, 1.9),
    "bulgur": (83, 3.1, 19, 0.2),
    "pita": (275, 9, 56, 1.2),
    "cornstarch": (381, 0.3, 91, 0.1),
    "breadcrumbs": (395, 13, 72, 5.8),
    "macaroni": (131, 5, 25, 1.1),
    "lasagna": (131, 5, 25, 1.1),
    "potato": (77, 2, 17, 0.1),
    "sweet potato": (86, 1.6, 20, 0.1),

    # Vegetables
    "onion": (40, 1.1, 9, 0.1),
    "garlic": (149, 6.4, 33, 0.5),
    "tomato": (18, 0.9, 3.9, 0.2),
    "tomatoes": (18, 0.9, 3.9, 0.2),
    "tomato paste": (82, 4.3, 19, 0.5),
    "tomato sauce": (29, 1.3, 6, 0.2),
    "tomato puree": (38, 1.7, 8.9, 0.2),
    "bell pepper": (31, 1, 6, 0.3),
    "carrot": (41, 0.9, 10, 0.2),
    "broccoli": (34, 2.8, 7, 0.4),
    "spinach": (23, 2.9, 3.6, 0.4),
    "cauliflower": (25, 1.9, 5, 0.3),
    "zucchini": (17, 1.2, 3.1, 0.3),
    "eggplant": (25, 1, 6, 0.2),
    "mushroom": (22, 3.1, 3.3, 0.3),
    "mushrooms": (22, 3.1, 3.3, 0.3),
    "lettuce": (15, 1.4, 2.9, 0.2),
    "cabbage": (25, 1.3, 6, 0.1),
    "corn": (86, 3.3, 19, 1.4),
    "peas": (81, 5.4, 14, 0.4),
    "green beans": (31, 1.8, 7, 0.2),
    "cucumber": (15, 0.7, 3.6, 0.1),
    "celery": (16, 0.7, 3, 0.2),
    "asparagus": (20, 2.2, 3.9, 0.1),
    "avocado": (160, 2, 9, 15),
    "artichoke": (47, 3.3, 11, 0.2),
    "leek": (61, 1.5, 14, 0.3),
    "kale": (49, 4.3, 9, 0.9),
    "bean sprouts": (31, 3.1, 6, 0.2),
    "bok choy": (13, 1.5, 2.2, 0.2),
    "bamboo shoots": (27, 2.6, 5.2, 0.3),
    "water chestnuts": (97, 2, 24, 0.1),
    "spring onion": (32, 1.8, 7, 0.2),
    "ginger": (80, 1.8, 18, 0.8),
    "lemongrass": (99, 1.8, 25, 0.5),

    # Legumes
    "chickpeas": (164, 9, 27, 2.6),
    "lentils": (116, 9, 20, 0.4),
    "toor dal": (343, 22, 63, 1.5),
    "black beans": (132, 9, 24, 0.5),
    "kidney beans": (127, 9, 22, 0.5),
    "beans": (127, 9, 22, 0.5),
    "hummus": (166, 8, 14, 10),
    "edamame": (121, 12, 9, 5),

    # Nuts & seeds
    "peanuts": (567, 26, 16, 49),
    "peanut butter": (588, 25, 20, 50),
    "cashew": (553, 18, 30, 44),
    "almond": (579, 21, 22, 50),
    "walnut": (654, 15, 14, 65),
    "pine nuts": (673, 14, 13, 68),
    "sesame seeds": (573, 18, 23, 50),
    "tahini": (595, 17, 21, 54),
    "coconut": (354, 3.3, 15, 33),
    "flaked almonds": (579, 21, 22, 50),

    # Oils & fats
    "olive oil": (884, 0, 0, 100),
    "vegetable oil": (884, 0, 0, 100),
    "oil": (884, 0, 0, 100),
    "sesame oil": (884, 0, 0, 100),
    "coconut oil": (862, 0, 0, 100),

    # Sauces & condiments
    "soy sauce": (53, 8, 5, 0),
    "fish sauce": (35, 5, 4, 0),
    "oyster sauce": (51, 1, 11, 0.3),
    "hoisin sauce": (220, 3.5, 44, 3.4),
    "sriracha": (93, 2, 19, 1),
    "worcestershire": (78, 0, 19, 0),
    "vinegar": (18, 0, 0.04, 0),
    "balsamic": (88, 0.5, 17, 0),
    "lime juice": (25, 0.4, 8, 0.1),
    "lemon juice": (22, 0.4, 6.9, 0.2),
    "ketchup": (112, 1.7, 26, 0.4),
    "mustard": (66, 4, 5.3, 3.3),
    "mayo": (680, 1, 1, 75),
    "mayonnaise": (680, 1, 1, 75),
    "miso paste": (199, 12, 26, 6),
    "curry paste": (94, 2, 12, 4.5),
    "enchilada sauce": (43, 1, 7, 1.4),
    "pad thai sauce": (140, 1, 32, 0.5),
    "salsa": (36, 1.5, 7, 0.3),
    "teriyaki sauce": (89, 6, 16, 0),
    "sweet chili sauce": (200, 0.5, 49, 0.3),
    "tamarind paste": (239, 2.8, 63, 0.6),

    # Spices & herbs (per 100g, but used in tiny amounts)
    "cumin": (375, 18, 44, 22),
    "turmeric": (354, 8, 65, 10),
    "paprika": (282, 14, 54, 13),
    "cinnamon": (247, 4, 81, 1.2),
    "black pepper": (251, 10, 64, 3.3),
    "chili powder": (282, 14, 50, 14),
    "coriander": (298, 12, 55, 18),
    "cilantro": (23, 2.1, 3.7, 0.5),
    "basil": (23, 3.2, 2.7, 0.6),
    "oregano": (265, 9, 69, 4.3),
    "thyme": (101, 6, 24, 1.7),
    "rosemary": (131, 3.3, 21, 5.9),
    "parsley": (36, 3, 6, 0.8),
    "mint": (44, 3.3, 8, 0.7),
    "bay leaf": (313, 8, 75, 8),
    "garam masala": (375, 15, 45, 15),
    "curry powder": (325, 14, 56, 14),
    "dried chili": (282, 14, 50, 14),
    "cumin seeds": (375, 18, 44, 22),
    "star anise": (337, 18, 50, 16),
    "cardamom": (311, 11, 68, 7),
    "nutmeg": (525, 6, 49, 36),
    "cloves": (274, 6, 66, 13),
    "saffron": (310, 11, 65, 6),
    "fennel seeds": (345, 16, 52, 15),
    "sumac": (239, 5, 71, 8),
    "za'atar": (276, 10, 48, 8),

    # Sweeteners
    "sugar": (387, 0, 100, 0),
    "honey": (304, 0.3, 82, 0),
    "maple syrup": (260, 0, 67, 0),
    "brown sugar": (380, 0, 98, 0),
    "jaggery": (383, 0.4, 98, 0.1),
    "palm sugar": (375, 0, 97, 0),

    # Other
    "wine": (83, 0.1, 2.6, 0),
    "white wine": (82, 0.1, 2.6, 0),
    "red wine": (85, 0.1, 2.6, 0),
    "beer": (43, 0.5, 3.6, 0),
    "sake": (134, 0.5, 5, 0),
    "mirin": (241, 0.3, 47, 0),
    "stock": (13, 2, 0.3, 0.3),
    "broth": (13, 2, 0.3, 0.3),
    "vegetable broth": (10, 0.4, 1.6, 0.2),
    "chicken stock": (13, 2, 0.3, 0.3),
    "beef stock": (13, 2, 0.3, 0.3),
    "baking powder": (53, 0, 28, 0),
    "baking soda": (0, 0, 0, 0),
    "gelatin": (335, 86, 0, 0),
    "nori": (35, 6, 5, 0.3),
    "seaweed": (35, 6, 5, 0.3),
    "chocolate": (546, 5, 60, 31),
    "cocoa": (228, 20, 58, 14),
    "vanilla": (288, 0.1, 13, 0.1),
    "cornmeal": (362, 8.1, 77, 3.6),
    "polenta": (362, 8.1, 77, 3.6),
    "wonton wrappers": (291, 8, 55, 3.7),
    "dumpling wrappers": (291, 8, 55, 3.7),
    "spring roll wrappers": (291, 8, 55, 3.7),
    "puff pastry": (558, 7, 45, 39),
    "phyllo": (310, 7, 52, 8),
    "filo": (310, 7, 52, 8),
    "dried fruit": (360, 3, 80, 1),
    "raisins": (299, 3.1, 79, 0.5),
    "dates": (282, 2.5, 75, 0.4),
    "apricot": (48, 1.4, 11, 0.4),
    "lemon": (29, 1.1, 9.3, 0.3),
    "lime": (30, 0.7, 11, 0.2),
    "orange": (47, 0.9, 12, 0.1),
    "pomegranate": (83, 1.7, 19, 1.2),
    "mango": (60, 0.8, 15, 0.4),
    "banana": (89, 1.1, 23, 0.3),
    "apple": (52, 0.3, 14, 0.2),
    "pineapple": (50, 0.5, 13, 0.1),
}

# ─── Unit → grams conversion (rough, for nutrition estimation) ───────────────
UNIT_TO_GRAMS = {
    "g": 1.0,
    "kg": 1000.0,
    "ml": 1.0,  # close enough for water-based liquids
    "l": 1000.0,
    "cup": 240.0,
    "cups": 240.0,
    "tbsp": 15.0,
    "tbs": 15.0,
    "tablespoon": 15.0,
    "tablespoons": 15.0,
    "tsp": 5.0,
    "teaspoon": 5.0,
    "teaspoons": 5.0,
    "oz": 28.35,
    "lb": 453.6,
    "clove": 5.0,
    "cloves": 5.0,
    "bunch": 50.0,
    "pinch": 1.0,
    "dash": 1.0,
    "slice": 30.0,
    "slices": 30.0,
    "piece": 100.0,
    "pieces": 100.0,
    "unit": 100.0,
    "units": 100.0,
    "head": 300.0,
    "leaves": 2.0,
    "leaf": 2.0,
    "sheets": 5.0,
    "sheet": 5.0,
    "inch": 10.0,
    "cm": 5.0,
    "stalk": 40.0,
    "stalks": 40.0,
    "sprig": 3.0,
    "sprigs": 3.0,
    "can": 400.0,
    "tin": 400.0,
    "packet": 200.0,
    "jar": 350.0,
    "handful": 30.0,
    "medium": 150.0,
    "large": 200.0,
    "small": 80.0,
}


def fetch_json(url):
    """Fetch JSON from a URL with error handling."""
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "MealPlanner/1.0"})
        with urllib.request.urlopen(req, timeout=15, context=_ssl_ctx) as resp:
            return json.loads(resp.read().decode())
    except (urllib.error.URLError, json.JSONDecodeError, Exception) as e:
        print(f"  ⚠ Failed to fetch {url}: {e}", file=sys.stderr)
        return None


def get_all_areas():
    """Get list of all areas from TheMealDB."""
    data = fetch_json("https://www.themealdb.com/api/json/v1/1/list.php?a=list")
    if not data or "meals" not in data:
        return []
    return [m["strArea"] for m in data["meals"] if m.get("strArea")]


def get_meals_by_area(area):
    """Get list of meals for an area (id + name + thumb only)."""
    data = fetch_json(f"https://www.themealdb.com/api/json/v1/1/filter.php?a={area}")
    if not data or "meals" not in data or data["meals"] is None:
        return []
    return data["meals"]


def get_meal_detail(meal_id):
    """Get full meal detail by ID."""
    data = fetch_json(f"https://www.themealdb.com/api/json/v1/1/lookup.php?i={meal_id}")
    if not data or "meals" not in data or not data["meals"]:
        return None
    return data["meals"][0]


def extract_ingredients(meal):
    """Extract (name, measure) pairs from TheMealDB meal detail."""
    ingredients = []
    for i in range(1, 21):
        name = (meal.get(f"strIngredient{i}") or "").strip()
        measure = (meal.get(f"strMeasure{i}") or "").strip()
        if name:
            ingredients.append((name, measure))
    return ingredients


def parse_measure(measure_str):
    """Parse a TheMealDB measure string into (amount, unit)."""
    measure_str = measure_str.strip()
    if not measure_str:
        return (1.0, "unit")

    # Handle fractions like "1/2", "1 1/2"
    fraction_map = {
        "½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 0.333, "⅔": 0.667,
        "⅛": 0.125, "⅜": 0.375, "⅝": 0.625, "⅞": 0.875,
    }

    for frac_char, frac_val in fraction_map.items():
        measure_str = measure_str.replace(frac_char, str(frac_val))

    # Try to extract number + unit
    match = re.match(r'^([\d./\s]+)\s*(.*)', measure_str)
    if match:
        num_str = match.group(1).strip()
        unit = match.group(2).strip().lower() or "unit"

        # Handle "1 1/2" style
        parts = num_str.split()
        total = 0
        for part in parts:
            if "/" in part:
                nums = part.split("/")
                try:
                    total += float(nums[0]) / float(nums[1])
                except (ValueError, ZeroDivisionError):
                    total += 1
            else:
                try:
                    total += float(part)
                except ValueError:
                    total += 1

        return (max(total, 0.1), unit)

    # No number found — "handful", "pinch", etc.
    return (1.0, measure_str.lower())


def classify_dietary(ingredients):
    """
    Classify dietary type based on ingredient list.
    Returns a list of DietaryType Swift enum case strings.
    """
    ing_text = " ".join(name.lower() for name, _ in ingredients)

    has_meat = any(kw in ing_text for kw in MEAT_KEYWORDS)
    has_fish = any(kw in ing_text for kw in FISH_KEYWORDS)
    has_dairy = any(kw in ing_text for kw in DAIRY_KEYWORDS)
    has_egg = any(kw in ing_text for kw in EGG_KEYWORDS)

    if has_meat or has_fish:
        return [".none"]  # Contains meat/fish → omnivore

    if has_dairy and has_egg:
        return [".vegetarian"]  # No meat, has dairy and eggs
    if has_egg and not has_dairy:
        return [".vegetarianWithEggs", ".dairyFree"]
    if has_dairy and not has_egg:
        return [".vegetarian"]
    if not has_dairy and not has_egg:
        return [".vegan", ".vegetarian"]  # No animal products at all

    return [".vegetarian"]


def estimate_nutrition(ingredients, servings=4):
    """
    Estimate calories, protein, carbs, fat per serving.
    Returns (cal, protein, carbs, fat) per serving.
    """
    total_cal = 0
    total_protein = 0
    total_carbs = 0
    total_fat = 0

    for name, measure in ingredients:
        name_lower = name.lower().strip()
        amount, unit_str = parse_measure(measure)

        # Find the nutrition entry (try exact, then substring)
        nutrition = None
        for key in sorted(NUTRITION_DB.keys(), key=len, reverse=True):
            if key in name_lower or name_lower in key:
                nutrition = NUTRITION_DB[key]
                break

        if not nutrition:
            # Default: assume ~50 cal per 100g (typical vegetable)
            nutrition = (50, 2, 8, 1)

        cal_per_100g, prot_per_100g, carb_per_100g, fat_per_100g = nutrition

        # Convert to grams
        grams = amount
        for unit_key in sorted(UNIT_TO_GRAMS.keys(), key=len, reverse=True):
            if unit_key in unit_str or unit_str in unit_key:
                grams = amount * UNIT_TO_GRAMS[unit_key]
                break
        else:
            grams = amount * 100  # Default assumption

        # Spices are used in tiny amounts — cap at 20g
        spice_keywords = ["cumin", "turmeric", "paprika", "cinnamon", "pepper",
                          "chili", "coriander", "oregano", "thyme", "rosemary",
                          "nutmeg", "cloves", "cardamom", "saffron", "bay",
                          "garam masala", "curry powder", "star anise", "sumac",
                          "za'atar", "fennel seed", "mustard seed"]
        if any(sk in name_lower for sk in spice_keywords):
            grams = min(grams, 20)

        factor = grams / 100.0
        total_cal += cal_per_100g * factor
        total_protein += prot_per_100g * factor
        total_carbs += carb_per_100g * factor
        total_fat += fat_per_100g * factor

    # Per serving
    per_serving_cal = round(total_cal / servings)
    per_serving_prot = round(total_protein / servings, 1)
    per_serving_carbs = round(total_carbs / servings, 1)
    per_serving_fat = round(total_fat / servings, 1)

    # Sanity clamp: a serving should be 100–1200 cal
    per_serving_cal = max(100, min(1200, per_serving_cal))

    return (per_serving_cal, per_serving_prot, per_serving_carbs, per_serving_fat)


def estimate_cook_time(instructions_text):
    """Estimate prep and cook time from instructions text."""
    text_lower = instructions_text.lower()
    total_minutes = 0

    # Look for explicit time mentions
    time_matches = re.findall(r'(\d+)\s*(?:minute|min)', text_lower)
    for m in time_matches:
        total_minutes += int(m)

    hour_matches = re.findall(r'(\d+)\s*(?:hour|hr)', text_lower)
    for m in hour_matches:
        total_minutes += int(m) * 60

    if total_minutes == 0:
        # Estimate based on instruction count
        step_count = len(text_lower.split('\r\n'))
        total_minutes = max(20, step_count * 8)

    # Split roughly 40% prep / 60% cook
    prep = max(5, round(total_minutes * 0.4 / 5) * 5)  # Round to 5min
    cook = max(10, round(total_minutes * 0.6 / 5) * 5)

    # Clamp
    prep = min(prep, 60)
    cook = min(cook, 120)

    return (prep, cook)


def clean_instructions(instructions_text):
    """Split instructions into clean steps."""
    if not instructions_text:
        return []

    # Split on newlines or numbered steps
    steps = re.split(r'\r\n|\n|(?:STEP\s*\d+)|(?:\d+\.(?:\s|$))', instructions_text)
    cleaned = []
    for step in steps:
        step = step.strip()
        # Remove empty lines and very short fragments
        if len(step) > 10:
            # Capitalize first letter
            step = step[0].upper() + step[1:]
            # Remove trailing period and add back for consistency
            step = step.rstrip('.')
            if step:
                cleaned.append(step)

    # Limit to 8 steps max for readability
    if len(cleaned) > 8:
        # Merge short adjacent steps
        merged = []
        i = 0
        while i < len(cleaned):
            if i + 1 < len(cleaned) and len(cleaned[i]) < 50:
                merged.append(cleaned[i] + ". " + cleaned[i + 1])
                i += 2
            else:
                merged.append(cleaned[i])
                i += 1
        cleaned = merged[:8]

    return cleaned[:8] if cleaned else ["Prepare according to recipe"]


def swift_escape(s):
    """Escape a string for Swift string literal."""
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def format_ingredient_tuple(name, amount, unit):
    """Format as Swift tuple: ("Name", amount, "unit")"""
    return f'("{swift_escape(name)}", {amount}, "{swift_escape(unit)}")'


def generate_swift_recipe(recipe_data, idx):
    """Generate a Swift makeSimpleRecipe() call."""
    r = recipe_data
    cuisine_prefix = {
        "indian": "ind", "italian": "it", "mexican": "mex", "thai": "th",
        "chinese": "cn", "japanese": "jp", "french": "fr", "american": "us",
        "middleEastern": "me", "mediterranean": "med", "korean": "kr",
    }
    prefix = cuisine_prefix.get(r["cuisine"], "xx")
    recipe_id = f"seed_{prefix}_{idx}"

    # Format ingredients as Swift tuple array
    ing_lines = []
    for name, amount, unit in r["ingredients"]:
        ing_lines.append(f'                ({format_ingredient_tuple(name, amount, unit)})')

    ingredients_str = ",\n".join(ing_lines)

    # Format instructions
    instr_lines = []
    for step in r["instructions"]:
        instr_lines.append(f'                "{swift_escape(step)}"')
    instructions_str = ",\n".join(instr_lines)

    # Dietary array
    dietary_str = ", ".join(r["dietary"])

    return f"""        seeds.append(makeSimpleRecipe(
            id: "{recipe_id}", title: "{swift_escape(r['title'])}", description: "{swift_escape(r['description'])}",
            image: "{swift_escape(r['image'])}", source: "TheMealDB", sourceType: .mealDB, cuisine: {CUISINE_SWIFT[r['cuisine']]},
            dietary: [{dietary_str}],
            prepMinutes: {r['prep_minutes']}, cookMinutes: {r['cook_minutes']}, servings: {r['servings']},
            calories: {r['calories']}, protein: {r['protein']}, carbs: {r['carbs']}, fat: {r['fat']},
            instructions: [
{instructions_str}
            ],
            ingredients: [
{ingredients_str}
            ]
        ))"""


def main():
    print("=" * 60)
    print("Recipe Pipeline — TheMealDB → Swift seed data")
    print("=" * 60)

    # Step 1: Get all areas
    print("\n📡 Fetching area list from TheMealDB...")
    areas = get_all_areas()
    print(f"   Found {len(areas)} areas: {', '.join(areas)}")

    # Step 2: Fetch meals for each mapped area
    all_recipes = defaultdict(list)  # cuisine → [recipe_data]
    cuisine_counters = defaultdict(int)  # for sequential IDs

    for area in areas:
        if area in SKIP_AREAS:
            print(f"   ⏭ Skipping {area} (not in CuisineType)")
            continue

        cuisine = AREA_TO_CUISINE.get(area)
        if not cuisine:
            print(f"   ⏭ Skipping {area} (no mapping)")
            continue

        print(f"\n🍽 Fetching {area} → .{cuisine}...")
        meals = get_meals_by_area(area)
        print(f"   Found {len(meals)} meals")
        time.sleep(0.5)

        for meal_summary in meals:
            meal_id = meal_summary.get("idMeal")
            if not meal_id:
                continue

            detail = get_meal_detail(meal_id)
            if not detail:
                continue

            time.sleep(0.5)  # Rate limit

            ingredients = extract_ingredients(detail)
            if not ingredients:
                continue

            # Parse instructions
            raw_instructions = detail.get("strInstructions", "")
            instructions = clean_instructions(raw_instructions)
            prep_min, cook_min = estimate_cook_time(raw_instructions)

            # Auto-tag dietary
            dietary = classify_dietary(ingredients)

            # Estimate nutrition
            cal, prot, carbs, fat = estimate_nutrition(ingredients, servings=4)

            # Build ingredient list with parsed amounts
            parsed_ingredients = []
            for name, measure in ingredients:
                amount, unit = parse_measure(measure)
                # Clean up unit names
                unit = unit.strip("s") if unit.endswith("s") and unit not in ("cups", "cloves") else unit
                if not unit or unit == "":
                    unit = "unit"
                parsed_ingredients.append((name, round(amount, 1), unit))

            # Description from category or auto-generate
            description = detail.get("strCategory", "")
            if not description or description in ("Miscellaneous", "Starter", "Side"):
                description = f"Traditional {area} dish"

            title = detail.get("strMeal", "Unknown")
            image = detail.get("strMealThumb", "")

            recipe_data = {
                "mealdb_id": meal_id,
                "title": title,
                "description": description,
                "image": image,
                "cuisine": cuisine,
                "dietary": dietary,
                "prep_minutes": prep_min,
                "cook_minutes": cook_min,
                "servings": 4,
                "calories": cal,
                "protein": prot,
                "carbs": carbs,
                "fat": fat,
                "instructions": instructions,
                "ingredients": parsed_ingredients,
            }

            all_recipes[cuisine].append(recipe_data)
            print(f"   ✓ {title} ({', '.join(dietary)}) ~{cal} cal/svg")

    # Step 3: Generate Swift output
    print("\n" + "=" * 60)
    print("📊 Summary")
    print("=" * 60)

    total = 0
    for cuisine in sorted(all_recipes.keys()):
        count = len(all_recipes[cuisine])
        total += count
        print(f"   {cuisine:20s}: {count:3d} recipes")
    print(f"   {'TOTAL':20s}: {total:3d} recipes")

    # Write Swift output
    output_path = "tools/pipeline_output.swift"
    with open(output_path, "w") as f:
        f.write("// Auto-generated by recipe_pipeline.py — DO NOT EDIT MANUALLY\n")
        f.write(f"// Generated: {time.strftime('%Y-%m-%d %H:%M')}\n")
        f.write(f"// Total: {total} recipes from TheMealDB\n\n")

        for cuisine in sorted(all_recipes.keys()):
            cuisine_upper = cuisine.upper()
            if cuisine == "middleEastern":
                cuisine_upper = "MIDDLE EASTERN"
            elif cuisine == "mediterranean":
                cuisine_upper = "MEDITERRANEAN"

            f.write(f"\n        // {cuisine_upper} CUISINE (from TheMealDB)\n")

            idx = 1
            for recipe in all_recipes[cuisine]:
                recipe["cuisine"] = cuisine
                f.write(generate_swift_recipe(recipe, idx) + "\n")
                idx += 1

    print(f"\n✅ Swift output written to {output_path}")
    print(f"   {total} recipes across {len(all_recipes)} cuisines")

    # Also write a JSON version for reference/debugging
    json_path = "tools/pipeline_output.json"
    with open(json_path, "w") as f:
        # Convert tuples to lists for JSON
        json_safe = {}
        for cuisine, recipes in all_recipes.items():
            json_safe[cuisine] = []
            for r in recipes:
                r_copy = dict(r)
                r_copy["ingredients"] = [[n, a, u] for n, a, u in r["ingredients"]]
                json_safe[cuisine].append(r_copy)
        json.dump(json_safe, f, indent=2)
    print(f"   JSON reference saved to {json_path}")


if __name__ == "__main__":
    main()

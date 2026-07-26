#!/usr/bin/env python3
"""Search TheMealDB for real image URLs for all hand-curated recipes."""
import json, urllib.request, ssl, time

ctx = ssl.create_default_context()
ctx.check_hostname = False
ctx.verify_mode = ssl.CERT_NONE

# dish name → search terms to try (first match wins)
DISHES = {
    "chana_masala": ["Chana", "Chickpea"],
    "aloo_gobi": ["Aloo Gobi", "Cauliflower"],
    "dal_tadka": ["Dal", "Lentil"],
    "baingan_bharta": ["Baingan", "Aubergine", "Eggplant"],
    "rajma": ["Kidney Bean", "Bean"],
    "veg_biryani": ["Biryani"],
    "samosa": ["Samosa"],
    "paneer_tikka": ["Paneer", "Tikka"],
    "pesto_pasta": ["Pesto"],
    "caprese": ["Caprese", "Bruschetta"],
    "guacamole": ["Guacamole", "Avocado"],
    "enchiladas": ["Enchilada"],
    "quesadilla": ["Quesadilla", "Tortilla"],
    "mac_cheese": ["Mac", "Macaroni"],
    "grilled_cheese": ["Grilled Cheese", "Cheese Sandwich"],
    "caesar": ["Caesar", "Salad"],
    "pad_thai": ["Pad Thai"],
    "green_curry": ["Thai Green Curry", "Green Curry"],
    "tom_yum": ["Tom Yum"],
    "massaman": ["Massaman"],
    "thai_pumpkin": ["Pumpkin Soup", "Thai Pumpkin"],
    "karaage": ["Karaage", "Chicken Karaage"],
    "teriyaki_salmon": ["Teriyaki Salmon", "Honey Teriyaki Salmon"],
    "gohan": ["Japanese gohan", "Rice"],
    "katsu_curry": ["Katsu", "Chicken curry"],
    "greek_salad": ["Greek Salad", "Greek"],
    "moussaka": ["Moussaka"],
    "spanakopita": ["Spanakopita", "Spinach Pie"],
    "souvlaki": ["Souvlaki", "Lamb Souvlaki"],
    "gigantes": ["Gigantes"],
    "ratatouille": ["Ratatouille"],
    "quiche": ["Quiche Lorraine", "Quiche"],
    "coq_au_vin": ["Coq au Vin", "Chicken Wine"],
    "onion_soup": ["French Onion Soup", "Onion Soup"],
    "crepes": ["Crepes", "Pancakes"],
    "falafel": ["Falafel"],
    "shakshuka": ["Shakshuka"],
    "hummus": ["Hummus"],
    "tagine": ["Lamb Tagine", "Tagine"],
    "tabbouleh": ["Tabbouleh", "Tabouli"],
    "bibimbap": ["Bibimbap", "Korean"],
    "kimchi_jjigae": ["Kimchi", "Korean Stew"],
    "japchae": ["Japchae", "Glass Noodle"],
    "kfc": ["Fried Chicken", "Chicken Wings"],
    "bulgogi": ["Bulgogi", "Korean Beef"],
    "tteokbokki": ["Tteokbokki", "Rice Cake"],
    "kimchi_rice": ["Fried Rice", "Kimchi"],
    "doenjang": ["Miso Soup", "Bean Stew"],
    "pajeon": ["Pancake", "Korean Pancake"],
    "sundubu": ["Tofu Stew", "Tofu Soup"],
}

def search(term):
    url = f"https://www.themealdb.com/api/json/v1/1/search.php?s={urllib.request.quote(term)}"
    req = urllib.request.Request(url, headers={"User-Agent": "MealPlanner/1.0"})
    try:
        with urllib.request.urlopen(req, timeout=10, context=ctx) as r:
            data = json.loads(r.read())
            if data.get("meals"):
                return data["meals"][0]["strMealThumb"]
    except Exception:
        pass
    return None

results = {}
for key, terms in DISHES.items():
    for term in terms:
        thumb = search(term)
        if thumb:
            results[key] = thumb
            print(f"  ✓ {key}: {thumb}")
            break
        time.sleep(0.3)
    else:
        print(f"  ✗ {key}: NOT FOUND")
    time.sleep(0.3)

print("\n\n# Results for copy-paste:")
for key, url in results.items():
    print(f'"{key}": "{url}",')

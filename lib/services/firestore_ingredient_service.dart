import '../services/ingredient_service.dart';

// =========================================================
// FirestoreIngredientService
// Previously read from Cloud Firestore.
// Now reads from the local JSON asset via IngredientService.
// User records (auth, history, etc.) remain on Firebase —
// only the ingredient knowledge base is now local.
// =========================================================

class FirestoreIngredientService {

  // =========================================================
  // GET ALL INGREDIENT NAMES
  // Returns lowercase canonical names from the local JSON DB.
  // =========================================================

  static Future<List<String>> getIngredientNames() async {

    // IngredientService.ingredients is already loaded in
    // main() via IngredientService.loadDatabase() before
    // runApp — so this is always a synchronous in-memory read,
    // no async needed, but we keep Future for API compatibility.

    return IngredientService.ingredients
        .map((i) => i.ingredientName.toLowerCase())
        .toList();
  }
}
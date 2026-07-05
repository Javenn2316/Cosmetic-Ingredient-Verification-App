import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/ingredient_model.dart';
import 'ml_api_service.dart';

class IngredientService {

  static List<IngredientModel> ingredients = [];

  static List<String> _ingredientNamesCache = [];

  // =========================================================
  // LOAD DATABASE
  // Called once at app startup in main.dart.
  // Tries to fetch ingredient names from API first.
  // Falls back to local JSON if API fails.
  // =========================================================

  static Future<void> loadDatabase() async {

    // ── Try API first ────────────────────────────────────────
    final apiNames =
        await MlApiService.fetchIngredientNames();

    if (apiNames != null && apiNames.isNotEmpty) {

      _ingredientNamesCache = apiNames
          .map((n) => n.toLowerCase())
          .toList();

      print(
        'INGREDIENT NAMES LOADED FROM API: '
        '${_ingredientNamesCache.length}',
      );

      return;
    }

    // ── Fallback: local JSON ──────────────────────────────────
    print('API failed — falling back to local JSON...');

    try {

      final String jsonString = await rootBundle.loadString(
        'assets/data/ingredients.json',
      );

      final List<dynamic> jsonData = json.decode(jsonString);

      ingredients = jsonData
          .map((item) => IngredientModel.fromJson(item))
          .toList();

      _ingredientNamesCache = ingredients
          .map((i) => i.ingredientName.toLowerCase())
          .toList();

      print(
        'FALLBACK: ${_ingredientNamesCache.length} '
        'ingredients from local JSON',
      );

    } catch (e) {

      print('ERROR LOADING DATABASE: $e');
    }
  }

  // =========================================================
  // GET ALL INGREDIENT NAMES
  // Used by IngredientMatcherService for fuzzy matching.
  // =========================================================

  static List<String> getIngredientNames() {
    return _ingredientNamesCache;
  }

  // =========================================================
  // FIND INGREDIENT BY NAME
  // Still uses local JSON if loaded (fallback scenario).
  // =========================================================

  static IngredientModel? findIngredient(String name) {

    final normalized = name.trim().toLowerCase();

    try {

      return ingredients.firstWhere(
        (i) => i.ingredientName.toLowerCase() == normalized,
      );

    } catch (_) {

      return null;
    }
  }
}
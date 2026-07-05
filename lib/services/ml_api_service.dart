import 'dart:convert';
import '../models/analysis_models.dart';

import 'package:http/http.dart' as http;

class MlApiService {
  // =========================
  // BASE URL
  // =========================

  static const String baseUrl = "https://cosmetic-ingredient-api.onrender.com";

  // =========================
  // ANALYZE INGREDIENTS
  // =========================

  static Future<Map<String, dynamic>?> analyzeIngredients(
    List<String> ingredients,
  ) async {
    try {
      final response = await http.post(
        Uri.parse("$baseUrl/analyze"),

        headers: {"Content-Type": "application/json"},

        body: jsonEncode({"ingredients": ingredients}),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);

        final count = data['ingredients'] is List
            ? (data['ingredients'] as List).length
            : 0;
        print("API RESPONSE OK: $count ingredients");

        return data;
      }

      print("API FAILED: ${response.body}");

      return null;
    } catch (e) {
      print("ML API ERROR: $e");

      return null;
    }
  }

  // =========================
  // FETCH INGREDIENT NAMES
  // For fuzzy matching at app startup
  // =========================

  static Future<List<String>?> fetchIngredientNames() async {
    try {
      final response = await http
          .get(Uri.parse("$baseUrl/ingredient-names"))
          .timeout(const Duration(seconds: 30));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);

        final names = List<String>.from(data['names']);

        print("FETCHED ${names.length} ingredient names from API");

        return names;
      }

      print("FETCH NAMES FAILED: ${response.statusCode}");

      return null;
    } catch (e) {
      print("FETCH NAMES ERROR: $e");

      return null;
    }
  }

  // =========================
  // FETCH INGREDIENT DETAIL
  // =========================

  static Future<IngredientAnalysis?> getIngredientDetail(
      String ingredientName) async {
    try {
      final response = await http
          .get(
            Uri.parse(
              "$baseUrl/ingredient/${Uri.encodeComponent(ingredientName)}",
            ),
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);

        return IngredientAnalysis.fromApiJson(data);
      }

      print(
        "FETCH INGREDIENT DETAIL FAILED: ${response.statusCode}",
      );

      return null;
    } catch (e) {
      print("FETCH INGREDIENT DETAIL ERROR: $e");

      return null;
    }
  }
}

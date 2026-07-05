import 'package:flutter/foundation.dart';

import '../ml_api_service.dart';
import '../ingredient_matcher_service.dart';
import '../ingredient_service.dart';
import '../../models/analysis_models.dart';

// =========================================================
// MAIN SERVICE
// =========================================================

class IngredientAnalysisService {
  IngredientAnalysisService._();

  // =======================================================
  // MAIN ANALYZE
  // =======================================================

  static Future<ProductAnalysis> analyze(List<String> ingredients) async {
    final totalTimer = Stopwatch()..start();

    // =====================================================
    // LOAD DATABASE INGREDIENT NAMES
    // =====================================================

    final ingredientNames = IngredientService.getIngredientNames();

    // =====================================================
    // OCR RECONSTRUCTION
    // =====================================================

    final reconstructTimer = Stopwatch()..start();
    final reconstructedIngredients = await Future<List<String>>(
      () => IngredientMatcherService.reconstructIngredients(
        ingredients,
        ingredientNames,
      ),
    );
    debugPrint(
      'TIMING reconstruction: ${reconstructTimer.elapsedMilliseconds}ms',
    );

    debugPrint('RECONSTRUCTED: $reconstructedIngredients');

    // =====================================================
    // CALL ML API
    // =====================================================

    final apiTimer = Stopwatch()..start();
    final apiResult = await MlApiService.analyzeIngredients(
      reconstructedIngredients,
    );
    debugPrint('TIMING product analysis: ${apiTimer.elapsedMilliseconds}ms');
    

    // =====================================================
    // FALLBACK if API fails
    // =====================================================

    if (apiResult == null) {
      final List<IngredientAnalysis> fallbackIngredients = [];

      for (final ingredient in reconstructedIngredients) {
        fallbackIngredients.add(_analyzeLocalIngredient(ingredient));
      }

      return ProductAnalysis(
        overallLabel: 'Caution',

        overallScore: 50,

        ingredients: fallbackIngredients,

        dataSources: const ['Fallback Local Analysis'],
      );
    }

    // =====================================================
    // PARSE API RESPONSE
    // =====================================================

    debugPrint('=== PROCESSING API RESULT ===');

    try {
      // ── Product-level safety ──────────────────────────
      final productSafety =
          apiResult['product_safety'] as Map<String, dynamic>? ?? {};

      final rawLabel = (productSafety['label'] ?? 'Caution').toString();
      final label = _normalizeProductLabel(rawLabel);

      final riskScore = ((productSafety['risk_score'] ?? 0.5) as num)
          .toDouble();

      // =====================================================
      // ML-BASED SAFETY SCORE
      // Derived from ML risk_score, clamped within label range.
      // Formula: safety_score = (1 - risk_score) * 100
      // Then clamped to label range for consistency.
      //
      // Reference: EWG Skin Deep methodology —
      // presents both numeric hazard score and categorical
      // safety rating (weight-of-evidence approach).
      //
      //   Safe              → 80–100%
      //   Safe with Warning → 60–79%
      //   Caution           → 35–59%
      //   Unsafe            → 0–34%
      // =====================================================
      final rawScore = ((1.0 - riskScore) * 100);

      double overallScore = 50;

      switch (label) {
        case 'Safe':
          overallScore = rawScore.clamp(75.0, 100.0).toDouble();
          break;

        case 'Safe with Warning':
          overallScore = rawScore.clamp(60.0, 74.0).toDouble();
          break;

        case 'Caution':
          overallScore = rawScore.clamp(35.0, 59.0).toDouble();
          break;

        case 'Unsafe':
          overallScore = rawScore.clamp(0.0, 34.0).toDouble();
          break;

        default:
          overallScore = rawScore.clamp(0.0, 100.0).toDouble();
      }

      final explanation = (productSafety['explanation'] ?? '').toString();


      final personalizedWarnings =
          productSafety['personalized_warnings'] as Map<String, dynamic>? ?? {};

      final flaggedIngredients =
          productSafety['flagged_ingredients'] as List<dynamic>? ?? [];
        
      debugPrint(
        'label=$label riskScore=$riskScore overallScore=$overallScore',
      );

      // ── Build smart comment ───────────────────────────
      final smartComment = _buildSmartComment(
        label,
        explanation,
        personalizedWarnings,
        flaggedIngredients,
      );

      // ── Build ingredient analyses ─────────────────────
      final apiIngredients = apiResult['ingredients'] as List<dynamic>? ?? [];

      final List<IngredientAnalysis> analyzedIngredients = [];

      for (final ing in apiIngredients) {
        final ingMap = ing as Map<String, dynamic>;

        final ingName = (ingMap['name'] ?? '').toString();
        final ingLabel = _normalizeLabel(
          (ingMap['label'] ?? 'Unknown').toString(),
        );
        final ingWeight = ((ingMap['weight'] ?? 0.5) as num).toDouble();
        final ingDescription = (ingMap['description'] ?? '').toString();
        final warningsRaw = ingMap['warnings'];
        final ingWarnings =
            warningsRaw is List
                ? warningsRaw.map((e) => e.toString()).toList()
                : warningsRaw is String && warningsRaw.isNotEmpty
                    ? [warningsRaw]
                    : <String>[];
       final sourcesRaw = ingMap['sources'];
      final sources =
          sourcesRaw is List
              ? sourcesRaw.map((e) => e.toString()).toList()
              : sourcesRaw is String && sourcesRaw.isNotEmpty
                  ? [sourcesRaw]
                  : <String>[];

        // Ingredient score: inverted weight → percentage
        final ingScore = ((1.0 - ingWeight) * 100).clamp(0.0, 100.0);

        final dataSources = sources.map(_buildDataSource).toList();

        final functions =
            (ingMap['functions'] ?? '').toString();

        final benefits =
            (ingMap['benefits'] ?? '').toString();

        final categories =
            (ingMap['categories'] ?? '').toString();

        final goodForRaw = ingMap['good_for'];

          List<String> goodFor = [];

          if (goodForRaw is List) {
            goodFor = goodForRaw
                .map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty)
                .toSet()
                .toList();
          } else if (goodForRaw is String && goodForRaw.trim().isNotEmpty) {
            goodFor = goodForRaw
                .replaceAll('[', '')
                .replaceAll(']', '')
                .split(',')
                .map((e) => e.replaceAll("'", "").replaceAll('"', "").trim())
                .where((e) => e.isNotEmpty)
                .toSet()
                .toList();
          }

        final avoidForRaw = ingMap['avoid_for'];

        List<String> avoidFor = [];

        if (avoidForRaw is List) {
          avoidFor = avoidForRaw
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toSet()
              .toList();
        } else if (avoidForRaw is String && avoidForRaw.trim().isNotEmpty) {
          avoidFor = avoidForRaw
              .replaceAll('[', '')
              .replaceAll(']', '')
              .replaceAll("'", '')
              .replaceAll('"', '')
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toSet()
              .toList();
        }

        final concerns =
            (ingMap['concerns'] ?? '').toString();

        final safetyComment =
            (ingMap['safety_comment'] ?? '').toString();

        analyzedIngredients.add(
          IngredientAnalysis(
            name: ingName,
            safetyLabel: ingLabel,
            score: ingScore,
            description: ingDescription.isNotEmpty
                ? ingDescription
                : 'No description available.',

            concern: ingWarnings.isNotEmpty
                ? ingWarnings.join(' ')
                : _concernForLabel(ingLabel),

            recommendation: _recommendationForLabel(ingLabel),

            dataSources: dataSources,

            // ===== NEW =====

            functions: functions,

            benefits: benefits,

            categories: categories,

            goodFor: goodFor,

            avoidFor: avoidFor,

            concerns: concerns,

            safetyComment: safetyComment,
          ),
        );
      }

      // Sort: Unsafe → Caution → Safe → Unknown
      analyzedIngredients.sort((a, b) {
        const order = {
          'Unsafe': 0,
          'Caution': 1,
          'Safe with Warning': 2,
          'Safe': 3,
          'Unknown': 4,
        };
        return (order[a.safetyLabel] ?? 5).compareTo(order[b.safetyLabel] ?? 5);
      });

      final realSources = analyzedIngredients
          .expand((i) => i.dataSources)
          .where((s) => s.isNotEmpty)
          .toSet()
          .toList();

      debugPrint('=== ANALYZE COMPLETE — RETURNING ===');
    

      return ProductAnalysis(
        overallLabel: label,
        overallScore: overallScore,
        ingredients: analyzedIngredients,
        dataSources: realSources,
        smartComment: smartComment,
      );
    } catch (e, stack) {
      debugPrint('=== API RESULT PROCESSING CRASH: $e ===');
      debugPrint('Stack: $stack');

      final List<IngredientAnalysis> fallbackIngredients = [];
      for (final ingredient in reconstructedIngredients) {
        fallbackIngredients.add(_analyzeLocalIngredient(ingredient));
      }

      // No ingredients detected at all
      if (fallbackIngredients.isEmpty) {
        return ProductAnalysis(
          overallLabel: 'Unable to Analyze',
          overallScore: 0,
          ingredients: const [],
          dataSources: const [],
          smartComment:
              'No cosmetic ingredient list was detected. Please retake the photo and ensure the ingredient section is visible.',
        );
      }

      return ProductAnalysis(
        overallLabel: 'Caution',
        overallScore: 50,
        ingredients: fallbackIngredients,
        dataSources: const [],
        smartComment: '',
      );
    }
  }

  // =======================================================
  // BUILD SMART COMMENT
  // =======================================================

  static String _buildSmartComment(
    String label,
    String explanation,
    Map<String, dynamic> personalizedWarnings,
    List<dynamic> flaggedIngredients,
  ) {
    if (explanation.isNotEmpty) return explanation;

      return 'This product has been analyzed based on its ingredient profile.';
  }

  // =======================================================
  // BUILD DATA SOURCE LABEL
  // =======================================================

  static String _buildDataSource(String source) {
  switch (source.toUpperCase()) {
    case 'PAULA':
      return "Paula's Choice";
    case 'COSING':
      return 'EU COSING';
    case 'INCI':
      return 'INCI Database';
    case 'RANDOMFOREST':
      return 'Machine Learning';
    default:
      return source;
  }
}

  // =======================================================
  // LOCAL INGREDIENT ANALYSIS (fallback)
  // =======================================================

  static IngredientAnalysis _analyzeLocalIngredient(String ingredient) {
    final normalized = ingredient.toLowerCase().trim();

    try {
      final match = IngredientService.ingredients.firstWhere(
        (i) => i.ingredientName.toLowerCase() == normalized,
      );

      final label = _normalizeLabel(match.safetyLabel);

      final source = match.source.isNotEmpty ? match.source : 'Local Database';

      return IngredientAnalysis(
        name: ingredient,
        safetyLabel: label,
        score: _scoreForLabel(label),

        description: match.description.isNotEmpty
            ? match.description
            : 'No description available.',

        concern: _concernForLabel(label),
        recommendation: _recommendationForLabel(label),
        dataSources: [source],
        functions: '',
        benefits: '',
        categories: '',
        goodFor: const [],
        avoidFor: const [],
        concerns: '',
        safetyComment: '',
      );
    } catch (_) {
      return IngredientAnalysis(
        name: ingredient,
        safetyLabel: 'Unknown',
        score: 50,
        description: 'This ingredient was not found in the local database.',
        concern: 'Limited safety information is available for this ingredient.',
        recommendation: 'Please verify this ingredient manually.',
        dataSources: const [],
        functions: '',
        benefits: '',
        categories: '',
        goodFor: const [],
        avoidFor: const [],
        concerns: '',
        safetyComment: '',
      );
    }
  }

  // =======================================================
  // PRODUCT LABEL NORMALIZATION
  // Product level: Safe / Safe with Warning / Caution / Unsafe
  // =======================================================

  static String _normalizeProductLabel(String label) {
    switch (label.trim().toLowerCase()) {
      case 'safe':
        return 'Safe';
      case 'safe with warning':
      case 'safe with warnings':
        return 'Safe with Warning';
      case 'caution':
        return 'Caution';
      case 'unsafe':
      case 'harmful':
        return 'Unsafe';
      default:
        return 'Caution';
    }
  }

  // =======================================================
  // INGREDIENT LABEL NORMALIZATION
  // Ingredient level: Safe / Caution / Unsafe / Unknown
  // =======================================================

  static String _normalizeLabel(String label) {
    switch (label.trim().toLowerCase()) {
      case 'safe':
      case 'safe with warning':
      case 'safe with warnings':
        return 'Safe';
      case 'harmful':
      case 'unsafe':
        return 'Unsafe';
      case 'caution':
        return 'Caution';
      default:
        return 'Unknown';
    }
  }

  // =======================================================
  // SCORE (for local fallback)
  // =======================================================

  static double _scoreForLabel(String label) {
    switch (label.toLowerCase()) {
      case 'safe':
        return 90;
      case 'safe with warning':
        return 70;
      case 'caution':
        return 50;
      case 'unsafe':
      case 'harmful':
        return 20;
      default:
        return 40;
    }
  }

  // =======================================================
  // CONCERN
  // =======================================================

  static String _concernForLabel(String label) {
    switch (label.toLowerCase()) {
      case 'safe':
        return 'No major safety concerns were detected for this ingredient.';
      case 'unsafe':
      case 'harmful':
        return 'This ingredient may pose higher safety or irritation risks.';
      case 'caution':
        return 'This ingredient may cause sensitivity depending on skin type or concentration.';
      case 'safe with warning':
        return 'Generally considered safe, but some users may experience mild irritation or sensitivity.';
      default:
        return 'Insufficient safety data is available for this ingredient.';
    }
  }

  // =======================================================
  // RECOMMENDATION
  // =======================================================

  static String _recommendationForLabel(String label) {
    switch (label.toLowerCase()) {
      case 'safe':
        return 'Generally suitable for normal cosmetic use.';
      case 'unsafe':
      case 'harmful':
        return 'Use cautiously or avoid prolonged exposure to this ingredient.';
      case 'caution':
        return 'Patch testing is recommended before regular use.';
      case 'safe with warning':
        return 'Monitor skin reactions during use if you have sensitive skin.';
      default:
        return 'Additional ingredient verification is recommended.';
    }
  }
}

class IngredientModel {

  final String ingredientName;
  final String safetyLabel;
  final double riskScore;
  final bool allergyRisk;
  final bool acneTrigger;
  final bool pregnancyRisk;
  final bool restricted;
  final String functions;
  final String description;
  final String source; // e.g. EWG, COSING, INCI, Paulas Choice

  IngredientModel({
    required this.ingredientName,
    required this.safetyLabel,
    required this.riskScore,
    required this.allergyRisk,
    required this.acneTrigger,
    required this.pregnancyRisk,
    required this.restricted,
    required this.functions,
    required this.description,
    required this.source,
  });

  factory IngredientModel.fromJson(Map<String, dynamic> json) {
    return IngredientModel(
      ingredientName: json['ingredient_name'] ?? '',
      safetyLabel:   json['safety_label'] ?? 'Unknown',
      riskScore:     (json['risk_score'] ?? 0).toDouble(),
      allergyRisk:   json['allergy_risk'] ?? false,
      acneTrigger:   json['acne_trigger'] ?? false,
      pregnancyRisk: json['pregnancy_risk'] ?? false,
      restricted:    json['restricted'] ?? false,
      functions:     json['functions'] ?? '',
      description:   json['description'] ?? '',
      source:        json['source'] ?? '',
    );
  }
}
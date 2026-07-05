class IngredientAnalysis {
  final String name;
  final String safetyLabel;
  final double score;
  final String description;
  final String concern;
  final String recommendation;
  final List<String> dataSources;
  final String functions;
  final String benefits;
  final String categories;
  final List<String> goodFor;
  final List<String> avoidFor;
  final String concerns;
  final String safetyComment;

  const IngredientAnalysis({
    required this.name,
    required this.safetyLabel,
    required this.score,
    required this.description,
    required this.concern,
    required this.recommendation,
    required this.dataSources,
    required this.functions,
    required this.benefits,
    required this.categories,
    required this.goodFor,
    required this.avoidFor,
    required this.concerns,
    required this.safetyComment,
  });

  Map<String, dynamic> toMap() {
    return {
      'name':           name,
      'safetyLabel':    safetyLabel,
      'score':          score,
      'description':    description,
      'concern':        concern,
      'recommendation': recommendation,
      'dataSources':    dataSources,
      'functions': functions,
      'benefits': benefits,
      'categories': categories,
      'goodFor': goodFor,
      'avoidFor': avoidFor,
      'concerns': concerns,
      'safetyComment': safetyComment,
    };
  }

  factory IngredientAnalysis.fromMap(Map<String, dynamic> map) {
    return IngredientAnalysis(
      name:           (map['name']           ?? '') as String,
      safetyLabel:    (map['safetyLabel']     ?? 'Caution') as String,
      score:          ((map['score']          ?? 50) as num).toDouble(),
      description:    (map['description']     ?? '') as String,
      concern:        (map['concern']         ?? '') as String,
      recommendation: (map['recommendation']  ?? '') as String,
      dataSources:    List<String>.from(map['dataSources'] ?? const []),
      functions: (map['functions'] ?? '') as String,
      benefits: (map['benefits'] ?? '') as String,
      categories: (map['categories'] ?? '') as String,

      goodFor: List<String>.from(map['goodFor'] ?? const []),
      avoidFor: List<String>.from(map['avoidFor'] ?? const []),

      concerns: (map['concerns'] ?? '') as String,
      safetyComment: (map['safetyComment'] ?? '') as String,
      
    );
  }

  factory IngredientAnalysis.fromApiJson(Map<String, dynamic> json) {
    return IngredientAnalysis(
      name: json['name'] ?? '',
      safetyLabel: json['label'] ?? 'Unknown',

      score: ((json['weight'] ?? 0) as num).toDouble(),

      description: json['description'] ?? '',

      concern: json['concerns'] ?? '',

      recommendation: json['label_reason'] ?? '',

      dataSources: List<String>.from(json['sources'] ?? []),

      functions: json['functions'] ?? '',

      benefits: json['benefits'] ?? '',

      categories: json['categories'] ?? '',

      goodFor: List<String>.from(json['good_for'] ?? []),

      avoidFor: List<String>.from(json['avoid_for'] ?? []),

      concerns: json['concerns'] ?? '',

      safetyComment: json['safety_comment'] ?? '',
    );
  }
}

class ProductAnalysis {
  final String overallLabel;
  final double overallScore;
  final List<IngredientAnalysis> ingredients;
  final List<String> dataSources;
  final String smartComment;

  const ProductAnalysis({
    required this.overallLabel,
    required this.overallScore,
    required this.ingredients,
    required this.dataSources,
    this.smartComment = '',
  });
}

class ScanRecord {
  final String id;
  final String productName;
  final String imagePath;
  final String rawText;
  final String cleanedText;
  final String overallLabel;
  final String smartComment;
  final double overallScore;
  final bool isSaved;
  final bool hiddenFromHistory;
  final DateTime analyzedAt;
  final List<IngredientAnalysis> ingredients;
  final List<String> dataSources;
  

  const ScanRecord({
    required this.id,
    required this.productName,
    required this.imagePath,
    required this.rawText,
    required this.cleanedText,
    required this.overallLabel,
    required this.smartComment,
    required this.overallScore,
    required this.isSaved,
    this.hiddenFromHistory = false,
    required this.analyzedAt,
    required this.ingredients,
    required this.dataSources,
  });

  ScanRecord copyWith({
    String? id,
    String? productName,
    String? imagePath,
    String? rawText,
    String? cleanedText,
    String? overallLabel,
    String? smartComment,
    double? overallScore,
    bool? isSaved,
    bool? hiddenFromHistory,
    DateTime? analyzedAt,
    List<IngredientAnalysis>? ingredients,
    List<String>? dataSources,
  }) {
    return ScanRecord(
      id:                id                ?? this.id,
      productName:       productName       ?? this.productName,
      imagePath:         imagePath         ?? this.imagePath,
      rawText:           rawText           ?? this.rawText,
      cleanedText:       cleanedText       ?? this.cleanedText,
      overallLabel:      overallLabel      ?? this.overallLabel,
      smartComment:      smartComment      ?? this.smartComment,
      overallScore:      overallScore      ?? this.overallScore,
      isSaved:           isSaved           ?? this.isSaved,
      hiddenFromHistory: hiddenFromHistory ?? this.hiddenFromHistory,
      analyzedAt:        analyzedAt        ?? this.analyzedAt,
      ingredients:       ingredients       ?? this.ingredients,
      dataSources:       dataSources       ?? this.dataSources,
    );
  }
}
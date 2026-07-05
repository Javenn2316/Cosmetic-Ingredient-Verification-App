class IngredientIndex {

  static final Map<int, List<String>> byLength = {};

  static bool _ready = false;

  static void build(List<String> ingredients) {

    if (_ready) return;

    for (final ingredient in ingredients) {

      final clean =
          ingredient.toLowerCase().trim();

      byLength.putIfAbsent(
        clean.length,
        () => [],
      );

      byLength[clean.length]!.add(clean);
    }

    _ready = true;
  }
}
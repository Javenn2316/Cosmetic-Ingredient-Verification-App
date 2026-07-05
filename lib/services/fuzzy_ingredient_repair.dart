/// FuzzyIngredientRepair
///
/// Replaces the ever-growing hand-written repair-rules map.
/// Strategy:
///   1. Normalise the token (strip noise, lowercase).
///   2. Try exact match against the canonical ingredient dictionary.
///   3. Try "prefix match" — token is the start of a known name.
///   4. Try character-level edit-distance (Levenshtein) with a
///      distance budget that scales with word length.
///   5. Try token-set ratio — useful when OCR reorders or drops chars
///      inside long multi-word names.
///   6. Return the best candidate above threshold; otherwise return
///      the cleaned token unchanged so the caller can decide.
///
/// The canonical dictionary is the same ingredient list fetched from
/// your DB / MongoDB. Pass it in once at startup and cache it.
library;

class FuzzyIngredientRepair {
  // ── Singleton cache ───────────────────────────────────────
  static List<String> _dictionary = [];
  static List<String> _dictLower = [];
  static int _dictionaryLength = -1;
  static String _dictionaryFingerprint = '';

  /// Call once after fetching ingredients from DB.
  static void initDictionary(List<String> ingredients) {
    final fingerprint = ingredients.isEmpty
        ? ''
        : '${ingredients.first}|${ingredients.last}';
    if (_dictionaryLength == ingredients.length &&
        _dictionaryFingerprint == fingerprint) {
      return;
    }
    _dictionary = ingredients;
    _dictLower = ingredients.map((e) => _norm(e)).toList();
    _dictionaryLength = ingredients.length;
    _dictionaryFingerprint = fingerprint;
  }

  // =========================================================
  // PUBLIC ENTRY POINT
  // =========================================================

  /// Attempt to repair a single OCR token.
  /// Returns the best canonical match, or [token] unchanged.
  static String repair(String token) {
    final clean = _norm(token);

    // Common OCR mistakes

    if (clean == '1,2-hexane') {
      return '1,2-HEXANEDIOL';
    }

    if (clean == 'trometh') {
      return 'TROMETHAMINE';
    }

    if (clean == 'hydroxyett') {
      return 'HYDROXYETHYLCELLULOSE';
    }

    if (clean == 'dise') {
      return 'DISODIUM EDTA';
    }

    if (clean == 'snall secretion filtrate') {
      return 'SNAIL SECRETION FILTRATE';
    }

    if (clean.contains('luronic')) {
      return 'HYALURONIC ACID';
    }

    if (clean == 'phaseol') {
      return 'PHASEOLUS';
    }

    if (clean.startsWith('endula')) {
      return 'CALENDULA';
    }

    if (clean.startsWith('ccinia')) {
      return 'COCCINIA';
    }

    if (clean.startsWith('canadic')) {
      return 'CANADIAN';
    }

    const protectedWords = {
      'taurate',
      'copolymer',
      'crosspolymer',
      'extract',
      'flower extract',
      'root extract',
      'leaf extract',
      'fruit extract',
      'glutamic',
      'acid',
      'oil',
      'tromethamine',
      'propanediol',
      'allantoin',
      'carbomer',
      'edta',
      'glycerin',
      'water',
    };
    if (protectedWords.contains(clean)) return token;
    if (clean.length < 3) return token;

    // Pre-process to remove repeated substrings
    final processed = preProcess(clean);
    if (processed.isEmpty) return '';
    if (processed != clean) {
      // After dedup, try exact match on cleaned version
      final exactClean = _exactMatch(processed);
      if (exactClean != null) return exactClean;
    }
    final workToken = processed;

    // 1. Exact
    final exact = _exactMatch(workToken);
    if (exact != null) return exact;

    // 2. Prefix (OCR truncated the end)
    final prefix = _prefixMatch(workToken);
    if (prefix != null) return prefix;

    // 3. Edit distance
    final edit = _editDistanceMatch(workToken);
    if (edit != null) {
      // Validate: result shouldn't be dramatically longer than input
      // e.g. "laurate" should not match "lauryl ether" (different ingredient)
      final inputLen = workToken.length;
      final resultLen = edit.toLowerCase().length;
      if (resultLen <= inputLen * 1.5 + 4) return edit;
    }

    // 4. Token-set ratio (for multi-word, garbled names)
    final tsr = _tokenSetMatch(workToken);
    if (tsr != null) return tsr;

    return token; // unchanged — let existing Dice/Jaccard handle it
  }

  /// Repair a whole list of OCR tokens.
  static List<String> repairAll(List<String> tokens) =>
      tokens.map(repair).toList();

  // =========================================================
  // NORMALISATION
  // =========================================================

  static String _norm(String s) => s
      .toLowerCase()
      // strip accents / unicode lookalikes
      .replaceAll(RegExp(r'[àáâãäå]'), 'a')
      .replaceAll(RegExp(r'[èéêë]'), 'e')
      .replaceAll(RegExp(r'[ìíîï]'), 'i')
      .replaceAll(RegExp(r'[òóôõö]'), 'o')
      .replaceAll(RegExp(r'[ùúûü]'), 'u')
      .replaceAll(RegExp(r'[ýÿ]'), 'y')
      .replaceAll(RegExp(r'[ñ]'), 'n')
      .replaceAll(RegExp(r'[ç]'), 'c')
      .replaceAll(RegExp(r'[ß]'), 'ss')
      // OCR commonly swaps these pairs
      .replaceAll('0', 'o') // zero → o
      .replaceAll('1', 'l') // one  → l  (careful — only in letter context)
      .replaceAll('|', 'l')
      .replaceAll('!', 'l')
      .replaceAll('1.2-', '1,2-')
      .replaceAll('12-', '1,2-')
      .replaceAll('l,2-', '1,2-')
      // normalise spacing and punctuation
      .replaceAll(RegExp(r'[_\t]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  // =========================================================
  // 1. EXACT MATCH
  // =========================================================

  static String? _exactMatch(String clean) {
    final idx = _dictLower.indexOf(clean);
    return idx >= 0 ? _dictionary[idx] : null;
  }

  // =========================================================
  // 2. PREFIX MATCH
  // OCR often truncates the end of long names.
  // Accept if: dictEntry.startsWith(clean) AND
  //            clean covers ≥ 70% of the dict entry length.
  // =========================================================

  static String? _prefixMatch(String clean) {
    if (clean.length < 6) return null;
    String? best;
    int bestLen = 0;
    for (int i = 0; i < _dictLower.length; i++) {
      final d = _dictLower[i];
      if (d.startsWith(clean) && clean.length >= d.length * 0.80) {
        if (d.length > bestLen) {
          bestLen = d.length;
          best = _dictionary[i];
        }
      }
    }
    return best;
  }

  // =========================================================
  // 3. LEVENSHTEIN EDIT DISTANCE
  // Budget scales with length so short names are strict and
  // long garbled names get more tolerance.
  //
  // Budget table:
  //   len  1-5  → 0  (must be exact)
  //   len  6-8  → 1
  //   len  9-12 → 2
  //   len 13-18 → 3
  //   len 19+   → 4
  //
  // Also require: candidate length is within ±25% of token length.
  // =========================================================

  static String? _editDistanceMatch(String clean) {
    final budget = _editBudget(clean.length);
    if (budget == 0) return null;

    String? best;
    int bestDist = budget + 1;

    for (int i = 0; i < _dictLower.length; i++) {
      final d = _dictLower[i];
      // Length gate — avoids O(N²) on hopeless candidates
      final lenDiff = (d.length - clean.length).abs();
      if (lenDiff > budget + 2) continue;
      // Reject if lengths differ by more than 25%
      final maxLen = clean.length > d.length ? clean.length : d.length;
      if (lenDiff / maxLen > 0.30) continue;

      final dist = _levenshtein(clean, d);
      if (dist < bestDist) {
        bestDist = dist;
        best = _dictionary[i];
      }
    }
    return bestDist <= budget ? best : null;
  }

  static int _editBudget(int len) {
    if (len <= 5) return 0;
    if (len <= 7) return 1;
    if (len <= 11) return 2;
    if (len <= 16) return 3;
    return 3; // cap at 3 — 4 causes too many wrong matches
  }

  /// Standard Levenshtein distance.
  static int _levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;

    // Use two-row DP for memory efficiency
    List<int> prev = List.generate(b.length + 1, (i) => i);
    List<int> curr = List.filled(b.length + 1, 0);

    for (int i = 1; i <= a.length; i++) {
      curr[0] = i;
      for (int j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        curr[j] = _min3(curr[j - 1] + 1, prev[j] + 1, prev[j - 1] + cost);
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev[b.length];
  }

  static int _min3(int a, int b, int c) =>
      a < b ? (a < c ? a : c) : (b < c ? b : c);

  // =========================================================
  // 4. TOKEN-SET RATIO
  // Splits both strings into word-tokens, sorts them,
  // then measures overlap. Good for:
  //   "polyglyceryl 10 laurate" ↔ "polyglyceryl-10 laurate"
  //   "ammonium polyacryloyldimethyl taurate" (split/merged)
  //
  // Score = |intersection| / max(|a|, |b|) — must be ≥ 0.75
  // Only applied to tokens with ≥ 2 meaningful words.
  // =========================================================

  static String? _tokenSetMatch(String clean) {
    final tokens = _significantWords(clean);
    if (tokens.length < 2) return null;

    String? best;
    double bestScore =
        0.90; // minimum threshold — raised to avoid false positives

    for (int i = 0; i < _dictLower.length; i++) {
      final dTokens = _significantWords(_dictLower[i]);
      if (dTokens.isEmpty) continue;

      // Quick length filter
      if ((dTokens.length - tokens.length).abs() > 2) continue;

      final intersection = tokens.intersection(dTokens);
      final maxLen = tokens.length > dTokens.length
          ? tokens.length
          : dTokens.length;
      final score = intersection.length / maxLen;

      if (score > bestScore) {
        bestScore = score;
        best = _dictionary[i];
      }
    }
    return best;
  }

  /// Words longer than 3 chars, normalised.
  static Set<String> _significantWords(String s) => s
      .replaceAll(RegExp(r'[-/]'), ' ')
      .split(' ')
      .where((w) => w.length > 3)
      .toSet();

  // =========================================================
  // COMMON OCR CHARACTER CONFUSIONS
  // Apply BEFORE fuzzy matching to improve hit rate.
  // These are universal OCR errors, not product-specific.
  // =========================================================

  /// Pre-process a raw OCR token to fix common character-level
  /// confusions before fuzzy matching.
  static String preProcess(String raw) {
    String s = raw.toLowerCase().trim();

    // Common OCR single-char substitutions at word boundaries
    // D → Bl, Oi, O, b (beginning of word)
    s = s.replaceAllMapped(RegExp(r'\b(bl|oi|di)(?=[a-z]{3,})'), (m) {
      switch (m.group(1)) {
        case 'bl':
          return 'di';
        case 'oi':
          return 'di';
        default:
          return m.group(1)!;
      }
    });

    // Remove stray leading digits that are clearly Korean OCR
    if (RegExp(r'^\d+[a-z]{2,}$').hasMatch(s) && s.length <= 8) {
      return '';
    }

    // Collapse repeating SUBSTRINGS — fuzzy matching artifacts
    // Single char repeats: "mmmatricaria" → "matricaria"
    // Substring repeats: "hohohouttuynia" → "houttuynia"
    //                    "phphphellinus" → "phellinus"
    //                    "recutitaita" → "recutita"
    //                    "methylpropanedioliol" → "methylpropanediol"

    // Step 1: collapse 3+ identical single chars
    String prev = '';
    while (prev != s) {
      prev = s;
      s = s.replaceAllMapped(RegExp(r'(.)\1{2,}'), (m) => m.group(1)!);
    }

    // Step 2: collapse repeating 2-char substrings (3+ repeats)
    // e.g. "hohoho" → "ho", "phph" → "ph" at start
    prev = '';
    while (prev != s) {
      prev = s;
      s = s.replaceAllMapped(RegExp(r'(..)\1{2,}'), (m) => m.group(1)!);
    }

    // Step 3: collapse repeating longer substrings that appear 2+ times
    // at word boundaries: "recutitaita" = "recutita" + "ita"
    // Use a simpler heuristic: if a suffix of length 3-6 repeats at the end
    // of a token, remove the extra copy
    for (int len = 3; len <= 6; len++) {
      if (s.length > len * 2) {
        final suffix = s.substring(s.length - len);
        if (s.substring(s.length - len * 2, s.length - len) == suffix) {
          s = s.substring(0, s.length - len);
        }
      }
    }

    s = s.replaceAll('tromethe', 'tromethamine');
    s = s.replaceAll('trometham', 'tromethamine');
    s = s.replaceAll('opanediol', 'propanediol');
    s = s.replaceAll('bpanediol', 'propanediol');
    s = s.replaceAll('gycerin', 'glycerin');
    s = s.replaceAll('gycol', 'glycol');

    return s;
  }
}

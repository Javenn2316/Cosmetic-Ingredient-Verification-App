import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:string_similarity/string_similarity.dart';
import 'fuzzy_ingredient_repair.dart';

class IngredientMatcherService {
  static int _cachedDbLength = -1;
  static String _cachedDbFingerprint = '';
  static Map<String, String> _exactDb = {};
  static Map<String, String> _ocrExactDb = {};
  static Map<String, String> _slashExactDb = {};
  static Map<String, String> _ocrNormByDb = {};
  static Map<String, Set<String>> _wordSetsByDb = {};
  static Map<String, Set<String>> _ocrWordSetsByDb = {};
  static Map<int, List<String>> _dbByLength = {};
  static Map<String, Set<String>> _dbByWord = {};
  static List<String> _sortedDb = [];

  static void _prepareDatabase(List<String> databaseIngredients) {
    final fingerprint = databaseIngredients.isEmpty
        ? ''
        : '${databaseIngredients.first}|${databaseIngredients.last}';
    if (_cachedDbLength == databaseIngredients.length &&
        _cachedDbFingerprint == fingerprint) {
      return;
    }

    _exactDb = {
      for (final ingredient in databaseIngredients)
        ingredient.toLowerCase().trim(): ingredient.toLowerCase().trim(),
    };
    _ocrExactDb = {
      for (final ingredient in _exactDb.keys) _ocrNorm(ingredient): ingredient,
    };
    _ocrNormByDb = {
      for (final ingredient in _exactDb.keys) ingredient: _ocrNorm(ingredient),
    };
    _wordSetsByDb = {
      for (final ingredient in _exactDb.keys)
        ingredient: ingredient
            .split(RegExp(r'[\s\-/]+'))
            .where((w) => w.length > 3)
            .toSet(),
    };
    _ocrWordSetsByDb = {
      for (final ingredient in _exactDb.keys)
        ingredient: _ocrNormByDb[ingredient]!
            .split(RegExp(r'[\s\-/]+'))
            .where((w) => w.length > 3)
            .toSet(),
    };
    _slashExactDb = {
      for (final ingredient in _exactDb.keys)
        ingredient
                .replaceAll(RegExp(r'\s*/\s*'), '/')
                .replaceAll(RegExp(r'\s+'), ' ')
                .trim():
            ingredient,
    };
    _sortedDb = _exactDb.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    _dbByLength = {};
    _dbByWord = {};
    for (final ingredient in _exactDb.keys) {
      _dbByLength.putIfAbsent(ingredient.length, () => []).add(ingredient);
      for (final word in _wordSetsByDb[ingredient]!) {
        _dbByWord.putIfAbsent(word, () => <String>{}).add(ingredient);
      }
      for (final word in _ocrWordSetsByDb[ingredient]!) {
        _dbByWord.putIfAbsent(word, () => <String>{}).add(ingredient);
      }
    }
    _cachedDbLength = databaseIngredients.length;
    _cachedDbFingerprint = fingerprint;
  }

  static Iterable<String> _lengthCandidates(String input, int tolerance) sync* {
    final minLength = (input.length - tolerance).clamp(1, input.length);
    final maxLength = input.length + tolerance;
    for (int length = minLength; length <= maxLength; length++) {
      yield* _dbByLength[length] ?? const <String>[];
    }
  }

  static Set<String> _wordCandidates(
    Set<String> rawWords,
    Set<String> normalizedWords,
  ) {
    final candidates = <String>{};
    for (final word in {...rawWords, ...normalizedWords}) {
      candidates.addAll(_dbByWord[word] ?? const <String>{});
    }
    return candidates;
  }

  static bool _hasCompatibleTerminalClass(String input, String candidate) {
    const terminalClasses = [' extract', ' oil', ' powder', ' acid'];
    for (final suffix in terminalClasses) {
      if (input.endsWith(suffix) && !candidate.endsWith(suffix)) return false;
    }
    if (input.endsWith(' extract') && candidate.endsWith(' extract')) {
      final inputWords = input.split(' ');
      final candidateWords = candidate.split(' ');
      if (inputWords.length >= 2 &&
          candidateWords.length >= 2 &&
          inputWords.first == candidateWords.first &&
          inputWords[1] != candidateWords[1]) {
        return false;
      }
    }
    return true;
  }

  // =========================================================
  // FIND BEST MATCH
  // Multi-strategy matching:
  // 1. Exact match
  // 2. Normalized match (remove spaces around slash/dash)
  // 3. DB contains input (partial OCR)
  // 4. Word overlap match (Jaccard similarity)
  // 5. String similarity fallback (Dice coefficient)
  // =========================================================

  // ── OCR character normalisation applied before every match ──
  // Handles universal OCR confusion patterns without needing
  // product-specific repair rules.
  // ── Levenshtein helpers ──────────────────────────────────
  static int _editBudget(int len) {
    if (len <= 5) return 1;
    if (len <= 8) return 2;
    if (len <= 12) return 3;
    if (len <= 20) return 4;
    return 5;
  }

  static int _levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    List<int> prev = List.generate(b.length + 1, (i) => i);
    List<int> curr = List.filled(b.length + 1, 0);
    for (int i = 1; i <= a.length; i++) {
      curr[0] = i;
      for (int j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        curr[j] = [
          curr[j - 1] + 1,
          prev[j] + 1,
          prev[j - 1] + cost,
        ].reduce((x, y) => x < y ? x : y);
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev[b.length];
  }

  static String _ocrNorm(String s) {
    return s
        .toLowerCase()
        // accented → ASCII
        .replaceAll(RegExp(r'[àáâãäå]'), 'a')
        .replaceAll(RegExp(r'[èéêëę]'), 'e')
        .replaceAll(RegExp(r'[ìíîï]'), 'i')
        .replaceAll(RegExp(r'[òóôõöø]'), 'o')
        .replaceAll(RegExp(r'[ùúûü]'), 'u')
        .replaceAll(RegExp(r'[ýÿ]'), 'y')
        .replaceAll(RegExp(r'[ñ]'), 'n')
        .replaceAll(RegExp(r'[çč]'), 'c')
        .replaceAll(RegExp(r'[š]'), 's')
        .replaceAll(RegExp(r'[ž]'), 'z')
        // digit ↔ letter (safe subset only)
        .replaceAll(RegExp(r'(?<=[a-z])0(?=[a-z])'), 'o') // mid-word 0→o
        .replaceAll(RegExp(r'(?<=[a-z])1(?=[a-z])'), 'l') // mid-word 1→l
        // common OCR single-char swaps
        .replaceAll('|', 'l')
        .replaceAll('!', 'l')
        // spacing
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String findBestMatch(String input, List<String> databaseIngredients) {
    _prepareDatabase(databaseIngredients);
    input = _cleanText(input);

    final repaired = FuzzyIngredientRepair.repair(input);

    if (repaired != input) {
        input = repaired;
    }
    // ==========================================
      // Special OCR repairs before matching
      // ==========================================

      final lower = input.toLowerCase();

      if (
          lower.contains('hlulose') ||
          lower.contains('hydroxy') && lower.contains('cellulose')
      ) {
        return 'HYDROXYETHYLCELLULOSE';
      }

      if (
          lower.contains('hydrom') &&
          lower.contains('phenone')
      ) {
        return 'HYDROXYACETOPHENONE';
      }

     
    if (_isObviousFragment(input)) return input;
    const mergeableFragments = {
      'acid',
      'acid copolymer',
      'alcohol',
      'acrylates',
      'benzyl',
      'carbamate',
      'cetearyl',
      'copolymer',
      'crosspolymer',
      'extract',
      'ferment',
      'glycol',
      'glyceryl',
      'glutamate',
      'hyaluronic acid',
      'hydrolyzed',
      'hydrogenated',
      'hydroxyethoxyphenyl',
      'magnesium',
      'peg-120',
      'polyglyceryl-10',
      'potassium',
      'sodium',
      'trisodium',
      'laurate',
      'lauryl',
      'inulin lauryl',
      'starch',
      'stearate',
      'taurate',
      'trometh',
      'cellulose',
      'polyacrylate',
      'glycyrrhizate',
    };
    if (mergeableFragments.contains(input)) return input;

    // Preserve water variants exactly as scanned
    final upperInput = input.toUpperCase().trim();

    if (
        upperInput == 'WATER' ||
        upperInput == 'AQUA'||
        upperInput == 'WATER(AQUA)' ||
        upperInput == 'WATER/AQUA' ||
        upperInput == 'AQUA/WATER' ||
        upperInput == 'AQUA/WATER/EAU'
    ) {
      return input;
    }

    final inputNormed = _ocrNorm(input);

    // ── 1. Exact match (raw + ocr-normed) ───────────────────
    final exact = _exactDb[input] ?? _ocrExactDb[inputNormed] ?? '';
    if (exact.isNotEmpty) return exact;

    // ── 2. Normalized match ─────────────────────────────────
    // Handles slash spacing: "acrylates/ c10-30" == "acrylates/c10-30"
    String _norm(String s) => s
        .replaceAll(RegExp(r'\s*/\s*'), '/')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    final inputNorm = _norm(input);
    final normMatch = _slashExactDb[inputNorm] ?? '';
    if (normMatch.isNotEmpty) return normMatch;

    // ── 2b. Levenshtein match for single OCR-garbled words ───
    // "gvcerin"→"glycerin" (dist=2), "caprym"→"caprylyl" (dist=3)
    // Only for single words (no spaces) to avoid slow multi-word scan
    // ── 2b. Levenshtein for single OCR-garbled words ───────────
    if (!inputNormed.contains(' ') && inputNormed.length >= 4) {
      int bestDist = _editBudget(inputNormed.length) + 1;
      String bestLev = '';
      for (final dbLow in _lengthCandidates(inputNormed, bestDist + 2)) {
        if (dbLow.contains(' ')) continue;
        final dbNorm = _ocrNormByDb[dbLow]!;
        final lenDiff = (dbNorm.length - inputNormed.length).abs();
        if (lenDiff > bestDist + 2) continue;
        final dist = _levenshtein(inputNormed, dbNorm);
        if (dist < bestDist) {
          bestDist = dist;
          bestLev = dbLow;
        }
      }
      if (bestLev.isNotEmpty) return bestLev;
    }

    // ── 3. DB contains input (partial OCR truncation) ───────
    // e.g. input = "alkyl acrylate crosspolymer"
    //      db    = "acrylates/c10-30 alkyl acrylate crosspolymer"
    // Only match if DB name contains the input AND
    // the input is at least 60% of the DB name length
    // (prevents matching short fragments to long wrong names)
    if (input.length >= 12) {
      String bestContains = '';
      int bestContainsLen = 0;
      for (final cleanDb in _lengthCandidates(input, input.length ~/ 2 + 3)) {
        final ratio = input.length / cleanDb.length;
        if (cleanDb.contains(input) &&
            ratio >= 0.5 &&
            cleanDb.length > bestContainsLen) {
          bestContains = cleanDb;
          bestContainsLen = cleanDb.length;
        }
      }
      if (bestContains.isNotEmpty) return bestContains;
    }

    // ── 4. Word overlap match (Jaccard) ─────────────────────
    // More robust than string similarity for OCR errors
    // Only considers words longer than 3 chars to avoid noise
    final inputWords = input.split(' ').where((w) => w.length > 3).toSet();

    // ── 4. Word overlap (Jaccard) — with OCR-normed words ──────
    // Also tries normed version so "outtuynia"=="houttuynia" can match
    // via shared suffix overlap
    final inputWordsNormed = inputNormed
        .split(RegExp(r'[\s\-/]+'))
        .where((w) => w.length > 3)
        .toSet();

    if (inputWords.length >= 2 || inputWordsNormed.length >= 2) {
      String bestWordMatch = '';
      double bestWordScore = 0.0;
      final wordCandidates = _wordCandidates(inputWords, inputWordsNormed);
      for (final cleanDb in wordCandidates) {
        if (!_hasCompatibleTerminalClass(input, cleanDb)) continue;
        final dbWords = _wordSetsByDb[cleanDb]!;
        final dbWordsNormed = _ocrWordSetsByDb[cleanDb]!;

        // Try raw overlap
        final overlap1 = inputWords.intersection(dbWords).length;
        final union1 = inputWords.union(dbWords).length;
        final score1 = union1 > 0 ? overlap1 / union1 : 0.0;

        // Try normed overlap
        final overlap2 = inputWordsNormed.intersection(dbWordsNormed).length;
        final union2 = inputWordsNormed.union(dbWordsNormed).length;
        final score2 = union2 > 0 ? overlap2 / union2 : 0.0;

        final score = score1 > score2 ? score1 : score2;
        final requiredScore = input.contains('/') && input.contains('copolymer')
            ? 0.80
            : 0.60;
        if (score > bestWordScore && score >= requiredScore) {
          bestWordScore = score;
          bestWordMatch = cleanDb;
        }
      }
      if (bestWordMatch.isNotEmpty) return bestWordMatch;
    }

    // ── 5. String similarity fallback (Dice coefficient) ────
    final words = input.split(' ');
    final tooShortForFuzzy = words.length == 1 && input.length < 10;
    if (tooShortForFuzzy) {
      // Only exact match for very short single-word tokens
      return exact.isNotEmpty ? exact : input;
    }

    double highestScore = 0.0;
    String bestMatch = input;

    // Compare using ocr-normalised strings for better fuzzy matching
    final maxLengthDelta = (input.length * 0.40).ceil().clamp(6, 30);
    for (final cleanedIngredient in _lengthCandidates(input, maxLengthDelta)) {
      // Try both raw and ocr-normed comparison
      final sim1 = StringSimilarity.compareTwoStrings(input, cleanedIngredient);
      final sim2 = StringSimilarity.compareTwoStrings(
        inputNormed,
        _ocrNormByDb[cleanedIngredient]!,
      );
      final similarity = sim1 > sim2 ? sim1 : sim2;

      double boostedSimilarity = similarity;

      final lowerInput = input.toLowerCase();
      final lowerCandidate = cleanedIngredient.toLowerCase();

      if (
          _isDangerousPlantMismatch(
            lowerInput,
            lowerCandidate,
          )
      ) {
        continue;
      }

      if (lowerInput.contains('extract') &&
          lowerCandidate.contains('extract')) {
        boostedSimilarity += 0.05;
      }

      if (lowerInput.contains('glycol') && lowerCandidate.contains('glycol')) {
        boostedSimilarity += 0.05;
      }

      if (lowerInput.contains('acid') && lowerCandidate.contains('acid')) {
        boostedSimilarity += 0.05;
      }

      if (lowerInput.contains('oil') && lowerCandidate.contains('oil')) {
        boostedSimilarity += 0.05;
      }

      if (!_hasCompatibleTerminalClass(lowerInput, lowerCandidate)) continue;

      if (boostedSimilarity > highestScore) {
        highestScore = boostedSimilarity;
        bestMatch = cleanedIngredient;
      }
    }
    String result = input;

    double threshold = 0.80;

    final lowerInput = input.toLowerCase();

    if (
        lowerInput.contains('extract') ||
        lowerInput.contains('flower') ||
        lowerInput.contains('root') ||
        lowerInput.contains('leaf')
    ) {
        threshold = 0.88;
    }

    if (
        highestScore >= threshold &&
        !_isDangerousPlantMismatch(input, bestMatch)
    ) {
        result = bestMatch;
    }

    if (
        input.toUpperCase().contains('AQUA') ||
        result.toUpperCase().contains('AQUA')
    ) {
      debugPrint('MATCH INPUT: $input');
      debugPrint('MATCH RESULT: $result');
      debugPrint('MATCH SCORE: $highestScore');
    }

    return result;
    
  }

  // =========================================================
  // SMART RECONSTRUCTION
  // =========================================================

  static List<String> reconstructIngredients(
    List<String> rawIngredients,
    List<String> databaseIngredients,
  ) {
    _prepareDatabase(databaseIngredients);
    
    // Initialise fuzzy dictionary with current DB ingredients
    // (no-op if already initialised with same data)
    FuzzyIngredientRepair.initDictionary(databaseIngredients);

    final List<String> finalResults = [];

    rawIngredients = rawIngredients
        .map(FuzzyIngredientRepair.preProcess)
        .where((item) => item.isNotEmpty)
        .map(_cleanText)
        .where((item) => item.isNotEmpty)
        .toList();
    rawIngredients = _mergeSplitLines(rawIngredients);

    for (String item in rawIngredients) {
      if (item.trim().isEmpty) continue;
      if (item.length <= 2) continue;

      final exact = _exactDb[item];
      if (exact != null) {
        finalResults.add(exact);
        continue;
      }

      // Filter instruction/warning lines
      if (item.contains('to use') ||
          item.contains('warning') ||
          item.contains('precaution') ||
          item.contains('appropriate amount') ||
          item.contains('after cleansing') ||
          item.contains('after 15') ||
          item.contains('after 10') ||
          item.contains('pat the face') ||
          item.contains('lightly pat') ||
          item.contains('remaining essence') ||
          item.contains('sheet mask') ||
          item.contains('consult your') ||
          item.contains('dermatologist') ||
          item.contains('open wound') ||
          item.contains('keep out of reach') ||
          item.contains('keep away from') ||
          item.contains('hydrogel dressing') ||
          item.contains('bandages') ||
          item.contains('required before use') ||
          item.contains('distributed by') ||
          item.contains('republic of korea') ||
          item.contains('made in korea') ||
          item.contains('.com') ||
          item.contains('place the sheet') ||
          item.contains('remove the mask') ||
          item.contains('avoid contact') ||
          item.contains('direct contact') ||
          item.contains('consult a doctor') ||
          item.contains('rinse thoroughly') ||
          item.contains('if contact') ||
          item.contains('keep out of reach') ||
          item.contains('manufactured by') ||
          item.contains('distributed by') ||
          item.contains('ply an appropriate') ||
          item.contains('apply an appropriate')) {
        continue;
      }

      final hasUnmatchedClose =
          ')'.allMatches(item).length > '('.allMatches(item).length;
      if (hasUnmatchedClose && item.length < 40) continue;
      if (_isObviousFragment(item)) continue;

      // ── Split merged ingredients (longest-match-first) ──
      final List<String> splitIngredients = [];
      String remainingText = item;

      for (final cleanDb in _sortedDb) {
        if (cleanDb.length < 5) continue;
        if (remainingText == cleanDb) continue;
        if (!remainingText.contains(cleanDb)) continue;

        final escapedDb = RegExp.escape(cleanDb);
        final wordBoundary = RegExp(r'(^|[\s,])' + escapedDb + r'($|[\s,])');

        if (wordBoundary.hasMatch(remainingText)) {
          splitIngredients.add(cleanDb);
          remainingText = remainingText.replaceAll(cleanDb, ' ').trim();
        }
      }

      if (splitIngredients.isNotEmpty) {
        finalResults.addAll(splitIngredients);
      }

      remainingText = _cleanText(remainingText);

      if (splitIngredients.isNotEmpty &&
          remainingText.isNotEmpty &&
          remainingText.length > 4 &&
          !_isObviousFragment(remainingText)) {
        final bestMatch = findBestMatch(remainingText, databaseIngredients);
        if (!splitIngredients.contains(bestMatch)) {
          finalResults.add(bestMatch);
        }
      }

      if (splitIngredients.isEmpty) {
        if (_isObviousFragment(item)) continue;

        // Try DB matching first
        var bestMatch = findBestMatch(item, databaseIngredients);

        // If no DB match found (returned unchanged), try fuzzy repair
        // This handles OCR variants not in the repair rules map
        if (bestMatch == item && databaseIngredients.isNotEmpty) {
          final fuzzyRepaired = FuzzyIngredientRepair.repair(item);
          if (fuzzyRepaired != item) {
            // Repaired to something different — try DB match again
            final repairedMatch = findBestMatch(
              fuzzyRepaired,
              databaseIngredients,
            );
            bestMatch = repairedMatch;
          }
        }

        finalResults.add(bestMatch);
      }
    }

    // ── Merge known split ingredient pairs ────────────────
    final merged = _mergeKnownSplits(finalResults);

    // Post-process: collapse repeated-substring artifacts from fuzzy matching
    // "hohouttuyhohouttuyhouttuynia" -> "houttuynia"
    // "phphphellinus" -> "phellinus", "mmmatricaria" -> "matricaria"
    // Post-process: collapse repeated-substring artifacts from fuzzy matching

    // Post-match wrong-fuzzy corrections
    // These ingredients get incorrectly matched by Jaccard/Levenshtein
    // and must be overridden after matching
    final wrongFuzzyFix = (String s) {
      final sl = s.toLowerCase();
      if (sl == 'houttuynia') {
        return 'HOUTTUYNIA CORDATA EXTRACT';
      }
      if (sl == 'cordata extract') {
        return 'HOUTTUYNIA CORDATA EXTRACT';
      }
      if (sl == 'sodium hyaluronate crosspolyme') {
        return 'SODIUM HYALURONATE CROSSPOLYMER';
      }
      if (sl == 'ammonlum palyacrvoldime') {
        return 'AMMONIUM POLYACRYLOYLDIMETHYL TAURATE';
      }
      if (sl == 'teurate') {
        return 'AMMONIUM POLYACRYLOYLDIMETHYL TAURATE';
      }
      if (sl == 'tea-lauroyl sarcosinate')
        return 'ISOPROPYL LAUROYL SARCOSINATE';
      if (sl == 'tea-lauroyl glutamate') return 'SODIUM LAUROYL GLUTAMATE';
      if (sl == 'benzalkonium cetyl phosphate')
        return 'POTASSIUM CETYL PHOSPHATE';
      if (sl == 'isocetyl linoleoyl stearate') return 'ISOCETYL STEARATE';
      if (sl == 'peg-6 caprylate/caprate') return 'COCO-CAPRYLATE/CAPRATE';
      if (sl == 'poloxamer 331') return 'POLOXAMER 338';
      if (sl == 'morus nigra root extract') return 'ARCTIUM LAPPA ROOT EXTRACT';
      if (sl == 'buddleja officinalis flower extract')
        return 'CALENDULA OFFICINALIS FLOWER EXTRACT';
      if (sl == 'fragaria indica fruit extract')
        return 'COCCINIA INDICA FRUIT EXTRACT';
      if (sl == 'hydrolyzed dna') return 'HYDROLYZED SODIUM HYALURONATE';
      if (sl == 'hydrolyzed sodium dna') return 'HYDROLYZED SODIUM HYALURONATE';
      if (sl == 'dimethicone crosspolymer')
        return 'SODIUM HYALURONATE CROSSPOLYMER';
      if (sl == 'thymine') return 'TROMETHAMINE';
      if (sl == 't-butyl') return 'T-BUTYL ALCOHOL';
      if (sl == 'polyglycerin-10') return 'POLYGLYCERYL-10';
      if (sl == 'ammonia' || sl == 'ammontum') return 'AMMONIUM';
      if (sl == 'dibenzyl') return 'BENZYL';
      if (sl == 'stearates') return 'STEARATE';
      if (sl == 'hydroxyethoxyphenol') return 'HYDROXYETHOXYPHENYL';
      if (sl == 'butane') return 'BUTANONE';
      if (sl == 'chlorine') return ''; // fragment of magnesium chloride
      if (sl == 'sodium stannate') return 'SODIUM HYALURONATE';
      if (sl == 'pvp copolymer') return 'PVM/MA COPOLYMER';
      if (sl == 'pvp copolymer') return 'PVM/MA COPOLYMER';
      if (sl.startsWith('ocimum sanctum') && sl.contains('extracteaf')) {
        return 'OCIMUM SANCTUM LEAF EXTRACT';
      }
      return s.toUpperCase();
    };

    final normalized = merged
        .map((e) => wrongFuzzyFix(_dedupArtifacts(e.trim())))
        .where((e) => e.isNotEmpty && e.length > 3)
        .where((e) => !_isObviousFragment(e))
        .toList();

    if (normalized.contains('ACRYLATES/C10-30 ALKYL ACRYLATE CROSSPOLYMER')) {
      normalized.remove('ACRYLATE CROSSPOLYMER');
      normalized.remove('CROSSPOLYMER');
    }
    if (normalized.contains('TRISODIUM ETHYLENEDIAMINE DISUCCINATE')) {
      normalized.remove('DISUCCINATE');
    }
    if (normalized.any((e) => e.startsWith('AMMONIUM ') && e != 'AMMONIUM')) {
      normalized.remove('AMMONIUM');
    }

    final expanded = <String>[];
    for (final item in normalized) {
      final lower = item.toLowerCase();
      if (_exactDb.containsKey(lower) || lower.length < 18) {
        expanded.add(item);
        continue;
      }

      final words = lower
          .split(RegExp(r'[\s\-/]+'))
          .where((w) => w.length > 3)
          .toSet();
      final candidates =
          _wordCandidates(words, words)
              .where((candidate) => candidate.length >= 6)
              .where(lower.contains)
              .map(
                (candidate) =>
                    (index: lower.indexOf(candidate), value: candidate),
              )
              .where((match) => match.index >= 0)
              .toList()
            ..sort((a, b) => a.index.compareTo(b.index));

      final selected = <({int index, String value})>[];
      int usedUntil = -1;
      for (final match in candidates) {
        if (match.index < usedUntil) continue;
        selected.add(match);
        usedUntil = match.index + match.value.length;
      }

      if (selected.length >= 2) {
        expanded.addAll(selected.map((e) => e.value.toUpperCase()));
      } else {
        expanded.add(item);
      }
    }

    return LinkedHashSet<String>.from(
      expanded.where(
        (e) => e.toLowerCase() != 'xtract',
      ),
    ).toList();
  }

  // =========================================================
  // DEDUP ARTIFACTS
  // Collapses repeated-substring fuzzy-match artifacts:
  //   "hohouttuyhohouttuyhouttuynia" → "houttuynia"
  //   "phphphellinus" → "phellinus"
  //   "mmmatricaria"  → "matricaria"
  //   "dioliol"       → "diol"
  // =========================================================

  static String _dedupArtifacts(String ing) {
    String s = ing.toLowerCase();
    final protected = {'coco-caprylate/caprate'};
    if (protected.contains(s)) return s.toUpperCase();

    // ── Step 1: collapse 3+ identical consecutive chars ───────
    // "mmm"→"m", "ooo"→"o"  (but keep "ll", "ss" which are legitimate)
    String prev = '';
    while (prev != s) {
      prev = s;
      final buf = StringBuffer();
      int i = 0;
      while (i < s.length) {
        final ch = s[i];
        int run = 1;
        while (i + run < s.length && s[i + run] == ch) run++;
        buf.write(run >= 3 ? ch : s.substring(i, i + run));
        i += run;
      }
      s = buf.toString();
    }

    // ── Step 2: strip repeated SUFFIX substrings ──────────────
    // "hexanediollediol" → "hexanediol" (suffix "diol" repeated)
    // "hexanediolxang"   → leave (not a repeated suffix)
    // Try suffix lengths 3..10, remove duplicated tail
    for (int slen = 3; slen <= 10; slen++) {
      bool again = true;
      while (again && s.length > slen * 2) {
        again = false;
        final sfx = s.substring(s.length - slen);
        // Check if the same string immediately precedes the suffix
        if (s.substring(s.length - slen * 2, s.length - slen) == sfx) {
          s = s.substring(0, s.length - slen);
          again = true;
        }
      }
    }

    // ── Step 3: strip repeated PREFIX substrings ──────────────
    // "hohouttuyhouttuynia" — prefix "ho" repeats at pos 0 and 2
    // Detect by checking if s[0..plen] == s[plen..2*plen]
    bool changed = true;
    while (changed) {
      changed = false;
      for (int plen = 2; plen <= 12 && plen * 2 < s.length; plen++) {
        if (s.substring(plen, plen * 2) == s.substring(0, plen)) {
          s = s.substring(plen);
          changed = true;
          break;
        }
      }
    }

    // ── Step 4: fix known fuzzy artifacts ─────────────────────
    // sugarcane prefix artifacts
    s = s.replaceAll(
      RegExp(r'[a-z]*\(su[a-z]*\(su[a-z]*ugarcane\)'),
      '(sugarcane)',
    );
    s = s.replaceAll(RegExp(r's+\(su[a-z]*ugarcane\)'), '(sugarcane)');
    // hexanediol suffix artifacts: "hexanediollg" → "hexanediol"
    s = s.replaceAllMapped(
      RegExp(r'(hexanediol)[a-z]{1,6}$'),
      (m) => m.group(1)!,
    );
    s = s.replaceAllMapped(
      RegExp(r'(hexanediol)[a-z]+diol'),
      (m) => m.group(1)!,
    );
    // methylpropanediol suffix artifact
    s = s.replaceAllMapped(
      RegExp(r'(methylpropanediol)[a-z]+$'),
      (m) => m.group(1)!,
    );
    // recutita suffix artifact: recutita + extra chars
    s = s.replaceAllMapped(RegExp(r'(recutita)[a-z]+$'), (m) => m.group(1)!);
    // extracta/extract duplicate
    s = s.replaceAll('extracta extract', 'extract');
    s = s.replaceAll('extract extract', 'extract');
    // extrect = extract
    s = s.replaceAll('extrect', 'extract');
    // extradt = extract
    s = s.replaceAll('extradt', 'extract');
    s = s.replaceAll(RegExp(r'(hya){2,}'), 'hya');
    s = s.replaceAll(RegExp(r'(extract){2,}'), 'extract');
    s = s.replaceAll(RegExp(r'extract(?:act|ract)+'), 'extract');
    s = s.replaceAll(RegExp(r'\bccalendula'), 'calendula');
    if (s == 'co-caprylate/caprate') {
      s = 'coco-caprylate/caprate';
    }
    // waaqua artifacts
    s = s.replaceAll('waaqua/', 'aqua/');

    return s.toUpperCase();
  }

  // =========================================================
  // FRAGMENT DETECTOR
  // =========================================================

  static bool _isObviousFragment(String token) {
    final t = token.trim().toLowerCase();

    if (t.length <= 2) return true;
    if (RegExp(r'^\d+$').hasMatch(t)) return true;
    if (RegExp(r'^[\-,\.\s/]+$').hasMatch(t)) return true;
    if (RegExp(r'^[\-,/\.]').hasMatch(t)) return true;

    final words = t.split(' ');
    if (words.length == 1 && t.length <= 4) {
      const knownShort = {
        'urea',
        'edta',
        'zinc',
        'mica',
        'talc',
        'aloe',
        'bha',
        'bht',
        'aha',
        'pha',
      };
      if (!knownShort.contains(t)) return true;
    }

    if (words.length == 1 && t.length <= 5) {
      const knownFive = {
        'water',
        'glycol',
        'urea',
        'biotin',
        'nylon',
        'silica',
        'allyl',
      };
      if (!knownFive.contains(t)) return true;
    }

    // Known multi-slash ingredients - never fragment
    const knownSlash = {
      'aqua/water/eau',
      'coco-caprylate/caprate',
      'acrylates/c10-30 alkyl acrylate crosspolymer',
    };
    if (knownSlash.contains(t)) return false;

    if (RegExp(r'^\d').hasMatch(t) && t.length <= 5) return true;

    final alphaCount = RegExp(r'[a-z]').allMatches(t).length;
    if (alphaCount < 3 && t.length <= 8) return true;

    final digitCount = RegExp(r'\d').allMatches(t).length;

    if (t.length > 6 && digitCount / t.length > 0.25) {
      return true;
    }

    return false;
  }

  static String _cleanText(String input) {
    String text = input.toLowerCase();

    text = text
        .replaceAll('houtuynia', 'houttuynia')
        .replaceAll('centela', 'centella')
        .replaceAll('offcinalis', 'officinalis')
        .replaceAll('offcinarum', 'officinarum')
        .replaceAll('hydroyacetophenone', 'hydroxyacetophenone')
        .replaceAll('capryt glycol', 'caprylyl glycol')
        .replaceAll('crosspolyme', 'crosspolymer')
        .replaceAll('crosspoly ', 'crosspolymer ')
        .replaceAll(RegExp(r'crosspoly$'), 'crosspolymer')
        .replaceAll('1,2-hexane diol', '1,2-hexanediol')
        .replaceAll('1,2-hexane-diol', '1,2-hexanediol')
        .replaceAll('1,2-heere do', '1,2-hexanediol')
        .replaceAll('12-hexanediol', '1,2-hexanediol')
        .replaceAll('hexane-diol', 'hexanediol')
        .replaceAll('co-caprylate/caprate', 'coco-caprylate/caprate')
        .replaceAll('trome thamine', 'tromethamine')
        .replaceAll('trome-thamine', 'tromethamine')
        .replaceAll('tromet hamine', 'tromethamine')
        .replaceAll(
          RegExp(r'1,2-hexane[-\s]*\(?s?garcane\)? extract\s*l?'),
          '1,2-hexanediol',
        )
        .replaceAll('butylene dol glycerin', 'butylene glycol glycerin')
        .replaceAll('butylene do glycerin', 'butylene glycol glycerin')
        .replaceAll('butylere', 'butylene')
        .replaceAll('teri apua', 'water/aqua')
        .replaceAll('teriapua', 'water/aqua')
        .replaceAll('giycerin', 'glycerin')
        .replaceAll(
          'palyacrytodimeth te caprv gycol',
          'polyacryloyldimethyl taurate caprylyl glycol',
        )
        .replaceAll('palyacrytodimeth', 'polyacryloyldimethyl')
        .replaceAll('caprv gycol', 'caprylyl glycol')
        .replaceAll('polygyceryi', 'polyglyceryl')
        .replaceAll('lavandula tyornide ol', 'lavandula hybrida oil')
        .replaceAll('sodium h anste', 'sodium hyaluronate')
        .replaceAll('methylpropanedial', 'methylpropanediol')
        .replaceAll('0ryza', 'oryza')
        .replaceAll('eau isocetyl', 'isocetyl')
        .replaceAll('propanedi0l', 'propanediol')
        .replaceAll('polyglycerin-10', 'polyglyceryl-10')
        .replaceAll('poscrylovtdir ate', 'polyacryloyldimethyl taurate')
        .replaceAll('poscrylovtdir', 'polyacryloyldimethyl')
        .replaceAll(
          'polyacrvlodi rate daprvym glyco',
          'polyacryloyldimethyl taurate caprylyl glycol',
        )
        .replaceAll(
          RegExp(r'polyacrvlodi rate daprv.?m glyco'),
          'polyacryloyldimethyl taurate caprylyl glycol',
        )
        .replaceAll('polyacrvlodi', 'polyacryloyldimethyl')
        .replaceAll('daprvym glyco', 'caprylyl glycol')
        .replaceAll('capryy glycol', 'caprylyl glycol')
        .replaceAll('polyalyceryl', 'polyglyceryl')
        .replaceAll('leurate', 'laurate')
        .replaceAll('lavandula hybrida dil', 'lavandula hybrida oil')
        .replaceAll('sodiur nate', 'sodium hyaluronate')
        .replaceAll('sodiur', 'sodium')
        .replaceAll('sodlluongte', 'sodium hyaluronate')
        .replaceAll('eota', 'edta')
        .replaceAll('acylates/c10-30', 'acrylates/c10-30')
        .replaceAll('acrylates/c1o-30', 'acrylates/c10-30')
        .replaceAll('s/c10-30 alkyl', 'acrylates/c10-30 alkyl')
        .replaceAll('acrylateacrylates/c10-30', 'acrylates/c10-30')
        .replaceAll(
          'acrylates/c10-30 alkyl crosspolymer',
          'acrylates/c10-30 alkyl acrylate crosspolymer',
        )
        .replaceAll('recutta', 'recutita')
        .replaceAll('recuta', 'recutita')
        .replaceAll('vitexx', 'vitex')
        .replaceAll('offcirarum', 'officinarum')
        .replaceAll('phelinus', 'phellinus')
        .replaceAll('frut extract', 'fruit extract')
        .replaceAll('root extret', 'root extract')
        .replaceAll('methylpropanedio', 'methylpropanediol')
        .replaceAll('flower e extract', 'flower extract')
        .replaceAll('flower extr', 'flower extract')
        .replaceAll('flower ext', 'flower extract')
        .replaceAll('hydrol yaluronic acid', 'hydrolyzed hyaluronic acid')
        .replaceAll('hydrol hyaluronic acid', 'hydrolyzed hyaluronic acid')
        .replaceAll(RegExp(r'\bodium hyaluronate'), 'sodium hyaluronate')
        .replaceAll(RegExp(r'\bssodium'), 'sodium')
        .replaceAll(
          'glyceryl acrylate/ac cid copolymer',
          'glyceryl acrylate/acrylic acid copolymer',
        )
        .replaceAll(
          'glyceryl acrylate/ac cid',
          'glyceryl acrylate/acrylic acid',
        )
        .replaceAll(
            'dium hyaluronate',
            'sodium hyaluronate')
        .replaceAll(
            'lendula officinalis',
            'calendula officinalis')
        .replaceAll(
            'malachit tract',
            'malachite extract')
        .replaceAll(
            'polyacryloyidime ste',
            'ammonium polyacryloyldimethyl taurate')
            .replaceAll(
            'polyacrviwdieeeth',
            'polyacryloyldimethyl')
        .replaceAll(
            'polyacrviwdieth',
            'polyacryloyldimethyl')
        .replaceAll(
            'taurata',
            'taurate')
        .replaceAll(
            'ghco',
            'glycol')
        .replaceAll(
            'bsodium hyaluronate',
            'sodium hyaluronate')
        .replaceAll(
            'bdium hyaluronate',
            'sodium hyaluronate')
        .replaceAll(
            'acrylie cid',
            'acrylic acid')
        .replaceAll(
            'filitrate',
            'filtrate')
        .replaceAll(
            'ktract',
            'extract')
        .replaceAll(
            'malachit',
            'malachite')
        .replaceAll(
            'hydroxyethoxyphenyl, butanone',
            'hydroxyethoxyphenyl butanone')
        .replaceAll('tror mine', 'tromethamine')
        .replaceAll('trormine', 'tromethamine')
        .replaceAll('mala xtract', 'malachite extract')
        .replaceAll('ocimum sanctum ktract', 'ocimum sanctum leaf extract')
        .replaceAll('tromethomine', 'tromethamine')
        .replaceAll('hydrolyzec', 'hydrolyzed')
        .replaceAll('ocimum sanctum lea extract', 'ocimum sanctum leaf extract')
        .replaceAll(
          'glyceryl acrylate/acryli acid copolymer',
          'glyceryl acrylate/acrylic acid copolymer',
        )
        .replaceAll('malachit extract', 'malachite extract')
        .replaceAll('ethylhexy salcylate', 'ethylhexyl salicylate')
        .replaceAll('phenoxye thanol', 'phenoxyethanol')
        .replaceAll('ammontum', 'ammonium')
        .replaceAll('stearoylglutamate', 'stearoyl glutamate')
        .replaceAll('acry l amide/sodium', 'acrylamide/sodium')
        .replaceAll('saccharide lsomerate', 'saccharide isomerate')
        .replaceAll('leaf xtract', 'leaf extract')
        .replaceAll('crossspolymer', 'crosspolymer')
        .replaceAll('sononyl isononanoate', 'isononyl isononanoate')
        .replaceAll('ho mosalate', 'homosalate')
        .replaceAll('am montum', 'ammonium')
        .replaceAll('linalylacetate', 'linalyl acetate')
        .replaceAll('irections 1', '')
        .replaceAll(
          'poyacrvowemob', 'polyacryloyldimethyl')
        .replaceAll(
          'polyacrvowemob', 'polyacryloyldimethyl')
        .replaceAll(
          'taurste', 'taurate')
        .replaceAll(
          'lpotassium',
          'dipotassium')
        .replaceAll(
          'dlsodiurm',
          'disodium')
        .replaceAll(
          'linaloal',
          'linalool')
          .replaceAll(
          '12-hexane lgycerin',
          '1,2-hexanediol, glycerin')
        .replaceAll(
          '12-hexane',
          '1,2-hexanediol')
        .replaceAll(
          'lgycerin',
          'glycerin')
        .replaceAll(
          'butyere',
          'butylene')
        .replaceAll(
          'hellinus',
          'phellinus')
        .replaceAll(
          'crosspolyr',
          'crosspolymer')
        .replaceAll(
          'malac tract',
          'malachite extract')
        .replaceAll(
          'lendula',
          'calendula')
        .replaceAll(
          'eid copolymer',
          'acid copolymer');

    // ── 1. Remove section headers ──────────────────────────
    const headers = [
      'ingredients',
      'safety warning',
      'precautions for use',
      'precaution for use',
      'how to use',
      'directions',
      'cautions',
      'storage and handling',
    ];
    for (final h in headers) {
      text = text.replaceAll(h, '');
    }

    // ── 2. Universal character-level OCR fixes ─────────────
    // These apply to ANY label on ANY device — pure char substitutions.
    text = text
        // Accented characters → ASCII
        .replaceAll(RegExp(r'[àáâãäå]'), 'a')
        .replaceAll(RegExp(r'[èéêë]'), 'e')
        .replaceAll(RegExp(r'[ìíîï]'), 'i')
        .replaceAll(RegExp(r'[òóôõö]'), 'o')
        .replaceAll(RegExp(r'[ùúûü]'), 'u')
        .replaceAll(RegExp(r'[ç]'), 'c')
        .replaceAll(RegExp(r'[ñ]'), 'n')
        .replaceAll(RegExp(r'[ý]'), 'y')
        .replaceAll(RegExp(r'[ł]'), 'l')
        .replaceAll(RegExp(r'[ß]'), 'ss')
        // OCR digit/letter confusion — ONLY in known safe positions
        // 0→o only mid-word (not standalone numbers)
        .replaceAll(RegExp(r'(?<=[a-z])0(?=[a-z])'), 'o')
        // 1→l only mid-word
        .replaceAll(RegExp(r'(?<=[a-z])1(?=[a-z])'), 'l')
        // Punctuation noise
        .replaceAll("'", '') // stray apostrophes
        .replaceAll('`', '')
        .replaceAll(r'$', 's') // \$ → s (OCR artifact)
        // Common joined words (no space between two ingredients)
        .replaceAll('coppertripeptide', 'copper tripeptide')
        .replaceAll('alkylacrylate', 'alkyl acrylate')
        .replaceAll('methylglucose', 'methyl glucose')
        .replaceAll('disodiumedta', 'disodium edta')
        .replaceAll('sodiumcocoyl', 'sodium cocoyl')
        .replaceAll('coconutacid', 'coconut acid')
        .replaceAll('potassiumhydroxide', 'potassium hydroxide')
        .replaceAll('fermentlysate', 'ferment lysate')
        .replaceAll('acetylhexapeptide', 'acetyl hexapeptide')
        .replaceAll('meliaazadirachta', 'melia azadirachta')
        .replaceAll('melia azadirachtaleaf', 'melia azadirachta leaf')
        .replaceAll('sodiumlauroyl', 'sodium lauroyl')
        .replaceAll('trisodiumethylenediamine', 'trisodium ethylenediamine')
        .replaceAll('citricacid', 'citric acid')
        .replaceAll('salicylicacid', 'salicylic acid')
        // Android Some By Mi heavy OCR distortion
        .replaceAll('giycarn', 'glycerin')
        .replaceAll('giycerin', 'glycerin')
        .replaceAll('gycarn', 'glycerin')
        .replaceAll('propenedol', 'propanediol')
        .replaceAll('betsine', 'betaine')
        .replaceAll('pohyecrioname', 'polyacryloyldimethyltaurate')
        .replaceAll('pohyecrio', 'polyacryloyldimethyl')
        .replaceAll('capnm gyoo', 'caprylyl glycol')
        .replaceAll('capnm gycol', 'caprylyl glycol')
        .replaceAll('pohgvcory-10', 'polyglyceryl-10')
        .replaceAll('pohgvco', 'polyglyceryl')
        .replaceAll('lsuratea', 'laurate')
        .replaceAll('t-buti alcohol', 't-butyl alcohol')
        .replaceAll('l2-maxanadiot', '1,2-hexanediol')
        .replaceAll('maxanadiot', 'hexanediol')
        .replaceAll('butytene', 'butylene')
        .replaceAll('lavandule', 'lavandula')
        .replaceAll('hybrlida', 'hybrida')
        .replaceAll('hybrlida 0u', 'hybrida oil')
        .replaceAll('hydozod', 'hydrolyzed')
        .replaceAll('gycyrhizste', 'glycyrrhizate')
        .replaceAll('gycyrh', 'glycyrh')
        .replaceAll('uinaiool', 'linalool')
        .replaceAll('disodiun', 'disodium')
        .replaceAll('armmonium', 'ammonium')
        .replaceAll('gtycol', 'glycol')
        .replaceAll('hydroxyecetophengne', 'hydroxyacetophenone')
        .replaceAll('hydroxyecetoph', 'hydroxyacetoph')
        .replaceAll('fitrgte', 'filtrate')
        .replaceAll('£0ta', 'edta')
        .replaceAll('disodiun £0ta', 'disodium edta');

    // ── 3. Water variants normalization ───────────────────

      // OCR mistakes only
      text = text
          .replaceAll('weter/aquo', 'water/aqua')
          .replaceAll('waer/adua', 'water/aqua')
          .replaceAll('vater/agua', 'water/aqua')
          .replaceAll('aqua/water/eaj', 'aqua/water/eau')
          .replaceAll('aqua/water/eaų', 'aqua/water/eau');

      // Fix truncated starts
      if (text.startsWith('ater/')) {
        text = 'water/' + text.substring(5);
      }

      if (text.startsWith('waer/')) {
        text = 'water/' + text.substring(5);
      }

      if (text.startsWith('weter/')) {
        text = 'water/' + text.substring(6);
      }

      if (text.startsWith('vater/')) {
        text = 'water/' + text.substring(6);
      }

      // Fix OCR-ed Agua
      if (text.startsWith('agua,')) {
        text = 'water,' + text.substring(5);
      }

      if (text.startsWith('er/aqua')) {
        text = 'water/aqua' + text.substring(7);
      }

      if (text.startsWith('r/aqua')) {
        text = 'water/aqua' + text.substring(6);
      }

    // ── 4. Known wrong fuzzy-match overrides ──────────────
    // These are post-match errors that Levenshtein gets wrong.
    // Only keep ones that are consistently wrong across many scans.
    text = text
        .replaceAll('tea-lauroyl sarcosinate', 'isopropyl lauroyl sarcosinate')
        .replaceAll('benzalkonium cetyl phosphate', 'potassium cetyl phosphate')
        .replaceAll('isocetyl linoleoyl stearate', 'isocetyl stearate')
        .replaceAll('peg-6 caprylate/caprate', 'coco-caprylate/caprate')
        .replaceAll('poloxamer 331', 'poloxamer 338')
        .replaceAll('poloxamer 33838', 'poloxamer 338')
        .replaceAll('morus nigra root extract', 'arctium lappa root extract')
        .replaceAll('buddleja officinalis', 'calendula officinalis')
        .replaceAll('fragaria indica', 'coccinia indica')
        .replaceAll('hydrolyzed dna', 'hydrolyzed sodium hyaluronate')
        .replaceAll('hydrolyzed sodium dna', 'hydrolyzed sodium hyaluronate')
        .replaceAll(
          'dimethicone crosspolymer',
          'sodium hyaluronate crosspolymer',
        )
        .replaceAll('sodium stannate', 'sodium hyaluronate')
        .replaceAll('pvp copolymer', 'pvm/ma copolymer')
        .replaceAll('thymine', 'tromethamine')
        .replaceAll('1.2-hexanediol', '1,2-hexanediol')
        // Cleanser block-order fixes
        .replaceAll(
          'juglans regia shell powder',
          'juglans regia (walnut) shell powder',
        )
        .replaceAll('rheum palmatum root,', 'rheum palmatum root extract,')
        .replaceAll('rheum palmatum root ', 'rheum palmatum root extract ')
        .replaceAll(
          'hydrogenated coconut acid',
          'hydrogenated coconut acid',
        ) // keep
        .replaceAll(
          'coconut acid',
          'hydrogenated coconut acid',
        ) // add hydrogenated if missing
        .replaceAll('peg-10 methyl', 'peg-120 methyl')
        .replaceAll('peg-10,', 'peg-120,')
        .replaceAll(', peg-10 ', ', peg-120 ')
        // La Roche Posay Android
        .replaceAll('thylhexyl salicylate', 'ethylhexyl salicylate')
        .replaceAll(
          'sutyl methoxydibenzoylmethane',
          'butyl methoxydibenzoylmethane',
        )
        .replaceAll('sutyl', 'butyl')
        .replaceAll(
          'ethylene bis-benzotriazolyl',
          'methylene bis-benzotriazolyl',
        )
        .replaceAll('co-caprylate/caprate', 'coco-caprylate/caprate')
        .replaceAll('chlorides,', 'magnesium chloride,')
        .replaceAll('chlorides ', 'magnesium chloride ')
        .replaceAll(
          'isopropyl lauroylsarcosinate',
          'isopropyl lauroyl sarcosinate',
        )
        .replaceAll('phenoxyethan0l', 'phenoxyethanol')
        .replaceAll('hom0salate', 'homosalate')
        // Torriden Android
        .replaceAll(
          'melia azadirachta flower extra-',
          'melia azadirachta flower extract',
        )
        .replaceAll(
          'melia azadirachta flower ext',
          'melia azadirachta flower extract',
        )
        .replaceAll('flower extra-', 'flower extract')
        .replaceAll('flower extra=', 'flower extract')
        .replaceAll('ocimum sanctum le tract', 'ocimum sanctum leaf extract')
        .replaceAll('ocimum sanctum le,', 'ocimum sanctum leaf extract,')
        .replaceAll(
          'glyceryl acrylate/acry cid',
          'glyceryl acrylate/acrylic acid',
        )
        .replaceAll('acry cid', 'acrylic acid')
        .replaceAll('malach xtract', 'malachite extract')
        .replaceAll('mala xtract', 'malachite extract')
        .replaceAll('malach,', 'malachite extract,')
        .replaceAll(
          'curcuma longa root,',
          'curcuma longa (turmeric) root extract,',
        )
        .replaceAll(
          'curcuma longa root ',
          'curcuma longa (turmeric) root extract ',
        )
        .replaceAll('ddium hyaluronate', 'sodium hyaluronate')
        .replaceAll('alendula officinalis', 'calendula officinalis')
        .replaceAll('occinia indica', 'coccinia indica')
        .replaceAll('tromet mine', 'tromethamine')
        .replaceAll('tromet\n', 'tromethamine')
        // Shu Uemura Android
        .replaceAll('v|treoscilla', 'vitreoscilla')
        .replaceAll('vitreoscilla ferment•', 'vitreoscilla ferment')
        .replaceAll(
          '2-0leamid0-1,3-0ctadecanediol',
          '2-oleamido-1,3-octadecanediol',
        )
        .replaceAll('acrylamid e/so d |um', 'acrylamide/sodium')
        .replaceAll('so d |um', 'sodium')
        .replaceAll('pol0xamer', 'poloxamer')
        .replaceAll('pir0ctone', 'piroctone')
        .replaceAll(
          'oryza sativa starch/ rice starch',
          'oryza sativa (rice) starch',
        )
        .replaceAll('oryza sativa,', 'oryza sativa (rice) starch,')
        .replaceAll('starch/,', '') // fragment
        .replaceAll('parfum/,', 'parfum/fragrance,')
        // Some By Mi Android
        .replaceAll(
          'polyscryloyldin taurate',
          'ammonium polyacryloyldimethyltaurate',
        )
        .replaceAll('polyscryloyldin', 'polyacryloyldimethyl')
        .replaceAll('csprytyl glycol', 'caprylyl glycol')
        .replaceAll('csprytyl', 'caprylyl')
        .replaceAll('sodlur luronate', 'sodium hyaluronate')
        .replaceAll('luronate', 'hyaluronate')
        .replaceAll('öipotassium', 'dipotassium')
        .replaceAll('glycerín', 'glycerin')
        .replaceAll('oipropylene', 'dipropylene')
        // Anua Android
        .replaceAll('meticaria', 'matricaria')
        .replaceAll('dhelinus linteus', 'phellinus linteus')
        .replaceAll('dhelinus', 'phellinus')
        .replaceAll('extrect', 'extract')
        .replaceAll('acryjlates', 'acrylates')
        .replaceAll('centella asiatica,', 'centella asiatica extract,')
        .replaceAll('centella asiatica ', 'centella asiatica extract ')
        // Cleanser Android
        .replaceAll('lactobacillusferment', 'lactobacillus ferment')
        .replaceAll('shellpowder', 'shell powder')
        .replaceAll('hexyleneglycol', 'hexylene glycol')
        .replaceAll('meliaazadirachta', 'melia azadirachta')
        .replaceAll('s/ci0-30 alkyl', 'acrylates/c10-30 alkyl')
        .replaceAll('acrylates/ci0-30', 'acrylates/c10-30')
        // Shu Uemura Android
        .replaceAll('alcohoł denat', 'alcohol denat')
        .replaceAll('alcoho denat', 'alcohol denat')
        .replaceAll('nhacinamide', 'niacinamide')
        .replaceAll('bis-ethylhexylo0xyphenol', 'bis-ethylhexyloxyphenol')
        .replaceAll('methoxydİbenzoylmethane', 'methoxydibenzoylmethane')
        .replaceAll(
          'methoxydibenzoylmethane',
          'methoxydibenzoylmethane',
        ) // keep
        .replaceAll('acryloyldimethyltauratenp', 'acryloyldimethyltaurate/vp')
        // Shu Uemura Duo
        .replaceAll('sodum hydroxide', 'sodium hydroxide')
        .replaceAll('sodum', 'sodium')
        .replaceAll('a cry l a mide/sodium', 'acrylamide/sodium')
        .replaceAll('a cry l a mide', 'acrylamide')
        .replaceAll('parfum/f ragrance', 'parfum/fragrance')
        .replaceAll(
          'oryza sativa starch/rice starch',
          'oryza sativa (rice) starch',
        )
        .replaceAll('rice starch,', '') // remove standalone rice starch
        // Torriden Android
        .replaceAll('peg-crosspolymer', 'sodium hyaluronate crosspolymer')
        .replaceAll('calendula oficinalis', 'calendula officinalis')
        .replaceAll('ocimum sanctum lez extract', 'ocimum sanctum leaf extract')
        .replaceAll('ocimum sanctum lez', 'ocimum sanctum leaf extract')
        .replaceAll(
          'melia azadirachta flower extrac,',
          'melia azadirachta flower extract,',
        )
        .replaceAll(
          'melia azadirachta flower extrac ',
          'melia azadirachta flower extract ',
        )
        .replaceAll(
          'glyceryl acrylate/acryl acid',
          'glyceryl acrylate/acrylic acid',
        )
        .replaceAll('glyoerin', 'glycerin')
        .replaceAll('glycern', 'glycerin')
        .replaceAll('trornetharni', 'tromethamine')
        .replaceAll('trometharni', 'tromethamine')
        .replaceAll('tromethe', 'tromethamine')
        .replaceAll('tromethar', 'tromethamine')
        .replaceAll('trornethe', 'tromethamine')
        .replaceAll('ppanediol', 'propanediol')
        .replaceAll('dise edta', 'disodium edta')
        .replaceAll('dise, edta', 'disodium edta')
        .replaceAll('hydrom phenone', 'hydroxyacetophenone')
        .replaceAll('hydron hlulose', 'hydroxyethylcellulose')
        .replaceAll('flower extrac=', 'flower extract')
        .replaceAll('flower extrac-', 'flower extract')
        .replaceAll('crosspolyme,', 'crosspolymer,')
        .replaceAll('crosspolyme ', 'crosspolymer ')
        .replaceAll('hydrolyze,', 'hydrolyzed hyaluronic acid,')
        .replaceAll('hydrolyze ', 'hydrolyzed ')
        .replaceAll('trometh amine', 'tromethamine');

    // ── 5. Normalize spacing ──────────────────────────────
    // Remove concentration percentages
    text = text.replaceAll(
      RegExp(r'\(\d+%?\)'),
      '',
    );

    // Remove standalone percentages
    text = text.replaceAll(
      RegExp(r'\b\d+(\.\d+)?%\b'),
      '',
    );

    // Remove ppm values
    text = text.replaceAll(
      RegExp(r'\b\d{1,3}(,\d{3})*\s*ppm\b',
          caseSensitive: false),
      '',
    );

    // Cleanup spaces
    text = text.replaceAll(
      RegExp(r'\s+'),
      ' ',
    ).trim();

    return text;
  }

  static List<String> _mergeKnownSplits(List<String> ingredients) {
    final result = List<String>.from(ingredients);

    // Known pairs: [first_word, second_word] → merged name
    final mergePairs = <List<String>>[
      ['potassium', 'hydroxide'],
      ['copper', 'tripeptide-1'],
      ['sodium', 'hydroxide'],
      ['hydrogenated', 'coconut acid'],
      ['hydrogenated', 'coconutacid'],
      ['cocamidopropyl', 'betaine'],
      ['butylene', 'glycol'],
      ['peg-120', 'methyl glucose'],
      ['magnesium', 'chloride'],
      ['cetearyl', 'alcohol'],
      ['isocetyl', 'stearate'],
      ['glyceryl', 'stearate se'],
      ['benzyl', 'alcohol'],
      ['benzyl', 'benzoate'],
      ['ammonium', 'acryloyldimethyltaurate/vp copolymer'],
      ['isopropyl', 'lauroyl sarcosinate'],
      ['inulin', 'lauryl carbamate'],
      ['inulin lauryl', 'carbamate'],
      ['lauryl', 'carbamate'],
      ['trisodium', 'ethylenediamine disuccinate'],
      ['trisodium ethylenediamine', 'disuccinate'],
      ['alcohol', 'denat.'],
      ['cetearyl', 'glucoside'],
      ['ascorbyl', 'glucoside'],
      ['sodium', 'stearoyl glutamate'],
      ['citrus', 'junos fruit extract'],
      ['citrus', 'junos fruit exiraci'],
      ['ammonium', 'polyacryloyldimethyltaurate'],
      ['dipotassium', 'glycyrrhizate'],
      ['dipotassium', 'glycyrrhizste'],
      ['sodium', 'hyaluronate'],
      ['peg-120', 'methyl glucose dioleate'],
      ['peg-120', 'methylglucose dioleate'],
      ['acrylates', 'copolymer'],
      ['sodium', 'cocoyl isethionate'],
      ['sodiumcocoyl', 'isethionate'],
      ['lavandula', 'hybrida oil'],
      ['polyglyceryl-10', 'laurate'],
      ['caprylyl', 'glycol'],
      ['snail', 'secretion filtrate'],
      ['hydrolyzed', 'corn starch'],
      ['sodium hyaluronate', 'crosspolymer'],
      ['hydrolyzed sodium', 'hyaluronate'],
      ['hydrolyzed', 'hyaluronic acid'],
      ['hydroxyethoxyphenyl', 'butanone'],
      ['vitreoscilla', 'ferment'],
      ['oryza sativa starch/ rice', 'starch'],
      ['saccharum officinarum', '(sugarcane) extract'],
      ['chamomilla recutita', '(matricaria) flower extract'],
      ['arctium lappa', 'root extract'],
      ['centella', 'asiatica extract'],
      ['acrylates/c10-30 alkyl', 'acrylate crosspolymer'],
      ['glutamic', 'acid'],
      ['sodium lauroyl', 'glutamate'],
      ['glyceryl acrylate/acryli', 'acid copolymer'],
      ['ocimum sanctum lea', 'extract'],
      ['hydrolyzec', 'hyaluronic acid'],
      ['portulaca oleracea', 'extract'],
      ['malachite', 'extract'],
      ['chamomilla recutita', 'flower extract'],
      ['calendula officinalis', 'flower extract'],
      ['centella asiatica', 'extract'],
      ['phellinus linteus', 'extract'],
    ];

    // Fix lysine lauroyl glutamate → split back
    for (int i = 0; i < result.length; i++) {
      if (result[i] == 'lysine lauroyl glutamate') {
        result[i] = 'lysine';
        result.insert(i + 1, 'sodium lauroyl glutamate');
      }
      if (result[i] == 'glutamatelysine') {
        result[i] = 'sodium lauroyl glutamate';
        result.insert(i + 1, 'lysine');
      }
    }

    // Fix "1" + "2-hexanediol" split (OCR reads comma as nothing)
    final oneIdx = result.indexOf('1');
    final hexIdx = result.indexWhere((e) => e.startsWith('2-hexanediol'));
    if (oneIdx != -1 && hexIdx != -1) {
      result[oneIdx] = '1,2-hexanediol';
      result.removeAt(hexIdx);
    }

    // Also fix "1" + "2-pentanediol"
    final pentIdx = result.indexWhere((e) => e.startsWith('2-pentanediol'));
    if (oneIdx != -1 && pentIdx != -1) {
      result[oneIdx] = '1,2-pentanediol';
      result.removeAt(pentIdx);
    }

    // Fix wrong fuzzy matches and OCR errors
    for (int i = 0; i < result.length; i++) {
      if (result[i] == 'cocamidopropyl dimethylamine') {
        result[i] = 'cocamidopropyl betaine';
      }
      if (result[i] == 'stearates') {
        result[i] = 'stearate';
      }
      if (result[i] == 'melia azadirachta leaf') {
        result[i] = 'melia azadirachta leaf extract';
      }
      // Fix OCR potassim → potassium (then merge with hydroxide via pairs)
      if (result[i] == 'potassim') {
        result[i] = 'potassium';
      }
      // Fix sodium stearoyl glutamate OCR issue
      if (result[i] == 'sodium glutamate') {
        result[i] = 'sodium stearoyl glutamate';
      }
      // Fix citrus junos
      if (result[i] == 'junos fruit extract') {
        result[i] = 'citrus junos fruit extract';
      }
      if (result[i] == 'citrus iyo fruit extract') {
        result[i] = 'citrus junos fruit extract';
      }
      // Fix OCR merging linalool+carvone
      if (result[i] == 'lnaloolcarvone' ||
          result[i] == 'línaloolcarvone' ||
          result[i] == 'linaloolcarvone') {
        result[i] = 'linalool';
        result.insert(i + 1, 'carvone');
      }
      // Fix potassiom → potassium
      if (result[i] == 'potassiom' || result[i] == 'potassiúm') {
        result[i] = 'potassium';
      }
      // Fix hydroxde → hydroxide
      if (result[i] == 'hydroxde') {
        result[i] = 'hydroxide';
      }
      // Fix t0copherol → tocopherol
      if (result[i] == 't0copherol') {
        result[i] = 'tocopherol';
      }
      // Fix ceteafyl/cejeafyl → cetearyl
      if (result[i] == 'ceteafyl' || result[i] == 'cejeafyl') {
        result[i] = 'cetearyl';
      }
      // Fix wrong fuzzy matches
      if (result[i] == 'homolinalyl acetate') {
        result[i] = 'linalyl acetate';
      }
      if (result[i] == 'behenyl benzoate') {
        result[i] = 'benzyl benzoate';
      }
      if ((result[i] == 'hyaluronate' ||
              result[i] == 'odium hyaluronate' ||
              result[i] == 'sodiur hyaluronate' ||
              result[i] == 'sodiur') &&
          result[i] != 'sodium hyaluronate') {
        result[i] = 'sodium hyaluronate';
      }
      // Fix citrus junos fruit oil → extract
      if (result[i] == 'citrus junos fruit oil' ||
          result[i] == 'citrus junos oil') {
        result[i] = 'citrus junos fruit extract';
      }
      // Fix benzyl glutamate → remove (OCR split error)
      if (result[i] == 'benzyl glutamate') {
        result[i] = 'benzyl alcohol'; // likely benzyl alcohol split
      }
      // Fix standalone sodium → try to keep for merging
      // Fix ceiearyl → cetearyl
      if (result[i] == 'ceiearyl') {
        result[i] = 'cetearyl';
      }
      // Fix t0copherl → tocopherol
      if (result[i] == 't0copherl') {
        result[i] = 'tocopherol';
      }
      if (result[i] == 'hydrox(d' || result[i] == 'hydrox(dē') {
        result[i] = 'hydroxide';
      }
      if (result[i] == 'citrus') {
        // standalone citrus - will be merged with junos by pairs
      }
      // Any wrong hydrogenated X → hydrogenated coconut acid
      // OCR reads COCONUTACID, fuzzy matches to wrong oil
      if (result[i].startsWith('hydrogenated ') &&
          result[i] != 'hydrogenated coconut acid' &&
          result[i] != 'hydrogenated coconut oil' &&
          result[i] != 'hydrogenated castor oil' &&
          result[i] != 'hydrogenated palm oil' &&
          result[i] != 'hydrogenated jojoba oil' &&
          result[i] != 'hydrogenated lecithin' &&
          result[i] != 'hydrogenated polyisobutene' &&
          result[i] != 'hydrogenated starch hydrolysate') {
        // Check if coconut acid is nearby in the list
        final hasCoconut =
            result.contains('coconut acid') || result.contains('coconutacid');
        if (hasCoconut) {
          result[i] = 'hydrogenated coconut acid';
        }
      }
    }

    for (final pair in mergePairs) {
      final first = pair[0];
      final second = pair[1];
      final firstIdx = result.indexOf(first);
      final secondIdx = result.indexOf(second);

      if (firstIdx != -1 && secondIdx != -1) {
        // Replace first with merged, remove second
        result[firstIdx] = '$first $second';
        final removeIdx = secondIdx > firstIdx ? secondIdx : secondIdx;
        result.removeAt(removeIdx);
      }
    }

    // Handle hydrogenated wrong match:
    // If 'hydrogenated avocado oil' AND 'coconut acid' both exist,
    // replace the wrong match with the correct one
    // Fix wrong hydrogenated matches BEFORE removing coconut acid
    // OCR reads COCONUTACID → fuzzy matches to wrong hydrogenated oil
    const wrongHydrogenated = [
      'hydrogenated avocado oil',
      'hydrogenated soybean oil',
      'hydrogenated palm kernel oil',
      'hydrogenated palm oil',
      'hydrogenated olive oil',
      'hydrogenated sunflower oil',
      'hydrogenated rapeseed oil',
      'hydrogenated lard',
    ];
    for (final wrong in wrongHydrogenated) {
      if (result.contains(wrong)) {
        final idx = result.indexOf(wrong);
        result[idx] = 'hydrogenated coconut acid';
        result.remove('coconut acid');
        result.remove('coconutacid');
        break;
      }
    }

    // Also fix standalone "hydrogenated" + "coconut acid" not yet merged
    final hydroIdx = result.indexOf('hydrogenated');
    final coconutIdx = result.indexOf('coconut acid');
    if (hydroIdx != -1 && coconutIdx != -1) {
      result[hydroIdx] = 'hydrogenated coconut acid';
      result.removeAt(coconutIdx > hydroIdx ? coconutIdx : coconutIdx);
    }

    // Remove standalone garbage fragments
    if (result.contains('acrylates/c10-30 alkyl acrylate crosspolymer')) {
      result.remove('acrylate crosspolymer');
      result.remove('crosspolymer');
    }
    result.removeWhere((e) {
      final t = e.trim();
      return t == 'extract' ||
          t == 'hydroxide' ||
          t == 'tripeptide-1' ||
          t == 'copper' ||
          t == 'potassium' ||
          t == 'acrylate' ||
          t == 'glucose' ||
          t == 'oleate' ||
          t == 'coconut acid' ||
          t == 'hydrogenated' ||
          t == 'cetearyl' ||
          t == 'benzyl' ||
          t == 'ammonium' ||
          t == 'magnesium' ||
          t == 'chloride' ||
          t == 'alcohol' ||
          t == 'inulin' ||
          t == 'trisodium' ||
          t == 'isopropyl' ||
          t == 'suca' || // OCR misread of silica
          t.startsWith('bo0st') ||
          t.startsWith('avancee') ||
          t == 'iude beige' ||
          t == 'iude' ||
          t == 'nude beige' ||
          t == 'denat.' ||
          t.contains('may contan') ||
          t.contains('peut contenr') ||
          t.contains('h4may') ||
          t.contains('exiraci') ||
          t == 'aluminas' ||
          t == 'cejeafyl' ||
          t == 'ceteafyl' ||
          t == 'ceiearyl' ||
          t == 'glycrin' ||
          t == 'hydrox(d' ||
          t == 'citrus' || // standalone, should merge
          t == 'burota' || // OCR fragment of dimethyltaurate
          t == 'extract extract' || // duplicate from matcher
          t == 'g erfkqua' || // GREDIENTS fragment
          t == 'aurate' || // OCR fragment from line break
          t == '10eyaoe' || // Korean OCR garbage
          t == 'gheerin' || // already repaired to glycerin (if seen alone)
          t == 'nater' || // OCR fragment
          t == 'jronate' || // OCR fragment of hyaluronate
          t == 'leurate' || // OCR misread of laurate (standalone)
          t == 'pantheno' || // OCR fragment — already repaired
          t == 'ng' || // OCR fragment from INGREDIENTS
          t == 'sd' || // OCR fragment from Sodium
          t == 'after cleansing' ||
          t == 'daily moisture mask' ||
          t.contains('multi low-molecular') ||
          t.contains('beon-gil') ||
          t.contains('republic of korea') ||
          t.startsWith('(') ||
          RegExp(r'^\d{5,}').hasMatch(t) ||
          t.endsWith(' -') ||
          t == '-' ||
          t == 'denat.' ||
          t == 'denat..' ||
          t.startsWith('denat');
    });

    return result;
  }

  static List<String> _mergeSplitLines(List<String> ingredients) {
    final result = <String>[];

    int i = 0;

    while (i < ingredients.length) {
      String current = ingredients[i].trim();

      if (i < ingredients.length - 1) {
        final next = ingredients[i + 1].trim();

        final combined = '$current $next'
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();

        final lower = combined.toLowerCase();

        final currentIsCanonical = _exactDb.containsKey(current.toLowerCase());
        final nextIsCanonical = _exactDb.containsKey(next.toLowerCase());

        if ((!currentIsCanonical || !nextIsCanonical) &&
            (lower.contains('houttuynia cordata') ||
                lower.contains('ammonium polyacryloyldimethyl taurate') ||
                lower.contains('polyacryloyldimethyl taurate') ||
                lower.contains('saccharum officinarum (sugarcane) extract') ||
                lower.contains(
                  'chamomilla recutita (matricaria) flower extract',
                ) ||
                lower.contains('arctium lappa root extract') ||
                lower.contains('centella asiatica extract') ||
                lower.contains(
                  'acrylates/c10-30 alkyl acrylate crosspolymer',
                ) ||
                lower.contains('glutamic acid') ||
                lower.contains('sodium hyaluronate crosspolymer') ||
                lower.contains('sodium hyaluronate crosspoly') ||
                lower.contains('hydrol yaluronic acid') ||
                lower.contains('hydrolyzed sodium hyaluronate') ||
                lower.contains('hydrolyzed hyaluronic acid') ||
                lower.contains('glyceryl acrylate/acrylic acid copolymer') ||
                lower.contains('glyceryl acrylate/acryli acid copolymer') ||
                lower.contains('portulaca oleracea extract') ||
                lower.contains('malachite extract') ||
                lower.contains('tromethamine') ||
                lower.contains('1,2-hexanediol') ||
                lower.contains('cocamidopropyl betaine'))) {
          result.add(_cleanText(combined));
          i += 2;
          continue;
        }
      }

      result.add(current);
      i++;
    }

    return result;
  }

   static bool _isDangerousPlantMismatch(
      String input,
      String candidate,
    ) {
      final a = input.toLowerCase();
      final b = candidate.toLowerCase();

      const protectedPlants = [
        'centella',
        'houttuynia',
        'chamomilla',
        'phellinus',

        // Anua
        'portulaca',
        'vitis',
        'pyrus',
        'arctium',
        'saccharum',

        // Torriden
        'coccinia',
        'melia',
        'calendula',
        'ocimum',
        'curcuma',

        // Common cosmetics
        'lavandula',
        'melaleuca',
        'punica',
        'oryza',
        'vitex',

        'corallina',
        'solanum',
        'citrus',
        'juglans',
        'phaseolus',
        'vigna',
        'olea',
        'rosmarinus',
        'juniperus',
        'anthemis',
      ];

      for (final plant in protectedPlants) {
        if (
            a.contains(plant) &&
            !b.contains(plant)
        ) {
          return true;
        }
      }

      return false;
    }
}

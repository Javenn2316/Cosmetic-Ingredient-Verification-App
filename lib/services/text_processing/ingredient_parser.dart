class IngredientParser {
  static List<String> parseIngredients(String text) {
    if (text.isEmpty) return [];

    String cleaned = text;

    // Remove product codes or barcode fragments that appear before the
    // ingredient header on some labels.
    cleaned = cleaned.replaceFirst(
      RegExp(r'^\s*\d{4,}(?:\s+\d+)?\s*[-:]\s*'),
      '',
    );

    /* // Remove product name / barcode prefix before INGREDIENTS:
    // Also handle "Ingredients :" with colon+space and damaged OCR headers.
    final headerMatch = RegExp(
      r'(?:\b|^)(ingredients|ngredients|gredients|redients)\s*:?',
      caseSensitive: false,
    ).firstMatch(cleaned);
    if (headerMatch != null) {
      cleaned = cleaned.substring(headerMatch.end).trim();
    } */

    // =========================================================
    // STEP 1 — Remove section headers
    // =========================================================
    const headers = [
      'INGREDIENTS',
      'Ingredients',
      'ingredients',
      'SAFETY WARNING',
      'Safety Warning',
      'PRECAUTIONS FOR USE',
      'Precautions For Use',
      'HOW TO USE',
      'How To Use',
      'CAUTIONS',
      'Cautions',
      'STORAGE AND HANDLING',
      'Storage And Handling',
      'DIRECTIONS',
      'Directions',
    ];
    for (final h in headers) {
      cleaned = cleaned.replaceAll(h, '');
    }

    // Handle bracket-style headers: [INGREDIENTS], [DIRECTIONS] etc
    cleaned = cleaned.replaceAllMapped(
      RegExp(
        r'\[(INGREDIENTS|DIRECTIONS|CAUTIONS|INGREDIENTS\s*:)\]',
        caseSensitive: false,
      ),
      (m) => m.group(1)!,
    );

    // Remove trailing colour section and product codes
    // e.g. "+/-MAY CONTAIN...", "CODE FL:", "[+/-"
    // Remove colour/may contain section and everything after
    final mayContainPhrases = [
      'MAY CONTAIN',
      'PEUT CONTENIR',
      '(+/-',
      '[+/-',
      'CODE FL',
      'CODE FI',
      'CODE FLL',
    ];
    for (final phrase in mayContainPhrases) {
      final idx2 = cleaned.toUpperCase().indexOf(phrase.toUpperCase());
      if (idx2 != -1) cleaned = cleaned.substring(0, idx2);
    }
    // Remove trailing OCR garbage - MAY CONTAIN variants
    final stopPhrases = [
      'MAY CONTAIN', 'PEUT CONTENIR', 'PEUT CONT',
      '(+/-', '[+/-', '(H4MAY', '(+/MAY',
      // CODE FIL/FL/FLL removed - appears mid-list on some products (e.g. Shu Uemura)
      'CI 77', 'CI77', 'C177', 'CT7891',
      // Cut off at Directions/Cautions sections
      'Directions 1.', 'DIRECTIONS 1.',
      'Cautions 1.', 'CAUTIONS 1.',
      'Directions:', 'DIRECTIONS:',
      'How to use:', 'HOW TO USE:',
      'Distributed by', 'DISTRIBUTED BY',
      '(CODE FIL', '(CODE FL',
      // Multi-language packaging — stop at language tags
      '[DE]', '[ES]', '[IT]', '[FR]', '[PL]', '[CZ]', '[RO]', '[LT]', '[DK]',
      // German instruction words that indicate non-ingredient text
      'Eine zu 100',
      'Ene zu 100',
      'Sne zu 100',
      'Tuchmaske',
      'Schneckenschleim',
      'Hautbarriere', 'Gesichtswasser', 'Gesichtswäsche',
      'Augenbereich', 'Sonnenlicht',
      'pflanzliche', 'biologisch', 'abbaubare', 'leistungsstarke',
      // Other language instruction words seen after English ingredient lists
      'Mascarilla', 'caracol', 'lumaca', 'maseczka', 'plantebaseret',
      // Stop at product manufacturer info
      'EU RP:', 'UK RP:', 'Liwela', 'MANUFACTURED FOR', 'MADE IN KOREA',
      'MANUFACTURED BY', 'GmbH',
      // Stop at directions/cautions for new products
      'Directions :', 'DIRECTIONS :', '[DIRECTIONS]', '[CAUTIONS]',
      'Directions 1', 'DIRECTIONS 1',
      'Caution :', 'CAUTION :', 'CAUTION For',
      'Key Ingredient', 'KEY INGREDIENT',
      // Shu Uemura / French products
      'CODE F.I.L.', 'CODE FIL',
      // Stop at SKU/barcode lines
      'SKU:', 'Imported By:', 'MFG :',
    ];
    for (final stop in stopPhrases) {
      final si = cleaned.toUpperCase().indexOf(stop.toUpperCase());
      if (si != -1) {
        cleaned = cleaned.substring(0, si);
        break;
      }
    }

    // Remove leading dash from ingredients like "-NIACINAMIDE"
    cleaned = cleaned.replaceAll(RegExp(r',\s*-(?=[A-Z])'), ', ');
    cleaned = cleaned.replaceAll(RegExp(r'^-(?=[A-Z])'), '');

    // =========================================================
    // STEP 1b — Remove inline product name fragments
    // OCR sometimes inserts product branding mid-ingredients
    // =========================================================
    const productFragments = [
      'nude beige',
      'Nude Beige',
      'NUDE BEIGE',
      'nude beige V',
      'rnude beige',
      'iude beige',
      'GOup Qe',
      'BmtGOup de',
      'coup de',
    ];
    for (final frag in productFragments) {
      cleaned = cleaned.replaceAll(frag, ' ');
    }
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();

    // Join OCR hyphenation inside ingredient names before comma splitting.
    cleaned = cleaned.replaceAllMapped(
      RegExp(r'(\w)-\s+(\w)'),
      (m) => '${m.group(1)}${m.group(2)}',
    );
    cleaned = cleaned
        .replaceAll(
          RegExp(r'\b1NUMCOMMA2-Hexane\s*diol\b', caseSensitive: false),
          '1NUMCOMMA2-Hexanediol',
        )
        .replaceAll(
          RegExp(r'\bTrome\s*thamine\b', caseSensitive: false),
          'Tromethamine',
        )
        .replaceAll(
          RegExp(r'\bTromet\s*hamine\b', caseSensitive: false),
          'Tromethamine',
        );

    // =========================================================
    // STEP 2 — Normalize separators
    // =========================================================
    cleaned = cleaned.replaceAll('\n', ' ');

    // Normalize unicode lookalike characters to ASCII
    // These appear in OCR of accented/stylized labels
    const unicodeMap = {
      'Ų': 'U',
      'Ū': 'U',
      'Ú': 'U',
      'Ù': 'U',
      'Û': 'U',
      'É': 'E',
      'È': 'E',
      'Ê': 'E',
      'Ë': 'E',
      'Á': 'A',
      'À': 'A',
      'Â': 'A',
      'Ä': 'A',
      'Í': 'I',
      'Ì': 'I',
      'Î': 'I',
      'Ï': 'I',
      'Ó': 'O',
      'Ò': 'O',
      'Ô': 'O',
      'Ö': 'O',
      'Ý': 'Y',
      'Ñ': 'N',
      'Ç': 'C',
      'ą': 'a',
      'ę': 'e',
      'ó': 'o',
      'ś': 's',
      'ż': 'z',
      'ź': 'z',
      'Ą': 'A',
      'Ę': 'E',
      'Ś': 'S',
      'Ż': 'Z',
      'Ź': 'Z',
      'Č': 'C',
      'Š': 'S',
      'Ž': 'Z',
      'Ď': 'D',
      'Ě': 'E',
      'Ň': 'N',
      'Ř': 'R',
      'Ť': 'T',
      'Ğ': 'G',
      'İ': 'I',
      'Ş': 'S',
    };
    for (final entry in unicodeMap.entries) {
      cleaned = cleaned.replaceAll(entry.key, entry.value);
    }

    // Fix "1.2-hexanediol" → "1,2-hexanediol"
    // OCR reads comma as period inside numbers
    cleaned = cleaned.replaceAllMapped(
      RegExp(r'(\d)\.(\d)'),
      (m) => '${m.group(1)},${m.group(2)}',
    );

    // CRITICAL: Protect numeric comma patterns BEFORE split
    // "1,2-hexanediol" → "1NUMCOMMA2-hexanediol"
    // so comma split doesn't break it
    cleaned = cleaned.replaceAllMapped(
      RegExp(r'(\d),(\d)'),
      (m) => '${m.group(1)}NUMCOMMA${m.group(2)}',
    );

    // Protect AQUA/WATER/EAU before any splitting
    // (spaces around slash handled here too)
    cleaned = cleaned.replaceAll(
      RegExp(r'AQUA\s*/\s*WATER\s*/\s*EAU', caseSensitive: false),
      'AQUASLASHWATERSLASHEAU',
    );

    // Protect known ingredient abbreviations with periods
    cleaned = cleaned.replaceAll('DENAT.,', 'DENAT,');
    cleaned = cleaned.replaceAll('DENAT. ', 'DENAT ');
    cleaned = cleaned.replaceAll('DENAT.', 'DENAT');

    // Bullet point • is used as separator in some products
    cleaned = cleaned.replaceAll('•', ',');
    cleaned = cleaned.replaceAll('●', ',');
    cleaned = cleaned.replaceAll('·', ',');

    // Period + space = ingredient separator (OCR reads , as .)
    cleaned = cleaned.replaceAll(RegExp(r'\.\s+'), ', ');
    cleaned = cleaned.replaceAll(RegExp(r'\.$'), ',');
    cleaned = cleaned.replaceAll(';', ',');
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();

    // =========================================================
    // STEP 3 — Split on comma
    // =========================================================
    final rawParts = cleaned.split(',');

    final mergedParts = _mergeBrokenIngredients(rawParts);

    final List<String> results = [];

    for (String part in mergedParts) {
      String ingredient = part.trim();

      // Restore protected numeric comma
      ingredient = ingredient.replaceAll('NUMCOMMA ', ',');
      ingredient = ingredient.replaceAll('NUMCOMMA', ',');

      // Restore protected slash ingredients
      ingredient = ingredient.replaceAll(
        'AQUASLASHWATERSLASHEAU',
        'AQUA/WATER/EAU',
      );

      // Remove standalone bracket content like (WALNUT)
      if (RegExp(r'^\(.*\)$').hasMatch(ingredient)) continue;

      // Clean special chars — keep comma for 1,2-hexanediol
      ingredient = ingredient.replaceAll(
        RegExp(r'[^a-zA-Z0-9\-\(\)\/\.,% ]'),
        '',
      );

      ingredient = ingredient.replaceAll(RegExp(r'\s+'), ' ').trim();

      ingredient = ingredient.replaceAll(RegExp(r'^[\-\.,:]+'), '');

      ingredient = ingredient.replaceAll(RegExp(r'[\-\.,:]+$'), '');

      // Convert to uppercase for MongoDB matching
      final upper = ingredient.toUpperCase().trim();

      if (_isValidIngredient(upper)) {
        results.add(upper);
      }
    }

    // Remove OCR header garbage
  results.removeWhere((i) {
    final t = i.toLowerCase().trim();

    return t == 'ingredients' ||
        t == 'ngredients' ||
        t == 'gredients' ||
        t == 'redients' ||
        t == 'edients' ||
        t == 'dients' ||
        t == 'ients';
  });

    // Remove duplicates while preserving order
    final seen = <String>{};
    return results.where((e) => seen.add(e)).toList();
  }

  static bool _isValidIngredient(String text) {
    if (text.isEmpty) return false;

    const blockedPhrases = [
      'SAFETY WARNING', 'PRECAUTIONS', 'HOW TO USE',
      'AVOID CONTACT', 'AVOID DIRECT', 'STORAGE',
      'KEEP OUT OF REACH', 'CONSULT A DOCTOR',
      'RINSE THOROUGHLY', 'SIDE EFFECTS', 'ERYTHEMA',
      'IF CONTACT OCCURS', 'MANUFACTURED BY',
      'DISTRIBUTED BY', 'NET WEIGHT', 'BEST BEFORE',
      'BATCH NO', 'LOT NO', 'ABNORMAL SYMPTOMS',
      'ITCHING', 'REDNESS',
      // Colour/may contain section
      'MAY CONTAIN', 'PEUT CONTENIR', 'CODE FL',
      'CODE FI', 'TITANIUM DIOXIDE', 'IRON OXIDES',
      // Product names / barcodes
      'DE TEINT', 'COUP DE', 'AVANCEE', 'NUDE BEIGE',
      'APPLY', 'AMOUNT TO', 'APPRONRIATA',
      // OCR garbage
      'ONT TWITH', 'NTAC', 'TWITH',
      // Product name fragments
      'IUDE BEIGE', 'NUDE BEIGE', 'COUP DE',
      'DE TEINT', 'BOOST', 'AVANCEE',
      // Barcode/code fragments
      'CODE FIL', 'CODE FL',
      // Instruction fragments from new products
      'FOR EXTERNAL USE', 'EXTERNAL USE ONLY',
      'AFTER CLEANSING', 'AFTER WASHING',
      'REMOVE THE MASK', 'PAT THE REMAINING',
      'PLACE THE SHEET', 'LAY THE SHEET',
      'KEY INGREDIENT', 'FORMULATED WITH',
      'MADE IN KOREA', 'MADE IN JAPAN',
      'DISTRIBUTED BY', 'MOMENTS COMPANY',
      // SKU / import info
      'SKU:', 'IMPORTED BY', 'MFG :',
      // Code fragments
      'CODE F.I.L',
      'CONSULT WITH A DOCTOR',
      'DIRECT SUNLIGHT',
      'KEEP OUT OF REACH',
      'STORAGE AND HANDLING',
      'NEGATIVE SKIN REACTIONS',
      'FOR STORAGE',
      'PRECAUTIONS FOR STORAGE',
      'WHILE USING',
      'PLEASE CONSULT',
      'CAUTIONS',
      'CAUTION',
      'USE ON AREAS WITH WOUNDS',
      'REACH OF CHILDREN',
    ];

    for (final phrase in blockedPhrases) {
      if (text.contains(phrase)) return false;
    }

    if (text.length < 3) return false;

    // Reject unusually long instruction sentences
    final wordCount = text.split(RegExp(r'\s+')).length;
    if (wordCount > 30) return false;
    if (RegExp(r'^[\d\-\s]+$').hasMatch(text)) return false;
    // Block product codes like "810324" or "11 -"
    if (RegExp(r'^\d{5,}').hasMatch(text)) return false;
    if (RegExp(r'^\d+\s*-$').hasMatch(text)) return false;

    final words = text.split(' ');
    if (words.length == 1) {
      const knownShort = {
        'UREA', 'EDTA', 'ZINC', 'MICA', 'TALC', 'ALOE',
        'SILK', 'IRON', 'GOLD', 'CLAY', 'HEMP', 'OATS',
        'BHA', 'BHT', 'AHA', 'PHA',
        // Common short INCI names
        'AQUA', 'EAU', 'GLYCINE', 'SERINE', 'LYSINE',
        'ALANINE', 'TAURINE', 'INULIN', 'RETINOL',
        'ADENOSINE', 'ALLANTOIN', 'ARGININE', 'LECITHIN',
        'ALUMINA', 'MANNOSE', 'SILICA', 'BIOTIN',
      };
      if (text.length < 4 && !knownShort.contains(text)) return false;
    }

    if (RegExp(r'^[-\/\.]').hasMatch(text)) return false;
    if (RegExp(r'^[^A-Z0-9]+$').hasMatch(text)) return false;
    if (RegExp(r'^\d+[\)\.\:]').hasMatch(text)) return false;

    final lower = text.toLowerCase();

    if (
        lower.contains('doctor') ||
        lower.contains('sunlight') ||
        lower.contains('children') ||
        lower.contains('storage') ||
        lower.contains('handling') ||
        lower.contains('wounds') ||
        lower.contains('reactions')
    ) {
        return false;
    }

    return true;
  }

  static List<String> _mergeBrokenIngredients(List<String> parts) {
    final result = <String>[];
    int i = 0;
    const targets = {
      'SODIUM HYALURONATE CROSSPOLYMER',
      'HYDROLYZED SODIUM HYALURONATE',
      'HYDROLYZED HYALURONIC ACID',
      'PORTULACA OLERACEA EXTRACT',
      'MALACHITE EXTRACT',
      'CHAMOMILLA RECUTITA FLOWER EXTRACT',
      'CHAMOMILLA RECUTITA (MATRICARIA) FLOWER EXTRACT',
      'CHAMOMILLA RECUTA (MATRICARIA) FLOWER EXTRACT',
      'CALENDULA OFFICINALIS FLOWER EXTRACT',
      'CENTELLA ASIATICA EXTRACT',
      'PHELLINUS LINTEUS EXTRACT',
      'SACCHARUM OFFICINARUM (SUGARCANE) EXTRACT',
      'ARCTIUM LAPPA ROOT EXTRACT',
      'ACRYLATES/C10-30 ALKYL ACRYLATE CROSSPOLYMER',
      'AMMONIUM POLYACRYLOYLDIMETHYL TAURATE',
      'HOUTTUYNIA CORDATA EXTRACT',
      'PHASEOLUS RADIATUS SEED EXTRACT',
      'PHASEOLUS RADIATUS SPROUT EXTRACT',
      'VIGNA RADIATA SEED EXTRACT',

      'COCOS NUCIFERA (COCONUT) SHELL POWDER',

      'ROSMARINUS OFFICINALIS (ROSEMARY) LEAF OIL',

      'CHAMOMILLA RECUTITA (MATRICARIA) FLOWER OIL',

      'SALVIA SCLAREA (CLARY) OIL',

      'ANTHEMIS NOBILIS FLOWER OIL',

      'OLEA EUROPAEA (OLIVE) FRUIT OIL',
    };
   while (i < parts.length) {
      final cur = parts[i].trim();
      if (i < parts.length - 1) {
        final next = parts[i + 1].trim();

        // Prevent wrong merge:
        // Chamomilla ... + Calendula ...
        if (
          cur.toUpperCase().contains('RECUTITA') &&
          next.toUpperCase().contains('CALENDULA')
        ) {
          result.add(cur);
          i++;
          continue;
        }

        final combined = ('$cur $next')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim()
            .toUpperCase();
   

        if (targets.contains(combined)) {
            if (i < parts.length - 2) {
              final next2 = parts[i + 2].trim();

              final combined3 =
                  ('$cur $next $next2')
                      .replaceAll(RegExp(r'\s+'), ' ')
                      .trim()
                      .toUpperCase();

              if (targets.contains(combined3)) {
                result.add(combined3);
                i += 3;
                continue;
              }
            }
          result.add(combined);
          i += 2;
          continue;
        }
        // ==========================================
        // Special repair:
        // SODIUM HYALURONATE CROSSPOLYMER
        // + IUM HYALURONATE
        // ==========================================
        /* if (
            cur.toUpperCase().endsWith('CROSSPOLYMER') &&
            next.toUpperCase() == 'IUM HYALURONATE'
        ) {
          result.add(cur);
          result.add('SODIUM HYALURONATE');
          i += 2;
          continue;
        } */

        // Generic merge rule
        const continuationWords = {
            'EXTRACT',
            'FLOWER',
            'ROOT',
            'LEAF',
            'FRUIT',
            'SEED',
            'SPROUT',

            'OIL',
            'POWDER',
            'FILTRATE',
            'LYSATE',
            'FERMENT',

            'GLYCOL',
            'GLUCOSIDE',

            'ACID',
            'AMINE',
            'DIOL',

            'POLYMER',
            'COPOLYMER',
            'CROSSPOLYMER',

            'CELLULOSE',
            'HYALURONATE',
            'HYALURONIC',

            'TAURATE',
            'THAMINE',
            'PHENONE',

            'OLAMINE',
            'GLUTAMATE',
            'GLYCYRRHIZATE',
            'POLYACRYLATE',
            'STEARATE',
            'ISOSTEARATE',
            'PHOSPHATE',

            'ANEDIOL',
            'THANOL',
            'ETHANOL',
            'HYDROXIDE',
            'CHLORIDE',
            'SULFOSUCCINATE',
            'DIACETATE',

            'METHYL',
            'GLUCOSE',
            'DIOLEATE',
          };

        final nextUpper = next.toUpperCase();

        if (
            continuationWords.any(
              (w) => nextUpper.startsWith(w),
            )
        ) {
            result.add('$cur $next');
            i += 2;
            continue;
        }
      }
      result.add(cur);
      i++;
    }
    return result;
  }
}

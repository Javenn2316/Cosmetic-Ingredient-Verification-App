import 'dart:io';
import 'dart:ui' show Rect;

import 'package:cosmetic_ingredient_app/services/text_processing/ocr_repair_dictionary.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;

class ScanOcrResult {
  final String displayImagePath;
  final String recognizedText;

  const ScanOcrResult({
    required this.displayImagePath,
    required this.recognizedText,
  });
}

class ScanOcrService {
  ScanOcrService._();

  static const double _edgeTrimPercent = 0.05;
  static final Map<String, String> _recognizedTextCache = {};

  static final TextRecognizer _textRecognizer = TextRecognizer(
    script: TextRecognitionScript.latin,
  );
  

  static Future<ScanOcrResult> processCapturedImage({
    required String imagePath,
    required Rect normalizedFrame,
  }) async {

    final cropWatch = Stopwatch()..start();

    final croppedPath = await _cropCapturedImage(
      originalPath: imagePath,
      normalizedFrame: normalizedFrame,
    );

    debugPrint(
      'CROP ONLY: ${cropWatch.elapsedMilliseconds}ms',
    );

    final ocrWatch = Stopwatch()..start();

    final recognizedText =
        await _recognizeBestText(croppedPath);

    debugPrint(
      'OCR ONLY: ${ocrWatch.elapsedMilliseconds}ms',
    );

    return ScanOcrResult(
      displayImagePath: imagePath,
      recognizedText: recognizedText,
    );
  }

  static Future<ScanOcrResult> processGalleryImage({
    required String imagePath,
    required double frameScale,
  }) async {
    final croppedPath = await _cropStillImageFromCenter(
      originalPath: imagePath,
      frameScale: frameScale,
    );

    final recognizedText = await _recognizeBestText(croppedPath);

    return ScanOcrResult(
      displayImagePath: croppedPath,
      recognizedText: recognizedText,
    );
  }

  static Future<void> dispose() async {
    await _textRecognizer.close();
  }

  static Future<String> _recognizeBestText(String imagePath) async {
    final cached = _recognizedTextCache[imagePath];
    if (cached != null) {
      debugPrint('TIMING ocr: cache hit');
      return cached;
    }
    final timer = Stopwatch()..start();
    // Use enhanced OCR image if available, fallback to display image
    final ocrPath1 = _withSuffix(
      imagePath,
      '_ocr',
    ).replaceAll('_cropped_ocr', '_ocr');
    final ocrPath2 = _withSuffix(
      imagePath,
      '_gallery_ocr',
    ).replaceAll('_gallery_crop_gallery_ocr', '_gallery_ocr');
    String ocrImagePath = imagePath;
    if (await File(ocrPath1).exists()) {
      ocrImagePath = ocrPath1;
    } else if (await File(ocrPath2).exists()) {
      ocrImagePath = ocrPath2;
    }
    final inputImage = InputImage.fromFile(File(ocrImagePath));
    final recognized = await _textRecognizer.processImage(inputImage);

    debugPrint('RAW MLKIT TEXT: ${recognized.text}');
    debugPrint('BLOCK COUNT: ${recognized.blocks.length}');

    final rebuilt = _extractEnglishIngredients(recognized);

    debugPrint('REBUILT TEXT: $rebuilt');

    _recognizedTextCache[imagePath] = rebuilt;
    if (_recognizedTextCache.length > 3) {
      _recognizedTextCache.remove(_recognizedTextCache.keys.first);
    }
    debugPrint('TIMING ocr: ${timer.elapsedMilliseconds}ms');
    return rebuilt;
  }

  static Future<String> _cropCapturedImage({
    required String originalPath,
    required Rect normalizedFrame,
  }) async {
    final file = File(originalPath);
    final bytes = await file.readAsBytes();
    final decoded = img.decodeImage(bytes);

    if (decoded == null) return originalPath;

    int cropX = (decoded.width * normalizedFrame.left).round();
    int cropY = (decoded.height * normalizedFrame.top).round();
    int cropWidth = (decoded.width * normalizedFrame.width).round();
    int cropHeight = (decoded.height * normalizedFrame.height).round();

    cropWidth = cropWidth.clamp(80, decoded.width).toInt();
    cropHeight = cropHeight.clamp(80, decoded.height).toInt();
    cropX = cropX.clamp(0, decoded.width - cropWidth).toInt();
    cropY = cropY.clamp(0, decoded.height - cropHeight).toInt();

    final horizontalTrim = (cropWidth * _edgeTrimPercent).round();
    if (horizontalTrim > 0 && cropWidth - (horizontalTrim * 2) >= 80) {
      cropX += horizontalTrim;
      cropWidth -= horizontalTrim * 2;
    }

    final cropped = img.copyCrop(
      decoded,
      x: cropX,
      y: cropY,
      width: cropWidth,
      height: cropHeight,
    );

    // Enhance for OCR: increase contrast + sharpen for small/light text
    final enhanced = _enhanceForOcr(cropped);

    final croppedPath = _withSuffix(originalPath, '_cropped');
    await File(croppedPath).writeAsBytes(img.encodeJpg(enhanced, quality: 100));

    return croppedPath;
  }

  static Future<String> _cropStillImageFromCenter({
    required String originalPath,
    required double frameScale,
  }) async {
    final file = File(originalPath);
    final bytes = await file.readAsBytes();
    final decoded = img.decodeImage(bytes);

    if (decoded == null) return originalPath;

    int cropWidth = (decoded.width * frameScale).round();
    int cropHeight = (cropWidth * 0.78).round();

    cropWidth = cropWidth.clamp(80, decoded.width).toInt();
    cropHeight = cropHeight.clamp(80, decoded.height).toInt();

    int cropX = ((decoded.width - cropWidth) / 2).round();
    int cropY = ((decoded.height - cropHeight) / 2).round();

    final cropped = img.copyCrop(
      decoded,
      x: cropX,
      y: cropY,
      width: cropWidth,
      height: cropHeight,
    );

    // Save original cropped for display
    final croppedPath = _withSuffix(originalPath, '_gallery_crop');
    await File(croppedPath).writeAsBytes(img.encodeJpg(cropped, quality: 95));

    // Save enhanced version for OCR only
    final enhanced = _enhanceForOcr(cropped);
    final ocrPath = _withSuffix(originalPath, '_gallery_ocr');
    await File(ocrPath).writeAsBytes(img.encodePng(enhanced));

    return croppedPath; // display path
  }

  // =========================================================
  // IMAGE ENHANCEMENT FOR OCR
  // Improves recognition of small text and low-contrast labels
  // =========================================================
  static img.Image _enhanceForOcr(img.Image image) {
    img.Image enhanced = image;
    

    // ── Step 1: Upscale if image is small ──────────────────
    // MLKit works best with text that is at least 20px tall.
    // Android cameras often produce lower-res crops.
    final minWidth = 1200;
    if (enhanced.width < minWidth) {
      final scale = minWidth / enhanced.width;
      enhanced = img.copyResize(
        enhanced,
        width: minWidth,
        height: (enhanced.height * scale).round(),
        interpolation: img.Interpolation.cubic,
      );
    }

    // ── Step 2: Grayscale ──────────────────────────────────
    // Removes colour noise; ingredient text is always black on white.
    enhanced = img.grayscale(enhanced);
    

    // ── Step 3: Adaptive contrast (CLAHE-like) ─────────────
    // Boosts local contrast so light-coloured text on light backgrounds
    // becomes readable. More aggressive than global contrast.
    // enhanced = img.adjustColor(
    //   enhanced,
    //   contrast: 2.0, // stronger than before (was 1.5)
    //   brightness: 1.15, // no brightness shift — avoid washing out
    //   saturation: 0, // already grayscale, no-op
    // );

    // ── Step 4: Sharpen ────────────────────────────────────
    // Sharpens text edges after binarisation.
    // enhanced = img.convolution(
    //   enhanced,
    //   filter: [0, -1, 0, -1, 5, -1, 0, -1, 0],
    //   div: 1,
    //   offset: 0,
    // );


    return enhanced;
  }

  // =========================================================
  // PATH HELPER
  // =========================================================
  static String _withSuffix(String originalPath, String suffix) {
    final file = File(originalPath);
    final dir = file.parent.path;
    final name = file.uri.pathSegments.last;
    final dotIndex = name.lastIndexOf('.');

    if (dotIndex == -1) return '$dir/${name}$suffix.jpg';

    final baseName = name.substring(0, dotIndex);
    final ext = name.substring(dotIndex);

    return '$dir/$baseName$suffix$ext';
  }

  // =========================================================
  // REBUILD ORDERED TEXT
  // =========================================================
  //
  // Strategy:
  //  1. Work at BLOCK level (MLKit reading order, most reliable).
  //  2. Find the block whose Y-bottom is closest to / just above
  //     a block that looks like an ingredient list (has commas +
  //     known ingredient words).  The INGREDIENTS header is often
  //     its own tiny block immediately above the list.
  //  3. Collect lines from ingredient-list blocks only.
  //  4. Stop at the first block that looks like multilingual instructions.
  // =========================================================
  static String _rebuildOrderedText(RecognizedText recognized) {
    if (recognized.blocks.isEmpty) return recognized.text;

    // ── helpers ──────────────────────────────────────────────
    bool _looksLikeIngredientBlock(String t) {
      final lower = t.toLowerCase();
      // Must have commas (ingredient lists always do)
      if (!lower.contains(',')) return false;
      // Must contain at least one known ingredient word
      const knownWords = [
        'aqua',
        'water',
        'glycerin',
        'propanediol',
        'betaine',
        'glycol',
        'butylene',
        'propylene',
        'panthenol',
        'niacinamide',
        'hyaluronate',
        'hyaluronic',
        'tocopherol',
        'ceramide',
        'extract',
        'filtrate',
        'alcohol',
        'starch',
        'sucrose',
        'linalool',
        'edta',
        'laurate',
        'caprylyl',
        'hexanediol',
        'sodium',
        'potassium',
        'disodium',
        'dipotassium',
        'fragrance',
        'parfum',
        'oil',
        'powder',
        'flower',
        'root',
        'leaf',
        'lysate',
        'ferment',
        'filtrate',
        'glucoside',
        'copolymer',
        'crosspolymer',
        'taurate',
        'extract',
      ];
      return knownWords.any((w) => lower.contains(w));
    }

    bool _isInstructionLine(String lower) {
      return lower.contains('after cleansing') ||
          lower.contains('after 15') ||
          lower.contains('after 10') ||
          lower.contains('pat the face') ||
          lower.contains('lightly pat') ||
          lower.contains('remaining essence') ||
          lower.contains('place the sheet') ||
          lower.contains('remove the mask') ||
          lower.contains('apply an appropriate') ||
          lower.contains('consult your') ||
          lower.contains('dermatologist') ||
          lower.contains('keep out of reach') ||
          lower.contains('keep away from') ||
          lower.contains('distributed by') ||
          lower.contains('republic of korea') ||
          lower.contains('made in korea') ||
          lower.contains('made in japan') ||
          lower.contains('.com') ||
          lower.contains('storage') ||
          lower.contains('open wound') ||
          lower.contains('hydrogel dressing') ||
          lower.contains('particular care') ||
          lower.contains('required before use') ||
          lower.startsWith('irections') ||
          lower.startsWith('autions') ||
          lower.startsWith('ctions ') ||
          lower.startsWith('hing while') ||
          lower.startsWith('nask and') ||
          lower.startsWith('mask and');
    }

    bool _looksLikeMultiLang(String t) {
      final lower = t.toLowerCase();
      // German
      if (lower.contains('tuchmaske') ||
          lower.contains('tuchmaske') ||
          lower.contains('tuchmzska') ||
          lower.contains('tuchngska') ||
          lower.contains('tuchmaska') ||
          lower.contains('tochmaske') ||
          lower.contains('tochmaske') ||
          lower.contains('tichmasa') ||
          lower.contains('schneckenschleim') ||
          lower.contains('schneckensch') ||
          lower.contains('pflanzliche') ||
          lower.contains('pflanziche') ||
          lower.contains('biologisch') && lower.contains('abbau') ||
          lower.contains('leistungsstarke') ||
          lower.contains('lelstungsstarke') ||
          lower.contains('hautbarriere') ||
          lower.contains('hartbarriere') ||
          lower.contains('hautbartere') ||
          lower.contains('hatbarter') ||
          lower.startsWith('eine zu 100') ||
          lower.startsWith('ene zu 100') ||
          lower.startsWith('enezy') ||
          lower.startsWith('ene zu') ||
          RegExp(r'^[1i]?ene\s+zu\s+100').hasMatch(lower))
        return true;
      // Spanish
      if (lower.contains('mascarilla') || lower.contains('caracol'))
        return true;
      // Italian
      if (lower.contains('lumaca nera')) return true;
      // Polish
      if (lower.contains('biodegradowalrna') || lower.contains('maseczka'))
        return true;
      // Czech/Slovak
      if (lower.contains('biologicky')) return true;
      // Danish
      if (lower.contains('plantebaseret') || lower.contains('sneglemucin'))
        return true;
      // Language tags (even mangled)
      if (RegExp(r'^\[?(DE|ES|IT|FR|PL|CZ|RO|LT|DK)\]').hasMatch(t.trim()))
        return true;
      // Manufacturer
      if (lower.contains('liwela') ||
          lower.contains('gmbh') ||
          lower.contains('eu rp:') ||
          lower.contains('uk rp:'))
        return true;
      return false;
    }

    // =========================================================
    // STEP A: Find ingredient-list blocks and stop blocks.
    //
    // Key insight: the INGREDIENTS *header* block is usually a tiny
    // block containing only "INGREDIENTS" (or a truncated variant).
    // The *content* blocks follow immediately after and contain commas
    // plus known ingredient words.
    //
    // We must NOT treat a block that is *both* an ingredient-content
    // block AND superficially matches "ingredient" as a header-only
    // block and skip it.  Rule: if a block contains "ingredient" but
    // ALSO looks like an ingredient list (has commas + ingredient words),
    // treat it as a content block (header merged into first line).
    // =========================================================
    bool _pastIngredients = false;
    final ingredientLines = <TextLine>[];

    // Pre-scan: find the Y-position of the *real* INGREDIENTS header.
    // The real header block:
    //   - contains "ingredient" (case-insensitive)
    //   - is SHORT (≤ 3 lines, ≤ 80 chars) OR is a pure header line
    //   - does NOT look like an ingredient list itself
    int _headerBlockIndex = -1;
    for (int i = 0; i < recognized.blocks.length; i++) {
      final bt = recognized.blocks[i].text;
      final bl = bt.toLowerCase();
      if ((bl.contains('ingredient') ||
              bl.contains('ngredient') ||
              bl.contains('gredient') ||
              bl.contains('redient')) &&
          !_looksLikeIngredientBlock(bt)) {
        _headerBlockIndex = i;
        break;
      }
    }
    // If no pure header found, look for a block where "ingredient" appears
    // at the START (first 20 chars) — header merged with content
    if (_headerBlockIndex < 0) {
      for (int i = 0; i < recognized.blocks.length; i++) {
        final bt = recognized.blocks[i].text;
        final bl = bt.toLowerCase();
        if (bl.length > 0 &&
            bl.substring(0, bl.length.clamp(0, 20)).contains('ingredient')) {
          _headerBlockIndex = i;
          break;
        }
      }
    }

    debugPrint('BLOCK COUNT CHECK: ' + recognized.blocks.length.toString());
    debugPrint('HEADER BLOCK INDEX: ' + _headerBlockIndex.toString());

    for (int i = 0; i < recognized.blocks.length; i++) {
      final block = recognized.blocks[i];
      final blockText = block.text;
      final lower = blockText.toLowerCase();

      // ── Before ingredients section ──────────────────────────
      if (!_pastIngredients) {
        // Is this the header block?
        if (i == _headerBlockIndex) {
          _pastIngredients = true;
          debugPrint('INGREDIENTS HEADER AT BLOCK ' + i.toString());
          // If the header block ALSO contains ingredient content
          // (header merged with list), include its lines too
          for (final line in block.lines) {
            final lt = line.text.toLowerCase();
            final iIdx = lt.indexOf('ingredients');
            if (iIdx >= 0) {
              // Check if there's ingredient content AFTER the header word on same line
              // e.g. "INGREDIENTS:AQUA/WATER/" or "2039071 39- INGREDIENTS :AQUA/WATER/"
              final afterHeader = line.text
                  .substring(iIdx + 11)
                  .replaceFirst(RegExp(r'^[:\s]*'), '')
                  .trim();
              if (afterHeader.length > 3 && !afterHeader.startsWith('[')) {
                ingredientLines.add(line); // collect the header line too
              }
              // Don't add remaining lines of header block here — they follow below
            } else if (_looksLikeIngredientBlock(line.text)) {
              ingredientLines.add(line);
            }
          }
          continue;
        }
        // Not the header yet — skip this block
        continue;
      }

      // ── After ingredients section started ───────────────────

      // Skip garbage/Korean blocks before real ingredients start
      if (ingredientLines.isEmpty && !_looksLikeIngredientBlock(blockText)) {
        debugPrint('SKIP PRE-INGREDIENT GARBAGE AT BLOCK ' + i.toString());
        continue;
      }

      // Check instruction blocks — stop entirely
      final looksLikeInstructions =
          lower.contains('apply an appropriate') ||
          lower.contains('how to use') ||
          lower.contains('caution') ||
          lower.contains('directions') ||
          lower.contains('safety warning') ||
          lower.contains('after cleansing') ||
          lower.contains('after washing') ||
          lower.contains('remove the mask') ||
          lower.contains('if you have') ||
          lower.contains('consult') ||
          lower.contains('keep out of reach') ||
          lower.contains('for external use') ||
          lower.contains('avoid contact') ||
          lower.contains('distributed by') ||
          lower.contains('made in korea') ||
          lower.contains('made in japan') ||
          lower.contains('www.') ||
          lower.contains('republic of korea') ||
          lower.contains('.com') ||
          lower.contains('after 15-20') ||
          lower.contains('after 10-20') ||
          lower.contains('pat the face') ||
          lower.contains('sheet mask');
      if (looksLikeInstructions) {
        debugPrint('SKIP INSTRUCTIONS AT BLOCK ' + i.toString());
        break;
      }

      // Always scan line-by-line — handles mixed blocks where ingredient
      // lines and multilang lines are in the same MLKit block.
      bool _stoppedMidBlock = false;
      for (final line in block.lines) {
        if (_looksLikeMultiLang(line.text)) {
          debugPrint(
            'STOP AT BLOCK ' +
                i.toString() +
                ' line: ' +
                line.text.substring(0, line.text.length.clamp(0, 50)),
          );
          _stoppedMidBlock = true;
          break;
        }
        ingredientLines.add(line);
      }
      if (_stoppedMidBlock) break;
    }

    // ── Validate collected lines — if they don't look like ingredients,
    // discard and use fallback
    if (ingredientLines.isNotEmpty) {
      final collectedText = ingredientLines
          .map((l) => l.text)
          .join(' ')
          .toLowerCase();
      final looksOk = _looksLikeIngredientBlock(collectedText);
      debugPrint(
        'VALIDATE: ' +
            ingredientLines.length.toString() +
            ' lines, looksLike=' +
            looksOk.toString(),
      );
      if (!looksOk) {
        debugPrint('COLLECTED LINES DONT LOOK LIKE INGREDIENTS — clearing');
        ingredientLines.clear();
      }
    }

    // ── Fallback A: header found AFTER content blocks
    // (e.g. curved bottle — OCR reads content first, then finds "INGREDIENTS")
    // Also fires when very few lines collected (< 3) but content exists before header.
    // Trust INGREDIENTS section once found.
    // Prevent Korean/foreign text before header from contaminating results.
    if (ingredientLines.isEmpty && _headerBlockIndex > 0) {
      // Find the first block before the header that contains ingredient content.
      // We look for ANY block with commas (ingredient lines often don't individually
      // pass _looksLikeIngredientBlock but together they form the full list).
      int fallbackStart = -1;
      for (int i = 0; i < _headerBlockIndex; i++) {
        final bt = recognized.blocks[i].text;
        final bl = bt.toLowerCase();
        // Skip pure garbage (no latin letters or commas)
        if (!bl.contains(',') && !RegExp(r'[a-z]{4,}').hasMatch(bl)) continue;
        // Skip instruction blocks
        if (bl.contains('how to use') ||
            bl.contains('caution') ||
            bl.contains('apply an') ||
            bl.contains('directions'))
          continue;
        if (_looksLikeMultiLang(bt)) continue;
        // Accept if it has commas OR looks like ingredient list
        if (bl.contains(',') || _looksLikeIngredientBlock(bt)) {
          fallbackStart = i;
          break;
        }
      }

      if (fallbackStart >= 0) {
        debugPrint(
          'FALLBACK A: content before header, starting at block ' +
              fallbackStart.toString(),
        );
        for (int j = fallbackStart; j < _headerBlockIndex; j++) {
          final bt = recognized.blocks[j].text;
          final bl = bt.toLowerCase();
          if (bl.contains('how to use') ||
              bl.contains('caution') ||
              bl.contains('apply an') ||
              bl.contains('safety warning'))
            break;
          if (_looksLikeMultiLang(bt)) break;
          // Skip pure garbage blocks (pure numbers, very short, barcodes)
          // but DON'T skip short ingredient fragments like "n Hya" between ingredient blocks
          final hasIngredientWords = _looksLikeIngredientBlock(bt);
          final hasCommas = bl.contains(',');
          final isShortFragment = bt.trim().length < 15 && !hasCommas;
          if (!hasIngredientWords && !hasCommas && !isShortFragment) continue;
          // Skip pure barcode/number lines
          if (RegExp(r'^[\d\s\-\|\(\)]+$').hasMatch(bt.trim())) continue;
          for (final line in recognized.blocks[j].lines) {
            final lt = line.text.trim().toLowerCase();
            // Skip standalone header words
            if (lt == 'ingredients' ||
                lt == 'ngredients' ||
                lt == 'gredients' ||
                lt == 'sredients' ||
                lt == 'bredients' ||
                lt == 'ingredients:')
              continue;
            // Skip very short meaningless fragments (but keep "n Hya" type)
            if (lt.length <= 2) continue;
            ingredientLines.add(line);
          }
        }
      }
    }

    // ── Fallback B: no header found at all
    if (ingredientLines.isEmpty) {
      debugPrint('FALLBACK B: searching for any ingredient-list block');
      for (int i = 0; i < recognized.blocks.length; i++) {
        final block = recognized.blocks[i];
        final bt = block.text;
        final bl = bt.toLowerCase();
        // Skip instruction blocks
        if (bl.contains('how to use') ||
            bl.contains('caution') ||
            bl.contains('directions') ||
            bl.contains('safety warning'))
          continue;
        if (_looksLikeMultiLang(bt)) continue;
        if (_looksLikeIngredientBlock(bt)) {
          debugPrint('FALLBACK B START AT BLOCK ' + i.toString());
          // Collect lines from this block, stop at instruction lines
          for (final line in block.lines) {
            if (_isInstructionLine(line.text.toLowerCase())) break;
            ingredientLines.add(line);
          }
          for (int j = i + 1; j < recognized.blocks.length; j++) {
            final jbt = recognized.blocks[j].text;
            final jbl = jbt.toLowerCase();
            if (_looksLikeMultiLang(jbt)) break;
            if (jbl.contains('how to use') ||
                jbl.contains('caution') ||
                jbl.contains('directions') ||
                jbl.contains('safety warning') ||
                jbl.contains('distributed by') ||
                jbl.contains('made in korea') ||
                jbl.contains('republic of korea') ||
                jbl.contains('.com') ||
                jbl.contains('storage') ||
                jbl.contains('keep out'))
              break;
            bool blockStopped = false;
            for (final line in recognized.blocks[j].lines) {
              if (_isInstructionLine(line.text.toLowerCase())) {
                blockStopped = true;
                break;
              }
              ingredientLines.add(line);
            }
            if (blockStopped) break;
          }
          break;
        }
      }
    }

    debugPrint(
      'INGREDIENT LINES COLLECTED: ' + ingredientLines.length.toString(),
    );

    if (ingredientLines.isEmpty) {
      // Fallback: use all text
      return recognized.text;
    }

    if (ingredientLines.isEmpty) return recognized.text;

    // ── Sort strategy ──────────────────────────────────────────
    // ingredientLines was collected in MLKit block order.
    // Within each block, line order is already correct.
    // We sort BLOCKS by Y position, but preserve intra-block line order.
    //
    // EXCEPTION: if lines came from Fallback A/B (curved bottle scenario),
    // the MLKit block order is already reading-order — use it directly.
    // We detect this by checking if block Y-order matches collection order.

    // Map line → block index
    final lineToBlock = <TextLine, int>{};
    for (int bi = 0; bi < recognized.blocks.length; bi++) {
      for (final line in recognized.blocks[bi].lines) {
        lineToBlock[line] = bi;
      }
    }

    // Group collected lines by source block
    final Map<int, List<TextLine>> byBlock = {};
    final List<int> collectionOrder = []; // block indices in collection order
    for (final line in ingredientLines) {
      final bi = lineToBlock[line] ?? 9999;
      if (!byBlock.containsKey(bi)) collectionOrder.add(bi);
      byBlock.putIfAbsent(bi, () => []).add(line);
    }

    // Check if Y-order matches collection order
    // If blocks are already in Y-order, no sort needed (avoids disturbing
    // curved-bottle scans where OCR block order IS the correct order)
    final yOrderedIndices = List<int>.from(collectionOrder)
      ..sort((a, b) {
        final aY = byBlock[a]!
            .map((l) => l.boundingBox.top)
            .reduce((x, y) => x < y ? x : y);
        final bY = byBlock[b]!
            .map((l) => l.boundingBox.top)
            .reduce((x, y) => x < y ? x : y);
        return aY.compareTo(bY);
      });

    // Always use Y-sort for multi-block ingredient lists
    // Collection order can differ from physical page order when blocks
    // are collected from different parts of the layout
    bool needsYSort = collectionOrder.length > 1;
    for (int i = 0; i < collectionOrder.length; i++) {
      if (collectionOrder[i] != yOrderedIndices[i]) {
        needsYSort = true;
        break;
      }
    }

    final finalBlockOrder = needsYSort ? yOrderedIndices : collectionOrder;
    debugPrint(
      'SORT: needsYSort=' +
          needsYSort.toString() +
          ' blocks=' +
          finalBlockOrder.length.toString(),
    );

    final sortedLines = <TextLine>[];
    for (final bi in finalBlockOrder) {
      final blockLines = List<TextLine>.from(byBlock[bi]!);
      // Y-sort within a single block only when it has many lines (>5)
      // For short blocks (<=5 lines), MLKit reading order is correct.
      // Curved bottles (Anua) produce single blocks with 10+ out-of-order lines.
      // Y-sort within single blocks:
      // Always sort by Y — for ingredient blocks MLKit ordering can be wrong
      // even for short blocks (3 lines on Some By Mi are in wrong Y order)
      if (finalBlockOrder.length == 1 && blockLines.length > 1) {
        // Check if lines are already in Y order
        bool alreadySorted = true;
        for (int li = 1; li < blockLines.length; li++) {
          if (blockLines[li].boundingBox.top <
              blockLines[li - 1].boundingBox.top - 3) {
            alreadySorted = false;
            break;
          }
        }
        // Always sort by Y for single blocks — ingredient labels read top-to-bottom
        blockLines.sort((a, b) {
          final diff = a.boundingBox.top - b.boundingBox.top;
          if (diff.abs() > 3) return diff < 0 ? -1 : 1;
          return a.boundingBox.left.compareTo(b.boundingBox.left);
        });
      sortedLines.addAll(blockLines);
    }

    }

    final lines = sortedLines;
    final avgLineHeight =
        lines.map((l) => l.boundingBox.height).reduce((a, b) => a + b) /
        lines.length;
    final threshold = (avgLineHeight * 0.6).clamp(12.0, 40.0);

    // Group into display rows for joining
    final groupedLines = <List<TextLine>>[];
    for (final line in lines) {
      if (groupedLines.isEmpty) {
        groupedLines.add([line]);
        continue;
      }
      final prevTop = groupedLines.last.first.boundingBox.top;
      final diff = (line.boundingBox.top - prevTop).abs();
      if (diff <= threshold) {
        groupedLines.last.add(line);
      } else {
        groupedLines.add([line]);
      }
    }

    // =========================================================
    // SECTION HEADERS TO SKIP
    // =========================================================
    final skipExact = <String>{
      'ingredients', 'how to use', 'cautions',
      'safety warning', 'safetywarning',
      'storage and handling', 'precautions for use',
      'precaution for use', 'directions',
      // curved OCR truncations
      'autions', 'gredients', 'wto use', 'afety warning',
    };

    const skipContains = [
      'apply an appropriate', 'appropriate amount',
      'avoid contact with eyes', 'avoid direct contact',
      'consult a doctor', 'keep out of reach',
      'rinse thoroughly', 'if contact occurs',
      'ply an appropriate', 'manufactured by',
      'distributed by', 'net weight', 'best before',
      'batch no', 'lot no', 'mfg date', 'exp date',
      'if the area of use', 'abnormal symptoms',
      'side effects such as', 'itching',
      'storage and handling', 'prevent from direct',
      'fragments gets into',
      // Multi-language packaging — skip non-English instruction lines
      'tuchmaske', 'schneckenschleim', 'hautbarriere',
      'gesichtswasser', 'augenbereich', 'sonnenlicht',
      'pflanzliche', 'biologisch abbaubare',
      'mascarilla', 'lumaca', 'caracol',
      'maseczka', 'lakštinė', 'sneglemucin',
      'biodegradowalrna', 'biologicky',
      'plantebaseret', 'sneglemucin',
      'after facial wash', 'lay the sheet',
      'take off the sheet', 'lightly tap the skin',
      'for external use only', 'avoid eye area',
      // Manufacturer info lines
      'liwela', 'eu rp:', 'uk rp:', 'gmbh',
      'manufactured for', 'made in korea',
      'for external use',
      'avoid eye area',
      'after cleansing',
      'remove the mask',
      'republic of korea', 'london uk',
    ];

    // =========================================================
    // REBUILD — groups are already filtered to ingredient blocks only
    // =========================================================
    final rebuiltLines = <String>[];

    for (final group in groupedLines) {
      group.sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left));

      String line = group.map((e) => e.text.trim()).join(' ');
      line = line.replaceAll('\n', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

      final lower = line.toLowerCase().trim();
      final trimmedLine = line.trim();

      // (multilang/manufacturer stop is handled at block level above)

      // Skip exact section headers
      if (skipExact.contains(lower)) continue;

      // Skip partial phrases
      if (skipContains.any((s) => lower.contains(s))) continue;

      // ── Skip lines that look like warnings/instructions ──
      // Long lines with no comma that contain action words
      if (!line.contains(',') && line.split(' ').length > 5) {
        const actionWords = [
          'avoid',
          'consult',
          'keep',
          'rinse',
          'apply',
          'use',
          'store',
          'wash',
          'contact',
          'doctor',
          'children',
          'eyes',
          'warning',
          'caution',
          'manufactured',
          'distributed',
          'contains',
        ];
        final wordCount = actionWords.where((w) => lower.contains(w)).length;
        if (wordCount >= 2) continue;
      }

      // Skip numbered instruction lines e.g. "1) IF THE AREA..."
      if (RegExp(r'^\d+[\)\.\:]').hasMatch(line.trim())) continue;

      // ── Skip very short all-caps non-ingredient lines ──
      if (!line.contains(',') &&
          RegExp(r'^[A-Z\s]+$').hasMatch(line) &&
          line.split(' ').length <= 3 &&
          line.length <= 20) {
        // But allow known short ingredient names
        const allowedShort = {
          'WATER',
          'MICA',
          'TALC',
          'ZINC',
          'UREA',
          'SILK',
          'IRON',
          'GOLD',
          'CLAY',
          'HEMP',
          'OATS',
          'BHA',
          'BHT',
          'AHA',
          'ALOE',
        };
        final trimmed = line.trim();
        if (!allowedShort.contains(trimmed)) continue;
      }

      // Skip very short garbage lines
      if (line.length <= 3 && !line.contains(',')) continue;

      rebuiltLines.add(line);
    }

    // =========================================================
    // JOIN — use space (commas already in OCR text)
    // =========================================================
    final buffer = StringBuffer();
    for (int i = 0; i < rebuiltLines.length; i++) {
      buffer.write(rebuiltLines[i]);
      if (i < rebuiltLines.length - 1) buffer.write(' ');
    }

    String result = buffer.toString();

    // =========================================================
    // CLEANUP
    // =========================================================

    // Strip leading ingredients header
    result = result.replaceFirst(
      RegExp(r'^ingredients[\s,]*', caseSensitive: false),
      '',
    );

    // Fix double commas
    result = result.replaceAll(RegExp(r',\s*,'), ',');
    result = result.replaceAll(RegExp(r',\s+,'), ', ');

    // Fix trailing comma before end
    result = result.replaceAll(RegExp(r',\s*$'), '');

    // Normalize spaces
    result = result.replaceAll(RegExp(r'\s+'), ' ').trim();

    return result;
  }

  // =========================================================
  // ENGLISH INGREDIENT EXTRACTOR
  // =========================================================
  static String _extractEnglishIngredients(RecognizedText recognized) {
    final lines = recognized.text
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    if (lines.isEmpty) {
      return recognized.text;
    }

    const startPatterns = [
      'ingredients',
      'ingredients:',
      'ingredient',
      'ingredient:',
      'gredients',
      'gredients:',
      'redients',
      'redients:',
      'ngredients',
      'ngredients:',
      '-redients',
      '-redients:',
      'edients',
      'edients:',
      'dients',
      'dients:',
    ];

    const stopPatterns = [
      'caution',
      'cautions',
      'aution',
      'ution',
      'ctions',
      'irections',
      'irections:',
      'ction :',
      'ctions :',
      'warning',
      'warnings',
      'safety warning',
      'direction',
      'directions',
      'ections',
      'how to use',
      'ow to use',
      'w to use',
      'nto use',
      'storage',
      'storage & handling',
      'manufacturer',
      'manufactured',
      'distributed by',
      'made in korea',
      'for external use',
      'avoid eye area',
      'after cleansing',
      'remove the mask',
      'made in japan',
      'seller',
      'net weight',
      'volume',
      'vol.',
      'www.',
      '[de]',
      '[es]',
      '[it]',
      '[fr]',
      '[pl]',
      '[ro]',
      '[lt]',
      '[dk]',
      'de)',
      'es]',
      'it]',
      'fr]',
      'cz]',
      'pl]',
      'ro]',
      'lt]',
      'dk]',
      'tuchmaske',
      'schneckenschleim',
      'pflanzliche',
      'biologisch',
      'hautbarriere',
      'gesichtswasser',
      'mascarilla',
      'caracol',
      'lumaca',
      'maseczka',
      'plantebaseret',
      'sneglemucin',
      'liwela',
      'gmbh',
      'eu rp:',
      'uk rp:',
      'pflanzliche',
      'schneckenschleim',
      'gesichtswasche',
      'mascarilla potente',
      'uso externa',
      'only for external use',
      'for external use only',
      'w to use',
      'ow to use',
      'how to use',
      'ections',
      'ections:',
      'ections :',
      'ution',
      'ution:',
      'ution :',
      'for external use',
      'do not get into eyes',
      'skin irritation test',
      'company inc',
      'made in korea',
      'manufactured by',
      'distributed by',
      'keep out of reach',
      'avoid contact with eyes',
      'avoid contact with eye area',
      'discontinue use',
      'if irritation occurs',
      'exp mmddyyyy',
      'www',
      '.com',
      '.co.kr',
      'key ingredient',
      'hero ingredient',
      'active ingredient',
      'consult with a doctor',
      'storage and handling',
      'direct sunlight',
      'keep out of reach of children',
      'negative skin reactions',
      'precautions for storage',
    ];

    

    

    bool looksLikeIngredientLine(String line) {
      final lower = line.toLowerCase();

      if (
          lower.startsWith('key ingredient') ||
          lower.startsWith('hero ingredient') ||
          lower.startsWith('active ingredient') ||
          lower.startsWith('ingredient -')||
      // Reject obvious non-ingredient descriptions
          lower.contains('facial mask') ||
          lower.contains('helps soothe') ||
          lower.contains('troubled skin') ||
          lower.contains('skin irritation test') ||
          lower.contains('fully absorbed') ||
          lower.contains('concentrated facial')||
          lower.contains('how to use') ||
          lower.contains('caution') ||
          lower.contains('warning') ||
          lower.contains('directions')||
          lower.contains('consult with a doctor') ||
          lower.contains('storage and handling') ||
          lower.contains('direct sunlight') ||
          lower.contains('keep out of reach') ||
          lower.contains('keep out of reach of children') ||
          lower.contains('negative skin reactions') ||
          lower.contains('skin reactions') ||
          lower.contains('for external use') ||
          lower.contains('avoid contact with eyes') ||
          lower.contains('precautions for storage')
          ) {
        return false;
      }
      const knownWords = [
        'aqua',
        'water',
        'glycerin',
        'propanediol',
        'betaine',
        'glycol',
        'panthenol',
        'hyaluronate',
        'hyaluronic',
        'extract',
        'filtrate',
        'alcohol',
        'starch',
        'sucrose',
        'linalool',
        'edta',
        'laurate',
        'caprylyl',
        'hexanediol',
        'sodium',
        'potassium',
        'disodium',
        'dipotassium',
        'fragrance',
        'parfum',
        'oil',
        'niacinamide',
        'allantoin',
        'carbomer',
        'tromethamine',
        'cellulose',
        'ferment',
        'copolymer',
        'crosspolymer',
        'acid',
        'amine',
        'lecithin',
        'xanthan',
        'polyacrylate',
        'allantoin',
        'carbomer',
        'arginine',
        'lecithin',
        'tocopherol',
        'ceramide',
        'cholesterol',
        'xanthan',
        'glycyrrhizate',
        'butylene',
      ];

      final hitCount = knownWords.where((w) => lower.contains(w)).length;

      return
          (lower.contains(',') && hitCount >= 2) ||
          (hitCount >= 3) ||
          RegExp(r'[a-z]*redients').hasMatch(lower);
    }

    bool isStopLine(String line) {
      final lower = line.toLowerCase();
      if (stopPatterns.any((p) => lower.contains(p))) return true;
      if (!lower.contains(',') &&
          RegExp(
                r'\b(apply|avoid|consult|keep|rinse|store|remove|pat|wash|children|eyes)\b',
              ).allMatches(lower).length >=
              2) {
        return true;
      }
      return false;
    }

    int startIndex = -1;

    // =====================================================
    // Anua / RoundLab / Skin1004 style
    // Ingredients appear BEFORE "INGREDIENTS"
    // =====================================================
    for (int i = 0; i < lines.length; i++) {
      final lower = lines[i].toLowerCase();

      if (
           (lower.contains('houttuynia') ||
            lower.contains('outtuynia')) &&
            lower.contains('extract')
      ) {
          startIndex = i;
          break;
      }
    }

    // =====================================================
    // Normal products
    // =====================================================
    for (int i = 0; i < lines.length; i++) {
      final lower = lines[i].toLowerCase();

      if (
          startIndex == -1 &&
          (
            startPatterns.any((p) => lower.contains(p))
          )
      ) {
        debugPrint('START FOUND: ${lines[i]}');
        startIndex = i;
        break;
      }
    }

    // fallback:
    // If no INGREDIENTS header found,
    // find first line that looks like ingredient list
    if (startIndex == -1) {
      for (int i = 0; i < lines.length; i++) {
        final lower = lines[i].toLowerCase();

        if (lower.contains('houttuynia cordata') ||
          lower.contains('outtuynia cordata')) { 
          startIndex = i;
          break;
        }

        if (
            lower.contains('key ingredient') ||
            lower.contains('hero ingredient')
        ) {
            continue;
        }

       if (
            looksLikeIngredientLine(lines[i]) &&
            lines[i].contains(',') &&
            !lower.contains('skin irritation') &&
            !lower.contains('facial mask') &&
            !lower.contains('helps soothe') &&
            !lower.contains('concentrated') &&
            !lower.contains('troubled skin') &&
            !lower.contains('apply the sheet mask')
        ) {
          startIndex = i;
          break;
        }
      }
    }

    // fallback 2
    if (startIndex == -1) {

      for (int i = 0; i < lines.length; i++) {

        final lower = lines[i].toLowerCase();

        final hits = [
          'water',
          'glycerin',
          'glycol',
          'panthenol',
          'niacinamide',
          'extract',
          'carbomer',
          'allantoin',
          'hyaluronate',
          'hexanediol',
        ].where(
          (e) => lower.contains(e)
        ).length;

        if (
            hits >= 5 &&
            lines[i].contains(',')
        ) {
          startIndex = i;
          debugPrint('ULTIMATE FALLBACK START: ${lines[i]}');
          break;
        }
      }
    }


    if (startIndex == -1) {
        debugPrint('NO INGREDIENT SECTION FOUND');
        return '';
      }

    int endIndex = lines.length;

    for (int i = startIndex + 1; i < lines.length; i++) {

      if (isStopLine(lines[i])) {
        final nearbyText =
            lines.skip(i).take(4).join(' ').toLowerCase();
        if (
            nearbyText.contains('extract') ||
            nearbyText.contains('glycol') ||
            nearbyText.contains('betaine') ||
            nearbyText.contains('panthenol')
        ) {
          continue;
        }
        endIndex = i;
        break;
      }
    }

    final ingredientLines = <String>[];
    for (final originalLine in lines.sublist(startIndex, endIndex)) {
      var line = originalLine
          .replaceAll('\n', ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (line.isEmpty) continue;
      final lowerLine = line.toLowerCase();

      if (
          lowerLine == 'ingredients' ||
          lowerLine == 'ngredients' ||
          lowerLine == 'redients' ||
          lowerLine == 'edients' ||
          lowerLine == 'gredients'
      ) {
          continue;
      }

      if (isStopLine(line)) break;
      if (
        ingredientLines.isNotEmpty &&
        !looksLikeIngredientLine(line) &&
        !line.contains(',') &&
        line.split(' ').length <= 1
    ) {
        continue;
    }
      ingredientLines.add(line);
    }


    if (ingredientLines.isEmpty) {
      return recognized.text;
    }

    ingredientLines[0] = ingredientLines[0]
        .replaceAll(
          RegExp(
            r'([a-z]*redients)\s*:?',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(
          RegExp(r'^[^a-zA-Z]*'),
          '',
        )
        .trim();

    final buffer = StringBuffer();
    for (final line in ingredientLines) {
      if (line.trim().isEmpty) continue;
      if (buffer.isEmpty) {
        buffer.write(line);
        continue;
      }

      final current = line.trim();
      final previous = buffer.toString().trimRight();
      final previousEndsWithSeparator =
          previous.endsWith(',') ||
          previous.endsWith('•') ||
          previous.endsWith(';');
      final previousEndsWithHyphen = previous.endsWith('-');
     final currentLooksContinuation =
        RegExp(
          r'^(diol|thamine|extract|glycol|acid|polymer|copolymer|crosspolymer|taurate|edta|cellulose|hyaluronate|flower|root|leaf|oil|powder|filtrate|lysate|ferment|starch)\b',
          caseSensitive: false,
        ).hasMatch(current.trim());

      if (previousEndsWithHyphen) {
        final withoutHyphen = previous.substring(0, previous.length - 1);
        buffer
          ..clear()
          ..write(withoutHyphen)
          ..write(current);

      } else if (
          previousEndsWithSeparator ||
          currentLooksContinuation
      ) {
        buffer.write(' ');
        buffer.write(current);

      } else {
        buffer.write(', ');
        buffer.write(current);
      }
    }

    String result = buffer.toString();

    result = OcrRepairDictionary.repair(result);

    result = result.replaceAll(
      RegExp(r'1,2-hexanedioldiol', caseSensitive: false),
      '1,2-Hexanediol',
    );

    result = result.replaceAll(
      RegExp(r'Hydroxye.*henone', caseSensitive: false),
      'Hydroxyacetophenone',
    );

    result = result.replaceAll(
      RegExp(r'Hydro.*ulose', caseSensitive: false),
      'Hydroxyethylcellulose',
    );

    result = result.replaceAll(
      RegExp(r'Trome.*thamine', caseSensitive: false),
      'Tromethamine',
    );

    result = result.replaceAll(
      RegExp(r'Snall', caseSensitive: false),
      'Snail',
    );

    result = result.replaceAll(
      RegExp(r'Capryy', caseSensitive: false),
      'Caprylyl',
    );

    result = result.replaceAll(
      RegExp(
        r'Hydrox[a-z]*[\s,\.-]*acetophenone',
        caseSensitive: false,
      ),
      'Hydroxyacetophenone',
    );

    result = result.replaceAll(
      RegExp(r'Secret.*Filtrat.*', caseSensitive: false),
      'Snail Secretion Filtrate',
    );

    result = result.replaceAll(
      RegExp(r'Centel+a.*Asiatica', caseSensitive: false),
      'Centella Asiatica',
    );

    result = result.replaceAll(
      RegExp(r'Phel+inus.*Linteus', caseSensitive: false),
      'Phellinus Linteus',
    );

    result = result.replaceAll(
      RegExp(
        r'Hydrox[a-z]*[\s,\.-]*ethylcellulose',
        caseSensitive: false,
      ),
      'Hydroxyethylcellulose',
    );

    result = result.replaceAll(
      RegExp(
        r'Trometh[\s\.-]*amine',
        caseSensitive: false,
      ),
      'Tromethamine',
    );

    result = result.replaceAll(
      RegExp(
        r'Dis[\s\.-]*odium EDTA',
        caseSensitive: false,
      ),
      'Disodium EDTA',
    );

    result = result.replaceAll('\n', ' ');
    result = result.replaceAll(RegExp(r'\s+'), ' ');
    result = result.replaceAll(RegExp(r',\s*,'), ',');

    // Remove OCR garbage with many digits but keep real ingredients
    final words = result.split(' ');

    result = words
        .where((w) {
          final digitCount = RegExp(r'\d').allMatches(w).length;

          if (w.length > 6 && digitCount / w.length > 0.4) {
            return false;
          }

          return true;
        })
        .join(' ');

    result = result.trim();

    debugPrint('INGREDIENT RESULT: $result');

    return result;
  }
}

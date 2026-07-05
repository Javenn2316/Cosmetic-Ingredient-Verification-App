import 'package:cosmetic_ingredient_app/services/ocr/scan_ocr_service.dart';
import 'package:flutter/material.dart';

import 'app_theme.dart';

import 'models/analysis_models.dart';
import 'result_screen.dart';
import 'services/analysis/ingredient_analysis_service.dart';
import 'services/storage/scan_repository.dart';
import 'services/text_processing/ingredient_parser.dart';

class ProcessingScreen extends StatefulWidget {
  final String imagePath;
  final Rect normalizedFrame;

  const ProcessingScreen({
    super.key,
    required this.imagePath,
    required this.normalizedFrame,
  });

  @override
  State<ProcessingScreen> createState() => _ProcessingScreenState();
}

class _ProcessingScreenState extends State<ProcessingScreen> {
  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _processScan();
    });
  }


  Future<void> _processScan() async {

    final cropTimer = Stopwatch()..start();

    final ocrResult =
        await ScanOcrService.processCapturedImage(
      imagePath: widget.imagePath,
      normalizedFrame: widget.normalizedFrame,
    );

    debugPrint(
      'TIMING crop+enhance: ${cropTimer.elapsedMilliseconds}ms',
    );

    final recognizedText = ocrResult.recognizedText;

    final ingredients = IngredientParser.parseIngredients(recognizedText,);


    if (ingredients.isEmpty) {

        if (!mounted) return;

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => ResultScreen(
              imagePath: widget.imagePath,
              recognizedText: recognizedText,
               fromScan: true,
            ),
          ),
        );

        return;
      }

      final analysis =
          await IngredientAnalysisService.analyze(
        ingredients,
      );

      if (!mounted) return;


    // =====================================================
    // AUTO-SAVE TO FIRESTORE
    // Save immediately after analysis so it appears in
    // history. ResultScreen receives the Firestore record
    // (with real ID) so Save/bookmark updates the same doc.
    // =====================================================
    ScanRecord record;

    try {
      debugPrint('=== AUTO SAVE START ===');
      record = await ScanRepository.saveScan(
        imagePath: widget.imagePath,
        rawText: recognizedText,
        cleanedText: recognizedText,
        analysis: analysis,
        isSaved: false,
      );
      debugPrint('=== AUTO SAVE OK: ${record.id} ===');
    } catch (e, stack) {
      debugPrint('=== AUTO SAVE FAILED: $e ===');
      debugPrint('Stack: $stack');
      // Fallback: build a local record so the app keeps working
      // even if Firestore is unreachable.
      record = ScanRecord(
        id:           DateTime.now().millisecondsSinceEpoch.toString(),
        productName:  'Scanned Product',
        imagePath:    widget.imagePath,
        rawText: recognizedText,
        cleanedText: recognizedText,
        overallLabel: analysis.overallLabel,
        smartComment: analysis.smartComment,
        overallScore: analysis.overallScore,
        isSaved:      false,
        analyzedAt:   DateTime.now(),
        ingredients:  analysis.ingredients,
        dataSources:  analysis.dataSources,
      );
    }

    if (!mounted) return;

   Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ResultScreen(
          imagePath: widget.imagePath,
          recognizedText: recognizedText,
          existingRecord: record,
           fromScan: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: AppTheme.background,
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 24),
              Text(
                'Processing Scan',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 12),
              Text(
                'Extracting ingredients, checking comma-separated '
                'ingredient names, and analyzing product safety.',
                textAlign: TextAlign.center,
                style: TextStyle(height: 1.45),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
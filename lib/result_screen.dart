import 'dart:convert';
import 'dart:io';

import 'package:cosmetic_ingredient_app/scan_screen.dart';
import 'package:flutter/material.dart';

import 'app_theme.dart';

import 'ingredient_detail_screen.dart';
import 'models/analysis_models.dart';
import 'services/analysis/ingredient_analysis_service.dart';
import 'services/storage/scan_repository.dart';
import 'services/text_processing/ingredient_parser.dart';

class ResultScreen extends StatefulWidget {
  final bool fromScan;
  final String imagePath;
  final String recognizedText;
  final ScanRecord? existingRecord;

  const ResultScreen({
    super.key,
    required this.imagePath,
    required this.recognizedText,
    this.existingRecord,
    this.fromScan = false,
  });

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {

  late final List<String> _parsedIngredients;
  late final Future<ProductAnalysis> _analysisFuture;

  String? _savedRecordId;
  bool _isSaved = false;
  bool _isSaving = false;
  bool _isFreshScan = false;
  String _productName = 'Scan Result';
  String _ingredientSort = 'Risk';

  @override
  void initState() {
    super.initState();

    _isFreshScan = widget.existingRecord == null;

    _parsedIngredients = widget.existingRecord?.ingredients
            .map((i) => i.name)
            .toList() ??
        IngredientParser.parseIngredients(widget.recognizedText);

    _isSaved = widget.existingRecord?.isSaved ?? false;
    _savedRecordId = widget.existingRecord?.id;
    _productName =
      widget.existingRecord?.productName.isNotEmpty == true
          ? widget.existingRecord!.productName
          : 'Scan Result';

    _analysisFuture = _prepareAnalysis();
  }

  // =========================================================
  // ANALYSIS
  // =========================================================

  Future<ProductAnalysis> _prepareAnalysis() async {
    if (widget.existingRecord != null) {
      return ProductAnalysis(
        overallLabel: widget.existingRecord!.overallLabel,
        overallScore: widget.existingRecord!.overallScore,
        ingredients: widget.existingRecord!.ingredients,
        dataSources: widget.existingRecord!.dataSources,
        smartComment: widget.existingRecord!.smartComment,
      );
    }
    // ===== START TOTAL TIMER =====
  final totalTimer = Stopwatch()..start();


    try {
      final analysis =
          await IngredientAnalysisService.analyze(_parsedIngredients);

          print('XXXXXXXXXX BEFORE AUTO SAVE XXXXXXXXXX');

      // Auto-save to history after successful analysis
      if (analysis.ingredients.isNotEmpty) {
        await _autoSaveHistory(analysis);
      }

      // ===== STOP TOTAL TIMER =====
      totalTimer.stop();

      debugPrint(
        'TIMING ingredient_analysis: ${totalTimer.elapsedMilliseconds}ms',
      );

      return analysis;

    } catch (e, stack) {
      // Print full error so we can see exactly where it crashes
      debugPrint('=== ANALYSIS CRASH ===');
      debugPrint('Error: $e');
      debugPrint('Stack: $stack');
      debugPrint('======================');
      rethrow;
    }
  }

  // =========================================================
  // AUTO-SAVE TO HISTORY
  // =========================================================

  Future<void> _autoSaveHistory(ProductAnalysis analysis) async {
    print('=== AUTO SAVE HISTORY CALLED ===');
    try {
      final record = await ScanRepository.saveScan(
        imagePath: widget.imagePath,
        rawText: widget.recognizedText,
        cleanedText: widget.recognizedText,
        analysis: analysis,
        isSaved: false,
      );

      if (mounted) {
        setState(() => _savedRecordId = record.id);
      }
    } catch (e, stack) {
      // Surface the real error so it's visible during testing
      debugPrint('Auto-save error: $e');
      debugPrint('Stack: $stack');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('History save error: $e'),
            duration: const Duration(seconds: 6),
          ),
        );
      }
    }
  }

  // =========================================================
  // BOOKMARK — asks for name then marks isSaved = true
  // =========================================================

  Future<void> _bookmarkProduct(ProductAnalysis analysis) async {
    if (_isSaving || _isSaved) return;

    // Default name = existing record's name (already in history)
    // so user sees their current product name, not "Product N+1"
    final defaultName = widget.existingRecord?.productName.isNotEmpty == true
        ? widget.existingRecord!.productName
        : await _suggestName();
    final name = await _showNameDialog(defaultName);

    // User cancelled the dialog.
    if (name == null) return;

    setState(() => _isSaving = true);

    try {
      if (_savedRecordId != null) {
        // Record already exists (auto-saved) — just update it.
        await ScanRepository.renameProduct(_savedRecordId!, name);
        await ScanRepository.toggleSaved(_savedRecordId!, true);
      } else {
        // Fallback: save fresh if auto-save hadn't finished yet.
        final record = await ScanRepository.saveScan(
          imagePath: widget.imagePath,
          rawText: widget.recognizedText,
          cleanedText: widget.recognizedText,
          analysis: analysis,
          productName: name,
          isSaved: true,
        );
        _savedRecordId = record.id;
      }

      if (!mounted) return;
      setState(() {
        _isSaved = true;
        _productName = name;
      });

      _showToast(context, '$name saved!', isSuccess: true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Save failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  // =========================================================
  // HELPERS
  // =========================================================

  // =========================================================
  // BEAUTIFUL TOAST NOTIFICATION
  // =========================================================

  void _showToast(BuildContext context, String message, {bool isSuccess = true}) {
    final overlay = Overlay.of(context);
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _ToastWidget(
        message: message,
        isSuccess: isSuccess,
        onDone: () => entry.remove(),
      ),
    );
    overlay.insert(entry);
  }

  /// Returns a suggested name like "Product 5" from the repo.
  Future<String> _suggestName() async {
    try {
      // Re-use the same counter logic as the repository.
      // We just peek at what the next default name would be.
      return await ScanRepository.peekNextName();
    } catch (_) {
      return 'My Product';
    }
  }

  Future<String?> _showNameDialog(String defaultName) async {
    final controller = TextEditingController(text: defaultName);
    // Select all text so user can easily type a new name
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
    String? result;

    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56, height: 56,
                decoration: const BoxDecoration(
                  color: AppTheme.softPink,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.bookmark_add_outlined,
                  color: AppTheme.primaryText,
                  size: 28,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Save Product',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Give this product a name to find it easily later.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.black45, fontSize: 13),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'e.g. My Cleanser',
                  filled: true,
                  fillColor: AppTheme.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 14,
                  ),
                ),
                textCapitalization: TextCapitalization.words,
                onSubmitted: (_) {
                  result = controller.text.trim();
                  Navigator.pop(ctx);
                },
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    result = controller.text.trim();
                    Navigator.pop(ctx);
                  },
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Save',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    side: const BorderSide(color: AppTheme.line),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: Colors.black54,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return (result?.isNotEmpty == true) ? result : null;
  }

  // =========================================================
  // BUILD
  // =========================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new),
          onPressed: () {
            if (widget.fromScan) {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(
                  builder: (_) => const ScanScreen(),
                ),
              );
            } else {
              Navigator.pop(context);
            }
          },
        ),
        title: Text(_productName),
        backgroundColor: AppTheme.background,
        elevation: 0,
        actions: [
          FutureBuilder<ProductAnalysis>(
            future: _analysisFuture,
            builder: (context, snapshot) {
              if (!snapshot.hasData) return const SizedBox.shrink();

              if (_isSaving) {
                return const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                );
              }

            if (snapshot.data!.ingredients.isEmpty) {
              return const SizedBox.shrink();
            }
            return TextButton.icon(
              onPressed: _isSaved
                  ? null
                  : () => _bookmarkProduct(snapshot.data!),
                icon: Icon(
                  _isSaved
                      ? Icons.bookmark
                      : Icons.bookmark_border,
                ),
                label: Text(_isSaved ? 'Saved' : 'Save'),
              );
            },
          ),
        ],
      ),
      body: FutureBuilder<ProductAnalysis>(
        future: _analysisFuture,
        builder: (context, snapshot) {
          final isLoading =
              snapshot.connectionState == ConnectionState.waiting;

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildProductImage(),
                const SizedBox(height: 16),

                if (isLoading)
                  const _SectionCard(
                    title: const Text(
                        'Processing Scan',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LinearProgressIndicator(),
                        SizedBox(height: 10),
                        Text(
                          'Extracting ingredients and analysing them using the machine learning model.',
                        ),
                      ],
                    ),
                  ),

                if (snapshot.hasError)
                  _SectionCard(
                    title: const Text(
                      'Analysis Error',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    child: Text(
                      'Unable to complete analysis: ${snapshot.error}',
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),

                if (snapshot.hasData) ...[
                  _buildOverallCard(snapshot.data!),
                  const SizedBox(height: 14),
                  _buildSmartCommentCard(snapshot.data!),
                  const SizedBox(height: 14),
                  _buildDescriptionCard(snapshot.data!),
                  const SizedBox(height: 14),
                  _buildRiskIngredientCards(snapshot.data!),
                  const SizedBox(height: 14),
                  _buildIngredientList(snapshot.data!),
                ],

                const SizedBox(height: 14),
              ],
            ),
          );
        },
      ),
    );
  }

  // =========================================================
  // UI SECTIONS
  // =========================================================

  Widget _buildProductImage() {
    final placeholder = ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        height: 220,
        width: double.infinity,
        color: AppTheme.softPink,
        child: const Icon(Icons.image_not_supported_outlined, size: 48),
      ),
    );

    if (widget.imagePath.isEmpty) return placeholder;

    // base64 — use try/decode as reliable check
    if (widget.imagePath.length > 200) {
      try {
        final bytes = base64Decode(widget.imagePath);
        return ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Image.memory(
            bytes,
            height: 220,
            width: double.infinity,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => placeholder,
          ),
        );
      } catch (_) {
        // not base64, fall through
      }
    }

    // https URL
    if (widget.imagePath.startsWith('http')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Image.network(
          widget.imagePath,
          height: 220,
          width: double.infinity,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => placeholder,
        ),
      );
    }

    // Local file
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: FutureBuilder<String>(
        future: ScanRepository.resolveImagePath(widget.imagePath),
        builder: (context, snap) {
          final path = snap.data ?? widget.imagePath;
          return Image.file(
            File(path),
            height: 220,
            width: double.infinity,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => placeholder,
          );
        },
      ),
    );
  }

  Widget _buildOverallCard(ProductAnalysis analysis) {

    // No ingredient detected
    if (analysis.ingredients.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.grey.withOpacity(0.12),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: Colors.grey.withOpacity(0.4),
            width: 1.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [

            const Text(
              'Analysis Status',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),

            const SizedBox(height: 12),

            const Text(
              'Unable to Analyze',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 10),

            const Text(
              'No cosmetic ingredient list was detected. '
              'Please retake the photo and ensure the ingredient section is clearly visible.',
            ),

            const SizedBox(height: 16),

            FilledButton.icon(
              onPressed: () {
                Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const ScanScreen(),
                  ),
                );
              },
              icon: const Icon(Icons.camera_alt_outlined),
              label: const Text('Retake Photo'),
            ),
          ],
        )
      );
    }

    final color = _statusColor(analysis.overallLabel);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.4), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Overall Product Safety',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(_statusIcon(analysis.overallLabel), color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  analysis.overallLabel,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ),
              Text(
                '${analysis.overallScore.toStringAsFixed(0)}%',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _overallExplanation(analysis),
            style: const TextStyle(height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _buildSmartCommentCard(ProductAnalysis analysis) {
  return _SmartCommentCard(
    comment: analysis.smartComment,
  );
}



  Widget _buildDescriptionCard(ProductAnalysis analysis) {

    if (analysis.ingredients.isEmpty) {
      return const SizedBox.shrink();
    }

    // ── Real external sources only ──────────────────────────
    // Filter out internal pipeline labels — users only care
    // about where the ingredient data actually came from.
    const internalSources = {
      'random forest ml model',
      'random forest ml api',
      'local ingredient database',
      'cloud firestore',
      'fallback analysis',
    };

    final realSources = analysis.dataSources
        .map((s) => s.trim())
        .where((s) => !internalSources.contains(s.toLowerCase()))
        .toSet()
        .toList();

    // ── Smart summary ───────────────────────────────────────
    // Instead of listing every ingredient's description,
    // build one paragraph that calls out what matters.

    final harmful = analysis.ingredients
        .where((i) => i.safetyLabel.toLowerCase() == 'harmful' ||
            i.safetyLabel.toLowerCase() == 'unsafe')
        .toList();

    final caution = analysis.ingredients
        .where((i) => i.safetyLabel.toLowerCase() == 'caution')
        .toList();

    final unknown = analysis.ingredients
        .where((i) =>
            i.safetyLabel.toLowerCase() != 'safe' &&
            i.safetyLabel.toLowerCase() != 'caution' &&
            i.safetyLabel.toLowerCase() != 'harmful' &&
            i.safetyLabel.toLowerCase() != 'unsafe' &&
            i.safetyLabel.toLowerCase() != 'safe with warning')
        .toList();

    final total = analysis.ingredients.length;
    final safeCount = analysis.ingredients
        .where((i) => i.safetyLabel.toLowerCase() == 'safe')
        .length;

    final harmfulCount = harmful.length;
    final cautionCount = caution.length;
    final unknownCount = unknown.length;


    return _SectionCard(
      title: const Text(
          'Analysis Summary',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
          ),
        ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [

          // ── Summary paragraph ──
          Column(
              children: [
                Text(
                    'This product contains $total detected ingredients.',
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.5,
                    ),
                  ),

                  const SizedBox(height: 16),
                _summaryItem(
                  Icons.check_circle,
                  Colors.green,
                  '$safeCount ingredients classified as safe',
                ),

                if (cautionCount > 0)
                  _summaryItem(
                    Icons.warning_amber_rounded,
                    Colors.orange,
                    '$cautionCount ingredients require caution',
                  ),

                if (harmfulCount > 0)
                  _summaryItem(
                    Icons.error,
                    Colors.red,
                    '$harmfulCount ingredient${harmfulCount > 1 ? 's' : ''} flagged as potentially harmful',
                  ),

                if (unknownCount > 0)
                  _summaryItem(
                    Icons.help,
                    Colors.grey,
                    '$unknownCount ingredient${unknownCount > 1 ? 's' : ''} not found in database',
                  ),
              ],
            ),

          // ── Sources ──
          if (realSources.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              'Data Sources',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: AppTheme.primaryText,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: realSources
                  .map(
                    (s) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.softPink,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        s,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.primaryText,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _summaryItem(
    IconData icon,
    Color color,
    String text,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [

          Icon(
            icon,
            color: color,
            size: 18,
          ),

          const SizedBox(width: 10),

          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 14,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRiskIngredientCards(ProductAnalysis analysis) {

  final caution = analysis.ingredients
      .where((e) =>
          e.safetyLabel.toLowerCase() == 'caution')
      .toList();

  final unsafe = analysis.ingredients
      .where((e) =>
          e.safetyLabel.toLowerCase() == 'unsafe' ||
          e.safetyLabel.toLowerCase() == 'harmful')
      .toList();

  if (caution.isEmpty && unsafe.isEmpty) {
    return const SizedBox.shrink();
  }

  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [

      if (caution.isNotEmpty)
        _RiskCard(
          title: 'Caution Ingredients',
          count: caution.length,
          ingredients: caution,
          color: Colors.orange,
        ),

      if (caution.isNotEmpty && unsafe.isNotEmpty)
        const SizedBox(height: 12),

      if (unsafe.isNotEmpty)
        _RiskCard(
          title: 'Unsafe Ingredients',
          count: unsafe.length,
          ingredients: unsafe,
          color: Colors.red,
        ),
    ],
  );
}

  Widget _buildIngredientList(ProductAnalysis analysis) {
    final sortedIngredients = [...analysis.ingredients];
    switch (_ingredientSort) {

        case 'A-Z':
          sortedIngredients.sort(
            (a, b) => a.name.compareTo(b.name),
          );
          break;

        case 'Z-A':
          sortedIngredients.sort(
            (a, b) => b.name.compareTo(a.name),
          );
          break;

        default: // Risk
          const priority = {
            'unsafe': 0,
            'harmful': 0,
            'caution': 1,
            'safe with warning': 2,
            'safe': 3,
          };

          sortedIngredients.sort((a, b) {
            return (priority[a.safetyLabel.toLowerCase()] ?? 99)
                .compareTo(
              priority[b.safetyLabel.toLowerCase()] ?? 99,
            );
          });
      }
    if (analysis.ingredients.isEmpty) {
    return const SizedBox.shrink();
  }

    return _SectionCard(
      title: Row(
        children: [
          Expanded(
            child: Text(
              'Ingredients (${sortedIngredients.length})',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),

          DropdownButton<String>(
            value: _ingredientSort,
            underline: const SizedBox(),
            items: const [

              DropdownMenuItem(
                value: 'Risk',
                child: Text('Risk'),
              ),

              DropdownMenuItem(
                value: 'A-Z',
                child: Text('A-Z'),
              ),

              DropdownMenuItem(
                value: 'Z-A',
                child: Text('Z-A'),
              ),
            ],
            onChanged: (value) {
              if (value == null) return;

              setState(() {
                _ingredientSort = value;
              });
            },
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: List.generate(sortedIngredients.length, (index) {
          final ingredient = sortedIngredients[index];

          return Column(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => IngredientDetailScreen(
                        ingredient: ingredient,
                      ),
                    ),
                  );
                },
                child: _IngredientSimpleTile(
                  ingredient: ingredient,
                ),
              ),
              if (index != sortedIngredients.length - 1)
                const Divider(height: 20),
            ],
          );
        }),
      ),
    );
  }

  // =========================================================
  // LABEL HELPERS
  // =========================================================

  String _overallExplanation(ProductAnalysis analysis) {
    final harmfulCount = analysis.ingredients
        .where((i) => i.safetyLabel.toLowerCase() == 'harmful')
        .length;
    final cautionCount = analysis.ingredients
        .where((i) => i.safetyLabel.toLowerCase() == 'caution')
        .length;
    final unknownCount = analysis.ingredients
        .where((i) => i.safetyLabel.toLowerCase() == 'not in database')
        .length;
    final allergyCount = analysis.ingredients.where((i) {
      final t = '${i.name} ${i.concern} ${i.recommendation}'.toLowerCase();
      return t.contains('allergy') ||
          t.contains('allergic') ||
          t.contains('sensitive') ||
          t.contains('sensitivity');
    }).length;

    if (harmfulCount > 0) {
      return 'The product contains at least one ingredient classified as harmful. Please review the ingredient list carefully before use.';
    }
    if (cautionCount >= 3) {
      return 'Several ingredients may require caution depending on formulation, concentration, or user sensitivity.';
    }
    if (cautionCount > 0) {
      return 'The product is generally acceptable, but some ingredients may need attention for sensitive or reactive skin.';
    }
    if (allergyCount > 0) {
      return 'This product is generally acceptable, but $allergyCount ingredient(s) may be related to allergy or sensitivity for certain users.';
    }
    if (unknownCount > 0) {
      return 'Some ingredients were detected but not found in the current database. Please verify them manually if needed.';
    }
    return 'Most ingredients are classified as safe for normal cosmetic use.';
  }

  Color _statusColor(String label) =>
      AppTheme.forProductLabel(label);

  IconData _statusIcon(String label) =>
      AppTheme.iconForProductLabel(label);
}

// =========================================================
// INGREDIENT TILE
// =========================================================

class _IngredientSimpleTile extends StatelessWidget {
  final IngredientAnalysis ingredient;
  const _IngredientSimpleTile({required this.ingredient});

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(ingredient.safetyLabel);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(_statusIcon(ingredient.safetyLabel), color: color, size: 26),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            ingredient.name.toUpperCase(),
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: color.withOpacity(0.12),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            ingredient.safetyLabel,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ),
        const SizedBox(width: 8),
        const Icon(
          Icons.chevron_right,
          size: 20,
          color: Colors.grey,
        ),
      ],
    );
  }

  Color _statusColor(String label) =>
      AppTheme.forIngredientLabel(label);

  IconData _statusIcon(String label) =>
      AppTheme.iconForIngredientLabel(label);
}

// =========================================================
// SECTION CARD
// =========================================================

class _SectionCard extends StatelessWidget {
  final Widget title;
  final Widget child;

  const _SectionCard({
    required this.title,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border.all(color: AppTheme.line),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          title,
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _RiskCard extends StatefulWidget {

    final String title;
    final int count;
    final List<IngredientAnalysis> ingredients;
    final Color color;

    const _RiskCard({
      required this.title,
      required this.count,
      required this.ingredients,
      required this.color,
    });

    @override
    State<_RiskCard> createState() => _RiskCardState();
  }

class _RiskCardState extends State<_RiskCard> {

  bool expanded = false;

  @override
  Widget build(BuildContext context) {

    final names = widget.ingredients
        .map((e) => e.name.toUpperCase())
        .toList();

    final preview =
        expanded ? names : names.take(4).toList();

    return GestureDetector(

      onTap: () {
        setState(() {
          expanded = !expanded;
        });
      },

      child: Container(

        padding: const EdgeInsets.all(14),

        decoration: BoxDecoration(
          color: widget.color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: widget.color.withOpacity(0.25),
          ),
        ),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [

            Row(
              children: [

                Expanded(
                  child: Text(
                    '${widget.title} (${widget.count})',
                    style: TextStyle(
                      color: widget.color,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),

                Icon(
                  expanded
                      ? Icons.expand_less
                      : Icons.expand_more,
                  color: widget.color,
                  size: 20,
                ),
              ],
            ),

            const SizedBox(height: 10),

            if (names.length > 4) ...[
              const SizedBox(height: 4),
            ],

            ...preview.map(
              (e) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• $e',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ),

            if (!expanded &&
                names.length > 4)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '...and ${names.length - 4} more',
                  style: TextStyle(
                    color: widget.color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (expanded &&
              names.length > 4)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Show less',
                style: TextStyle(
                  color: widget.color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SmartCommentCard extends StatefulWidget {
  final String comment;

  const _SmartCommentCard({
    required this.comment,
  });

  @override
  State<_SmartCommentCard> createState() =>
      _SmartCommentCardState();
}

class _SmartCommentCardState
    extends State<_SmartCommentCard> {

  bool expanded = false;

  @override
  Widget build(BuildContext context) {

    if (widget.comment.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8F2),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: Colors.orange.withOpacity(0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [

          const Row(
            children: [

              Icon(
                Icons.auto_awesome,
                size: 18,
                color: Colors.orange,
              ),

              SizedBox(width: 6),

              Text(
                'Safety Assessment',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),

            ],
          ),

          const SizedBox(height: 10),

          AnimatedCrossFade(

            duration: const Duration(milliseconds: 250),

            crossFadeState: expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,

            firstChild: Text(
              widget.comment,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                height: 1.5,
              ),
            ),

            secondChild: Text(
              widget.comment,
              style: const TextStyle(
                height: 1.5,
              ),
            ),

          ),

          if (widget.comment.length > 220)

            Align(

              alignment: Alignment.centerRight,

              child: TextButton(

                onPressed: () {

                  setState(() {
                    expanded = !expanded;
                  });

                },

                child: Text(
                  expanded
                      ? "Show Less"
                      : "Read More",
                ),

              ),

            ),

        ],
      ),
    );
  }
}

// =========================================================
// TOAST WIDGET — beautiful floating notification
// =========================================================

class _ToastWidget extends StatefulWidget {
  final String message;
  final bool isSuccess;
  final VoidCallback onDone;

  const _ToastWidget({
    required this.message,
    required this.isSuccess,
    required this.onDone,
  });

  @override
  State<_ToastWidget> createState() => _ToastWidgetState();
}

class _ToastWidgetState extends State<_ToastWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _opacity;
  late Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _opacity = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    _slide   = Tween<Offset>(
      begin: const Offset(0, 0.3),
      end:   Offset.zero,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));

    _ctrl.forward();

    // Auto dismiss after 2.5s
    Future.delayed(const Duration(milliseconds: 2500), () {
      if (mounted) {
        _ctrl.reverse().then((_) => widget.onDone());
      }
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.isSuccess
        ? AppTheme.safe
        : AppTheme.unsafe;
    final bg = widget.isSuccess
        ? AppTheme.safe.withOpacity(0.12)
        : AppTheme.unsafe.withOpacity(0.12);
    final icon = widget.isSuccess
        ? Icons.check_circle_rounded
        : Icons.error_rounded;

    return Positioned(
      bottom: 40,
      left: 24,
      right: 24,
      child: FadeTransition(
        opacity: _opacity,
        child: SlideTransition(
          position: _slide,
          child: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 18, vertical: 14,
              ),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: color.withOpacity(0.3)),
                boxShadow: [
                  BoxShadow(
                    color: color.withOpacity(0.15),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Icon(icon, color: color, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.message,
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
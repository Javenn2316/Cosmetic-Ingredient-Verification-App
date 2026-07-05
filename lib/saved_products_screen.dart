import 'package:flutter/material.dart';

import 'app_theme.dart';

import 'models/analysis_models.dart';
import 'result_screen.dart';
import 'services/storage/scan_repository.dart';
import 'home_screen.dart';
import 'history_screen.dart';
import 'scan_screen.dart';

class SavedProductsScreen extends StatelessWidget {
  const SavedProductsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,

      bottomNavigationBar: _BottomNavigation(
        currentIndex: 3,
        onTap: (index) => _handleNavigation(context, index),
      ),

      appBar: AppBar(
        title: const Text('Saved Products'),
        backgroundColor: AppTheme.background,
        elevation: 0,
      ),
      body: StreamBuilder<List<ScanRecord>>(
        stream: ScanRepository.watchSavedProducts(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final products = snapshot.data ?? const [];

          if (products.isEmpty) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.bookmark_outline, size: 56, color: Colors.black26),
                  SizedBox(height: 14),
                  Text(
                    'No saved products yet.',
                    style: TextStyle(color: Colors.black45),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Tap the bookmark icon after scanning to save.',
                    style: TextStyle(color: Colors.black38, fontSize: 13),
                  ),
                ],
              ),
            );
          }

          // Group by overall label — include all possible labels
          final grouped = <String, List<ScanRecord>>{};
          for (final p in products) {
            grouped.putIfAbsent(p.overallLabel, () => []).add(p);
          }

          // Show in severity order
          final orderedLabels = [
            'Unsafe',
            'Harmful',
            'Caution',
            'Safe with Warnings',
            'Safe with Warning',
            'Safe',
          ].where((l) => grouped[l]?.isNotEmpty == true).toList();

          // Any label not in the ordered list goes at the bottom
          final otherLabels = grouped.keys
              .where((l) => !orderedLabels.contains(l))
              .toList();

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              ...orderedLabels.map(
                (label) => _GroupSection(
                  label: label,
                  products: grouped[label]!,
                ),
              ),
              ...otherLabels.map(
                (label) => _GroupSection(
                  label: label,
                  products: grouped[label]!,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

void _handleNavigation(BuildContext context, int index) {
  switch (index) {

    case 0:
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => const HomeScreen(),
        ),
      );
      break;

    case 1:
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => const ScanScreen(),
        ),
      );
      break;

    case 2:
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => const HistoryScreen(),
        ),
      );
      break;

    case 3:
      break;
  }
}

// =========================================================
// GROUP SECTION
// =========================================================

class _GroupSection extends StatelessWidget {
  final String label;
  final List<ScanRecord> products;

  const _GroupSection({
    required this.label,
    required this.products,
  });

  @override
  Widget build(BuildContext context) {
    final color = _labelColor(label);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10, top: 4),
          child: Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
        ),
        ...products.map(
          (product) => _SavedProductCard(product: product),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Color _labelColor(String label) =>
      AppTheme.forProductLabel(label);
}

// =========================================================
// SAVED PRODUCT CARD
// =========================================================

class _SavedProductCard extends StatelessWidget {
  final ScanRecord product;

  const _SavedProductCard({required this.product});

  void _openResult(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ResultScreen(
          imagePath: product.imagePath,
          recognizedText: product.rawText,
          existingRecord: product,
          fromScan: false,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _openResult(context),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.line),
        ),
        child: Row(
          children: [
            // ── Info ──
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.productName,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${product.overallScore.toStringAsFixed(0)}% · ${product.ingredients.length} ingredients',
                    style: const TextStyle(
                      color: Colors.black54,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),

            // ── Edit name ──
            IconButton(
              tooltip: 'Rename',
              onPressed: () => _showRenameDialog(context, product),
              icon: const Icon(Icons.edit_outlined, size: 20),
            ),

            // ── Unbookmark ──
            IconButton(
              tooltip: 'Remove from saved',
              onPressed: () => _confirmUnsave(context, product),
              icon: const Icon(
                Icons.bookmark_remove_outlined,
                size: 20,
                color: Color(0xFF8A6B4B),
              ),
            ),

            // ── Chevron ──
            const Icon(
              Icons.chevron_right,
              color: Colors.black38,
            ),
          ],
        ),
      ),
    );
  }

  

  // ── Toast notification ──────────────────────────────────

  void _showToast(BuildContext context, String message, {bool isSuccess = true}) {
    final overlay = Overlay.of(context);
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _SavedToastWidget(
        message: message,
        isSuccess: isSuccess,
        onDone: () => entry.remove(),
      ),
    );
    overlay.insert(entry);
  }

  // ── Rename dialog ────────────────────────────────────────

  Future<void> _showRenameDialog(
    BuildContext context,
    ScanRecord product,
  ) async {
    final controller = TextEditingController(text: product.productName);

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
                  Icons.edit_outlined,
                  color: Color(0xFF8A6B4B),
                  size: 26,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Rename Product',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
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
                onSubmitted: (_) async {
                  final value = controller.text.trim();
                  if (value.isNotEmpty) {
                    await ScanRepository.renameProduct(product.id, value);
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () async {
                    final value = controller.text.trim();
                    if (value.isNotEmpty) {
                      await ScanRepository.renameProduct(product.id, value);
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                        _showToast(context, 'Renamed to $value!', isSuccess: true);
                      }
                    } else {
                      if (ctx.mounted) Navigator.pop(ctx);
                    }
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
                    side: const BorderSide(color: Color(0xFFD4C4B0)),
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
  }

  // ── Confirm unsave ───────────────────────────────────────

  Future<void> _confirmUnsave(
    BuildContext context,
    ScanRecord product,
  ) async {
    final confirmed = await showDialog<bool>(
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
                  Icons.bookmark_remove_outlined,
                  color: Color(0xFF8A6B4B),
                  size: 28,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Remove from Saved?',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text.rich(
                TextSpan(
                  style: const TextStyle(
                    color: Colors.black54,
                    fontSize: 14,
                    height: 1.4,
                  ),
                  children: [
                    TextSpan(
                      text: product.productName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Colors.black87,
                      ),
                    ),
                    const TextSpan(text: ' will be removed from saved products but will remain in your history.'),
                  ],
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFC0392B),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Remove',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    side: const BorderSide(color: Color(0xFFD4C4B0)),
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

    if (confirmed == true) {
      await ScanRepository.toggleSaved(product.id, false);
      _showToast(context, '${product.productName} removed from saved!', isSuccess: true);
    }
  }
}

// =========================================================
// TOAST WIDGET
// =========================================================

class _SavedToastWidget extends StatefulWidget {
  final String message;
  final bool isSuccess;
  final VoidCallback onDone;

  const _SavedToastWidget({
    required this.message,
    required this.isSuccess,
    required this.onDone,
  });

  @override
  State<_SavedToastWidget> createState() => _SavedToastWidgetState();
}

class _SavedToastWidgetState extends State<_SavedToastWidget>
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
    Future.delayed(const Duration(milliseconds: 2500), () {
      if (mounted) _ctrl.reverse().then((_) => widget.onDone());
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
        ? const Color(0xFF2D6A4F)
        : const Color(0xFFC0392B);
    final bg = widget.isSuccess
        ? const Color(0xFFD8F3DC)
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
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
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


class _BottomNavigation extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const _BottomNavigation({
    required this.currentIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const items = [
      (Icons.home_outlined, 'Home'),
      (Icons.camera_alt_outlined, 'Camera'),
      (Icons.history_rounded, 'History'),
      (Icons.bookmark_outline_rounded, 'Saved'),
    ];

    return Container(
      margin: const EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16,
      ),
      padding: const EdgeInsets.symmetric(
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 20,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: List.generate(items.length, (index) {
          final item = items[index];
          final selected = currentIndex == index;

          return InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => onTap(index),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    item.$1,
                    color: selected ? AppTheme.accent : Colors.grey,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item.$2,
                    style: TextStyle(
                      color: selected ? AppTheme.accent : Colors.grey,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}
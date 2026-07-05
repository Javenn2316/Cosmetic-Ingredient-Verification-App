import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'models/analysis_models.dart';
import 'result_screen.dart';
import 'services/storage/scan_repository.dart';
import 'home_screen.dart';
import 'saved_products_screen.dart';
import 'scan_screen.dart';

// =========================================================
// HISTORY SCREEN
// =========================================================

// ── Image helper — handles base64, https URL, and local file path ──────────
Widget _buildScanImage({
  required String imagePath,
  required double width,
  required double height,
  required Widget placeholder,
}) {
  if (imagePath.isEmpty) return placeholder;

  // https URL
  if (imagePath.startsWith('http')) {
    return Image.network(
      imagePath,
      width: width, height: height, fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => placeholder,
    );
  }

  // Try base64 decode (most reliable check)
  if (imagePath.length > 200) {
    try {
      final bytes = base64Decode(imagePath);
      return Image.memory(
        bytes,
        width: width, height: height, fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => placeholder,
      );
    } catch (_) {
      // not base64, fall through to local file
    }
  }

  // Local file
  return FutureBuilder<String>(
    future: ScanRepository.resolveImagePath(imagePath),
    builder: (_, snap) {
      final path = snap.data ?? imagePath;
      return Image.file(
        File(path),
        width: width, height: height, fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => placeholder,
      );
    },
  );
}


class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  bool _selecting = false;

  // ValueNotifier so card widgets can listen individually —
  // changing selection never rebuilds the whole list.
  final ValueNotifier<Set<String>> _selected = ValueNotifier({});

  // Swipe-select tracking
  bool?   _swipeSelecting;   // true = selecting, false = deselecting
  String? _lastSwipedId;

  @override
  void dispose() {
    _selected.dispose();
    super.dispose();
  }

  // ── Mode helpers ─────────────────────────────────────────

  void _enterSelectMode(String? firstId) {
    setState(() => _selecting = true);
    if (firstId != null) {
      _selected.value = {firstId};
    }
  }

  void _exitSelectMode() {
    setState(() => _selecting = false);
    _selected.value = {};
    _swipeSelecting = null;
    _lastSwipedId = null;
  }

  void _toggleItem(String id) {
    final next = Set<String>.from(_selected.value);
    if (next.contains(id)) {
      next.remove(id);
    } else {
      next.add(id);
    }
    _selected.value = next;
  }

  void _selectAll(List<ScanRecord> scans) {
    _selected.value = scans.map((s) => s.id).toSet();
  }

  void _deselectAll() {
    _selected.value = {};
  }

  // Called when finger enters a card during a swipe gesture
  void _onSwipeEnter(String id) {
    if (!_selecting) return;
    if (id == _lastSwipedId) return;
    _lastSwipedId = id;

    final next = Set<String>.from(_selected.value);
    // First card touched in this swipe determines add/remove mode
    _swipeSelecting ??= !next.contains(id);

    if (_swipeSelecting!) {
      next.add(id);
    } else {
      next.remove(id);
    }
    _selected.value = next;
  }

  void _onSwipeEnd() {
    _swipeSelecting = null;
    _lastSwipedId = null;
  }

  Future<void> _deleteSelected() async {
    final ids = Set<String>.from(_selected.value);
    if (ids.isEmpty) return;

    final count = ids.length;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _DeleteConfirmSheet(count: count),
    );
    if (confirmed != true || !mounted) return;

    final overlay = Overlay.of(context);
    for (final id in ids) {
      await ScanRepository.deleteScan(id);
    }
    _exitSelectMode();

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _HistoryToastWidget(
        message: '$count ${count == 1 ? 'scan' : 'scans'} deleted',
        onDone: () => entry.remove(),
      ),
    );
    overlay.insert(entry);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
        backgroundColor: AppTheme.background,

        bottomNavigationBar: _BottomNavigation(
          currentIndex: 2,
          onTap: (index) => _handleNavigation(context, index),
        ),
        appBar: _buildAppBar(),
        body: StreamBuilder(
        stream: ScanRepository.watchHistory(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Error loading history:\n${snapshot.error}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.red),
                ),
              ),
            );
          }

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final scans = snapshot.data ?? const [];

          if (scans.isEmpty) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.history_rounded, size: 56, color: Colors.black26),
                  SizedBox(height: 14),
                  Text(
                    'No scan history yet.',
                    style: TextStyle(color: Colors.black45),
                  ),
                ],
              ),
            );
          }

          return Column(
            children: [
              // Action bar — only visible in select mode
              if (_selecting)
                ValueListenableBuilder<Set<String>>(
                  valueListenable: _selected,
                  builder: (_, sel, __) => _SelectActionBar(
                    selectedCount: sel.length,
                    totalCount: scans.length,
                    allSelected: sel.length == scans.length,
                    onSelectAll: () => _selectAll(scans),
                    onDeselectAll: _deselectAll,
                    onDelete: _deleteSelected,
                  ),
                ),

              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                  itemCount: scans.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final scan = scans[index];

                    if (_selecting) {
                      return ValueListenableBuilder<Set<String>>(
                        valueListenable: _selected,
                        builder: (_, sel, __) => _SelectableCard(
                          scan: scan,
                          isSelected: sel.contains(scan.id),
                          onTap: () => _toggleItem(scan.id),
                          onSwipeEnter: () => _onSwipeEnter(scan.id),
                          onSwipeEnd: _onSwipeEnd,
                        ),
                      );
                    }

                    return _HistoryCard(
                      scan: scan,
                      onLongPress: () => _enterSelectMode(scan.id),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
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
        break;

      case 3:
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => const SavedProductsScreen(),
          ),
        );
        break;
    }
  }

  PreferredSizeWidget _buildAppBar() {
    if (_selecting) {
      return AppBar(
        backgroundColor: AppTheme.background,
        elevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.close, size: 22),
          onPressed: _exitSelectMode,
          tooltip: 'Cancel',
        ),
        title: const Text(
          'Select',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
      );
    }

    return AppBar(
      backgroundColor: AppTheme.background,
      elevation: 0,
      title: const Text('Scan History'),
      actions: [
        IconButton(
          icon: const Icon(Icons.checklist_rounded),
          tooltip: 'Select to delete',
          onPressed: () => _enterSelectMode(null),
        ),
      ],
    );
  }
}

// =========================================================
// SELECT ACTION BAR  (count / select-all / delete)
// =========================================================

class _SelectActionBar extends StatelessWidget {
  final int selectedCount;
  final int totalCount;
  final bool allSelected;
  final VoidCallback onSelectAll;
  final VoidCallback onDeselectAll;
  final VoidCallback onDelete;

  const _SelectActionBar({
    required this.selectedCount,
    required this.totalCount,
    required this.allSelected,
    required this.onSelectAll,
    required this.onDeselectAll,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: Color(0xFFFBF8F3),
        border: Border(bottom: BorderSide(color: Color(0xFFE8DDD2))),
      ),
      child: Row(
        children: [
          // Select all toggle
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: allSelected ? onDeselectAll : onSelectAll,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Circle(checked: allSelected),
                const SizedBox(width: 7),
                Text(
                  allSelected ? 'Deselect All' : 'Select All',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF8A6B4B),
                  ),
                ),
              ],
            ),
          ),

          const Spacer(),

          // Count label
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: Text(
              selectedCount == 0 ? 'None' : '$selectedCount selected',
              key: ValueKey(selectedCount),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: selectedCount > 0
                    ? const Color(0xFF333333)
                    : Colors.black38,
              ),
            ),
          ),

          const SizedBox(width: 12),

          // Delete button
          _DeleteChip(
            enabled: selectedCount > 0,
            onTap: onDelete,
          ),
        ],
      ),
    );
  }
}

class _Circle extends StatelessWidget {
  final bool checked;
  const _Circle({required this.checked});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: checked ? const Color(0xFF8A6B4B) : Colors.transparent,
        border: Border.all(
          color: checked ? const Color(0xFF8A6B4B) : const Color(0xFFB0A090),
          width: 2,
        ),
      ),
      child: checked
          ? const Icon(Icons.check, size: 12, color: Colors.white)
          : null,
    );
  }
}

class _DeleteChip extends StatelessWidget {
  final bool enabled;
  final VoidCallback onTap;
  const _DeleteChip({required this.enabled, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
        decoration: BoxDecoration(
          color: enabled
              ? const Color(0xFFC0392B)
              : AppTheme.line,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.delete_outline_rounded,
              size: 15,
              color: enabled ? Colors.white : Colors.black26,
            ),
            const SizedBox(width: 4),
            Text(
              'Delete',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: enabled ? Colors.white : Colors.black26,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =========================================================
// SELECTABLE CARD  (select mode)
// Supports swipe-to-select via onSwipeEnter / onSwipeEnd
// =========================================================

class _SelectableCard extends StatelessWidget {
  final ScanRecord scan;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onSwipeEnter;
  final VoidCallback onSwipeEnd;

  const _SelectableCard({
    required this.scan,
    required this.isSelected,
    required this.onTap,
    required this.onSwipeEnter,
    required this.onSwipeEnd,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      // No vertical drag here — let scroll pass through
      child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFF8A6B4B).withOpacity(0.07)
                : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF8A6B4B)
                  : AppTheme.line,
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              // Checkbox — drag down over this column to multi-select
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                onVerticalDragUpdate: (_) => onSwipeEnter(),
                onVerticalDragEnd: (_) => onSwipeEnd(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                  child: _Circle(checked: isSelected),
                ),
              ),
              const SizedBox(width: 7),

              // Thumbnail
              ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: _buildScanImage(
                  imagePath: scan.imagePath,
                  width: 58,
                  height: 58,
                  placeholder: _thumb(),
                ),
              ),
              const SizedBox(width: 12),

              // Text
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      scan.productName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _fmt(scan.analyzedAt),
                      style: const TextStyle(
                        color: Colors.black45,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 6),
                    _LabelBadge(
                      label: scan.overallLabel,
                      score: scan.overallScore,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
    );
  }

  Widget _thumb() => Container(
        width: 58,
        height: 58,
        color: AppTheme.softPink,
        child: const Icon(Icons.image_not_supported_outlined, size: 20),
      );

  String _fmt(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '${dt.day}/${dt.month}/${dt.year}  $h:$m';
  }
}

// =========================================================
// HISTORY CARD  (normal mode — swipe-to-delete + long-press)
// =========================================================

class _HistoryCard extends StatelessWidget {
  final ScanRecord scan;
  final VoidCallback onLongPress;
  const _HistoryCard({required this.scan, required this.onLongPress});

  @override
  Widget build(BuildContext context) {
    return _SwipeToDeleteCard(
      scan: scan,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ResultScreen(
              imagePath: scan.imagePath,
              recognizedText: scan.rawText,
              existingRecord: scan,
               fromScan: false,
            ),
          ),
        ),
        onLongPress: onLongPress,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppTheme.line),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: _buildScanImage(
                  imagePath: scan.imagePath,
                  width: 72,
                  height: 72,
                  placeholder: _placeholder(),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      scan.productName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _formatDate(scan.analyzedAt),
                      style: const TextStyle(
                        color: Colors.black54,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _LabelBadge(
                      label: scan.overallLabel,
                      score: scan.overallScore,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: scan.isSaved ? 'Saved' : 'Save',
                onPressed: () async {
                  try {
                    final newSaved = !scan.isSaved;
                    await ScanRepository.toggleSaved(scan.id, newSaved);
                    if (context.mounted) {
                      final overlay = Overlay.of(context);
                      late OverlayEntry entry;
                      entry = OverlayEntry(
                        builder: (_) => _HistoryToastWidget(
                          message: newSaved
                              ? '${scan.productName} saved'
                              : '${scan.productName} removed from saved',
                          onDone: () => entry.remove(),
                        ),
                      );
                      overlay.insert(entry);
                    }
                  } catch (e) {
                    debugPrint('=== TOGGLE SAVED ERROR: $e ===');
                  }
                },
                icon: Icon(
                  scan.isSaved ? Icons.bookmark : Icons.bookmark_border,
                  color: const Color(0xFF8A6B4B),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _placeholder() => Container(
        width: 72,
        height: 72,
        color: AppTheme.softPink,
        child: const Icon(Icons.image_not_supported_outlined),
      );

  String _formatDate(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '${dt.day}/${dt.month}/${dt.year}  $h:$m';
  }
}

// =========================================================
// SWIPE TO DELETE CARD
// =========================================================

class _SwipeToDeleteCard extends StatefulWidget {
  final ScanRecord scan;
  final Widget child;
  const _SwipeToDeleteCard({required this.scan, required this.child});

  @override
  State<_SwipeToDeleteCard> createState() => _SwipeToDeleteCardState();
}

class _SwipeToDeleteCardState extends State<_SwipeToDeleteCard> {
  double _dragOffset = 0;
  bool   _revealed   = false;
  static const double _revealWidth = 80;

  void _onDragUpdate(DragUpdateDetails d) => setState(() {
    _dragOffset = (_dragOffset + d.delta.dx).clamp(-_revealWidth, 0.0);
  });

  void _onDragEnd(DragEndDetails d) {
    if (_dragOffset < -_revealWidth / 2) {
      setState(() { _dragOffset = -_revealWidth; _revealed = true; });
    } else {
      _close();
    }
  }

  void _close() => setState(() { _dragOffset = 0; _revealed = false; });

  Future<void> _confirmDelete() async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _DeleteConfirmSheet(count: 1),
    );
    if (confirmed == true && mounted) {
      final overlay = Overlay.of(context);
      await ScanRepository.deleteScan(widget.scan.id);
      late OverlayEntry entry;
      entry = OverlayEntry(
        builder: (_) => _HistoryToastWidget(
          message: '${widget.scan.productName} deleted',
          onDone: () => entry.remove(),
        ),
      );
      overlay.insert(entry);
    } else {
      _close();
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd:    _onDragEnd,
      onTap: _revealed ? _close : null,
      child: Stack(
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFFC0392B),
                borderRadius: BorderRadius.circular(18),
              ),
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              child: GestureDetector(
                onTap: _confirmDelete,
                child: const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.delete_outline, color: Colors.white, size: 24),
                    SizedBox(height: 4),
                    Text(
                      'Delete',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            transform: Matrix4.translationValues(_dragOffset, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

// =========================================================
// DELETE CONFIRM SHEET
// =========================================================

class _DeleteConfirmSheet extends StatelessWidget {
  final int count;
  const _DeleteConfirmSheet({required this.count});

  @override
  Widget build(BuildContext context) {
    final label = count == 1 ? '1 Scan' : '$count Scans';
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 4,
            margin: const EdgeInsets.only(bottom: 18),
            decoration: BoxDecoration(
              color: Colors.black12,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: const BoxDecoration(
              color: Color(0xFFFDECEC),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.delete_outline_rounded,
              color: Color(0xFFC0392B),
              size: 26,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Delete $label?',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          const Text(
            'This cannot be undone.',
            style: TextStyle(color: Colors.black45, fontSize: 14),
          ),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFC0392B),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text(
                'Delete $label',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () => Navigator.pop(context, false),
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
    );
  }
}

// =========================================================
// LABEL BADGE
// =========================================================

class _LabelBadge extends StatelessWidget {
  final String label;
  final double score;
  const _LabelBadge({required this.label, required this.score});

  @override
  Widget build(BuildContext context) {
    final color = AppTheme.forProductLabel(label);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.14),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '$label  ·  ${score.toStringAsFixed(0)}%',
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
      ),
    );
  }
}

// =========================================================
// TOAST
// =========================================================

class _HistoryToastWidget extends StatefulWidget {
  final String message;
  final VoidCallback onDone;
  const _HistoryToastWidget({required this.message, required this.onDone});

  @override
  State<_HistoryToastWidget> createState() => _HistoryToastWidgetState();
}

class _HistoryToastWidgetState extends State<_HistoryToastWidget>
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
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.3),
      end: Offset.zero,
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
              padding:
                  const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                color: const Color(0xFFD8F3DC),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFF2D6A4F).withOpacity(0.3),
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF2D6A4F).withOpacity(0.12),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    color: Color(0xFF2D6A4F),
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.message,
                      style: const TextStyle(
                        color: Color(0xFF2D6A4F),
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
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import '../../models/analysis_models.dart';

// =========================================================
// ScanRepository
//
// Collection layout (Firestore):
//   users/{uid}/scan_history/{docId}
//
// Deletion logic:
//   - If isSaved = true  → set hiddenFromHistory = true
//                          (stays in Saved Products)
//   - If isSaved = false → delete permanently
//
// Image storage:
//   - On save, copy image to app's permanent directory
//   - Stored as: <appDir>/scans/<docId>.jpg
// =========================================================

class ScanRepository {
  ScanRepository._();

  static final FirebaseFirestore _db = FirebaseFirestore.instance;

  static String get _uid => FirebaseAuth.instance.currentUser?.uid ?? 'guest';

  static CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection('users').doc(_uid).collection('scan_history');

  // =========================================================
  // ENSURE USER DOCUMENT EXISTS
  // =========================================================

  static Future<void> _ensureUserDoc() async {
    try {
      debugPrint('=== ENSURE USER DOC: uid=$_uid ===');
      final userDoc = _db.collection('users').doc(_uid);
      final snap = await userDoc.get();
      debugPrint('User doc exists: ${snap.exists}');
      if (!snap.exists) {
        await userDoc.set({'uid': _uid});
        debugPrint('User doc created');
      }
    } catch (e, stack) {
      debugPrint('=== ENSURE USER DOC FAILED: $e ===');
      debugPrint('Stack: $stack');
      rethrow;
    }
  }

  // =========================================================
  // COPY IMAGE TO PERMANENT STORAGE
  // iOS temp files get cleaned up — we copy to app docs dir
  // =========================================================

  /// Compress image and encode as base64 for Firestore storage.
  /// Also keeps a local copy for fast display.
  /// Returns base64 string — works on any device without Firebase Storage.
  static Future<String> _saveImagePermanently(
    String tempPath,
    String docId,
  ) async {
    if (tempPath.isEmpty) return '';

    try {
      final file = File(tempPath);
      if (!await file.exists()) return '';

      // Compress image before encoding to Base64
      final compressedBytes = await FlutterImageCompress.compressWithFile(
        tempPath,
        quality: 45,
        minWidth: 1200,
        minHeight: 1200,
        format: CompressFormat.jpeg,
      );

      if (compressedBytes == null) {
        debugPrint('=== IMAGE COMPRESS FAILED ===');
        return '';
      }

      // Keep local original image for offline display
      try {
        final appDir = await getApplicationDocumentsDirectory();
        final scansDir = Directory('${appDir.path}/scans');

        if (!await scansDir.exists()) {
          await scansDir.create(recursive: true);
        }

        final dest = File('${scansDir.path}/$docId.jpg');

        if (!await dest.exists()) {
          await file.copy(dest.path);
          debugPrint('=== IMAGE SAVED LOCALLY: ${dest.path} ===');
        }
      } catch (_) {}

      final base64Str = base64Encode(compressedBytes);

      debugPrint(
        '=== COMPRESSED IMAGE: ${(compressedBytes.length / 1024).toStringAsFixed(1)} KB ===',
      );

      debugPrint(
        '=== BASE64 LENGTH: ${base64Str.length} chars ===',
      );

      return base64Str;
    } catch (e) {
      debugPrint('=== IMAGE ENCODE FAILED: \$e ===');
      return '';
    }
  }

  /// Get current full path for a stored image.
  /// Extracts just the filename and rebuilds path using current app dir.
  /// This handles iOS changing the container path on reinstall.
  /// Get local permanent path for same-device display
  static Future<String> _getLocalImagePath(
    String originalPath,
    String docId,
  ) async {
    if (originalPath.isEmpty) return '';
    try {
      final appDir = await getApplicationDocumentsDirectory();
      return '${appDir.path}/scans/$docId.jpg';
    } catch (_) {
      return originalPath;
    }
  }

  static Future<String> resolveImagePath(String stored) async {
    if (stored.isEmpty) return '';
    try {
      // Check if stored path still exists
      if (await File(stored).exists()) return stored;

      // Extract filename and rebuild with current app dir
      final fileName = stored.split('/').last;
      if (fileName.isEmpty) return stored;

      final appDir = await getApplicationDocumentsDirectory();
      final newPath = '${appDir.path}/scans/$fileName';

      if (await File(newPath).exists()) {
        debugPrint('=== IMAGE PATH RESOLVED: $newPath ===');
        return newPath;
      }
      return stored;
    } catch (e) {
      return stored;
    }
  }

  // =========================================================
  // SAVE / UPDATE SCAN
  // =========================================================

  static Future<ScanRecord> saveScan({
    required String imagePath,
    required String rawText,
    required String cleanedText,
    required ProductAnalysis analysis,
    String? existingId,
    String? productName,
    bool isSaved = false,
  }) async {
    debugPrint('=== SAVE SCAN START: uid=$_uid ===');
    print('SAVE SCAN CALLED');

    await _ensureUserDoc();

    final name = (productName?.trim().isNotEmpty == true)
        ? productName!.trim()
        : await _buildDefaultName();

    debugPrint('Saving as: $name');

    // Save image permanently first (before we have a docId,
    // use timestamp as temp name then rename after)
    final tempDocId =
        existingId ?? DateTime.now().millisecondsSinceEpoch.toString();
    final permanentImagePath = await _saveImagePermanently(
      imagePath,
      tempDocId,
    );

    // _saveImagePermanently always returns base64 (or empty)
    // Keep local path for same-device display
    final localPath = permanentImagePath.isEmpty
        ? ''
        : await _getLocalImagePath(imagePath, tempDocId);

    final payload = <String, dynamic>{
      'uid': _uid,
      'productName': name,
      'imagePath': localPath,
      'imageBase64': permanentImagePath,
      'rawText': rawText,
      'cleanedText': cleanedText,
      'overallLabel': analysis.overallLabel,
      'smartComment': analysis.smartComment,
      'overallScore': analysis.overallScore,
      'isSaved': isSaved,
      'hiddenFromHistory': false,
      'analyzedAt': FieldValue.serverTimestamp(),
      'ingredientResults': analysis.ingredients.map((i) => i.toMap()).toList(),
      'dataSources': analysis.dataSources,
    };

    try {
      if (existingId != null && existingId.isNotEmpty) {
        await _col.doc(existingId).set(payload, SetOptions(merge: true));
        final snap = await _col.doc(existingId).get();
        debugPrint('=== SAVE SCAN UPDATE OK: $existingId ===');
        return _toRecord(snap);
      }

      final ref = await _col.add(payload);
      final snap = await ref.get();
      debugPrint('=== SAVE SCAN NEW OK: ${ref.id} ===');
      return _toRecord(snap);
    } catch (e, stack) {
      debugPrint('=== SAVE SCAN FAILED: $e ===');
      debugPrint('Stack: $stack');
      rethrow;
    }
  }

  // =========================================================
  // UPDATE isSaved FLAG ONLY (bookmark / unbookmark)
  // =========================================================

  static Future<void> toggleSaved(String id, bool isSaved) async {
    if (isSaved) {
      // Bookmarking: also make visible in history
      await _col.doc(id).update({'isSaved': true, 'hiddenFromHistory': false});
    } else {
      // Unbookmarking: just remove saved flag
      await _col.doc(id).update({'isSaved': false});
    }
  }

  // =========================================================
  // RENAME PRODUCT
  // =========================================================

  static Future<void> renameProduct(String id, String name) =>
      _col.doc(id).update({'productName': name.trim()});

  // =========================================================
  // STREAMS
  // =========================================================

  /// Last [limit] scans for home screen (excludes hidden).
  static Stream<List<ScanRecord>> watchRecentScans({int limit = 5}) => _col
      .where('hiddenFromHistory', isEqualTo: false)
      .orderBy('analyzedAt', descending: true)
      .limit(limit)
      .snapshots()
      .map((s) => s.docs.map(_toRecord).toList());

  /// Full history — excludes records hidden by deletion.
  static Stream<List<ScanRecord>> watchHistory() => _col
      .orderBy('analyzedAt', descending: true)
      .snapshots()
      .map(
        (s) =>
            s.docs.map(_toRecord).where((r) => !r.hiddenFromHistory).toList(),
      );

  /// Only bookmarked scans (regardless of hiddenFromHistory).
  static Stream<List<ScanRecord>> watchSavedProducts() => _col
      .where('isSaved', isEqualTo: true)
      .orderBy('analyzedAt', descending: true)
      .snapshots()
      .map((s) => s.docs.map(_toRecord).toList());

  // =========================================================
  // DELETE
  // =========================================================

  /// Delete from history.
  /// - If isSaved = true  → hide from history, keep in Saved Products
  /// - If isSaved = false → delete permanently from Firestore
  static Future<void> deleteScan(String id) async {
    try {
      final snap = await _col.doc(id).get();
      final isSaved = snap.data()?['isSaved'] as bool? ?? false;

      if (isSaved) {
        // Keep in Saved Products, just hide from history
        await _col.doc(id).update({'hiddenFromHistory': true});
        debugPrint('=== SCAN HIDDEN FROM HISTORY: $id ===');
      } else {
        // Delete permanently
        await _col.doc(id).delete();
        debugPrint('=== SCAN DELETED: $id ===');
      }
    } catch (e) {
      debugPrint('=== DELETE FAILED: $e ===');
      rethrow;
    }
  }

  // =========================================================
  // PEEK NEXT DEFAULT NAME
  // =========================================================

  static Future<String> peekNextName() => _buildDefaultName();

  // =========================================================
  // HELPERS
  // =========================================================

  static Future<String> _buildDefaultName() async {
    final snap = await _col.count().get();
    final count = (snap.count ?? 0) + 1;
    return 'Product $count';
  }

  static ScanRecord _toRecord(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    final ts = data['analyzedAt'];

    // Prefer base64 if available (cross-device), fall back to path
    final imageBase64 = (data['imageBase64'] ?? '') as String;
    final imagePath = imageBase64.isNotEmpty
        ? imageBase64
        : (data['imagePath'] ?? '') as String;

    return ScanRecord(
      id: doc.id,
      productName: (data['productName'] ?? 'Scanned Product') as String,
      imagePath: imagePath,
      rawText: (data['rawText'] ?? '') as String,
      cleanedText: (data['cleanedText'] ?? '') as String,
      overallLabel: (data['overallLabel'] ?? 'Caution') as String,
      smartComment: (data['smartComment'] ?? '') as String,
      overallScore: ((data['overallScore'] ?? 0) as num).toDouble(),
      isSaved: (data['isSaved'] ?? false) as bool,
      hiddenFromHistory: (data['hiddenFromHistory'] ?? false) as bool,
      analyzedAt: ts is Timestamp ? ts.toDate() : DateTime.now(),
      ingredients: List<Map<String, dynamic>>.from(
        data['ingredientResults'] ?? const [],
      ).map(IngredientAnalysis.fromMap).toList(),
      dataSources: List<String>.from(data['dataSources'] ?? const []),
    );
  }
}

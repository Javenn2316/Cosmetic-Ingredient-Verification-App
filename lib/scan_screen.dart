import 'dart:io';

import 'package:camera/camera.dart';
import 'package:cosmetic_ingredient_app/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_theme.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';

import 'main.dart';
import 'processing_screen.dart';

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  CameraController? _cameraController;
  final ImagePicker _imagePicker = ImagePicker();

  bool _isCameraInitialized = false;
  bool _isProcessing = false;

  double _currentZoomLevel = 1.0;
  double _minZoomLevel = 1.0;
  double _maxZoomLevel = 1.0;
  double _baseZoomLevel = 1.0;
  double _frameScale = 0.82;
  bool _flashEnabled = false;

  Size _previewViewportSize = Size.zero;

  @override
  void initState() {
    super.initState();
    _initializeCamera();
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
    ]);
  }

  Future<void> _initializeCamera() async {
    if (cameras.isEmpty) return;

    _cameraController = CameraController(
      cameras.first,
      ResolutionPreset.high,
      enableAudio: false,
    );

    await _cameraController!.initialize();
    await _cameraController!.setFlashMode(
      FlashMode.off,
    );

    _minZoomLevel = await _cameraController!.getMinZoomLevel();
    _maxZoomLevel = await _cameraController!.getMaxZoomLevel();

    if (!mounted) return;

    setState(() {
      _currentZoomLevel = _minZoomLevel;
      _isCameraInitialized = true;
    });
  }

  Future<void> _captureAndScan() async {
    if (_cameraController == null ||
        !_cameraController!.value.isInitialized ||
        _previewViewportSize == Size.zero) {
      return;
    }

    try {
      final start = DateTime.now();

      final file = await _cameraController!.takePicture();

      debugPrint('PHOTO TAKEN');

      debugPrint(
        'TAKE PHOTO: ${DateTime.now().difference(start).inMilliseconds}ms',
      );

      if (_flashEnabled) {
        await _cameraController!.setFlashMode(
          FlashMode.off,
        );

        if (mounted) {
          setState(() {
            _flashEnabled = false;
          });
        }
      }

      final frame =
          _buildCenteredFrameRect(_previewViewportSize);

      final normalizedFrame = Rect.fromLTWH(
        frame.left / _previewViewportSize.width,
        frame.top / _previewViewportSize.height,
        frame.width / _previewViewportSize.width,
        frame.height / _previewViewportSize.height,
      );

      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ProcessingScreen(
            imagePath: file.path,
            normalizedFrame: normalizedFrame,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Capture failed: $e'),
        ),
      );
    }
  }

  Future<void> _pickFromGallery() async {
    try {
      // Step 1: Pick image from gallery
      final picked = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 100,
      );

      if (picked == null) return;
      if (!mounted) return;

      // Step 2: Crop — user can adjust framing before scan
      final cropped = await ImageCropper().cropImage(
        sourcePath: picked.path,
        uiSettings: [
          IOSUiSettings(
            title: 'Crop Ingredients',
            doneButtonTitle: 'Done',
            cancelButtonTitle: 'Cancel',
            rotateButtonsHidden: false,
            resetButtonHidden: false,
            aspectRatioLockEnabled: false,
          ),
          AndroidUiSettings(
            toolbarTitle: 'Crop Ingredients',
            toolbarColor: const Color(0xFF8A6B4B),
            toolbarWidgetColor: Colors.white,
            initAspectRatio: CropAspectRatioPreset.original,
            lockAspectRatio: false,
          ),
        ],
      );

      // User cancelled crop
      if (cropped == null) return;
      if (!mounted) return;

      // Step 3: Preview dialog after crop
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.transparent,
          child: Container(
            decoration: BoxDecoration(
              color: AppTheme.background,
              borderRadius: BorderRadius.circular(20),
            ),
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Confirm Image',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Make sure the ingredients list is clearly visible.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54, fontSize: 13),
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(
                    File(cropped.path),
                    height: 280,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('Choose Again'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('Scan This'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

      if (confirmed != true) {
        if (confirmed == false) _pickFromGallery();
        return;
      }

      // Step 4: Process the cropped image
      setState(() { _isProcessing = true; });

      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ProcessingScreen(
            imagePath: cropped.path,
            normalizedFrame: const Rect.fromLTWH(
              0,
              0,
              1,
              1,
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gallery import failed: $e')),
      );
    } finally {
      if (mounted) {
        setState(() { _isProcessing = false; });
      }
    }
  }

  Rect _buildCenteredFrameRect(Size viewportSize) {

    final isLandscape =
        viewportSize.width > viewportSize.height;

    final frameWidth =
        isLandscape
            ? viewportSize.width * 0.55
            : viewportSize.width * _frameScale;

    final frameHeight =
        isLandscape
            ? viewportSize.height * 0.70
            : frameWidth * 0.56;

    final left = (viewportSize.width - frameWidth) / 2;
    final top = (viewportSize.height - frameHeight) / 2;

    return Rect.fromLTWH(
      left,
      top,
      frameWidth,
      frameHeight,
    );
  }

  Future<void> _toggleFlash() async {

    if (_cameraController == null) return;

    _flashEnabled = !_flashEnabled;

    await _cameraController!.setFlashMode(
      _flashEnabled
          ? FlashMode.torch
          : FlashMode.off,
    );

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _setZoomLevel(double value) async {
    final limitedValue =
        value.clamp(_minZoomLevel, _maxZoomLevel > 6 ? 6.0 : _maxZoomLevel)
            .toDouble();

    setState(() {
      _currentZoomLevel = limitedValue;
    });

    await _cameraController?.setZoomLevel(limitedValue);
  }

  @override
  void dispose() {
    _cameraController?.dispose();
    SystemChrome.setPreferredOrientations(
    DeviceOrientation.values,
);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: !_isCameraInitialized
          ? const Center(
              child: CircularProgressIndicator(color: Colors.white),
            )
          : SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                    child: Row(
                      children: [
                        _TopActionButton(
                          icon: Icons.arrow_back_ios_new_rounded,
                          onTap: () {
                            Navigator.pushAndRemoveUntil(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const HomeScreen(),
                              ),
                              (route) => false,
                            );
                          },
                        ),
                        const Spacer(),
                        _TopActionButton(
                          icon: _flashEnabled
                              ? Icons.flash_on
                              : Icons.flash_off,
                          onTap: _toggleFlash,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        _previewViewportSize = Size(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );

                        final frame =
                            _buildCenteredFrameRect(_previewViewportSize);

                        return GestureDetector(
                          onScaleStart: (_) {
                            _baseZoomLevel = _currentZoomLevel;
                          },
                          onScaleUpdate: (details) async {
                            if (details.scale == 1) return;
                            await _setZoomLevel(
                              _baseZoomLevel * details.scale,
                            );
                          },
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: ClipRect(
                                  child: FittedBox(
                                    fit: BoxFit.cover,
                                    child: SizedBox(
                                      width: constraints.maxWidth,
                                      height: constraints.maxHeight,
                                      child: CameraPreview(
                                        _cameraController!,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _FrameOverlayPainter(frame: frame),
                                ),
                              ),
                              Positioned.fromRect(
                                rect: frame,
                                child: Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 2,
                                    ),
                                  ),
                                  child: const Center(
                                    child: Icon(
                                      Icons.center_focus_strong_rounded,
                                      color: Colors.white54,
                                      size: 26,
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                left: 24,
                                right: 24,
                                bottom: 22,
                                child: Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.42),
                                    borderRadius: BorderRadius.circular(22),
                                    border: Border.all(color: Colors.white12),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(
                                            Icons.crop_free_rounded,
                                            color: Colors.white,
                                            size: 18,
                                          ),
                                          const SizedBox(width: 8),
                                          const Text(
                                            'Frame Size',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const Spacer(),
                                          Text(
                                            '${(_frameScale * 100).round()}%',
                                            style: const TextStyle(
                                              color: Colors.white70,
                                            ),
                                          ),
                                        ],
                                      ),
                                      Slider(
                                        value: _frameScale,
                                        min: 0.55,
                                        max: 0.92,
                                        activeColor: Colors.white,
                                        inactiveColor: Colors.white30,
                                        onChanged: (value) {
                                          setState(() {
                                            _frameScale = value;
                                          });
                                        },
                                      ),

                                    ],
                                  ),
                                ),
                              ),
                              if (_isProcessing)
                              Positioned.fill(
                                child: Container(
                                  color: Colors.black54,
                                  child: const Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        CircularProgressIndicator(
                                          color: Colors.white,
                                        ),
                                        SizedBox(height: 16),
                                        Text(
                                          'Processing Image...',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
                    child: Column(
                      children: [
                        const Text(
                          'Keep only the ingredient text inside the frame.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (_isProcessing)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 14),
                            child: CircularProgressIndicator(
                              color: Colors.white,
                            ),
                          ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            GestureDetector(
                              onTap: _captureAndScan,
                              child: Container(
                                width: 88,
                                height: 88,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.grey.shade400,
                                    width: 6,
                                  ),
                                ),
                                child: Container(
                                  margin: const EdgeInsets.all(8),
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        TextButton.icon(
                          onPressed: _pickFromGallery,
                          icon: const Icon(Icons.photo_library_outlined),
                          label: const Text('Choose from Gallery'),
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _TopActionButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _TopActionButton({
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.35),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white12),
        ),
        child: Icon(icon, color: Colors.white),
      ),
    );
  }
}

class _FrameOverlayPainter extends CustomPainter {
  final Rect frame;

  const _FrameOverlayPainter({
    required this.frame,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final overlayPaint = Paint()..color = Colors.black.withOpacity(0.40);
    final clearPaint = Paint()..blendMode = BlendMode.clear;

    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawRect(Offset.zero & size, overlayPaint);
    canvas.drawRRect(
      RRect.fromRectAndRadius(frame, const Radius.circular(24)),
      clearPaint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FrameOverlayPainter oldDelegate) {
    return oldDelegate.frame != frame;
  }
}
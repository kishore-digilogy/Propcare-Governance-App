import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_snack_bar.dart';

class OdometerCaptureResult {
  final String? photoPath;
  final double? readingKm;
  final bool skippedPhoto;

  const OdometerCaptureResult({
    this.photoPath,
    this.readingKm,
    this.skippedPhoto = false,
  });
}

/// Unified single-screen pre check-in / check-out odometer flow:
/// message banner at top, odometer reading TextField, live back camera
/// preview (or captured photo with Retake), and action button on the same page.
class OdometerCapturePage extends StatefulWidget {
  final String actionLabel; // "Check In" | "Check Out"

  /// Test hook: avoids initializing native camera plugins in widget tests.
  final bool enableCameraOnInit;

  const OdometerCapturePage({
    super.key,
    required this.actionLabel,
    this.enableCameraOnInit = true,
  });

  static Future<OdometerCaptureResult?> open(
    BuildContext context, {
    required String actionLabel,
  }) {
    return Navigator.of(context).push<OdometerCaptureResult>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => OdometerCapturePage(actionLabel: actionLabel),
      ),
    );
  }

  @override
  State<OdometerCapturePage> createState() => _OdometerCapturePageState();
}

class _OdometerCapturePageState extends State<OdometerCapturePage>
    with WidgetsBindingObserver {
  final _picker = ImagePicker();
  final _readingController = TextEditingController();

  CameraController? _cameraController;
  bool _initializingCamera = false;
  bool _cameraReady = false;
  bool _capturingPhoto = false;
  bool _flashOn = false;
  String? _cameraError;
  String? _photoPath;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.enableCameraOnInit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _initBackCamera();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cameraController?.dispose();
    _readingController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      controller.dispose();
      _cameraController = null;
      if (mounted) setState(() => _cameraReady = false);
    } else if (state == AppLifecycleState.resumed &&
        _photoPath == null &&
        widget.enableCameraOnInit) {
      _initBackCamera();
    }
  }

  Future<bool> _ensureCameraPermission() async {
    var status = await Permission.camera.status;
    if (status.isGranted) return true;
    status = await Permission.camera.request();
    return status.isGranted;
  }

  Future<void> _initBackCamera() async {
    if (_initializingCamera) return;
    setState(() {
      _initializingCamera = true;
      _cameraError = null;
      _cameraReady = false;
    });

    try {
      final allowed = await _ensureCameraPermission();
      if (!allowed) {
        if (mounted) {
          setState(() {
            _cameraError =
                'Camera permission is needed for live odometer capture.';
          });
        }
        return;
      }

      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (mounted) {
          setState(() {
            _cameraError = 'No camera found on this device.';
          });
        }
        return;
      }

      final backCamera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      await _cameraController?.dispose();
      final controller = CameraController(
        backCamera,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      _cameraController = controller;
      await controller.initialize();
      await controller.setFlashMode(FlashMode.off);

      if (!mounted) return;
      setState(() {
        _cameraReady = true;
        _flashOn = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _cameraError = 'Camera preview unavailable. Use System Camera or Retry.';
        });
      }
    } finally {
      if (mounted) setState(() => _initializingCamera = false);
    }
  }

  Future<void> _toggleFlash() async {
    final controller = _cameraController;
    if (controller == null || !_cameraReady) return;
    try {
      final next = !_flashOn;
      await controller.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _flashOn = next);
    } catch (_) {}
  }

  Future<void> _captureFromPreview() async {
    final controller = _cameraController;
    if (controller == null || !_cameraReady || _capturingPhoto) return;
    setState(() => _capturingPhoto = true);
    try {
      final file = await controller.takePicture();
      if (!mounted) return;
      setState(() {
        _photoPath = file.path;
      });
    } catch (e) {
      if (mounted) {
        AppSnackBar.error(
          context,
          title: 'Capture failed',
          message: e.toString().replaceAll('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _capturingPhoto = false);
    }
  }

  Future<void> _openSystemCameraFallback() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.rear,
        imageQuality: 85,
        maxWidth: 1920,
      );
      if (file != null && mounted) {
        setState(() => _photoPath = file.path);
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.error(
          context,
          title: 'Camera error',
          message: e.toString().replaceAll('Exception: ', ''),
        );
      }
    }
  }

  void _retakePhoto() {
    setState(() => _photoPath = null);
    if (!_cameraReady && widget.enableCameraOnInit) {
      _initBackCamera();
    }
  }

  double? _parseOptionalReading({required bool strict}) {
    final raw = _readingController.text.trim().replaceAll(',', '');
    if (raw.isEmpty) return null;
    final parsed = double.tryParse(raw);
    if (parsed == null && strict) {
      AppSnackBar.error(
        context,
        title: 'Invalid reading',
        message: 'Enter a valid odometer number (km).',
      );
    }
    return parsed;
  }

  void _submitAndContinue() {
    final raw = _readingController.text.trim().replaceAll(',', '');
    double? reading;
    if (raw.isNotEmpty) {
      reading = _parseOptionalReading(strict: true);
      if (reading == null) return;
    }

    Navigator.of(context).pop(
      OdometerCaptureResult(
        photoPath: _photoPath,
        readingKm: reading,
        skippedPhoto: _photoPath == null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isCheckOut = widget.actionLabel.toLowerCase().contains('out');
    final hasPhoto = _photoPath != null && File(_photoPath!).existsSync();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.cardBg,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: AppColors.secondary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          '${widget.actionLabel} · Odometer',
          style: GoogleFonts.outfit(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: AppColors.secondary,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Message banner at top
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFED7AA)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.speed_rounded,
                      color: Color(0xFFEA580C),
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Enter odometer km & capture photo for ${widget.actionLabel.toLowerCase()}.',
                        style: GoogleFonts.outfit(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF9A3412),
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // 2. Odometer number TextField right above the camera
              TextField(
                controller: _readingController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                style: GoogleFonts.outfit(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
                decoration: InputDecoration(
                  labelText: 'Odometer reading (km)',
                  labelStyle: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF64748B),
                  ),
                  hintText: 'e.g. 45230.5',
                  hintStyle: GoogleFonts.outfit(color: const Color(0xFF94A3B8)),
                  prefixIcon: const Icon(
                    Icons.pin_outlined,
                    color: Color(0xFFEA580C),
                    size: 20,
                  ),
                  suffixText: 'km',
                  suffixStyle: GoogleFonts.outfit(
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF64748B),
                  ),
                  filled: true,
                  fillColor: Colors.white,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide:
                        const BorderSide(color: Color(0xFFEA580C), width: 1.4),
                  ),
                ),
              ),
              const SizedBox(height: 10),

              // 3. Inline Back Camera Viewfinder or Captured Photo Preview
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: _buildCameraBody(hasPhoto),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // 4. Bottom Check In / Check Out action button on the same page
              SizedBox(
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: _capturingPhoto ? null : _submitAndContinue,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isCheckOut
                        ? const Color(0xFFEF4444)
                        : AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: Icon(
                    isCheckOut ? Icons.logout_rounded : Icons.login_rounded,
                    size: 20,
                  ),
                  label: Text(
                    hasPhoto
                        ? widget.actionLabel
                        : '${widget.actionLabel} (Without Photo)',
                    style: GoogleFonts.outfit(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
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

  Widget _buildCameraBody(bool hasPhoto) {
    if (hasPhoto) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Image.file(
            File(_photoPath!),
            fit: BoxFit.cover,
          ),
          Positioned(
            top: 12,
            right: 12,
            child: Material(
              color: Colors.black.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: _retakePhoto,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.refresh_rounded,
                        color: Colors.white,
                        size: 16,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Retake',
                        style: GoogleFonts.outfit(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 12,
            left: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF16A34A).withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    color: Colors.white,
                    size: 15,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'Odometer photo captured',
                    style: GoogleFonts.outfit(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    if (_cameraReady && _cameraController != null) {
      final controller = _cameraController!;
      return Stack(
        fit: StackFit.expand,
        children: [
          ClipRect(
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: controller.value.previewSize?.height ?? 720,
                height: controller.value.previewSize?.width ?? 1280,
                child: CameraPreview(controller),
              ),
            ),
          ),
          Positioned(
            top: 12,
            right: 12,
            child: Material(
              color: Colors.black.withValues(alpha: 0.55),
              shape: const CircleBorder(),
              child: IconButton(
                onPressed: _toggleFlash,
                icon: Icon(
                  _flashOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                  color: _flashOn ? const Color(0xFFFBBF24) : Colors.white,
                  size: 20,
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 14,
            left: 0,
            right: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: _capturingPhoto ? null : _captureFromPreview,
                  child: Container(
                    width: 66,
                    height: 66,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.22),
                      border: Border.all(color: Colors.white, width: 3),
                    ),
                    child: Center(
                      child: _capturingPhoto
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            )
                          : Container(
                              width: 50,
                              height: 50,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white,
                              ),
                              child: const Icon(
                                Icons.camera_alt_rounded,
                                color: Color(0xFF0F172A),
                                size: 24,
                              ),
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Tap shutter to capture photo',
                    style: GoogleFonts.outfit(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    if (_initializingCamera) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(
              strokeWidth: 2.5,
              color: Color(0xFFEA580C),
            ),
            const SizedBox(height: 12),
            Text(
              'Starting back camera…',
              style: GoogleFonts.outfit(
                color: Colors.white70,
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.photo_camera_back_rounded,
              color: Colors.white70,
              size: 42,
            ),
            const SizedBox(height: 10),
            Text(
              _cameraError ?? 'Tap below to capture your odometer photo.',
              textAlign: TextAlign.center,
              style: GoogleFonts.outfit(
                color: Colors.white70,
                fontSize: 13,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: _initBackCamera,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEA580C),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('Retry Camera'),
                ),
                OutlinedButton.icon(
                  onPressed: _openSystemCameraFallback,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white54),
                  ),
                  icon: const Icon(Icons.camera_alt_outlined, size: 17),
                  label: const Text('System Camera'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

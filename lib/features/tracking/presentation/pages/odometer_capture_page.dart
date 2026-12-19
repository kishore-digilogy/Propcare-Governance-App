import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../widgets/gps_guard_dialog.dart';

class OdometerCaptureResult {
  final String? photoPath;
  final double? readingKm;
  final bool skippedPhoto;
  final String remarks;

  const OdometerCaptureResult({
    this.photoPath,
    this.readingKm,
    this.skippedPhoto = false,
    this.remarks = '',
  });
}

/// Unified single-screen pre check-in / check-out odometer flow:
/// friendly tip, odometer km, remarks (required when photo/km skipped),
/// live camera / captured photo, and action button.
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
  final _remarksController = TextEditingController();
  final _remarksFocus = FocusNode();

  CameraController? _cameraController;
  bool _initializingCamera = false;
  bool _cameraReady = false;
  bool _capturingPhoto = false;
  bool _flashOn = false;
  bool _attemptedSubmit = false;
  String? _cameraError;
  String? _photoPath;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _readingController.addListener(() {
      if (_attemptedSubmit && mounted) setState(() {});
    });
    _remarksController.addListener(() {
      if (_attemptedSubmit && mounted) setState(() {});
    });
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
    _remarksController.dispose();
    _remarksFocus.dispose();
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

  bool get _hasPhoto =>
      _photoPath != null && File(_photoPath!).existsSync();

  double? get _parsedReading {
    final raw = _readingController.text.trim().replaceAll(',', '');
    if (raw.isEmpty) return null;
    return double.tryParse(raw);
  }

  bool get _isCheckOut =>
      widget.actionLabel.toLowerCase().contains('out');

  /// Check-in: remarks required when photo or km is skipped.
  /// Check-out: remarks are always optional.
  bool get _remarksRequired =>
      !_isCheckOut && (!_hasPhoto || _parsedReading == null);

  Future<bool> _ensureCameraPermission() async {
    return ensureCameraPermissionWithDisclosure(context);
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
          _cameraError =
              'Camera preview unavailable. Use System Camera or Retry.';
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
      final allowed = await ensureCameraPermissionWithDisclosure(context);
      if (!allowed || !mounted) return;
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

  void _submitAndContinue() {
    setState(() => _attemptedSubmit = true);

    final raw = _readingController.text.trim().replaceAll(',', '');
    double? reading;
    if (raw.isNotEmpty) {
      reading = double.tryParse(raw);
      if (reading == null) {
        AppSnackBar.error(
          context,
          title: 'Invalid reading',
          message: 'Enter a valid odometer number (km).',
        );
        return;
      }
    }

    // Check-out: no remarks field / key. Check-in: still required when skipped.
    final remarks = _isCheckOut ? '' : _remarksController.text.trim();
    if (!_isCheckOut && _remarksRequired && remarks.isEmpty) {
      AppSnackBar.warning(
        context,
        title: 'Remarks required',
        message: !_hasPhoto && reading == null
            ? 'Add a short note why odometer km and photo are skipped.'
            : !_hasPhoto
                ? 'Add a short note why you are checking in without a photo.'
                : 'Add a short note why odometer km is not entered.',
      );
      _remarksFocus.requestFocus();
      return;
    }

    Navigator.of(context).pop(
      OdometerCaptureResult(
        photoPath: _photoPath,
        readingKm: reading,
        skippedPhoto: !_hasPhoto,
        remarks: remarks,
      ),
    );
  }

  String get _remarksHelper {
    if (_isCheckOut || !_remarksRequired) {
      return 'Optional — add a note if needed';
    }
    if (!_hasPhoto && _parsedReading == null) {
      return 'Required — explain why km & photo are skipped';
    }
    if (!_hasPhoto) {
      return 'Required — explain why photo is skipped';
    }
    return 'Required — explain why odometer km is skipped';
  }

  @override
  Widget build(BuildContext context) {
    final isCheckOut = _isCheckOut;
    final hasPhoto = _hasPhoto;
    final remarksMissing =
        _attemptedSubmit && _remarksRequired && _remarksController.text.trim().isEmpty;
    final accent = isCheckOut ? const Color(0xFFEF4444) : AppColors.primary;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: Color(0xFF334155)),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          widget.actionLabel,
          style: GoogleFonts.outfit(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF0F172A),
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildFriendlyBanner(isCheckOut: isCheckOut),
              const SizedBox(height: 12),
              _buildOdometerField(accent: accent),
              if (!isCheckOut) ...[
                const SizedBox(height: 10),
                _buildRemarksField(
                  accent: accent,
                  remarksMissing: remarksMissing,
                ),
              ],
              const SizedBox(height: 12),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0F172A).withValues(alpha: 0.12),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: _buildCameraBody(hasPhoto),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: _capturingPhoto ? null : _submitAndContinue,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: accent.withValues(alpha: 0.55),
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

  Widget _buildFriendlyBanner({required bool isCheckOut}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isCheckOut
              ? const [Color(0xFFFEF2F2), Color(0xFFFFF7F7)]
              : const [Color(0xFFEFF6FF), Color(0xFFF8FBFF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isCheckOut
              ? const Color(0xFFFECACA)
              : const Color(0xFFBFDBFE),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Icon(
              Icons.speed_rounded,
              color: isCheckOut
                  ? const Color(0xFFEF4444)
                  : AppColors.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Quick ${widget.actionLabel.toLowerCase()}',
                  style: GoogleFonts.outfit(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Enter km + snap odometer photo. Skipping either? Add a short remark.',
                  style: GoogleFonts.outfit(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF475569),
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOdometerField({required Color accent}) {
    return TextField(
      controller: _readingController,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
      ],
      style: GoogleFonts.outfit(
        fontSize: 16.5,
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
        prefixIcon: Icon(Icons.pin_outlined, color: accent, size: 20),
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
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
      ),
    );
  }

  Widget _buildRemarksField({
    required Color accent,
    required bool remarksMissing,
  }) {
    final required = _remarksRequired;
    final borderColor = remarksMissing
        ? const Color(0xFFEF4444)
        : required
            ? const Color(0xFFF59E0B)
            : const Color(0xFFE2E8F0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _remarksController,
          focusNode: _remarksFocus,
          maxLines: 2,
          minLines: 2,
          textInputAction: TextInputAction.done,
          style: GoogleFonts.outfit(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF0F172A),
            height: 1.35,
          ),
          decoration: InputDecoration(
            labelText: required ? 'Remarks *' : 'Remarks',
            labelStyle: GoogleFonts.outfit(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: remarksMissing
                  ? const Color(0xFFDC2626)
                  : const Color(0xFF64748B),
            ),
            hintText: 'e.g. Meter not visible / vehicle unavailable',
            hintStyle: GoogleFonts.outfit(
              color: const Color(0xFF94A3B8),
              fontSize: 13,
            ),
            prefixIcon: Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Icon(
                Icons.chat_bubble_outline_rounded,
                color: remarksMissing
                    ? const Color(0xFFEF4444)
                    : required
                        ? const Color(0xFFF59E0B)
                        : accent,
                size: 20,
              ),
            ),
            filled: true,
            fillColor: remarksMissing
                ? const Color(0xFFFEF2F2)
                : Colors.white,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: borderColor),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: borderColor),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: remarksMissing ? const Color(0xFFEF4444) : accent,
                width: 1.5,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Icon(
              required ? Icons.info_outline_rounded : Icons.check_circle_outline,
              size: 14,
              color: remarksMissing
                  ? const Color(0xFFDC2626)
                  : required
                      ? const Color(0xFFD97706)
                      : const Color(0xFF16A34A),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                remarksMissing
                    ? 'Please enter remarks to continue'
                    : _remarksHelper,
                style: GoogleFonts.outfit(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: remarksMissing
                      ? const Color(0xFFDC2626)
                      : required
                          ? const Color(0xFFB45309)
                          : const Color(0xFF64748B),
                ),
              ),
            ),
          ],
        ),
      ],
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
                    'Photo ready',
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
              color: Color(0xFF3B82F6),
            ),
            const SizedBox(height: 12),
            Text(
              'Starting camera…',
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
                    backgroundColor: AppColors.primary,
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

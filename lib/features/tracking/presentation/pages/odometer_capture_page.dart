import 'dart:io';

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

/// Pre check-in / check-out flow:
/// back camera (or Skip) → odometer text field → return result.
class OdometerCapturePage extends StatefulWidget {
  final String actionLabel; // "Check In" | "Check Out"

  const OdometerCapturePage({
    super.key,
    required this.actionLabel,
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

class _OdometerCapturePageState extends State<OdometerCapturePage> {
  final _picker = ImagePicker();
  final _readingController = TextEditingController();

  /// 0 = camera step, 1 = reading step
  int _step = 0;
  String? _photoPath;
  bool _skippedPhoto = false;
  bool _openingCamera = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openBackCamera();
    });
  }

  @override
  void dispose() {
    _readingController.dispose();
    super.dispose();
  }

  Future<bool> _ensureCameraPermission() async {
    var status = await Permission.camera.status;
    if (status.isGranted) return true;
    status = await Permission.camera.request();
    if (status.isGranted) return true;
    if (mounted) {
      AppSnackBar.error(
        context,
        title: 'Camera permission needed',
        message: 'Allow camera access to capture the odometer photo, or skip.',
      );
    }
    return false;
  }

  Future<void> _openBackCamera() async {
    if (_openingCamera) return;
    setState(() => _openingCamera = true);
    try {
      final allowed = await _ensureCameraPermission();
      if (!allowed) return;

      final file = await _picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.rear,
        imageQuality: 85,
        maxWidth: 1920,
      );
      if (!mounted) return;
      if (file != null) {
        setState(() {
          _photoPath = file.path;
          _skippedPhoto = false;
          _step = 1;
        });
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.error(
          context,
          title: 'Camera error',
          message: e.toString().replaceAll('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _openingCamera = false);
    }
  }

  void _skipPhoto() {
    setState(() {
      _photoPath = null;
      _skippedPhoto = true;
      _step = 1;
    });
  }

  void _submitReading() {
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

    Navigator.of(context).pop(
      OdometerCaptureResult(
        photoPath: _photoPath,
        readingKm: reading,
        skippedPhoto: _skippedPhoto || _photoPath == null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: _step == 0 ? _buildCameraStep() : _buildReadingStep(),
        ),
      ),
    );
  }

  Widget _buildCameraStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF7ED),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFFED7AA)),
          ),
          child: Row(
            children: [
              const Icon(Icons.speed_rounded, color: Color(0xFFEA580C)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Capture your vehicle odometer with the back camera before ${widget.actionLabel.toLowerCase()}.',
                  style: GoogleFonts.outfit(
                    fontSize: 13.5,
                    color: const Color(0xFF9A3412),
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Spacer(),
        Center(
          child: Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF1E8),
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFFDBA74), width: 2),
            ),
            child: _openingCamera
                ? const Padding(
                    padding: EdgeInsets.all(36),
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Color(0xFFEA580C),
                    ),
                  )
                : const Icon(
                    Icons.photo_camera_back_rounded,
                    size: 48,
                    color: Color(0xFFEA580C),
                  ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          _openingCamera ? 'Opening back camera…' : 'Ready to capture',
          textAlign: TextAlign.center,
          style: GoogleFonts.outfit(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF334155),
          ),
        ),
        const Spacer(),
        SizedBox(
          height: 48,
          child: ElevatedButton.icon(
            onPressed: _openingCamera ? null : _openBackCamera,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEA580C),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.camera_alt_rounded, size: 20),
            label: Text(
              'Open Back Camera',
              style: GoogleFonts.outfit(
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 46,
          child: OutlinedButton(
            onPressed: _openingCamera ? null : _skipPhoto,
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF64748B),
              side: const BorderSide(color: Color(0xFFCBD5E1)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              'Skip Photo',
              style: GoogleFonts.outfit(
                fontWeight: FontWeight.w600,
                fontSize: 14.5,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildReadingStep() {
    final hasPhoto = _photoPath != null && File(_photoPath!).existsSync();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasPhoto) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 16 / 10,
              child: Image.file(
                File(_photoPath!),
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: () {
              setState(() {
                _step = 0;
                _photoPath = null;
                _skippedPhoto = false;
              });
              _openBackCamera();
            },
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text(
              'Retake photo',
              style: GoogleFonts.outfit(fontWeight: FontWeight.w600),
            ),
          ),
        ] else
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline_rounded, color: Color(0xFF64748B)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Photo skipped. You can still enter the odometer reading.',
                    style: GoogleFonts.outfit(
                      fontSize: 13,
                      color: const Color(0xFF475569),
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 20),
        Text(
          'Odometer reading (km)',
          style: GoogleFonts.outfit(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF334155),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _readingController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          ],
          style: GoogleFonts.outfit(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF0F172A),
          ),
          decoration: InputDecoration(
            hintText: 'e.g. 45230.5',
            hintStyle: GoogleFonts.outfit(color: const Color(0xFF94A3B8)),
            filled: true,
            fillColor: Colors.white,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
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
              borderSide: const BorderSide(color: Color(0xFFEA580C), width: 1.4),
            ),
            suffixText: 'km',
            suffixStyle: GoogleFonts.outfit(
              fontWeight: FontWeight.w600,
              color: const Color(0xFF64748B),
            ),
          ),
        ),
        const Spacer(),
        SizedBox(
          height: 48,
          child: ElevatedButton(
            onPressed: _submitReading,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              'Continue ${widget.actionLabel}',
              style: GoogleFonts.outfit(
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () {
            setState(() => _step = 0);
          },
          child: Text(
            'Back',
            style: GoogleFonts.outfit(
              fontWeight: FontWeight.w600,
              color: const Color(0xFF64748B),
            ),
          ),
        ),
      ],
    );
  }
}

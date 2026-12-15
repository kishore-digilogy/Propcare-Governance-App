import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../core/network/dio_client.dart';
import '../../data/services/pdf_download_service.dart';

const Color kObsOrange = Color(0xFFEA580C);
const Color kObsOrangeLight = Color(0xFFFFF7ED);
const Color kObsDark = Color(0xFF0F172A);
const Color kObsSlate = Color(0xFF64748B);
const Color kObsBorder = Color(0xFFE2E8F0);

({Color bg, Color border, Color text}) observationStatusColors(String status) {
  switch (status.trim().toLowerCase()) {
    case 'closed':
      return (
        bg: const Color(0xFFF0FDF4),
        border: const Color(0xFFBBF7D0),
        text: const Color(0xFF16A34A),
      );
    case 'pending':
      return (
        bg: const Color(0xFFFFFBEB),
        border: const Color(0xFFFDE68A),
        text: const Color(0xFFD97706),
      );
    default:
      return (
        bg: const Color(0xFFFEF2F2),
        border: const Color(0xFFFECACA),
        text: const Color(0xFFDC2626),
      );
  }
}

({Color bg, Color border, Color text}) observationSeverityColors(
  String severity,
) {
  switch (severity.trim().toLowerCase()) {
    case 'critical':
      return (
        bg: const Color(0xFFFEF2F2),
        border: const Color(0xFFFCA5A5),
        text: const Color(0xFFB91C1C),
      );
    case 'high':
      return (
        bg: const Color(0xFFFFF7ED),
        border: const Color(0xFFFDBA74),
        text: const Color(0xFFEA580C),
      );
    case 'low':
      return (
        bg: const Color(0xFFF0F9FF),
        border: const Color(0xFFBAE6FD),
        text: const Color(0xFF0284C7),
      );
    default:
      return (
        bg: const Color(0xFFFFFBEB),
        border: const Color(0xFFFDE68A),
        text: const Color(0xFFB45309),
      );
  }
}

class ObservationBadgePill extends StatelessWidget {
  final String label;
  final Color bgColor;
  final Color textColor;
  final Color? borderColor;

  const ObservationBadgePill({
    super.key,
    required this.label,
    required this.bgColor,
    required this.textColor,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
        border: borderColor != null ? Border.all(color: borderColor!) : null,
      ),
      child: Text(
        label,
        style: GoogleFonts.outfit(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
      ),
    );
  }
}

/// Renders an attachment stored as a URL (`/api/uploads/...`, `https://...`)
/// or base64 data URI, using [DioClient.instance] for authenticated fetches,
/// supporting both images and documents (PDF, Word, Excel, PPT, TXT/CSV).
class ObservationAuthenticatedImage extends StatefulWidget {
  final String source;
  final String? fileName;
  final String emptyLabel;
  final double height;
  /// When set, tapping a non-previewable photo (failed / document placeholder)
  /// shows this snackbar instead of opening a document viewer.
  final String? unavailableMessage;

  const ObservationAuthenticatedImage({
    super.key,
    required this.source,
    this.fileName,
    this.emptyLabel = 'No Photo',
    this.height = 140,
    this.unavailableMessage,
  });

  @override
  State<ObservationAuthenticatedImage> createState() =>
      _ObservationAuthenticatedImageState();
}

class _ObservationAuthenticatedImageState
    extends State<ObservationAuthenticatedImage> {
  Uint8List? _bytes;
  String? _contentType;
  String _resolvedName = '';
  bool _isDocument = false;
  bool _loading = false;
  bool _failed = false;

  static const Set<String> _docExts = {
    'pdf',
    'doc',
    'docx',
    'xls',
    'xlsx',
    'ppt',
    'pptx',
    'csv',
    'txt',
  };

  @override
  void initState() {
    super.initState();
    _resolveSource();
  }

  @override
  void didUpdateWidget(covariant ObservationAuthenticatedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source ||
        oldWidget.fileName != widget.fileName) {
      _resolveSource();
    }
  }

  String _extractNameFromUrl(String src) {
    final hint = widget.fileName?.trim() ?? '';
    if (hint.isNotEmpty) return hint;
    try {
      final uri = Uri.parse(src);
      final qName = uri.queryParameters['name'] ??
          uri.queryParameters['filename'] ??
          '';
      if (qName.trim().isNotEmpty) return qName.trim();
      if (uri.pathSegments.isNotEmpty) {
        final last = uri.pathSegments.last.trim();
        if (last.contains('.')) return last;
      }
    } catch (_) {}
    return '';
  }

  String _extOf(String name) {
    final clean = name.split('?').first.trim().toLowerCase();
    final idx = clean.lastIndexOf('.');
    if (idx < 0 || idx == clean.length - 1) return '';
    return clean.substring(idx + 1);
  }

  bool _looksLikePdfBytes(Uint8List bytes) {
    return bytes.length >= 4 &&
        bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46; // %PDF
  }

  bool _looksLikeImageBytes(Uint8List bytes) {
    if (bytes.length < 4) return false;
    // PNG
    if (bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) {
      return true;
    }
    // JPEG
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return true;
    }
    // GIF
    if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) {
      return true;
    }
    // BMP
    if (bytes[0] == 0x42 && bytes[1] == 0x4D) {
      return true;
    }
    // WEBP (RIFF....WEBP)
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return true;
    }
    return false;
  }

  bool _detectIsDocument({
    required String name,
    String? contentType,
    Uint8List? bytes,
  }) {
    final ct = (contentType ?? '').toLowerCase();
    if (ct.startsWith('image/')) return false;
    if (ct.contains('pdf') ||
        ct.contains('msword') ||
        ct.contains('officedocument') ||
        ct.contains('ms-excel') ||
        ct.contains('ms-powerpoint') ||
        ct.startsWith('text/')) {
      return true;
    }
    final ext = _extOf(name);
    if (_docExts.contains(ext)) return true;
    if (bytes != null) {
      if (_looksLikePdfBytes(bytes)) return true;
      if (_looksLikeImageBytes(bytes)) return false;
    }
    return false;
  }

  String _extFromContentType(String? contentType) {
    final ct = (contentType ?? '').toLowerCase();
    if (ct.contains('pdf')) return 'PDF';
    if (ct.contains('spreadsheet') || ct.contains('excel')) return 'XLSX';
    if (ct.contains('wordprocessing') || ct.contains('msword')) return 'DOCX';
    if (ct.contains('presentation') || ct.contains('powerpoint')) return 'PPTX';
    if (ct.contains('csv')) return 'CSV';
    if (ct.startsWith('text/')) return 'TXT';
    return '';
  }

  Future<void> _resolveSource() async {
    final src = widget.source.trim();
    if (src.isEmpty) {
      setState(() {
        _bytes = null;
        _contentType = null;
        _resolvedName = '';
        _isDocument = false;
        _loading = false;
        _failed = false;
      });
      return;
    }

    final initialName = _extractNameFromUrl(src);
    final initialDoc = _detectIsDocument(name: initialName);

    if (src.startsWith('data:')) {
      try {
        final headerEnd = src.indexOf(',');
        final header = headerEnd >= 0 ? src.substring(5, headerEnd) : '';
        final mime = header.split(';').first.trim();
        final b64 = headerEnd >= 0 ? src.substring(headerEnd + 1) : src;
        final decoded = base64Decode(b64);
        final isDoc = _detectIsDocument(
          name: initialName,
          contentType: mime,
          bytes: decoded,
        );
        setState(() {
          _bytes = decoded;
          _contentType = mime;
          _resolvedName = initialName.isNotEmpty
              ? initialName
              : (isDoc ? 'document.${_extFromContentType(mime).toLowerCase()}' : 'image');
          _isDocument = isDoc;
          _loading = false;
          _failed = false;
        });
      } catch (_) {
        setState(() {
          _bytes = null;
          _isDocument = initialDoc;
          _resolvedName = initialName;
          _loading = false;
          _failed = !initialDoc;
        });
      }
      return;
    }

    setState(() {
      _bytes = null;
      _contentType = null;
      _resolvedName = initialName;
      _isDocument = initialDoc;
      _loading = true;
      _failed = false;
    });

    try {
      String requestUrl = src;
      if (src.startsWith('/api/')) {
        final base =
            DioClient.instance.options.baseUrl.replaceAll(RegExp(r'/$'), '');
        final stripped = src.substring(4); // remove leading /api
        requestUrl = '$base$stripped';
      } else if (src.startsWith('/')) {
        final base =
            DioClient.instance.options.baseUrl.replaceAll(RegExp(r'/$'), '');
        requestUrl = '$base$src';
      }

      final res = await DioClient.instance.get<List<int>>(
        requestUrl,
        options: Options(responseType: ResponseType.bytes),
      );
      final data = res.data;
      if (!mounted) return;
      final ct = res.headers.value('content-type');
      final disp = res.headers.value('content-disposition') ?? '';
      String dispName = initialName;
      final match = RegExp(r'filename="?([^";]+)"?').firstMatch(disp);
      if (match != null && (match.group(1) ?? '').trim().isNotEmpty) {
        dispName = match.group(1)!.trim();
      }

      if (data == null || data.isEmpty) {
        setState(() {
          _contentType = ct;
          _resolvedName = dispName;
          _isDocument = _detectIsDocument(name: dispName, contentType: ct);
          _loading = false;
          _failed = !_isDocument;
        });
      } else {
        final bytes = Uint8List.fromList(data);
        final isDoc = _detectIsDocument(
          name: dispName,
          contentType: ct,
          bytes: bytes,
        );
        setState(() {
          _bytes = bytes;
          _contentType = ct;
          _resolvedName = dispName;
          _isDocument = isDoc;
          _loading = false;
          _failed = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _isDocument = initialDoc;
        _resolvedName = initialName;
        _failed = !initialDoc;
      });
    }
  }

  void _openImagePreview(BuildContext context, Uint8List bytes) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            InteractiveViewer(
              child: Center(child: Image.memory(bytes, fit: BoxFit.contain)),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _displayExtLabel() {
    final ext = _extOf(_resolvedName).toUpperCase();
    if (ext.isNotEmpty) return ext;
    final ctExt = _extFromContentType(_contentType);
    if (ctExt.isNotEmpty) return ctExt;
    if (_bytes != null && _looksLikePdfBytes(_bytes!)) return 'PDF';
    return 'DOC';
  }

  Color _badgeColor(String ext) {
    switch (ext) {
      case 'PDF':
        return const Color(0xFFDC2626);
      case 'XLS':
      case 'XLSX':
      case 'CSV':
        return const Color(0xFF16A34A);
      case 'DOC':
      case 'DOCX':
        return const Color(0xFF2563EB);
      case 'PPT':
      case 'PPTX':
        return const Color(0xFFD97706);
      default:
        return kObsSlate;
    }
  }

  String? _extractDocumentPreviewSnippet(Uint8List bytes, String ext) {
    if (ext == 'TXT' || ext == 'CSV') {
      final text = utf8.decode(bytes, allowMalformed: true).trim();
      return text.isEmpty ? null : text;
    }
    if (ext == 'PDF') {
      final raw = latin1.decode(bytes, allowInvalid: true);
      final pageMatches = RegExp(r'/Type\s*/Page\b').allMatches(raw).length;
      final literals = RegExp(r'\(([^()]{3,80})\)')
          .allMatches(raw)
          .map((m) => m.group(1) ?? '')
          .where((s) => RegExp(r'[A-Za-z0-9]{2,}').hasMatch(s))
          .take(8)
          .toList();
      final parts = <String>[];
      if (pageMatches > 0) parts.add('Detected $pageMatches PDF Page(s)');
      if (literals.isNotEmpty) parts.add(literals.join('\n'));
      return parts.isEmpty ? null : parts.join('\n\n');
    }
    return null;
  }

  Future<void> _openDocumentPreview(BuildContext context) async {
    final ext = _displayExtLabel();
    final color = _badgeColor(ext);
    final name = _resolvedName.isNotEmpty
        ? _resolvedName
        : 'Training_Attachment.${ext.toLowerCase()}';
    final sizeKb = _bytes != null
        ? '${(_bytes!.length / 1024).toStringAsFixed(1)} KB'
        : 'Remote File';
    final snippet =
        _bytes != null ? _extractDocumentPreviewSnippet(_bytes!, ext) : null;

    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460, maxHeight: 520),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        ext,
                        style: GoogleFonts.outfit(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: GoogleFonts.outfit(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: kObsDark,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '$sizeKb · Document Preview',
                            style: GoogleFonts.outfit(
                              fontSize: 11.5,
                              color: kObsSlate,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close_rounded, color: kObsSlate),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: kObsBorder),
                    ),
                    child: SingleChildScrollView(
                      child: snippet != null
                          ? Text(
                              snippet,
                              style: GoogleFonts.outfit(
                                fontSize: 12.5,
                                height: 1.45,
                                color: kObsDark,
                              ),
                            )
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.description_outlined,
                                  size: 38,
                                  color: color,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '$ext Document Ready',
                                  style: GoogleFonts.outfit(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: kObsDark,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Uploaded to server. Tap Download / Save to store or open locally.',
                                  style: GoogleFonts.outfit(
                                    fontSize: 12,
                                    color: kObsSlate,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: Text(
                        'Close',
                        style: GoogleFonts.outfit(
                          fontWeight: FontWeight.w600,
                          color: kObsSlate,
                        ),
                      ),
                    ),
                    if (_bytes != null)
                      ElevatedButton.icon(
                        onPressed: () async {
                          try {
                            if (ext == 'PDF') {
                              final pdfService = NativePdfDownloadService();
                              final saved = await pdfService.saveAndNotifyPdf(
                                fileName: name.toLowerCase().endsWith('.pdf')
                                    ? name
                                    : '$name.pdf',
                                bytes: _bytes!,
                              );
                              await pdfService.openPdf(
                                filePath: saved.filePath,
                                contentUri: saved.contentUri,
                              );
                            } else {
                              final dir =
                                  await getApplicationDocumentsDirectory();
                              final file = File('${dir.path}/$name');
                              await file.writeAsBytes(_bytes!, flush: true);
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Saved document: ${file.path}',
                                  ),
                                ),
                              );
                            }
                          } catch (e) {
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Unable to open: $e')),
                            );
                          }
                        },
                        icon: const Icon(Icons.download_rounded, size: 17),
                        label: Text(
                          ext == 'PDF' ? 'Download & Open' : 'Save File',
                          style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kObsOrange,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showUnavailableSnack(BuildContext context) {
    final msg = widget.unavailableMessage?.trim();
    if (msg == null || msg.isEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: GoogleFonts.outfit()),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Widget _buildDocumentTile(BuildContext context) {
    final ext = _displayExtLabel();
    final color = _badgeColor(ext);
    final label = _resolvedName.isNotEmpty ? _resolvedName : '$ext Document';
    final compact = widget.height <= 80;
    final useComingSoon = (widget.unavailableMessage ?? '').trim().isNotEmpty;

    return GestureDetector(
      onTap: () {
        if (useComingSoon) {
          _showUnavailableSnack(context);
          return;
        }
        _openDocumentPreview(context);
      },
      child: Container(
        height: widget.height,
        width: double.infinity,
        padding: EdgeInsets.all(compact ? 4 : 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 5 : 6,
                vertical: compact ? 1 : 2,
              ),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                ext,
                style: GoogleFonts.outfit(
                  fontSize: compact ? 8.5 : 9.5,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
            SizedBox(height: compact ? 2 : 4),
            Icon(
              Icons.description_outlined,
              size: compact ? 15 : 22,
              color: color,
            ),
            SizedBox(height: compact ? 2 : 3),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  fontSize: compact ? 9 : 10.5,
                  fontWeight: FontWeight.w600,
                  color: kObsDark,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return SizedBox(
        height: widget.height,
        child: const Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2, color: kObsOrange),
          ),
        ),
      );
    }

    if (_isDocument) {
      return _buildDocumentTile(context);
    }

    if (_bytes != null) {
      return GestureDetector(
        onTap: () => _openImagePreview(context, _bytes!),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.memory(
            _bytes!,
            height: widget.height,
            width: double.infinity,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _buildDocumentTile(context),
          ),
        ),
      );
    }

    final useComingSoon = (widget.unavailableMessage ?? '').trim().isNotEmpty;
    return GestureDetector(
      onTap: useComingSoon ? () => _showUnavailableSnack(context) : null,
      child: Container(
        height: widget.height,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              _failed ? Icons.broken_image_outlined : Icons.image_outlined,
              size: 24,
              color: const Color(0xFF94A3B8),
            ),
            const SizedBox(height: 6),
            Text(
              _failed ? 'Unable to load image' : widget.emptyLabel,
              textAlign: TextAlign.center,
              style: GoogleFonts.outfit(
                fontSize: 12,
                color: const Color(0xFF94A3B8),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Interactive photo upload card ("Take Before Photo" / "Take After Photo").
class ObservationPhotoPickerBox extends StatelessWidget {
  final String label;
  final String buttonText;
  final String? photoUrl;
  final bool isUploading;
  final Future<void> Function(ImageSource source) onPickImage;
  final VoidCallback onRemove;

  const ObservationPhotoPickerBox({
    super.key,
    required this.label,
    required this.buttonText,
    required this.photoUrl,
    required this.isUploading,
    required this.onPickImage,
    required this.onRemove,
  });

  void _showPickerSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: kObsOrangeLight,
                  child: Icon(Icons.camera_alt_outlined, color: kObsOrange),
                ),
                title: Text(
                  'Take Photo with Camera',
                  style: GoogleFonts.outfit(fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  onPickImage(ImageSource.camera);
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: kObsOrangeLight,
                  child: Icon(Icons.photo_library_outlined, color: kObsOrange),
                ),
                title: Text(
                  'Choose from Gallery',
                  style: GoogleFonts.outfit(fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  onPickImage(ImageSource.gallery);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasPhoto = photoUrl != null && photoUrl!.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: kObsDark,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFFAFAFC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kObsBorder),
          ),
          child: isUploading
              ? const SizedBox(
                  height: 110,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: kObsOrange,
                        ),
                        SizedBox(height: 8),
                        Text('Uploading image...'),
                      ],
                    ),
                  ),
                )
              : hasPhoto
                  ? Column(
                      children: [
                        ObservationAuthenticatedImage(
                          source: photoUrl!,
                          height: 130,
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => _showPickerSheet(context),
                                icon: const Icon(
                                  Icons.camera_alt_outlined,
                                  size: 16,
                                  color: kObsOrange,
                                ),
                                label: Text(
                                  'Retake',
                                  style: GoogleFonts.outfit(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: kObsOrange,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(color: Color(0xFFFDBA74)),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: 'Remove photo',
                              onPressed: onRemove,
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                color: Color(0xFFDC2626),
                              ),
                            ),
                          ],
                        ),
                      ],
                    )
                  : SizedBox(
                      height: 88,
                      child: Center(
                        child: OutlinedButton.icon(
                          onPressed: () => _showPickerSheet(context),
                          icon: const Icon(
                            Icons.camera_alt_outlined,
                            size: 16,
                            color: kObsOrange,
                          ),
                          label: Text(
                            buttonText,
                            style: GoogleFonts.outfit(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: kObsOrange,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white,
                            side: const BorderSide(color: Color(0xFFFDBA74)),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    ),
        ),
      ],
    );
  }
}

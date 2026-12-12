import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

class DownloadedPdfResult {
  final String fileName;
  final String filePath;
  final String? contentUri;

  const DownloadedPdfResult({
    required this.fileName,
    required this.filePath,
    this.contentUri,
  });
}

abstract class PdfDownloadService {
  Future<DownloadedPdfResult> saveAndNotifyPdf({
    required String fileName,
    required Uint8List bytes,
  });

  Future<void> openPdf({
    required String filePath,
    String? contentUri,
  });
}

class NativePdfDownloadService implements PdfDownloadService {
  static const MethodChannel _channel = MethodChannel('propcare/pdf');

  @override
  Future<DownloadedPdfResult> saveAndNotifyPdf({
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (Platform.isAndroid) {
      try {
        await Permission.notification.request();
      } catch (_) {}
    }

    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'saveAndNotifyPdf',
        {
          'fileName': fileName,
          'bytes': bytes,
        },
      );
      if (result != null) {
        return DownloadedPdfResult(
          fileName: result['fileName']?.toString() ?? fileName,
          filePath: result['filePath']?.toString() ?? '',
          contentUri: result['contentUri']?.toString(),
        );
      }
    } on MissingPluginException {
      // Fallback to local app documents directory in headless/test environments.
    }

    final dir = await getApplicationDocumentsDirectory();
    final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final file = File('${dir.path}/$safeName');
    await file.writeAsBytes(bytes, flush: true);
    return DownloadedPdfResult(fileName: safeName, filePath: file.path);
  }

  @override
  Future<void> openPdf({
    required String filePath,
    String? contentUri,
  }) async {
    await _channel.invokeMethod<void>('openPdf', {
      'filePath': filePath,
      'contentUri': contentUri,
    });
  }
}

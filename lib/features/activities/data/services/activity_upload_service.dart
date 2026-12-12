import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../../core/network/dio_client.dart';
import '../models/activity_detail_model.dart';

/// Uploads and fetches supporting files for MMR / MIS and R&R activity emails.
class ActivityUploadService {
  ActivityUploadService({Dio? dio}) : _dio = dio ?? DioClient.instance;

  static const int maxFiles = 10;
  static const int maxFileBytes = 25 * 1024 * 1024; // 25 MB

  static const List<String> allowedExtensions = [
    'png',
    'jpg',
    'jpeg',
    'webp',
    'heic',
    'heif',
    'gif',
    'bmp',
    'ppt',
    'pptx',
    'pdf',
    'doc',
    'docx',
    'xls',
    'xlsx',
  ];

  final Dio _dio;

  Future<(Map<String, dynamic>?, String, String?)> _uploadRaw({
    required String fileName,
    Uint8List? bytes,
    String? filePath,
  }) async {
    late final MultipartFile multipart;
    if (bytes != null) {
      if (bytes.length > maxFileBytes) {
        throw Exception('$fileName exceeds the 25 MB limit');
      }
      multipart = MultipartFile.fromBytes(bytes, filename: fileName);
    } else if (filePath != null && filePath.isNotEmpty) {
      multipart = await MultipartFile.fromFile(filePath, filename: fileName);
    } else {
      throw Exception('Unable to read selected file');
    }

    final formData = FormData.fromMap({'file': multipart});
    final response = await _dio.post(
      '/uploads',
      data: formData,
      options: Options(contentType: Headers.multipartFormDataContentType),
    );

    final data = response.data;
    Map<String, dynamic>? obj;
    if (data is Map && data['upload'] is Map) {
      obj = Map<String, dynamic>.from(data['upload'] as Map);
    } else if (data is Map && data['data'] is Map) {
      obj = Map<String, dynamic>.from(data['data'] as Map);
    } else if (data is Map) {
      obj = Map<String, dynamic>.from(data);
    }

    // Prefer explicit upload id keys used by Digilogy /uploads
    final id = (obj?['id'] ??
                obj?['uploadId'] ??
                obj?['fileId'] ??
                (data is Map ? data['uploadId'] : null))
            ?.toString()
            .trim() ??
        '';

    final directUrl = (obj?['url'] ??
            obj?['fileUrl'] ??
            obj?['downloadUrl'] ??
            obj?['path'] ??
            (data is Map ? data['url'] : null))
        ?.toString()
        .trim();

    if (id.isEmpty && (directUrl == null || directUrl.isEmpty)) {
      throw Exception('Invalid upload response');
    }

    return (obj, id, directUrl);
  }

  Future<EmailAttachmentModel> uploadFile({
    required String fileName,
    Uint8List? bytes,
    String? filePath,
  }) async {
    final (obj, id, _) = await _uploadRaw(
      fileName: fileName,
      bytes: bytes,
      filePath: filePath,
    );
    if (id.isEmpty) {
      throw Exception('Invalid upload response');
    }
    return EmailAttachmentModel.fromJson({
      ...?obj,
      'id': id,
      if ((obj?['name']?.toString() ?? '').isEmpty) 'name': fileName,
    });
  }

  /// Uploads a photo via `/uploads` and returns its persisted URL.
  Future<String> uploadPhotoUrl({
    required String fileName,
    Uint8List? bytes,
    String? filePath,
  }) async {
    final (_, id, directUrl) = await _uploadRaw(
      fileName: fileName,
      bytes: bytes,
      filePath: filePath,
    );
    if (directUrl != null && directUrl.isNotEmpty) {
      return directUrl;
    }
    final base = _dio.options.baseUrl.replaceAll(RegExp(r'/$'), '');
    if (base.isEmpty) return '/uploads/$id?view=1';
    return '$base/uploads/$id?view=1';
  }

  /// Downloads attachment bytes via authenticated [Dio] for in-app preview.
  Future<Uint8List> fetchAttachmentBytes(String attachmentId) async {
    final response = await _dio.get<List<int>>(
      '/uploads/$attachmentId',
      queryParameters: const {'view': '1'},
      options: Options(responseType: ResponseType.bytes),
    );
    final raw = response.data;
    if (raw == null || raw.isEmpty) {
      throw Exception('Attachment preview is unavailable');
    }
    return Uint8List.fromList(raw);
  }
}

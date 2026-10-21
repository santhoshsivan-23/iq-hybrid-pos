import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import '../constants/app_constants.dart';
import 'auth_service.dart';
import 'firebase_service.dart';

/// Result of picking and uploading a product image.
class UploadResult {
  /// URL the backend serves the stored file from — this is what goes in the DB.
  final String? imageUrl;

  /// Unique file name the backend generated for the stored file.
  final String? filename;

  /// Original name of the file the user picked, for display only.
  final String? originalName;

  final String? error;

  /// True when the user dismissed the file picker without choosing anything.
  final bool cancelled;

  const UploadResult._({
    this.imageUrl,
    this.filename,
    this.originalName,
    this.error,
    this.cancelled = false,
  });

  const UploadResult.cancelled() : this._(cancelled: true);
  const UploadResult.failure(String message) : this._(error: message);

  const UploadResult.success({
    required String url,
    String? filename,
    String? originalName,
  }) : this._(imageUrl: url, filename: filename, originalName: originalName);

  bool get isSuccess => imageUrl != null;
}

/// Uploads product images picked from the device to the backend's file store.
///
/// Supports Firebase Cloud Storage and fallback Node.js multipart upload.
class UploadService {
  UploadService._();
  static final UploadService instance = UploadService._();

  static const List<String> allowedExtensions = ['png', 'jpg', 'jpeg', 'webp', 'gif'];

  /// Hard cap mirroring the backend's multer limit, so oversized files are
  /// rejected before they are sent over the wire.
  static const int maxBytes = 5 * 1024 * 1024;

  /// Overridable for tests; defaults to a plain client.
  http.Client client = http.Client();

  Future<String> _resolveBusinessId() async {
    try {
      final user = await AuthService.instance.getStoredUser();
      final bid = user?.businessId.trim() ?? '';
      return bid.isEmpty ? '100' : bid;
    } catch (_) {
      return '100';
    }
  }

  /// Opens the system file picker and uploads the chosen image.
  Future<UploadResult> pickAndUploadImage() async {
    FilePickerResult? picked;
    try {
      picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: allowedExtensions,
        allowMultiple: false,
        // Required so the bytes are available on web and desktop alike.
        withData: true,
      );
    } catch (e) {
      return UploadResult.failure('Could not open the file picker: $e');
    }

    if (picked == null || picked.files.isEmpty) {
      return const UploadResult.cancelled();
    }

    final file = picked.files.first;
    final bytes = file.bytes;

    if (bytes == null || bytes.isEmpty) {
      return const UploadResult.failure('That file could not be read. Please pick another image.');
    }

    if (bytes.length > maxBytes) {
      return const UploadResult.failure('Image is larger than 5 MB. Please pick a smaller file.');
    }

    return uploadBytes(bytes, file.name);
  }

  /// The image type of [bytes], or null when it is not one the backend takes.
  static MediaType? sniffImageType(List<int> bytes) {
    bool startsWith(List<int> signature, [int offset = 0]) {
      if (bytes.length < offset + signature.length) return false;
      for (var i = 0; i < signature.length; i++) {
        if (bytes[offset + i] != signature[i]) return false;
      }
      return true;
    }

    if (startsWith([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
      return MediaType('image', 'png');
    }
    if (startsWith([0xFF, 0xD8, 0xFF])) {
      return MediaType('image', 'jpeg');
    }
    if (startsWith([0x47, 0x49, 0x46, 0x38])) {
      return MediaType('image', 'gif');
    }
    // "RIFF" .... "WEBP"
    if (startsWith([0x52, 0x49, 0x46, 0x46]) &&
        startsWith([0x57, 0x45, 0x42, 0x50], 8)) {
      return MediaType('image', 'webp');
    }
    return null;
  }

  /// Uploads raw image [bytes] under [filename].
  Future<UploadResult> uploadBytes(List<int> bytes, String filename) async {
    final mediaType = sniffImageType(bytes);
    if (mediaType == null) {
      return const UploadResult.failure(
        'That file is not a PNG, JPG, WEBP or GIF image.',
      );
    }

    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _uploadBytesFirebase(bytes, filename, mediaType);
    }
    return _uploadBytesHttp(bytes, filename, mediaType);
  }

  Future<UploadResult> _uploadBytesFirebase(
    List<int> bytes,
    String filename,
    MediaType mediaType,
  ) async {
    try {
      final businessId = await _resolveBusinessId();
      final ext = filename.contains('.') ? filename.split('.').last : mediaType.subtype;
      final uniqueName = 'prod_${DateTime.now().millisecondsSinceEpoch}.$ext';
      final storagePath = 'businesses/$businessId/products/$uniqueName';

      final ref = PosFirebaseService.instance.storage.ref().child(storagePath);
      final metadata = SettableMetadata(
        contentType: '${mediaType.type}/${mediaType.subtype}',
        customMetadata: {
          'originalName': filename,
          'businessId': businessId,
        },
      );

      final uploadTask = await ref.putData(Uint8List.fromList(bytes), metadata);
      final downloadUrl = await uploadTask.ref.getDownloadURL();

      return UploadResult.success(
        url: downloadUrl,
        filename: uniqueName,
        originalName: filename,
      );
    } catch (e) {
      return UploadResult.failure('Could not upload image to Firebase Storage: $e');
    }
  }

  Future<UploadResult> _uploadBytesHttp(
    List<int> bytes,
    String filename,
    MediaType mediaType,
  ) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/upload');
      final request = http.MultipartRequest('POST', uri)
        ..headers.addAll(AppConstants.apiHeaders)
        ..files.add(http.MultipartFile.fromBytes(
          'image',
          bytes,
          filename: filename,
          contentType: mediaType,
        ));

      final streamed = await client.send(request).timeout(const Duration(seconds: 30));
      final response = await http.Response.fromStream(streamed);

      if (response.statusCode != 200) {
        return UploadResult.failure(
          _messageFrom(response.body) ??
              'Upload failed (${response.statusCode}). Please try again.',
        );
      }

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] != true || (body['imageUrl'] == null && body['path'] == null)) {
        return UploadResult.failure(body['message'] as String? ?? 'Upload failed.');
      }

      final url = (body['imageUrl'] as String?) ?? (body['path'] as String);
      return UploadResult.success(
        url: url,
        filename: body['filename'] as String?,
        originalName: filename,
      );
    } catch (e) {
      return UploadResult.failure('Could not reach the server to upload the image.');
    }
  }

  /// The `message` from an error response, or null when the body is not the
  /// JSON shape the API uses (a proxy's HTML error page, say).
  static String? _messageFrom(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['message'] is String) {
        return decoded['message'] as String;
      }
    } catch (_) {
      // Not JSON — fall back to the generic message.
    }
    return null;
  }
}

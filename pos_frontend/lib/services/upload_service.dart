import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import '../constants/app_constants.dart';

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
/// The backend writes the bytes under a generated unique name and returns the
/// URL it serves them from; only that URL is ever persisted, so nothing here
/// depends on the user pasting a link.
class UploadService {
  UploadService._();
  static final UploadService instance = UploadService._();

  static const List<String> allowedExtensions = ['png', 'jpg', 'jpeg', 'webp', 'gif'];

  /// Hard cap mirroring the backend's multer limit, so oversized files are
  /// rejected before they are sent over the wire.
  static const int maxBytes = 5 * 1024 * 1024;

  /// Overridable for tests; defaults to a plain client.
  http.Client client = http.Client();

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

  /// Uploads raw image [bytes] under [filename].
  ///
  /// Split out from the picker so it can be driven directly in tests and by
  /// any caller that already holds the bytes.
  Future<UploadResult> uploadBytes(List<int> bytes, String filename) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/upload');
      final request = http.MultipartRequest('POST', uri)
        ..headers.addAll(AppConstants.apiHeaders)
        ..files.add(http.MultipartFile.fromBytes('image', bytes, filename: filename));

      final streamed = await client.send(request).timeout(const Duration(seconds: 30));
      final response = await http.Response.fromStream(streamed);

      if (response.statusCode != 200) {
        return UploadResult.failure('Upload failed (${response.statusCode}). Please try again.');
      }

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] != true || body['imageUrl'] == null) {
        return UploadResult.failure(body['message'] as String? ?? 'Upload failed.');
      }

      return UploadResult.success(
        url: body['imageUrl'] as String,
        filename: body['filename'] as String?,
        originalName: filename,
      );
    } catch (e) {
      return UploadResult.failure('Could not reach the server to upload the image.');
    }
  }
}
